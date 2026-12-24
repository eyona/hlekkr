//go:build linux && !android

package fsys

import (
	"errors"

	"golang.org/x/sys/unix"
)

// renameNew: the kernel checks and renames at once. A filesystem that does
// not know the flag (some network ones) refuses it.
func renameNew(from, to string) error {
	err := unix.Renameat2(unix.AT_FDCWD, from, unix.AT_FDCWD, to, unix.RENAME_NOREPLACE)
	if err == unix.EINVAL || err == unix.ENOSYS {
		return errors.ErrUnsupported
	}
	return err
}
