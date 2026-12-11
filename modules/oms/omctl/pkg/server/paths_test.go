package server

import (
	"path/filepath"
	"strings"
	"testing"

	"omctl/pkg/ipc/hyprland"
	"omctl/pkg/ipc/mango"
	"omctl/pkg/ipc/niri"
)

func TestResolveTargetPath(t *testing.T) {
	t.Setenv("HOME", "/home/tester")

	cases := []struct {
		name      string
		target    string
		configDir string
		want      string
	}{
		{"empty", "", "/etc/omctl", ""},
		{"tilde alone", "~", "/etc/omctl", "/home/tester"},
		{"tilde slash", "~/share/omctl", "/etc/omctl", "/home/tester/share/omctl"},
		{"absolute", "/var/lib/omctl/out", "/etc/omctl", "/var/lib/omctl/out"},
		{"relative", "hyprland.lua", "/etc/omctl", "/etc/omctl/hyprland.lua"},
		{"relative nested", "sub/dir/file.conf", "/etc/omctl", "/etc/omctl/sub/dir/file.conf"},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			got := ResolveTargetPath(c.target, c.configDir)
			if got != c.want {
				t.Fatalf("got %q, want %q", got, c.want)
			}
		})
	}
}

func TestPathsForCompositorWithTargetDefaults(t *testing.T) {
	t.Setenv("XDG_CONFIG_HOME", "/cfg")
	dir := xdgConfigDir()

	hypr := &hyprland.Hyprland{}
	n := &niri.Niri{}
	m := &mango.Mango{}

	if got := PathsForCompositorWithTarget(hypr, "", "", "", "/anywhere"); !strings.HasSuffix(got.Primary(), "hypr/omctl.generated.conf") {
		t.Fatalf("hypr default primary = %q", got.Primary())
	} else if got.Primary() != filepath.Join(dir, "hypr", "omctl.generated.conf") {
		t.Fatalf("hypr default primary full = %q", got.Primary())
	}
	if got := PathsForCompositorWithTarget(n, "", "", "", "/anywhere"); !strings.HasSuffix(got.Primary(), "niri/omctl.generated.kdl") {
		t.Fatalf("niri default primary = %q", got.Primary())
	}
	if got := PathsForCompositorWithTarget(m, "", "", "", "/anywhere"); !strings.HasSuffix(got.Primary(), "mango/omctl.generated.conf") {
		t.Fatalf("mango default primary = %q", got.Primary())
	}
}

func TestPathsForCompositorWithTargetHyprlandLua(t *testing.T) {
	t.Setenv("HOME", "/home/tester")
	hypr := &hyprland.Hyprland{}

	got := PathsForCompositorWithTarget(hypr, "~/.local/share/oms/hyprland.lua", "", "", "/anywhere")
	if got.Alt() != "/home/tester/.local/share/oms/hyprland.lua" {
		t.Fatalf("lua alt = %q", got.Alt())
	}
	if got.Primary() != "/home/tester/.local/share/oms/hyprland.conf" {
		t.Fatalf("conf primary = %q", got.Primary())
	}
}

func TestPathsForCompositorWithTargetHyprlandConf(t *testing.T) {
	t.Setenv("HOME", "/home/tester")
	hypr := &hyprland.Hyprland{}

	got := PathsForCompositorWithTarget(hypr, "~/.local/share/oms/hyprland.conf", "", "", "/anywhere")
	if got.Primary() != "/home/tester/.local/share/oms/hyprland.conf" {
		t.Fatalf("conf primary = %q", got.Primary())
	}
	if got.Alt() != "/home/tester/.local/share/oms/hyprland.lua" {
		t.Fatalf("lua alt = %q", got.Alt())
	}
}

func TestPathsForCompositorWithTargetHyprlandNoExt(t *testing.T) {
	t.Setenv("HOME", "/home/tester")
	hypr := &hyprland.Hyprland{}

	got := PathsForCompositorWithTarget(hypr, "~/.local/share/oms/hyprland", "", "", "/anywhere")
	if got.Primary() != "/home/tester/.local/share/oms/hyprland.conf" {
		t.Fatalf("conf primary = %q", got.Primary())
	}
	if got.Alt() != "/home/tester/.local/share/oms/hyprland.lua" {
		t.Fatalf("lua alt = %q", got.Alt())
	}
}

func TestPathsForCompositorWithTargetRelative(t *testing.T) {
	t.Setenv("HOME", "/home/tester")
	hypr := &hyprland.Hyprland{}

	got := PathsForCompositorWithTarget(hypr, "./hyprland.lua", "", "", "/etc/omctl")
	if got.Alt() != "/etc/omctl/hyprland.lua" {
		t.Fatalf("relative lua = %q", got.Alt())
	}
	if got.Primary() != "/etc/omctl/hyprland.conf" {
		t.Fatalf("relative conf = %q", got.Primary())
	}
}

func TestPathsForCompositorWithTargetNiri(t *testing.T) {
	t.Setenv("HOME", "/home/tester")
	n := &niri.Niri{}

	got := PathsForCompositorWithTarget(n, "", "~/.local/share/oms/niri.kdl", "", "/anywhere")
	if got.Primary() != "/home/tester/.local/share/oms/niri.kdl" {
		t.Fatalf("niri primary = %q", got.Primary())
	}
	if got.Alt() != "" {
		t.Fatalf("niri alt = %q, want empty", got.Alt())
	}
}

func TestPathsForCompositorWithTargetMango(t *testing.T) {
	t.Setenv("HOME", "/home/tester")
	m := &mango.Mango{}

	got := PathsForCompositorWithTarget(m, "", "", "~/.local/share/oms/mango.conf", "/anywhere")
	if got.Primary() != "/home/tester/.local/share/oms/mango.conf" {
		t.Fatalf("mango primary = %q", got.Primary())
	}
}

func TestPathsForCompositorWithTargetWrongFieldIgnored(t *testing.T) {
	t.Setenv("XDG_CONFIG_HOME", "/cfg")
	t.Setenv("HOME", "/home/tester")
	hypr := &hyprland.Hyprland{}

	got := PathsForCompositorWithTarget(hypr, "", "~/.local/share/oms/niri.kdl", "", "/anywhere")
	if !strings.HasSuffix(got.Primary(), "hypr/omctl.generated.conf") {
		t.Fatalf("niri target on hypr should be ignored, got %q", got.Primary())
	}
}
