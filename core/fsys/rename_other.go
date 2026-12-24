//go:build !linux || android

package fsys

import "errors"

func renameNew(_, _ string) error { return errors.ErrUnsupported }
