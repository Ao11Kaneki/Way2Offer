//go:build !linux && !darwin

package syncengine

func tryLockLibraryBank(_ string) (func(), error) { return func() {}, nil }
