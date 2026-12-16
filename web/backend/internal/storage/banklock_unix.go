//go:build linux || darwin

package storage

import (
	"errors"
	"os"
	"path/filepath"
	"syscall"
)

func (s *Store) lockBank() (func(), error) {
	f, err := os.OpenFile(filepath.Join(s.LibraryDir(), "data", ".bank-write.lock"), os.O_CREATE|os.O_WRONLY|syscall.O_NOFOLLOW, 0600)
	if err != nil {
		return nil, err
	}
	if err = syscall.Flock(int(f.Fd()), syscall.LOCK_EX|syscall.LOCK_NB); err != nil {
		f.Close()
		return nil, errors.New("Agent 正在写入题库，请稍后重试")
	}
	return func() { f.Close() }, nil
}
