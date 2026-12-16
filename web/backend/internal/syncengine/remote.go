package syncengine

import "context"

type RemoteEntry struct {
	Path string
	Size int64
	ETag string
}

// RemoteStore is the minimal capability interface (Section 8) implemented by
// MemoryRemote in M1 and WebDAV / Folder / S3 / GitHub adapters in M2+.
type RemoteStore interface {
	List(ctx context.Context, prefix string) ([]RemoteEntry, error)
	Get(ctx context.Context, path string) ([]byte, string, error)
	GetIfChanged(ctx context.Context, path, ifNoneMatch string) ([]byte, string, error)
	PutImmutable(ctx context.Context, path string, data []byte) (string, error)
	// PutConditional writes data only if the current ETag matches ifMatch
	// (empty ifMatch requires the path to not exist yet).
	PutConditional(ctx context.Context, path string, data []byte, ifMatch string) (string, error)
	Delete(ctx context.Context, path string) error
	Stat(ctx context.Context, path string) (RemoteEntry, error)
}
