package syncengine

import (
	"bytes"
	"context"
	"sort"
	"strings"
	"sync"
	"sync/atomic"

	"way2offer-web/internal/syncproto"
)

type MemoryRemote struct {
	mu      sync.RWMutex
	objects map[string][]byte
	hidden  map[string]bool

	// FaultHook lets tests inject transient errors, timeouts after write, 401/429, etc.
	// Return (err, writtenAlready) — if writtenAlready is true on Put, data stays stored before err returns.
	FaultHook func(op, path string) (err error, writeBeforeErr bool)

	ListCalls atomic.Int64
	GetCalls  atomic.Int64
	PutCalls  atomic.Int64
}

func NewMemoryRemote() *MemoryRemote {
	return &MemoryRemote{
		objects: map[string][]byte{},
		hidden:  map[string]bool{},
	}
}

func (m *MemoryRemote) SetHidden(path string, hidden bool) {
	m.mu.Lock()
	defer m.mu.Unlock()
	if hidden {
		m.hidden[path] = true
	} else {
		delete(m.hidden, path)
	}
}

func (m *MemoryRemote) CorruptBytes(path string, raw []byte) {
	m.mu.Lock()
	defer m.mu.Unlock()
	cp := make([]byte, len(raw))
	copy(cp, raw)
	m.objects[path] = cp
}

func (m *MemoryRemote) checkFault(op, path string) (error, bool) {
	if m.FaultHook != nil {
		return m.FaultHook(op, path)
	}
	return nil, false
}

func (m *MemoryRemote) List(_ context.Context, prefix string) ([]RemoteEntry, error) {
	m.ListCalls.Add(1)
	if err, _ := m.checkFault("list", prefix); err != nil {
		return nil, err
	}
	m.mu.RLock()
	defer m.mu.RUnlock()
	var out []RemoteEntry
	for k, v := range m.objects {
		if m.hidden[k] || !strings.HasPrefix(k, prefix) {
			continue
		}
		out = append(out, RemoteEntry{Path: k, Size: int64(len(v)), ETag: syncproto.SHA256Hex(v)})
	}
	sort.Slice(out, func(i, j int) bool { return out[i].Path < out[j].Path })
	return out, nil
}

func (m *MemoryRemote) Get(_ context.Context, path string) ([]byte, string, error) {
	m.GetCalls.Add(1)
	if err, _ := m.checkFault("get", path); err != nil {
		return nil, "", err
	}
	m.mu.RLock()
	defer m.mu.RUnlock()
	if m.hidden[path] {
		return nil, "", ErrNotFound
	}
	raw, ok := m.objects[path]
	if !ok {
		return nil, "", ErrNotFound
	}
	cp := make([]byte, len(raw))
	copy(cp, raw)
	return cp, syncproto.SHA256Hex(raw), nil
}

func (m *MemoryRemote) GetIfChanged(ctx context.Context, path, ifNoneMatch string) ([]byte, string, error) {
	m.GetCalls.Add(1)
	if err, _ := m.checkFault("get", path); err != nil {
		return nil, "", err
	}
	m.mu.RLock()
	defer m.mu.RUnlock()
	if m.hidden[path] {
		return nil, "", ErrNotFound
	}
	raw, ok := m.objects[path]
	if !ok {
		return nil, "", ErrNotFound
	}
	etag := syncproto.SHA256Hex(raw)
	if ifNoneMatch != "" && etag == ifNoneMatch {
		return nil, etag, ErrNotModified
	}
	cp := make([]byte, len(raw))
	copy(cp, raw)
	return cp, etag, nil
}

func (m *MemoryRemote) PutImmutable(_ context.Context, path string, data []byte) (string, error) {
	m.PutCalls.Add(1)
	err, writeFirst := m.checkFault("put_immutable", path)
	if err != nil && !writeFirst {
		return "", err
	}
	m.mu.Lock()
	if existing, ok := m.objects[path]; ok {
		m.mu.Unlock()
		if bytes.Equal(existing, data) {
			if err != nil {
				return "", err
			}
			return syncproto.SHA256Hex(existing), nil
		}
		return "", ErrPreconditionFailed
	}
	cp := make([]byte, len(data))
	copy(cp, data)
	m.objects[path] = cp
	etag := syncproto.SHA256Hex(cp)
	m.mu.Unlock()
	if err != nil {
		return "", err
	}
	return etag, nil
}

func (m *MemoryRemote) PutConditional(_ context.Context, path string, data []byte, ifMatch string) (string, error) {
	m.PutCalls.Add(1)
	err, writeFirst := m.checkFault("put_conditional", path)
	if err != nil && !writeFirst {
		return "", err
	}
	m.mu.Lock()
	existing, exists := m.objects[path]
	if ifMatch == "" {
		if exists {
			m.mu.Unlock()
			return "", ErrPreconditionFailed
		}
	} else {
		if !exists || syncproto.SHA256Hex(existing) != ifMatch {
			m.mu.Unlock()
			return "", ErrPreconditionFailed
		}
	}
	cp := make([]byte, len(data))
	copy(cp, data)
	m.objects[path] = cp
	etag := syncproto.SHA256Hex(cp)
	m.mu.Unlock()
	if err != nil {
		return "", err
	}
	return etag, nil
}

func (m *MemoryRemote) Delete(_ context.Context, path string) error {
	m.mu.Lock()
	defer m.mu.Unlock()
	delete(m.objects, path)
	return nil
}

func (m *MemoryRemote) Stat(_ context.Context, path string) (RemoteEntry, error) {
	m.mu.RLock()
	defer m.mu.RUnlock()
	if m.hidden[path] {
		return RemoteEntry{}, ErrNotFound
	}
	raw, ok := m.objects[path]
	if !ok {
		return RemoteEntry{}, ErrNotFound
	}
	return RemoteEntry{Path: path, Size: int64(len(raw)), ETag: syncproto.SHA256Hex(raw)}, nil
}
