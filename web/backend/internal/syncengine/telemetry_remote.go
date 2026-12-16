package syncengine

import (
	"context"
	"strings"
	"sync/atomic"
)

type RemoteStats struct {
	ListCalls        int64 `json:"listCalls"`
	GetCalls         int64 `json:"getCalls"`
	PutCalls         int64 `json:"putCalls"`
	DeleteCalls      int64 `json:"deleteCalls"`
	BytesUp          int64 `json:"bytesUp"`
	BytesDown        int64 `json:"bytesDown"`
	BizObjDownloads  int64 `json:"bizObjDownloads"`
	PackDownloads    int64 `json:"packDownloads"`
	HeadDownloads    int64 `json:"headDownloads"`
}

func (s RemoteStats) TotalRequests() int64 {
	return s.ListCalls + s.GetCalls + s.PutCalls + s.DeleteCalls
}

// TelemetryRemote wraps any RemoteStore to count requests, bytes, and object downloads (Section 13.2).
type TelemetryRemote struct {
	inner           RemoteStore
	listCalls       atomic.Int64
	getCalls        atomic.Int64
	putCalls        atomic.Int64
	deleteCalls     atomic.Int64
	bytesUp         atomic.Int64
	bytesDown       atomic.Int64
	bizObjDownloads atomic.Int64
	packDownloads   atomic.Int64
	headDownloads   atomic.Int64
}

func NewTelemetryRemote(inner RemoteStore) *TelemetryRemote {
	return &TelemetryRemote{inner: inner}
}

func (t *TelemetryRemote) Snapshot() RemoteStats {
	return RemoteStats{
		ListCalls:       t.listCalls.Load(),
		GetCalls:        t.getCalls.Load(),
		PutCalls:        t.putCalls.Load(),
		DeleteCalls:     t.deleteCalls.Load(),
		BytesUp:         t.bytesUp.Load(),
		BytesDown:       t.bytesDown.Load(),
		BizObjDownloads: t.bizObjDownloads.Load(),
		PackDownloads:   t.packDownloads.Load(),
		HeadDownloads:   t.headDownloads.Load(),
	}
}

func (t *TelemetryRemote) recordDownload(p string, n int) {
	if n <= 0 {
		return
	}
	t.bytesDown.Add(int64(n))
	switch {
	case strings.Contains(p, "/objects/"):
		t.bizObjDownloads.Add(1)
	case strings.Contains(p, "/packs/"):
		t.packDownloads.Add(1)
	case strings.Contains(p, "/heads/"):
		t.headDownloads.Add(1)
	}
}

func (t *TelemetryRemote) List(ctx context.Context, prefix string) ([]RemoteEntry, error) {
	t.listCalls.Add(1)
	return t.inner.List(ctx, prefix)
}

func (t *TelemetryRemote) Get(ctx context.Context, p string) ([]byte, string, error) {
	t.getCalls.Add(1)
	b, etag, err := t.inner.Get(ctx, p)
	if err == nil {
		t.recordDownload(p, len(b))
	}
	return b, etag, err
}

func (t *TelemetryRemote) GetIfChanged(ctx context.Context, p, ifNoneMatch string) ([]byte, string, error) {
	t.getCalls.Add(1)
	b, etag, err := t.inner.GetIfChanged(ctx, p, ifNoneMatch)
	if err == nil {
		t.recordDownload(p, len(b))
	}
	return b, etag, err
}

func (t *TelemetryRemote) PutImmutable(ctx context.Context, p string, data []byte) (string, error) {
	t.putCalls.Add(1)
	t.bytesUp.Add(int64(len(data)))
	return t.inner.PutImmutable(ctx, p, data)
}

func (t *TelemetryRemote) PutConditional(ctx context.Context, p string, data []byte, ifMatch string) (string, error) {
	t.putCalls.Add(1)
	t.bytesUp.Add(int64(len(data)))
	return t.inner.PutConditional(ctx, p, data, ifMatch)
}

func (t *TelemetryRemote) Delete(ctx context.Context, p string) error {
	t.deleteCalls.Add(1)
	return t.inner.Delete(ctx, p)
}

func (t *TelemetryRemote) Stat(ctx context.Context, p string) (RemoteEntry, error) {
	t.getCalls.Add(1)
	return t.inner.Stat(ctx, p)
}
