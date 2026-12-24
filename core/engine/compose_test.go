package engine

import (
	"strings"
	"testing"
	"time"

	"golang.org/x/text/unicode/norm"
)

// composeNodes: MemFS tells the two forms of a name apart, as Linux does.
func composeNodes(t *testing.T) (a, b *tnode) {
	clock := &testClock{t: time.Unix(1700000000, 0)}
	return newNode(t, "a", clock, Config{}), newNode(t, "b", clock, Config{})
}

func (n *tnode) wait() { n.clock.t = n.clock.t.Add(2 * ComposeQuiet) }

// Decomposed names, of a directory and of what is in it, are composed on
// the disk, then synchronized (docs/DECISIONS.md D70).
func TestComposeNames(t *testing.T) {
	a, b := composeNodes(t)
	const name = "Été/Reçu à garder.txt"
	if err := a.fs.MkdirAll(norm.NFD.String("Été"), 0o755); err != nil {
		t.Fatal(err)
	}
	a.write(norm.NFD.String(name), "one")
	a.wait()
	syncAll(t, a, b)
	if got := b.read(name); got != "one" {
		t.Fatalf("b: %q", got)
	}
	if a.exists(norm.NFD.String("Été")) || a.read(name) != "one" {
		t.Fatal("a: not renamed")
	}
	if errs := a.fileErrors(); len(errs) != 0 {
		t.Fatalf("errors: %v", errs)
	}
	if st := a.scan(); st.Changed+st.Deleted+st.Unquiet != 0 {
		t.Fatalf("a second scan sees changes: %+v", st)
	}
}

// A copy under way keeps its names: they are composed once it is over.
func TestComposeWaitsForQuiet(t *testing.T) {
	a, _ := composeNodes(t)
	dir := norm.NFD.String("Été")
	if err := a.fs.MkdirAll(dir, 0o755); err != nil {
		t.Fatal(err)
	}
	a.wait()
	a.write(dir+"/new.txt", "one")
	if st := a.scan(); st.Unquiet != 1 || st.Changed != 0 || !a.exists(dir) {
		t.Fatalf("%+v", st)
	}
	if errs := a.fileErrors(); len(errs) != 0 {
		t.Fatalf("errors: %v", errs)
	}
	a.wait()
	if st := a.scan(); st.Unquiet != 0 || st.Changed != 2 || a.exists(dir) {
		t.Fatalf("%+v", st)
	}
}

// Both forms at once are two files: neither is touched, and it is said.
func TestComposeOverwritesNothing(t *testing.T) {
	a, b := composeNodes(t)
	const name = "Reçu.txt"
	a.write(name, "composed")
	a.write(norm.NFD.String(name), "decomposed")
	a.wait()
	syncAll(t, a, b)
	if a.read(name) != "composed" || a.read(norm.NFD.String(name)) != "decomposed" {
		t.Fatal("a file was replaced")
	}
	if errs := a.fileErrors(); len(errs) != 1 || !strings.Contains(errs[0].Message, "rename one") {
		t.Fatalf("errors: %v", errs)
	}
	if got := b.read(name); got != "composed" {
		t.Fatalf("b: %q", got)
	}
}

// A synchronized file put back under its decomposed name was not deleted:
// the others keep theirs, then get the new content.
func TestComposeReplacedFile(t *testing.T) {
	a, b := composeNodes(t)
	const name = "Reçu.txt"
	a.write(name, "one")
	syncAll(t, a, b)
	if err := a.fs.Remove(name); err != nil {
		t.Fatal(err)
	}
	a.write(norm.NFD.String(name), "two")
	syncAll(t, a, b)
	if got := b.read(name); got != "one" {
		t.Fatalf("b: %q", got)
	}
	a.wait()
	syncAll(t, a, b)
	if got := b.read(name); got != "two" {
		t.Fatalf("b: %q", got)
	}
}
