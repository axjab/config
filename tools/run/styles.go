package main

import (
	"os"
	"strings"

	"charm.land/lipgloss/v2"
	"github.com/charmbracelet/x/ansi"
)

// The Charm palette.
var (
	purple = lipgloss.Color("#7D56F4")
	pink   = lipgloss.Color("#F25D94")
	mint   = lipgloss.Color("#04B575")
	amber  = lipgloss.Color("#FFB86C")
	red    = lipgloss.Color("#FF5F5F")
	gray   = lipgloss.Color("#767676")
	cream  = lipgloss.Color("#FFFDF5")
)

type styles struct {
	badge, op, name, ok, warn, bad, changed, faint, accent, group lipgloss.Style
	box                                                           lipgloss.Style
}

// newStyles uses the palette's explicit colours, so no background query is
// needed. Lip Gloss v2 down-samples colours when output is written through
// lipgloss.Println/Fprintln or rendered by Bubble Tea.
func newStyles() styles {
	return styles{
		badge:   lipgloss.NewStyle().Bold(true).Foreground(cream).Background(purple).Padding(0, 1),
		op:      lipgloss.NewStyle().Bold(true).Foreground(pink),
		name:    lipgloss.NewStyle().Bold(true),
		ok:      lipgloss.NewStyle().Foreground(mint),
		warn:    lipgloss.NewStyle().Foreground(amber),
		bad:     lipgloss.NewStyle().Foreground(red),
		changed: lipgloss.NewStyle().Foreground(pink),
		faint:   lipgloss.NewStyle().Foreground(gray),
		accent:  lipgloss.NewStyle().Bold(true).Foreground(pink),
		group:   lipgloss.NewStyle().Bold(true).Foreground(amber),
		box:     lipgloss.NewStyle().Border(lipgloss.RoundedBorder()).Padding(0, 1),
	}
}

// header is the badge line shown above both views.
func (s styles) header(op, detail string) string {
	return s.badge.Render("dotfiles") + " " + s.op.Render(op) + s.faint.Render(" · "+detail)
}

// home shortens a path under the home directory to ~/...
func home(p string) string {
	if h, err := os.UserHomeDir(); err == nil && h != "" && strings.HasPrefix(p, h) {
		return "~" + p[len(h):]
	}
	return p
}

// fit cuts s to at most w display columns, ending in an ellipsis when cut.
func fit(s string, w int) string {
	if w <= 0 {
		return ""
	}
	if ansi.StringWidth(s) <= w {
		return s
	}
	return ansi.Truncate(s, w, "…")
}

// pad pads s with spaces to n display columns; it never cuts.
func pad(s string, n int) string {
	if k := ansi.StringWidth(s); k < n {
		return s + strings.Repeat(" ", n-k)
	}
	return s
}
