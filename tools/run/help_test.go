package main

import (
	"strings"
	"testing"

	"github.com/charmbracelet/x/ansi"
)

const sampleHelp = `Available recipes:
    help                       # List recipes
    pull dir=""                # Update this repository, then fetch prerequisites (no dir: choose)
    add name="" config_file="" # Create a config-only component from the template [alias: new]

    [planned, not built]
    kindle                     # Enroll and bootstrap this host
`

const sampleUsage = "Usage: just <recipe> [dir|.]  (edit: one dir; bare pull/install: choose)"

// checkWidth fails when any line of s is wider than width display columns,
// or when the renderer returned something without a final newline.
func checkWidth(t *testing.T, s string, width int) {
	t.Helper()
	if s == "" {
		t.Fatal("renderHelp returned empty output")
	}
	if !strings.HasSuffix(s, "\n") {
		t.Fatalf("output has no final newline: %q", s)
	}
	for i, line := range strings.Split(strings.TrimSuffix(s, "\n"), "\n") {
		if w := ansi.StringWidth(line); w > width {
			t.Errorf("line %d is %d columns > %d: %q", i+1, w, width, line)
		}
	}
}

func TestHelpWideIsUnchanged(t *testing.T) {
	want := sampleUsage + "\n" + strings.Replace(sampleHelp, "[planned, not built]", "planned, not built", 1)
	if got := renderHelp(sampleHelp, sampleUsage, 120); got != want {
		t.Errorf("wide help differs from just's listing:\n got: %q\nwant: %q", got, want)
	}
}

func TestHelpStacksOnNarrowTerminal(t *testing.T) {
	got := renderHelp(sampleHelp, sampleUsage, 50)
	want := strings.Join([]string{
		"Usage: just <recipe> [dir|.] (edit: one dir; bare",
		"       pull/install: choose)",
		"Available recipes:",
		"    help",
		"      List recipes",
		`    pull dir=""`,
		"      Update this repository, then fetch",
		"      prerequisites (no dir: choose)",
		`    add name="" config_file=""`,
		"      Create a config-only component from the",
		"      template [alias: new]",
		"",
		"    planned, not built",
		"    kindle",
		"      Enroll and bootstrap this host",
	}, "\n") + "\n"
	if got != want {
		t.Errorf("stacked help:\n got:\n%s\nwant:\n%s", got, want)
	}
	checkWidth(t, got, 50)
}

func TestHelpWrapsInTwoColumns(t *testing.T) {
	got := renderHelp(sampleHelp, sampleUsage, 60)
	checkWidth(t, got, 60)
	indent := strings.Repeat(" ", 33)
	for _, want := range []string{
		// A line that already fits stays exactly as just printed it.
		"    help                       # List recipes\n",
		// The description starts in the aligned column and continuation
		// lines align under it.
		"    pull dir=\"\"                # Update this repository,\n",
		indent + "then fetch prerequisites\n",
		indent + "(no dir: choose)\n",
		// The blank line before a group survives; brackets are dropped.
		"\n\n    planned, not built\n",
	} {
		if !strings.Contains(got, want) {
			t.Errorf("output lacks %q:\n%s", want, got)
		}
	}
}

func TestHelpBreaksLongWords(t *testing.T) {
	long := strings.Repeat("x", 50)
	listing := "Available recipes:\n    cmd # head " + long + " tail\n"
	got := renderHelp(listing, "", 35)
	checkWidth(t, got, 35)
	if strings.Count(got, "x") != 50 {
		t.Errorf("long word lost characters: %q", got)
	}
	for _, word := range []string{"head", "tail"} {
		if !strings.Contains(got, word) {
			t.Errorf("output lacks %q: %q", word, got)
		}
	}
}

func TestHelpVeryNarrowNeverOverflows(t *testing.T) {
	for _, width := range []int{10, 20, 30} {
		checkWidth(t, renderHelp(sampleHelp, sampleUsage, width), width)
	}
}

func TestHelpEdgeCases(t *testing.T) {
	// A group as the first entry has no leading blank line, as in just.
	firstGroup := "Available recipes:\n    [g1]\n    gamma # d\n"
	if got, want := renderHelp(firstGroup, "", 80), "Available recipes:\n    g1\n    gamma # d\n"; got != want {
		t.Errorf("group-first listing changed:\n got %q\nwant %q", got, want)
	}
	// A recipe without a description stays alone on its line.
	noDoc := "Available recipes:\n    alpha                # alpha doc\n    beta arg=\"x\" flag=\"\"\n"
	got := renderHelp(noDoc, "", 80)
	if got != noDoc {
		t.Errorf("widest signature sets the column:\n got %q\nwant %q", got, noDoc)
	}
	// Width falls back to 80 when unset.
	if got := renderHelp("Available recipes:\n    help # List\n", "", 0); got != "Available recipes:\n    help # List\n" {
		t.Errorf("zero width = %q", got)
	}
	// Empty input renders nothing.
	if got := renderHelp("", "", 80); got != "" {
		t.Errorf("empty listing = %q", got)
	}
}

func TestStyledHelpKeepsTextAndFitsWidth(t *testing.T) {
	s := testStyles()
	for _, width := range []int{120, 60, 50, 30, 10} {
		got := renderStyledHelp(sampleHelp, sampleUsage, width, s)
		checkWidth(t, got, width)
		if !strings.Contains(got, "\x1b[") {
			t.Errorf("styled help at width %d has no colour: %q", width, got)
		}
	}
	// At a normal width, stripping ANSI gives the badge header, the rule and
	// the plain layout without the redundant "Available recipes:" heading.
	got := renderStyledHelp(sampleHelp, sampleUsage, 60, s)
	header := plain(s.header("help", "4 recipes"))
	body := strings.Replace(renderHelp(sampleHelp, sampleUsage, 60), "Available recipes:\n", "", 1)
	want := header + "\n" + strings.Repeat("─", 60) + "\n" + body
	if plain(got) != want {
		t.Errorf("styled help changed the text:\n got: %q\nwant: %q", plain(got), want)
	}
	if strings.Contains(plain(got), "Available recipes:") {
		t.Errorf("styled help repeats the plain heading: %q", plain(got))
	}
	if strings.Contains(plain(got), "planned, not built]") || strings.Contains(plain(got), "[planned") {
		t.Errorf("styled help keeps group brackets: %q", plain(got))
	}
	// Descriptions are faint (not the default foreground) in colour output.
	if !strings.Contains(got, "\x1b[38;5;243m") && !strings.Contains(got, "\x1b[38;2;118;118;118m") {
		t.Errorf("styled help does not style descriptions faint: %q", got)
	}
}

func TestParseHelpStripsColour(t *testing.T) {
	colored := "Available recipes:\n    help                       \x1b[34m#\x1b[0m \x1b[34mList recipes\x1b[0m\n"
	heading, entries := parseHelp(colored)
	if heading != "Available recipes:" || len(entries) != 1 {
		t.Fatalf("parseHelp = %q, %+v", heading, entries)
	}
	if e := entries[0]; e.group || e.signature != "help" || e.doc != "List recipes" {
		t.Errorf("entry = %+v, want signature %q doc %q", e, "help", "List recipes")
	}
}

func TestHelpKeepsSourceOrderAndGroups(t *testing.T) {
	_, entries := parseHelp(sampleHelp)
	var got []string
	for _, e := range entries {
		got = append(got, e.signature)
	}
	want := `help|pull dir=""|add name="" config_file=""|[planned, not built]|kindle`
	if strings.Join(got, "|") != want {
		t.Errorf("entries = %q, want %q", strings.Join(got, "|"), want)
	}
}
