//go:build !linux && !darwin

package storage

// The bundled Python importer uses POSIX flock. Other platforms retain Store.mu.
func (s *Store) lockBank() (func(), error) { return func() {}, nil }
