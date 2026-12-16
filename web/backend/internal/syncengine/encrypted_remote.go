package syncengine

import (
	"context"
	"strings"
	"sync"

	"way2offer-web/internal/syncproto"
)

// EncryptedRemote wraps any RemoteStore to transparently gzip + AES-256-GCM encrypt
// all v1/<epoch>/... payloads with AAD binding (repoID, epoch, purpose, path, keyVersion).
// repository.json remains plaintext manifest metadata containing only wrapped keys and KDF params.
type EncryptedRemote struct {
	Inner   RemoteStore
	KeyRing *KeyRing

	mu         sync.Mutex
	sealCache  map[string][]byte // path+"|"+plainSHA256 -> sealed bytes (retry reuses identical ciphertext)
}

func NewEncryptedRemote(inner RemoteStore, kr *KeyRing) *EncryptedRemote {
	return &EncryptedRemote{
		Inner:     inner,
		KeyRing:   kr,
		sealCache: map[string][]byte{},
	}
}

func purposeForPath(p string) (string, bool) {
	switch {
	case strings.Contains(p, "/changes/"):
		return "pack", true
	case strings.Contains(p, "/heads/"):
		return "head", true
	case strings.Contains(p, "/objects/"):
		return "object", true
	case strings.Contains(p, "/snapshots/"):
		return "snapshot", true
	case strings.Contains(p, "/acknowledgements/"):
		return "ack", true
	default:
		return "", false // repository.json & probe files
	}
}

func (e *EncryptedRemote) sealCached(purpose, path string, plain []byte) ([]byte, error) {
	cacheKey := path + "|" + syncproto.SHA256Hex(plain)
	e.mu.Lock()
	if cached, ok := e.sealCache[cacheKey]; ok {
		e.mu.Unlock()
		return cached, nil
	}
	e.mu.Unlock()

	sealed, err := e.KeyRing.SealPayload(purpose, path, plain)
	if err != nil {
		return nil, err
	}
	e.mu.Lock()
	e.sealCache[cacheKey] = sealed
	e.mu.Unlock()
	return sealed, nil
}

func (e *EncryptedRemote) List(ctx context.Context, prefix string) ([]RemoteEntry, error) {
	return e.Inner.List(ctx, prefix)
}

func (e *EncryptedRemote) Get(ctx context.Context, path string) ([]byte, string, error) {
	raw, etag, err := e.Inner.Get(ctx, path)
	if err != nil {
		return nil, etag, err
	}
	purpose, encrypted := purposeForPath(path)
	if !encrypted {
		return raw, etag, nil
	}
	plain, err := e.KeyRing.OpenPayload(purpose, path, raw)
	if err != nil {
		return nil, etag, ErrCorruptedPack
	}
	return plain, etag, nil
}

func (e *EncryptedRemote) GetIfChanged(ctx context.Context, path, ifNoneMatch string) ([]byte, string, error) {
	raw, etag, err := e.Inner.GetIfChanged(ctx, path, ifNoneMatch)
	if err != nil {
		return nil, etag, err
	}
	purpose, encrypted := purposeForPath(path)
	if !encrypted {
		return raw, etag, nil
	}
	plain, err := e.KeyRing.OpenPayload(purpose, path, raw)
	if err != nil {
		return nil, etag, ErrCorruptedPack
	}
	return plain, etag, nil
}

func (e *EncryptedRemote) PutImmutable(ctx context.Context, path string, data []byte) (string, error) {
	purpose, encrypted := purposeForPath(path)
	if !encrypted {
		return e.Inner.PutImmutable(ctx, path, data)
	}
	sealed, err := e.sealCached(purpose, path, data)
	if err != nil {
		return "", err
	}
	return e.Inner.PutImmutable(ctx, path, sealed)
}

func (e *EncryptedRemote) PutConditional(ctx context.Context, path string, data []byte, ifMatch string) (string, error) {
	purpose, encrypted := purposeForPath(path)
	if !encrypted {
		return e.Inner.PutConditional(ctx, path, data, ifMatch)
	}
	sealed, err := e.sealCached(purpose, path, data)
	if err != nil {
		return "", err
	}
	return e.Inner.PutConditional(ctx, path, sealed, ifMatch)
}

func (e *EncryptedRemote) Delete(ctx context.Context, path string) error {
	return e.Inner.Delete(ctx, path)
}

func (e *EncryptedRemote) Stat(ctx context.Context, path string) (RemoteEntry, error) {
	return e.Inner.Stat(ctx, path)
}
