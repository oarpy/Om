package main

import (
	"fmt"
	"os"
	"path/filepath"
	"testing"
)

func TestDefaultSocketPathPrefersRuntimeDir(t *testing.T) {
	dir := t.TempDir()
	t.Setenv("OMCTL_SOCKET", "")
	t.Setenv("XDG_RUNTIME_DIR", dir)
	if got := defaultSocketPath(); got != filepath.Join(dir, "omctl.sock") {
		t.Fatalf("want runtime-dir path, got %q", got)
	}
}

func TestDefaultSocketPathFallsBackToTmp(t *testing.T) {
	t.Setenv("OMCTL_SOCKET", "")
	t.Setenv("XDG_RUNTIME_DIR", "")
	want := fmt.Sprintf("/tmp/omctl-%d.sock", os.Getuid())
	if got := defaultSocketPath(); got != want {
		t.Fatalf("want %q, got %q", want, got)
	}
}

func TestDefaultSocketPathOverride(t *testing.T) {
	t.Setenv("OMCTL_SOCKET", "/custom/omctl.sock")
	if got := defaultSocketPath(); got != "/custom/omctl.sock" {
		t.Fatalf("want override honored, got %q", got)
	}
}
