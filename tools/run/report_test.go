package main

import (
	"os"
	"strings"
	"testing"

	"github.com/charmbracelet/x/ansi"
)

func TestParseReportLine(t *testing.T) {
	t.Setenv("HOME", "/home/tester")
	cases := []struct {
		raw  string
		kind lineKind
		text string
		ok   bool
	}{
		{"ok:   omp at /home/tester/.local/bin/omp", lineOK, "omp @ ~/.local/bin/omp", true},
		{"warn: python3 yaml unavailable; skipped YAML validation", lineWarn, "python3 yaml unavailable; skipped YAML validation", true},
		{"fail: /home/tester/.config/x exists but is not a link to /home/tester/config/x", lineFail, "~/.config/x ↛ ~/config/x", true},
		{"skip: /home/tester/a is not a link to /home/tester/b", lineSkip, "~/a ↛ ~/b", true},
		{"changed: /home/tester/a already links to /home/tester/b", lineChanged, "~/a → ~/b", true},
		{"changed: /home/tester/a -> /home/tester/b", lineChanged, "~/a → ~/b", true},
		{"changed: removed /home/tester/a", lineChanged, "− ~/a", true},
		{"note: plain detail /home/tester/x", lineNote, "plain detail ~/x", true},
		{"  \x1b[32mok:\x1b[0m colored\r", lineOK, "colored", true},
		{"1 problem(s) found", lineRaw, "", false},
		{"no problems found", lineRaw, "", false},
		{"error: recipe `health` failed with exit code 1", lineRaw, "", false},
		{"", lineRaw, "", false},
	}
	for _, c := range cases {
		got, ok := parseReportLine(c.raw)
		if ok != c.ok {
			t.Errorf("parse %q ok = %v, want %v", c.raw, ok, c.ok)
			continue
		}
		if !ok {
			continue
		}
		if got.kind != c.kind || got.text != c.text {
			t.Errorf("parse %q = {%v %q}, want {%v %q}", c.raw, got.kind, got.text, c.kind, c.text)
		}
	}
}

func TestTildifyBoundaries(t *testing.T) {
	t.Setenv("HOME", "/home/tester")
	for in, want := range map[string]string{
		"/home/tester":                  "~",
		"/home/tester/x":                "~/x",
		"/home/tester2/x":               "/home/tester2/x",
		"/var/home/tester/x":            "/var/home/tester/x",
		"in /home/tester/.config/x":     "in ~/.config/x",
		"/home/tester/a:/home/tester/b": "~/a:~/b",
	} {
		if got := tildify(in); got != want {
			t.Errorf("tildify(%q) = %q, want %q", in, got, want)
		}
	}
}

func TestParseReportStream(t *testing.T) {
	t.Setenv("HOME", "/home/tester")
	lines := parseReportStream(strings.NewReader("ok: one\nwarn: careful\nno problems found\n"), false)
	if len(lines) != 2 || lines[0].kind != lineOK || lines[1].kind != lineWarn {
		t.Errorf("ok/warn stream = %+v", lines)
	}
	failed := parseReportStream(strings.NewReader("ok: one\nrefusing /home/tester/x\n"), true)
	if len(failed) != 2 || failed[1].kind != lineFail || failed[1].text != "refusing ~/x" {
		t.Errorf("failed stream = %+v", failed)
	}
	if failed[0].kind != lineOK {
		t.Errorf("structured ok line lost: %+v", failed)
	}
	rawOnly := parseReportStream(strings.NewReader("boom\nmore\n"), true)
	if len(rawOnly) != 2 || rawOnly[1].kind != lineFail || rawOnly[1].text != "more" {
		t.Errorf("raw failure = %+v", rawOnly)
	}
	empty := parseReportStream(strings.NewReader(""), true)
	if len(empty) != 1 || empty[0].kind != lineFail {
		t.Errorf("empty failure = %+v", empty)
	}
}

func TestRenderSingleReport(t *testing.T) {
	t.Setenv("HOME", "/home/tester")
	s := newStyles()
	lines := []reportLine{
		{lineOK, normalizeReportText(lineOK, "omp at /home/tester/.local/bin/omp")},
		{lineWarn, normalizeReportText(lineWarn, "python3 yaml unavailable; skipped YAML validation")},
		{lineOK, normalizeReportText(lineOK, "/home/tester/.omp/agent/config.yml links to /home/tester/config/omp/config.yml")},
	}
	out := renderSingleReport("health", "omp", lines, 0, 60, s)
	plainOut := plain(out)
	for _, want := range []string{"dotfiles", "health · omp", "omp @ ~/.local/bin/omp", "! python3 yaml unavailable", "~/.omp/agent/config.yml → ~/config/omp/config.yml", "2 ok · 1 warning"} {
		if !strings.Contains(plainOut, want) {
			t.Errorf("report lacks %q:\n%s", want, plainOut)
		}
	}
	if strings.Contains(plainOut, "links to") || strings.Contains(plainOut, "/home/tester") {
		t.Errorf("report leaked raw text:\n%s", plainOut)
	}
	for i, line := range strings.Split(plainOut, "\n") {
		if ansi.StringWidth(line) > 60 {
			t.Errorf("line %d is %d columns > 60: %q", i+1, ansi.StringWidth(line), line)
		}
	}
}

func TestRenderSingleReportFailureAndNarrow(t *testing.T) {
	t.Setenv("HOME", "/home/tester")
	s := newStyles()
	lines := []reportLine{
		{lineOK, "check passed"},
		{lineFail, normalizeReportText(lineFail, "/home/tester/.config/x is missing; run 'just install'")},
	}
	out := plain(renderSingleReport("health", "chroncal", lines, 1, 24, s))
	for _, want := range []string{"✗", "1 ok · 1 failed"} {
		if !strings.Contains(out, want) {
			t.Errorf("failure report lacks %q:\n%s", want, out)
		}
	}
	for i, line := range strings.Split(out, "\n") {
		if ansi.StringWidth(line) > 24 {
			t.Errorf("narrow line %d is %d columns > 24: %q", i+1, ansi.StringWidth(line), line)
		}
	}
	interrupted := plain(renderSingleReport("install", "omp", nil, 130, 40, s))
	if !strings.Contains(interrupted, "interrupted") {
		t.Errorf("interrupted report = %q", interrupted)
	}
}

func TestReportRowsKeepWidthInWideText(t *testing.T) {
	t.Setenv("HOME", "/home/tester")
	s := newStyles()
	l := reportLine{lineFail, strings.Repeat("漢字", 40)}
	for _, w := range []int{8, 20, 80} {
		row := plain(s.reportRow(l, w, 4))
		if ansi.StringWidth(row) > w {
			t.Errorf("width %d row is %d columns: %q", w, ansi.StringWidth(row), row)
		}
	}
}

func TestStripTerminalQueries(t *testing.T) {
	in := "a\x1b[?2026$pb\x1b[?2027$pc\x1b[?ud\x1b[?25le"
	got := stripTerminalQueries(in)
	if got != "abcd\x1b[?25le" {
		t.Errorf("stripTerminalQueries = %q", got)
	}
	if got := stripTerminalQueries("\x1b[?u\x1b[?2026$p\x1b[?2027$p"); got != "" {
		t.Errorf("all queries should vanish, got %q", got)
	}
}

func TestReadReportFile(t *testing.T) {
	p := write(t, "ok: first\nwarn: second\n")
	lines := readReportFile(p, false)
	if len(lines) != 2 || lines[0].text != "first" || lines[1].text != "second" {
		t.Errorf("readReportFile = %+v", lines)
	}
	if lines := readReportFile("/nonexistent", false); lines != nil {
		t.Errorf("missing file = %+v", lines)
	}
	if _, err := os.Stat(p); err != nil {
		t.Fatal(err)
	}
}
