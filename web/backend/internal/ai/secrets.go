package ai

import (
	"crypto/aes"
	"crypto/cipher"
	"crypto/rand"
	"crypto/sha256"
	"encoding/base64"
	"encoding/json"
	"errors"
	"io"
	"os"
	"path/filepath"
	"strings"
	"sync"
)

// SecretStore encrypts provider API keys at rest in <dataDir>/secrets.enc using AES-256-GCM.
type SecretStore struct {
	mu      sync.Mutex
	dataDir string
}

func NewSecretStore(dataDir string) *SecretStore {
	return &SecretStore{dataDir: dataDir}
}

func (s *SecretStore) secretsPath() string {
	return filepath.Join(s.dataDir, "secrets.enc")
}

func (s *SecretStore) masterKeyPath() string {
	return filepath.Join(s.dataDir, ".master.key")
}

func (s *SecretStore) deriveKey() ([]byte, error) {
	if envKey := strings.TrimSpace(os.Getenv("WAY2OFFER_SECRET_KEY")); envKey != "" {
		sum := sha256.Sum256([]byte("way2offer-v1:" + envKey))
		return sum[:], nil
	}
	kp := s.masterKeyPath()
	raw, err := os.ReadFile(kp)
	if err == nil && len(raw) >= 32 {
		sum := sha256.Sum256(raw)
		return sum[:], nil
	}
	if err != nil && !errors.Is(err, os.ErrNotExist) {
		return nil, err
	}
	key := make([]byte, 32)
	if _, err := io.ReadFull(rand.Reader, key); err != nil {
		return nil, err
	}
	if err := os.MkdirAll(s.dataDir, 0o755); err != nil {
		return nil, err
	}
	encoded := base64.StdEncoding.EncodeToString(key)
	if err := os.WriteFile(kp, []byte(encoded), 0o600); err != nil {
		return nil, err
	}
	sum := sha256.Sum256([]byte(encoded))
	return sum[:], nil
}

func (s *SecretStore) loadAllLocked() (map[string]string, error) {
	raw, err := os.ReadFile(s.secretsPath())
	if errors.Is(err, os.ErrNotExist) {
		return map[string]string{}, nil
	}
	if err != nil {
		return nil, err
	}
	if len(raw) == 0 {
		return map[string]string{}, nil
	}
	key, err := s.deriveKey()
	if err != nil {
		return nil, err
	}
	block, err := aes.NewCipher(key)
	if err != nil {
		return nil, err
	}
	gcm, err := cipher.NewGCM(block)
	if err != nil {
		return nil, err
	}
	if len(raw) < gcm.NonceSize() {
		return nil, errors.New("corrupted secrets.enc")
	}
	nonce, ciphertext := raw[:gcm.NonceSize()], raw[gcm.NonceSize():]
	plain, err := gcm.Open(nil, nonce, ciphertext, nil)
	if err != nil {
		return nil, errors.New("failed to decrypt secrets.enc (check WAY2OFFER_SECRET_KEY)")
	}
	out := map[string]string{}
	if err := json.Unmarshal(plain, &out); err != nil {
		return nil, err
	}
	return out, nil
}

func (s *SecretStore) saveAllLocked(m map[string]string) error {
	key, err := s.deriveKey()
	if err != nil {
		return err
	}
	block, err := aes.NewCipher(key)
	if err != nil {
		return err
	}
	gcm, err := cipher.NewGCM(block)
	if err != nil {
		return err
	}
	plain, err := json.Marshal(m)
	if err != nil {
		return err
	}
	nonce := make([]byte, gcm.NonceSize())
	if _, err := io.ReadFull(rand.Reader, nonce); err != nil {
		return err
	}
	sealed := gcm.Seal(nonce, nonce, plain, nil)
	tmp := s.secretsPath() + ".tmp"
	if err := os.WriteFile(tmp, sealed, 0o600); err != nil {
		return err
	}
	return os.Rename(tmp, s.secretsPath())
}

func (s *SecretStore) Get(profileID string) (string, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	m, err := s.loadAllLocked()
	if err != nil {
		return "", err
	}
	return m[profileID], nil
}

func (s *SecretStore) Set(profileID, apiKey string) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	m, err := s.loadAllLocked()
	if err != nil {
		return err
	}
	clean := SanitizeAPIKey(apiKey)
	if clean == "" {
		delete(m, profileID)
	} else {
		m[profileID] = clean
	}
	return s.saveAllLocked(m)
}

func (s *SecretStore) Delete(profileID string) error {
	return s.Set(profileID, "")
}

func (s *SecretStore) AllMasked() (map[string]string, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	m, err := s.loadAllLocked()
	if err != nil {
		return nil, err
	}
	out := make(map[string]string, len(m))
	for id, k := range m {
		if k != "" {
			out[id] = MaskAPIKey(k)
		}
	}
	return out, nil
}

func SanitizeAPIKey(raw string) string {
	s := strings.TrimSpace(raw)
	if len(s) >= 7 && strings.EqualFold(s[:7], "Bearer ") {
		s = strings.TrimSpace(s[7:])
	}
	return s
}

func MaskAPIKey(k string) string {
	r := []rune(k)
	if len(r) <= 8 {
		return "••••"
	}
	return string(r[:4]) + "••••" + string(r[len(r)-4:])
}
