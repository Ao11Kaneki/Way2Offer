//go:build linux || darwin

package syncengine

import (
	"os"
	"path/filepath"
	"syscall"
)

func tryLockLibraryBank(libDir string) (func(), error) {
	dataDir := filepath.Join(libDir, "data")
	if _, err := os.Stat(dataDir); os.IsNotExist(err) {
		return func() {}, nil
	}
	lockPath := filepath.Join(dataDir, ".bank-write.lock")
	f, err := os.OpenFile(lockPath, os.O_CREATE|os.O_WRONLY|syscall.O_NOFOLLOW, 0o600)
	if err != nil {
		return nil, err
	}
	if err := syscall.Flock(int(f.Fd()), syscall.LOCK_EX|syscall.LOCK_NB); err != nil {
		_ = f.Close()
		return nil, ErrLibraryLocked
	}
	return func() { _ = f.Close() }, nil
}
