//go:build linux && !android

package fsys

import (
	"errors"
	"io/fs"
	"os"
	"path/filepath"
	"testing"
)

func TestRenameNew(t *testing.T) {
	root := t.TempDir()
	b, err := NewBasicFS(root)
	if err != nil {
		t.Fatal(err)
	}
	for _, name := range []string{"a", "b"} {
		if err := os.WriteFile(filepath.Join(root, name), []byte(name), 0o644); err != nil {
			t.Fatal(err)
		}
	}
	err = b.RenameNew("a", "b")
	if errors.Is(err, errors.ErrUnsupported) {
		t.Skip("not on this filesystem")
	}
	if !errors.Is(err, fs.ErrExist) {
		t.Fatalf("over an existing file: %v", err)
	}
	if err := b.RenameNew("a", "c"); err != nil {
		t.Fatal(err)
	}
	if got, err := os.ReadFile(filepath.Join(root, "b")); err != nil || string(got) != "b" {
		t.Fatalf("b: %q, %v", got, err)
	}
	if got, err := os.ReadFile(filepath.Join(root, "c")); err != nil || string(got) != "a" {
		t.Fatalf("c: %q, %v", got, err)
	}
}
