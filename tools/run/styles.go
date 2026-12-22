package main

import (
	"os"
	"strings"

	"github.com/charmbracelet/lipgloss"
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
	badge, op, name, ok, warn, bad, faint, accent lipgloss.Style
	box                                           lipgloss.Style
}

// newStyles renders for one output (stdout for the status view, stderr
// for the picker), so colour detection looks at the right terminal.
// The palette needs no adaptive colours, so the background is set rather
// than asked of the terminal again. (Bubble Tea v1 still asks once when it
// loads, if stdout is a terminal; the picker's stdout is a pipe.)
func newStyles(r *lipgloss.Renderer) styles {
	r.SetHasDarkBackground(true)
	lipgloss.SetHasDarkBackground(true)
	return styles{
		badge:  r.NewStyle().Bold(true).Foreground(cream).Background(purple).Padding(0, 1),
		op:     r.NewStyle().Bold(true).Foreground(pink),
		name:   r.NewStyle().Bold(true),
		ok:     r.NewStyle().Foreground(mint),
		warn:   r.NewStyle().Foreground(amber),
		bad:    r.NewStyle().Foreground(red),
		faint:  r.NewStyle().Foreground(gray),
		accent: r.NewStyle().Bold(true).Foreground(pink),
		box:    r.NewStyle().Border(lipgloss.RoundedBorder()).Padding(0, 1),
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

// fit cuts s to w columns.
func fit(s string, w int) string {
	if w < 8 {
		return ""
	}
	r := []rune(s)
	if len(r) <= w {
		return s
	}
	return string(r[:w-1]) + "…"
}

func pad(s string, n int) string {
	if k := len([]rune(s)); k < n {
		return s + strings.Repeat(" ", n-k)
	}
	return s
}
