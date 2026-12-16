package syncengine

import (
	"bytes"
	"compress/gzip"
	"crypto/aes"
	"crypto/cipher"
	"crypto/hkdf"
	"crypto/hmac"
	"crypto/rand"
	"crypto/sha256"
	"encoding/base64"
	"encoding/hex"
	"errors"
	"fmt"
	"io"

	"golang.org/x/crypto/argon2"
)

var (
	ErrWrongPassphrase  = errors.New("wrong sync passphrase or recovery key")
	ErrCorruptedCipher  = errors.New("corrupted or tampered ciphertext")
	ErrDecompressLimit  = errors.New("decompressed payload exceeds safety limit")
)

const (
	MaxDecompressedBytes = 64 * 1024 * 1024 // 64 MiB decompression bomb guard
	defaultArgonTime     = uint32(3)
	defaultArgonMemory   = uint32(64 * 1024) // 64 MiB per RFC 9106 interactive profile
	defaultArgonThreads  = uint8(2)
)

type CryptoManifest struct {
	KDF               string `json:"kdf"` // "argon2id"
	SaltB64           string `json:"salt"`
	Time              uint32 `json:"time"`
	MemoryKiB         uint32 `json:"memoryKiB"`
	Threads           uint8  `json:"threads"`
	KeyVersion        int    `json:"keyVersion"`
	WrappedPassphrase string `json:"wrappedPassphrase"`
	WrappedRecovery   string `json:"wrappedRecovery"`
}

type RepositoryManifest struct {
	Protocol    int            `json:"protocol"`
	RepoID      string         `json:"repoID"`
	Epoch       int64          `json:"epoch"`
	CreatedAtMs int64          `json:"createdAtMs"`
	Crypto      CryptoManifest `json:"crypto"`
}

type KeyRing struct {
	RepoID     string
	Epoch      int64
	KeyVersion int
	MasterKey  []byte // 32 bytes
}

// CreateRepoCrypto generates a random 32-byte master key and a random 32-byte recovery key,
// wrapping the master key with both the user's passphrase (via Argon2id) and the recovery key.
func CreateRepoCrypto(repoID string, epoch int64, passphrase string) (*KeyRing, CryptoManifest, string, error) {
	if len(passphrase) < 6 {
		return nil, CryptoManifest{}, "", errors.New("passphrase must be at least 6 characters")
	}
	masterKey := make([]byte, 32)
	recoveryBytes := make([]byte, 32)
	salt := make([]byte, 16)
	if _, err := io.ReadFull(rand.Reader, masterKey); err != nil {
		return nil, CryptoManifest{}, "", err
	}
	if _, err := io.ReadFull(rand.Reader, recoveryBytes); err != nil {
		return nil, CryptoManifest{}, "", err
	}
	if _, err := io.ReadFull(rand.Reader, salt); err != nil {
		return nil, CryptoManifest{}, "", err
	}

	passWrapKey := argon2.IDKey([]byte(passphrase), salt, defaultArgonTime, defaultArgonMemory, defaultArgonThreads, 32)
	wrappedPass, err := sealRaw(passWrapKey, []byte(fmt.Sprintf("wrap:pass:%s:%d:1", repoID, epoch)), masterKey)
	if err != nil {
		return nil, CryptoManifest{}, "", err
	}
	wrappedRec, err := sealRaw(recoveryBytes, []byte(fmt.Sprintf("wrap:recovery:%s:%d:1", repoID, epoch)), masterKey)
	if err != nil {
		return nil, CryptoManifest{}, "", err
	}
	cm := CryptoManifest{
		KDF:               "argon2id",
		SaltB64:           base64.StdEncoding.EncodeToString(salt),
		Time:              defaultArgonTime,
		MemoryKiB:         defaultArgonMemory,
		Threads:           defaultArgonThreads,
		KeyVersion:        1,
		WrappedPassphrase: base64.StdEncoding.EncodeToString(wrappedPass),
		WrappedRecovery:   base64.StdEncoding.EncodeToString(wrappedRec),
	}
	recoveryKeyHex := hex.EncodeToString(recoveryBytes)
	kr := &KeyRing{RepoID: repoID, Epoch: epoch, KeyVersion: 1, MasterKey: masterKey}
	return kr, cm, recoveryKeyHex, nil
}

func UnlockWithPassphrase(m RepositoryManifest, passphrase string) (*KeyRing, error) {
	salt, err := base64.StdEncoding.DecodeString(m.Crypto.SaltB64)
	if err != nil {
		return nil, err
	}
	wrapped, err := base64.StdEncoding.DecodeString(m.Crypto.WrappedPassphrase)
	if err != nil {
		return nil, err
	}
	wrapKey := argon2.IDKey([]byte(passphrase), salt, m.Crypto.Time, m.Crypto.MemoryKiB, m.Crypto.Threads, 32)
	aad := []byte(fmt.Sprintf("wrap:pass:%s:%d:%d", m.RepoID, m.Epoch, m.Crypto.KeyVersion))
	mk, err := openRaw(wrapKey, aad, wrapped)
	if err != nil {
		return nil, ErrWrongPassphrase
	}
	return &KeyRing{RepoID: m.RepoID, Epoch: m.Epoch, KeyVersion: m.Crypto.KeyVersion, MasterKey: mk}, nil
}

func UnlockWithRecoveryKey(m RepositoryManifest, recoveryKeyHex string) (*KeyRing, error) {
	rk, err := hex.DecodeString(recoveryKeyHex)
	if err != nil || len(rk) != 32 {
		return nil, ErrWrongPassphrase
	}
	wrapped, err := base64.StdEncoding.DecodeString(m.Crypto.WrappedRecovery)
	if err != nil {
		return nil, err
	}
	aad := []byte(fmt.Sprintf("wrap:recovery:%s:%d:%d", m.RepoID, m.Epoch, m.Crypto.KeyVersion))
	mk, err := openRaw(rk, aad, wrapped)
	if err != nil {
		return nil, ErrWrongPassphrase
	}
	return &KeyRing{RepoID: m.RepoID, Epoch: m.Epoch, KeyVersion: m.Crypto.KeyVersion, MasterKey: mk}, nil
}

func (k *KeyRing) deriveSubkey(purpose string) ([]byte, error) {
	info := fmt.Sprintf("way2offer-sync-v1:%s:%d:kv%d:%s", k.RepoID, k.Epoch, k.KeyVersion, purpose)
	return hkdf.Key(sha256.New, k.MasterKey, nil, info, 32)
}

func (k *KeyRing) HMACObjectID(plain []byte) (string, error) {
	sub, err := k.deriveSubkey("object-hmac")
	if err != nil {
		return "", err
	}
	mac := hmac.New(sha256.New, sub)
	mac.Write(plain)
	return hex.EncodeToString(mac.Sum(nil)), nil
}

func (k *KeyRing) SealPayload(purpose, remotePath string, plain []byte) ([]byte, error) {
	sub, err := k.deriveSubkey(purpose)
	if err != nil {
		return nil, err
	}
	var gzBuf bytes.Buffer
	zw, err := gzip.NewWriterLevel(&gzBuf, gzip.DefaultCompression)
	if err != nil {
		return nil, err
	}
	if _, err := zw.Write(plain); err != nil {
		return nil, err
	}
	if err := zw.Close(); err != nil {
		return nil, err
	}
	aad := []byte(fmt.Sprintf("w2o-v1|%s|%d|%s|%s|kv%d", k.RepoID, k.Epoch, purpose, remotePath, k.KeyVersion))
	return sealRaw(sub, aad, gzBuf.Bytes())
}

func (k *KeyRing) OpenPayload(purpose, remotePath string, sealed []byte) ([]byte, error) {
	sub, err := k.deriveSubkey(purpose)
	if err != nil {
		return nil, err
	}
	aad := []byte(fmt.Sprintf("w2o-v1|%s|%d|%s|%s|kv%d", k.RepoID, k.Epoch, purpose, remotePath, k.KeyVersion))
	compressed, err := openRaw(sub, aad, sealed)
	if err != nil {
		return nil, ErrCorruptedCipher
	}
	zr, err := gzip.NewReader(bytes.NewReader(compressed))
	if err != nil {
		return nil, ErrCorruptedCipher
	}
	defer zr.Close()
	limited := io.LimitReader(zr, MaxDecompressedBytes+1)
	plain, err := io.ReadAll(limited)
	if err != nil {
		return nil, ErrCorruptedCipher
	}
	if len(plain) > MaxDecompressedBytes {
		return nil, ErrDecompressLimit
	}
	return plain, nil
}

func sealRaw(key, aad, plain []byte) ([]byte, error) {
	block, err := aes.NewCipher(key)
	if err != nil {
		return nil, err
	}
	gcm, err := cipher.NewGCM(block)
	if err != nil {
		return nil, err
	}
	nonce := make([]byte, gcm.NonceSize())
	if _, err := io.ReadFull(rand.Reader, nonce); err != nil {
		return nil, err
	}
	return gcm.Seal(nonce, nonce, plain, aad), nil
}

func openRaw(key, aad, sealed []byte) ([]byte, error) {
	block, err := aes.NewCipher(key)
	if err != nil {
		return nil, err
	}
	gcm, err := cipher.NewGCM(block)
	if err != nil {
		return nil, err
	}
	if len(sealed) < gcm.NonceSize()+gcm.Overhead() {
		return nil, ErrCorruptedCipher
	}
	nonce, ct := sealed[:gcm.NonceSize()], sealed[gcm.NonceSize():]
	return gcm.Open(nil, nonce, ct, aad)
}
