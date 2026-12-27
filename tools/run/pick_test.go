package main

import (
	"strings"
	"testing"

	tea "charm.land/bubbletea/v2"
	"github.com/charmbracelet/x/ansi"
)

func newTestPick(op string, items ...item) *pickModel {
	return &pickModel{s: testStyles(), op: op, items: items}
}

func runes(s string) tea.KeyPressMsg {
	r := []rune(s)
	return tea.KeyPressMsg{Code: r[0], Text: s}
}

var (
	space = tea.KeyPressMsg{Code: tea.KeySpace}
	enter = tea.KeyPressMsg{Code: tea.KeyEnter}
	esc   = tea.KeyPressMsg{Code: tea.KeyEscape}
	down  = tea.KeyPressMsg{Code: tea.KeyDown}
	up    = tea.KeyPressMsg{Code: tea.KeyUp}
	ctrlC = tea.KeyPressMsg{Code: 'c', Mod: tea.ModCtrl}
)

func chosenNames(m *pickModel) string {
	var out []string
	for _, it := range m.items {
		if it.on {
			out = append(out, it.name)
		}
	}
	return strings.Join(out, " ")
}

func sample() *pickModel {
	return newTestPick("install",
		item{name: "helix", needs: "hx git g++ ca-certificates", on: true},
		item{name: "tldr", on: true},
		item{name: "yazi", needs: "yazi", on: true})
}

func TestPickEnterChoosesAll(t *testing.T) {
	m := sample()
	_, cmd := m.Update(enter)
	if !m.chosen || cmd == nil || chosenNames(m) != "helix tldr yazi" {
		t.Errorf("enter: chosen=%v cmd=%v names=%q", m.chosen, cmd != nil, chosenNames(m))
	}
}

func TestPickToggleOne(t *testing.T) {
	m := sample()
	m.Update(runes("j"))
	m.Update(space)
	if chosenNames(m) != "tldr yazi" {
		t.Errorf("j space = %q", chosenNames(m))
	}
	m.Update(down)
	m.Update(runes("x"))
	if chosenNames(m) != "yazi" {
		t.Errorf("down x = %q", chosenNames(m))
	}
	m.Update(runes("k"))
	m.Update(up)
	m.Update(space) // row 0 is All: not everything is on, so all on
	if chosenNames(m) != "helix tldr yazi" {
		t.Errorf("space on All = %q", chosenNames(m))
	}
	m.Update(space) // everything on, so all off
	if chosenNames(m) != "" {
		t.Errorf("space on All again = %q", chosenNames(m))
	}
}

func TestPickCursorStaysInRange(t *testing.T) {
	m := sample()
	for i := 0; i < 10; i++ {
		m.Update(down)
	}
	if m.cursor != len(m.items) {
		t.Errorf("cursor after many downs = %d", m.cursor)
	}
	for i := 0; i < 10; i++ {
		m.Update(up)
	}
	if m.cursor != 0 {
		t.Errorf("cursor after many ups = %d", m.cursor)
	}
}

func TestPickAllKeyAndEmptyEnter(t *testing.T) {
	m := sample()
	m.Update(runes("a"))
	if chosenNames(m) != "" {
		t.Errorf("a with all on = %q", chosenNames(m))
	}
	_, cmd := m.Update(enter)
	if m.chosen || cmd != nil || !strings.Contains(m.note, "Select at least one") {
		t.Errorf("enter with none: chosen=%v note=%q", m.chosen, m.note)
	}
	if !strings.Contains(plain(m.View().Content), "Select at least one") {
		t.Error("View should show the note")
	}
	m.Update(runes("a"))
	if m.note != "" || chosenNames(m) != "helix tldr yazi" {
		t.Errorf("a again: note=%q names=%q", m.note, chosenNames(m))
	}
}

func TestPickCancel(t *testing.T) {
	for _, k := range []tea.KeyPressMsg{esc, runes("q"), ctrlC} {
		m := sample()
		_, cmd := m.Update(k)
		if !m.cancelled || m.chosen || cmd == nil {
			t.Errorf("%q: cancelled=%v chosen=%v", k.String(), m.cancelled, m.chosen)
		}
		if m.View().Content != "" {
			t.Errorf("%q: View after cancel should be empty", k.String())
		}
	}
}

func TestPickView(t *testing.T) {
	m := sample()
	m.Update(runes("j"))
	m.Update(runes("j"))
	m.Update(space) // tldr off
	v := plain(m.View().Content)
	for _, want := range []string{
		" dotfiles  install · choose directories",
		"All directories",
		"   ◉ helix needs hx git g++ ca-certificates",
		" › ○ tldr  nothing to install",
		"2 selected · 5 packages to install (sudo)",
		"enter install · esc cancel",
	} {
		if !strings.Contains(v, want) {
			t.Errorf("View lacks %q:\n%s", want, v)
		}
	}
	p := newTestPick("pull", item{name: "yazi", needs: "yazi", on: true})
	if v := plain(p.View().Content); !strings.Contains(v, "1 package to download (sudo)") || !strings.Contains(v, "enter pull") {
		t.Errorf("pull View:\n%s", v)
	}
}

func TestPickWidthAware(t *testing.T) {
	m := newTestPick("install",
		item{name: "chroncal", needs: "hx git g++ ca-certificates", on: true},
		item{name: "long-component-name", needs: "a b c d e f g h i j k l m n o p", on: true},
	)
	m.Update(tea.WindowSizeMsg{Width: 80})
	if m.width != 80 {
		t.Fatalf("WindowSizeMsg width = %d, want 80", m.width)
	}
	wide := plain(m.View().Content)
	want := "chroncal" + strings.Repeat(" ", 12) + "needs hx"
	if !strings.Contains(wide, want) {
		t.Errorf("wide picker should compute the name column from the data:\n%s", wide)
	}
	// Narrow terminals stack needs under the name and never overflow.
	m.Update(tea.WindowSizeMsg{Width: 40})
	narrow := plain(m.View().Content)
	for i, line := range strings.Split(narrow, "\n") {
		if ansi.StringWidth(line) > 40 {
			t.Errorf("narrow picker line %d is %d columns > 40: %q", i+1, ansi.StringWidth(line), line)
		}
	}
	if !strings.Contains(narrow, "     needs hx git") {
		t.Errorf("narrow picker should stack needs under the name:\n%s", narrow)
	}
	// Wide characters and long package lists are truncated by display width.
	m.Update(tea.WindowSizeMsg{Width: 24})
	narrow = plain(m.View().Content)
	for i, line := range strings.Split(narrow, "\n") {
		if ansi.StringWidth(line) > 24 {
			t.Errorf("very narrow picker line %d is %d columns > 24: %q", i+1, ansi.StringWidth(line), line)
		}
	}
	wideChar := newTestPick("install", item{name: "漢字漢字漢字", needs: "漢字漢字漢字漢字", on: true})
	wideChar.Update(tea.WindowSizeMsg{Width: 30})
	for i, line := range strings.Split(plain(wideChar.View().Content), "\n") {
		if ansi.StringWidth(line) > 30 {
			t.Errorf("wide-character picker line %d is %d columns > 30: %q", i+1, ansi.StringWidth(line), line)
		}
	}
}
