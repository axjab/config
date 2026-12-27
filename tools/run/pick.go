package main

import (
	"flag"
	"fmt"
	"os"
	"strings"

	tea "charm.land/bubbletea/v2"
	"github.com/charmbracelet/x/ansi"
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
	width             int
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
	m := &pickModel{s: newStyles(), op: *op, width: defaultHelpWidth}
	for _, a := range fs.Args() {
		name, needs, _ := strings.Cut(a, "=")
		// Nothing starts selected: choose with space, or a for all.
		m.items = append(m.items, item{name: name, needs: strings.Join(strings.Fields(needs), " ")})
	}
	if _, err := tea.NewProgram(m, tea.WithOutput(os.Stderr)).Run(); err != nil {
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
	switch msg := msg.(type) {
	case tea.WindowSizeMsg:
		if msg.Width > 0 {
			m.width = msg.Width
		}
		return m, nil
	case tea.KeyPressMsg:
		return m.updateKey(msg)
	}
	return m, nil
}

func (m *pickModel) updateKey(key tea.KeyPressMsg) (tea.Model, tea.Cmd) {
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
	case "space", "x":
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

func (m *pickModel) View() tea.View {
	if m.chosen || m.cancelled {
		return tea.NewView("")
	}
	s := m.s
	width := m.width
	if width <= 0 {
		width = defaultHelpWidth
	}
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
	// Wide enough for two columns: compute the name column from the actual
	// names. Narrower terminals stack the needs under each name.
	const stackBelow = 50
	stacked := width < stackBelow
	nameW := 0
	for _, it := range m.items {
		if w := ansi.StringWidth(it.name); w > nameW {
			nameW = w
		}
	}
	if !stacked {
		if maxW := width - 5; nameW > maxW {
			nameW = maxW
		}
		if nameW < 0 {
			nameW = 0
		}
	}
	var b strings.Builder
	b.WriteString(fit(s.header(m.op, "choose directories"), width) + "\n\n")
	b.WriteString(fit(row(0, box(m.all())+" "+s.name.Render("All directories")), width) + "\n")
	pkgs := 0
	for i, it := range m.items {
		needs := s.faint.Render("nothing to " + m.op)
		if it.needs != "" {
			needs = s.faint.Render("needs ") + it.needs
		}
		if stacked {
			b.WriteString(fit(row(i+1, box(it.on)+" "+s.name.Render(fit(it.name, width-5))), width) + "\n")
			if width > 5 {
				b.WriteString("     " + fit(needs, width-5) + "\n")
			}
		} else {
			name := pad(fit(it.name, nameW), nameW)
			line := box(it.on) + " " + s.name.Render(name)
			if needsW := width - 5 - nameW - 1; needsW > 0 {
				line += " " + fit(needs, needsW)
			}
			b.WriteString(fit(row(i+1, line), width) + "\n")
		}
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
	b.WriteString("\n" + fit("   "+s.faint.Render(summary), width) + "\n")
	if m.note != "" {
		b.WriteString(fit("   "+s.warn.Render(m.note), width) + "\n")
	}
	b.WriteString(fit("   "+s.faint.Render("↑/↓ move · space toggle · a all · enter "+m.op+" · esc cancel"), width))
	return tea.NewView(b.String())
}
