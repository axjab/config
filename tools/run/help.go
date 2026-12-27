package main

import (
	"flag"
	"fmt"
	"io"
	"os"
	"strconv"
	"strings"

	"charm.land/lipgloss/v2"
	"github.com/charmbracelet/x/ansi"
	"github.com/charmbracelet/x/term"
)

const defaultHelpWidth = 80

// helpEntry is one line of `just --list --unsorted`: a group heading or a
// recipe with its signature and optional description.
type helpEntry struct {
	group     bool
	signature string
	doc       string
}

type helpLineKind int

const (
	lineBlank helpLineKind = iota
	lineUsage
	lineHeading
	lineGroup
	lineRecipe
	lineInline
	lineDesc
)

// helpLine is one laid-out line before colour is applied. The styled view
// uses the kind; stripping ANSI from it leaves these lines unchanged.
type helpLine struct {
	kind helpLineKind
	text string
}

// helpMain prints the recipe listing from stdin below the usage line, laid
// out for the terminal width. The root justfile pipes `just --list
// --unsorted` into it when tools/run is built and stdout is a terminal.
func helpMain(args []string) int {
	fs := flag.NewFlagSet("help", flag.ContinueOnError)
	usage := fs.String("usage", "", "usage line shown above the recipes")
	width := fs.Int("w", 0, "output width in columns (default: terminal width)")
	if fs.Parse(args) != nil || fs.NArg() != 0 {
		fmt.Fprintln(os.Stderr, "usage: run help -usage TEXT [-w N] < listing")
		return 2
	}
	listing, err := io.ReadAll(os.Stdin)
	if err != nil {
		fmt.Fprintln(os.Stderr, "run:", err)
		return 1
	}
	w := *width
	if w <= 0 {
		w = helpWidth(os.Stdout)
	}
	if _, err := lipgloss.Print(renderStyledHelp(string(listing), *usage, w, newStyles())); err != nil {
		fmt.Fprintln(os.Stderr, "run:", err)
		return 1
	}
	return 0
}

// helpWidth is stdout's terminal width, or $COLUMNS, or 80.
func helpWidth(f *os.File) int {
	if w, _, err := term.GetSize(f.Fd()); err == nil && w > 0 {
		return w
	}
	if w, err := strconv.Atoi(os.Getenv("COLUMNS")); err == nil && w > 0 {
		return w
	}
	return defaultHelpWidth
}

// parseHelp keeps the listing's heading and turns its indented lines into
// entries in source order. Colours are stripped so the output is predictable.
func parseHelp(listing string) (heading string, entries []helpEntry) {
	lines := strings.Split(strings.TrimRight(ansi.Strip(listing), "\r\n"), "\n")
	for i, line := range lines {
		line = strings.TrimRight(line, "\r")
		if i == 0 && !strings.HasPrefix(line, "    ") {
			heading = line
			continue
		}
		if line == "" {
			continue
		}
		body := strings.TrimPrefix(line, "    ")
		if strings.HasPrefix(body, "[") && strings.HasSuffix(body, "]") {
			entries = append(entries, helpEntry{group: true, signature: body})
			continue
		}
		sig, doc, _ := strings.Cut(body, "# ")
		entries = append(entries, helpEntry{signature: strings.TrimRight(sig, " "), doc: doc})
	}
	return heading, entries
}

// groupLabel drops just's brackets around a group heading.
func groupLabel(signature string) string {
	return strings.TrimSuffix(strings.TrimPrefix(signature, "["), "]")
}

// layoutHelp formats the usage line and recipe list to fit width columns.
// The heading is only included when includeHeading is true; the styled view
// already has a header carrying the recipe count.
func layoutHelp(listing, usage string, width int, includeHeading bool) []helpLine {
	if width < 1 {
		width = defaultHelpWidth
	}
	heading, entries := parseHelp(listing)
	sigW := 0
	for _, e := range entries {
		if !e.group {
			if w := ansi.StringWidth(e.signature); w > sigW {
				sigW = w
			}
		}
	}
	var lines []helpLine
	if usage != "" {
		if ansi.StringWidth(usage) <= width {
			lines = append(lines, helpLine{lineUsage, usage})
		} else {
			rest := ""
			if strings.HasPrefix(usage, "Usage: ") {
				rest = "       "
			}
			for _, l := range wrapPrefix(usage, width, "", rest) {
				lines = append(lines, helpLine{lineUsage, l})
			}
		}
	}
	if includeHeading && heading != "" {
		lines = append(lines, helpLine{lineHeading, fit(heading, width)})
	}
	// Descriptions sit in a second column when at least 20 cells remain for
	// them; narrower terminals stack each description below its recipe.
	descX := 4 + sigW + 3
	inline := width-descX >= 20
	emitted := false
	for _, e := range entries {
		switch {
		case e.group:
			if emitted {
				lines = append(lines, helpLine{lineBlank, ""})
			}
			lines = append(lines, helpLine{lineGroup, fit("    "+groupLabel(e.signature), width)})
		case e.doc == "":
			lines = append(lines, helpLine{lineRecipe, fit("    "+e.signature, width)})
		case inline:
			head := "    " + pad(e.signature, sigW) + " # "
			for i, l := range wrapPrefix(e.doc, width, head, strings.Repeat(" ", descX)) {
				kind := lineInline
				if i > 0 {
					kind = lineDesc
				}
				lines = append(lines, helpLine{kind, l})
			}
		default:
			lines = append(lines, helpLine{lineRecipe, fit("    "+e.signature, width)})
			for _, l := range wrapPrefix(e.doc, width, "      ", "      ") {
				lines = append(lines, helpLine{lineDesc, l})
			}
		}
		emitted = true
	}
	// No path above may reach the terminal edge, so the terminal never wraps
	// a line on its own.
	for i := range lines {
		if lines[i].kind != lineBlank {
			lines[i].text = fit(lines[i].text, width)
		}
	}
	return lines
}

// renderHelp formats the usage line and recipe list to fit width columns.
// When width is wide enough, every line is what just printed, except that
// group headings lose their literal brackets.
func renderHelp(listing, usage string, width int) string {
	lines := layoutHelp(listing, usage, width, true)
	if len(lines) == 0 {
		return ""
	}
	var b strings.Builder
	for _, l := range lines {
		b.WriteString(l.text)
		b.WriteByte('\n')
	}
	return b.String()
}

// renderStyledHelp is renderHelp with the Charm palette: a badge header and
// rule, coloured recipe signatures, groups and faint descriptions. The
// header already names the view, so the plain "Available recipes:" heading is
// not repeated. Styling never changes display widths: stripping ANSI leaves
// the header, the rule and the laid-out lines. Lip Gloss's writer downsamples
// or strips colour when stdout is not a terminal.
func renderStyledHelp(listing, usage string, width int, s styles) string {
	if width < 1 {
		width = defaultHelpWidth
	}
	_, entries := parseHelp(listing)
	recipes := 0
	for _, e := range entries {
		if !e.group {
			recipes++
		}
	}
	var b strings.Builder
	header := s.header("help", fmt.Sprintf("%d %s", recipes, plural(recipes, "recipe", "recipes")))
	b.WriteString(fit(header, width))
	b.WriteByte('\n')
	b.WriteString(s.faint.Render(strings.Repeat("─", width)))
	b.WriteByte('\n')
	for _, l := range layoutHelp(listing, usage, width, false) {
		switch l.kind {
		case lineBlank:
			b.WriteByte('\n')
		case lineUsage:
			b.WriteString(styleUsageLine(l.text, s))
			b.WriteByte('\n')
		case lineHeading:
			b.WriteString(s.op.Render(l.text))
			b.WriteByte('\n')
		case lineGroup:
			b.WriteString(styleGroup(l.text, s))
			b.WriteByte('\n')
		case lineRecipe:
			b.WriteString(styleSignature(l.text, s))
			b.WriteByte('\n')
		case lineInline:
			b.WriteString(styleInline(l.text, s))
			b.WriteByte('\n')
		case lineDesc:
			b.WriteString(s.faint.Render(l.text))
			b.WriteByte('\n')
		default:
			b.WriteString(l.text)
			b.WriteByte('\n')
		}
	}
	return b.String()
}

// styleUsageLine colours the "Usage:" label of the first wrapped line.
func styleUsageLine(line string, s styles) string {
	if strings.HasPrefix(line, "Usage:") {
		return s.op.Render("Usage:") + strings.TrimPrefix(line, "Usage:")
	}
	return line
}

// styleGroup colours a group heading as an amber section header.
func styleGroup(line string, s styles) string {
	indent := line[:len(line)-len(strings.TrimLeft(line, " "))]
	return indent + s.group.Render(line[len(indent):])
}

// styleInline colours a recipe line with its description in the aligned
// column: the signature keeps its padding, "#" and the description are faint.
func styleInline(line string, s styles) string {
	left, doc, ok := strings.Cut(line, " # ")
	if !ok {
		return styleSignature(line, s)
	}
	return styleSignature(left, s) + " " + s.faint.Render("#") + " " + s.faint.Render(doc)
}

// styleSignature colours the recipe name bold, its parameters faint, and
// keeps the padding that aligns the description column.
func styleSignature(left string, s styles) string {
	const indentW = 4
	indent := left[:min(indentW, len(left))]
	sig := strings.TrimRight(left[len(indent):], " ")
	pad := ansi.StringWidth(left) - ansi.StringWidth(indent) - ansi.StringWidth(sig)
	name, params, _ := strings.Cut(sig, " ")
	out := indent + s.name.Render(name)
	if params != "" {
		out += " " + s.faint.Render(params)
	}
	return out + strings.Repeat(" ", pad)
}

// wrapPrefix wraps text to width columns. The first line starts with first
// and later lines with rest. A word too long for a line is split rather than
// allowed to overflow.
func wrapPrefix(text string, width int, first, rest string) []string {
	if width < 1 {
		width = 1
	}
	clamp := func(prefix string) string {
		if ansi.StringWidth(prefix) >= width {
			return fit(prefix, width-1)
		}
		return prefix
	}
	prefix := clamp(first)
	limit := width - ansi.StringWidth(prefix)
	var out []string
	var line strings.Builder
	lineW := 0
	flush := func() {
		out = append(out, prefix+line.String())
		line.Reset()
		lineW = 0
		prefix = clamp(rest)
		limit = width - ansi.StringWidth(prefix)
	}
	for _, word := range strings.Fields(text) {
		for word != "" {
			w := ansi.StringWidth(word)
			gap := 0
			if lineW > 0 {
				gap = 1
			}
			if lineW+gap+w <= limit {
				if gap == 1 {
					line.WriteByte(' ')
				}
				line.WriteString(word)
				lineW += gap + w
				break
			}
			if lineW > 0 {
				flush()
				continue
			}
			chunk := ansi.Truncate(word, limit, "")
			if chunk == "" {
				// A single grapheme wider than the line; emit it so the
				// final fit guard in renderHelp can cut it down.
				chunk = word
			}
			out = append(out, prefix+chunk)
			word = strings.TrimPrefix(word, chunk)
			prefix = clamp(rest)
			limit = width - ansi.StringWidth(prefix)
		}
	}
	if lineW > 0 || len(out) == 0 {
		out = append(out, prefix+line.String())
	}
	return out
}
