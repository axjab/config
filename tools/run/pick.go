package main

import (
	"flag"
	"fmt"
	"os"
	"strings"

	tea "github.com/charmbracelet/bubbletea"
	"github.com/charmbracelet/lipgloss"
)

type item struct {
	name, needs string
	on          bool
}

// pickModel is a checklist: row 0 is "All directories", then one row per
// directory with the packages it would add. Enter confirms the choice and
// the packages it lists.
type pickModel struct {
	s                 styles
	op                string
	items             []item
	cursor            int
	note              string
	chosen, cancelled bool
}

func pickMain(args []string) int {
	fs := flag.NewFlagSet("pick", flag.ContinueOnError)
	op := fs.String("op", "", "operation, e.g. install")
	if fs.Parse(args) != nil || *op == "" || fs.NArg() == 0 {
		fmt.Fprintln(os.Stderr, "usage: run pick -op OP NAME[=PACKAGES]...")
		return 2
	}
	m := &pickModel{s: newStyles(lipgloss.NewRenderer(os.Stderr)), op: *op}
	for _, a := range fs.Args() {
		name, needs, _ := strings.Cut(a, "=")
		// Everything starts selected: Enter alone means all.
		m.items = append(m.items, item{name: name, needs: strings.Join(strings.Fields(needs), " "), on: true})
	}
	if _, err := tea.NewProgram(m, tea.WithInputTTY(), tea.WithOutput(os.Stderr)).Run(); err != nil {
		fmt.Fprintln(os.Stderr, "run:", err)
		return 1
	}
	if !m.chosen {
		return 1
	}
	for _, it := range m.items {
		if it.on {
			fmt.Println(it.name)
		}
	}
	return 0
}

func (m *pickModel) Init() tea.Cmd { return nil }

func (m *pickModel) all() bool {
	for _, it := range m.items {
		if !it.on {
			return false
		}
	}
	return true
}

func (m *pickModel) setAll(on bool) {
	for i := range m.items {
		m.items[i].on = on
	}
}

func (m *pickModel) Update(msg tea.Msg) (tea.Model, tea.Cmd) {
	key, ok := msg.(tea.KeyMsg)
	if !ok {
		return m, nil
	}
	m.note = ""
	switch key.String() {
	case "ctrl+c", "esc", "q":
		m.cancelled = true
		return m, tea.Quit
	case "up", "k":
		if m.cursor > 0 {
			m.cursor--
		}
	case "down", "j":
		if m.cursor < len(m.items) {
			m.cursor++
		}
	case " ", "x":
		if m.cursor == 0 {
			m.setAll(!m.all())
		} else {
			m.items[m.cursor-1].on = !m.items[m.cursor-1].on
		}
	case "a":
		m.setAll(!m.all())
	case "enter":
		if m.selected() == 0 {
			m.note = "Select at least one directory (space), or press a for all."
			return m, nil
		}
		m.chosen = true
		return m, tea.Quit
	}
	return m, nil
}

func (m *pickModel) selected() int {
	n := 0
	for _, it := range m.items {
		if it.on {
			n++
		}
	}
	return n
}

func (m *pickModel) View() string {
	if m.chosen || m.cancelled {
		return ""
	}
	s := m.s
	box := func(on bool) string {
		if on {
			return s.ok.Render("◉")
		}
		return s.faint.Render("○")
	}
	row := func(i int, text string) string {
		if m.cursor == i {
			return " " + s.accent.Render("›") + " " + text
		}
		return "   " + text
	}
	var b strings.Builder
	b.WriteString(s.header(m.op, "choose directories") + "\n\n")
	b.WriteString(row(0, box(m.all())+" "+s.name.Render("All directories")) + "\n")
	pkgs := 0
	for i, it := range m.items {
		needs := s.faint.Render("nothing to " + m.op)
		if it.needs != "" {
			needs = s.faint.Render("needs ") + it.needs
		}
		b.WriteString(row(i+1, box(it.on)+" "+s.name.Render(pad(it.name, 8))+" "+needs) + "\n")
		if it.on {
			pkgs += len(strings.Fields(it.needs))
		}
	}
	verb := "to install"
	if m.op == "pull" {
		verb = "to download"
	}
	summary := fmt.Sprintf("%d selected", m.selected())
	if pkgs > 0 {
		summary += fmt.Sprintf(" · %d %s %s (sudo)", pkgs, plural(pkgs, "package", "packages"), verb)
	}
	b.WriteString("\n   " + s.faint.Render(summary) + "\n")
	if m.note != "" {
		b.WriteString("   " + s.warn.Render(m.note) + "\n")
	}
	b.WriteString("   " + s.faint.Render("↑/↓ move · space toggle · a all · enter "+m.op+" · esc cancel"))
	return b.String()
}
