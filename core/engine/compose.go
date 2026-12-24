package engine

import (
	"errors"
	"fmt"
	"io/fs"
	"path"
	"time"
	"unicode/utf8"

	"golang.org/x/text/unicode/norm"

	"hlekkr/core/fsys"
)

// ComposeQuiet: a name is left alone this long after the last change of
// what it names. A copy under way would not find its file again.
const ComposeQuiet = time.Minute

var (
	errNotNFC = errors.New("name is not valid NFC Unicode, not synchronized")
	// errUnquiet: a later scan composes the name.
	errUnquiet = errors.New("changed a moment ago")
)

// composeName renames an entry whose accents are written decomposed ("e"
// then an accent) to the composed form, the only one the index and the
// protocol know (SPEC.md §7), and describes it under that name. The two
// read the same, but on Linux they are two files (docs/DECISIONS.md D70).
//
// Nothing is ever overwritten: where both forms exist, or where the system
// cannot promise it, the name stays and an error says so.
func (f *Folder) composeName(name string, e fs.FileInfo) (fs.FileInfo, error) {
	if !utf8.ValidString(name) {
		return nil, errNotNFC
	}
	composed := norm.NFC.String(name)
	if _, err := f.fs.Lstat(composed); err == nil {
		return nil, errBothForms
	}
	quiet, err := f.quiet(name, e)
	if err != nil {
		return nil, err
	}
	if !quiet {
		return nil, errUnquiet
	}
	switch err := f.fs.RenameNew(name, composed); {
	case errors.Is(err, errors.ErrUnsupported):
		return nil, errNotNFC
	case errors.Is(err, fs.ErrExist):
		return nil, errBothForms
	case errors.Is(err, fs.ErrNotExist):
		return nil, errUnquiet // removed or renamed since the listing
	case err != nil:
		return nil, fmt.Errorf("%w; it cannot be renamed: %w", errNotNFC, err)
	}
	if err := f.fs.SyncDir(path.Dir(name)); err != nil {
		return nil, err
	}
	f.event(EventNameComposed, composed, "accents written in one character (Unicode NFC)", 0)
	return f.fs.Lstat(composed)
}

var errBothForms = errors.New("another file has the same name with its accents written the other way (Unicode NFC and NFD), not synchronized: rename one of the two")

// quiet tells whether nothing changed for ComposeQuiet in what e describes,
// at name: for a directory, in all that is under it.
func (f *Folder) quiet(name string, e fs.FileInfo) (bool, error) {
	now := f.now()
	for _, t := range []time.Time{e.ModTime(), time.Unix(0, fsys.ChangeTime(e))} {
		// A date well in the future says nothing: it would never be quiet.
		if d := now.Sub(t); d > -ComposeQuiet && d < ComposeQuiet {
			return false, nil
		}
	}
	if !e.IsDir() {
		return true, nil
	}
	entries, err := f.fs.ReadDir(name)
	if err != nil {
		return false, fmt.Errorf("cannot read directory: %w", err)
	}
	for _, e := range entries {
		if quiet, err := f.quiet(path.Join(name, e.Name()), e); err != nil || !quiet {
			return false, err
		}
	}
	return true, nil
}
