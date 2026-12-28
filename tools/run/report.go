package main

import (
	"bufio"
	"flag"
	"fmt"
	"io"
	"os"
	"os/exec"
	"regexp"
	"strings"
	"sync"
	"syscall"
	"time"

	"charm.land/bubbles/v2/spinner"
	tea "charm.land/bubbletea/v2"
	"charm.land/lipgloss/v2"
	"github.com/charmbracelet/x/ansi"
	"github.com/charmbracelet/x/term"
)

// lineKind is the result vocabulary component recipes print: a short prefix
// word followed by a detail. report.go turns those lines into the shared
// symbol-and-colour presentation used by single-component reports and the
// aggregate status view.
type lineKind int

const (
	lineRaw lineKind = iota
	lineOK
	lineWarn
	lineFail
	lineSkip
	lineNote
	lineChanged
)

type reportLine struct {
	kind lineKind
	text string
}

var (
	justErrorRE   = regexp.MustCompile(`(?i)^error: recipe .* failed`)
	summaryOnlyRE = regexp.MustCompile(`^(?:no problems found|\d+ problems?(?:\(s\))? found)$`)
	notLinkRE     = regexp.MustCompile(`^(.*?) (?:exists but is not a link to|is not a link to) (.*)$`)
	alreadyLinkRE = regexp.MustCompile(`^(.*?) already links to (.*)$`)
	linksRE       = regexp.MustCompile(`^(.*?) links to (.*)$`)
	atPathRE      = regexp.MustCompile(`^(.*?\S) at ((?:~|/)\S+)$`)
	removedRE     = regexp.MustCompile(`^removed (.+)$`)
)

type prefixSpec struct {
	prefix string
	kind   lineKind
}

var reportPrefixes = []prefixSpec{
	{"ok:", lineOK},
	{"warn:", lineWarn},
	{"fail:", lineFail},
	{"skip:", lineSkip},
	{"skipped:", lineSkip},
	{"note:", lineNote},
	{"changed:", lineChanged},
	{"relinked:", lineChanged},
}

// parseReportLine strips terminal noise and parses one output line. Summary
// lines and just's own recipe failure banner are dropped; the report renders
// its own footer and the exit status carries the same information.
func parseReportLine(raw string) (reportLine, bool) {
	s := strings.TrimSpace(ansiRE.ReplaceAllString(strings.TrimRight(raw, "\r"), ""))
	if s == "" || summaryOnlyRE.MatchString(s) || justErrorRE.MatchString(s) {
		return reportLine{}, false
	}
	kind, text := lineRaw, s
	for _, p := range reportPrefixes {
		if strings.HasPrefix(s, p.prefix) {
			kind = p.kind
			text = strings.TrimSpace(s[len(p.prefix):])
			break
		}
	}
	return reportLine{kind: kind, text: normalizeReportText(kind, text)}, true
}

// lineCollector keeps every structured line and only the last several raw
// lines, so a noisy package manager cannot flood a report.
type lineCollector struct {
	structured []reportLine
	raw        []reportLine
}

const maxRawLines = 10

func (c *lineCollector) add(l reportLine) {
	if l.kind == lineRaw {
		c.raw = append(c.raw, l)
		if len(c.raw) > maxRawLines {
			c.raw = c.raw[len(c.raw)-maxRawLines:]
		}
		return
	}
	if len(c.structured) < 1000 {
		c.structured = append(c.structured, l)
	}
}

func (c *lineCollector) finish(failed bool) []reportLine {
	if len(c.structured) == 0 {
		out := append([]reportLine(nil), c.raw...)
		if failed {
			for i := range out {
				out[i].kind = lineFail
			}
			if len(out) == 0 {
				out = append(out, reportLine{lineFail, "failed"})
			}
		}
		return out
	}
	out := append([]reportLine(nil), c.structured...)
	hasFail := false
	for _, l := range out {
		if l.kind == lineFail {
			hasFail = true
			break
		}
	}
	// A component that failed without a fail: line still needs its raw error
	// text shown; structured success lines stay above it.
	if failed && !hasFail {
		if len(c.raw) == 0 {
			out = append(out, reportLine{lineFail, "failed"})
		} else {
			out = append(out, c.raw...)
			for i := len(out) - len(c.raw); i < len(out); i++ {
				out[i].kind = lineFail
			}
		}
	}
	return out
}

func parseReportStream(r io.Reader, failed bool) []reportLine {
	sc := bufio.NewScanner(r)
	sc.Buffer(make([]byte, 64*1024), 1024*1024)
	var c lineCollector
	for sc.Scan() {
		raw := sc.Text()
		if i := strings.LastIndex(raw, "\r"); i >= 0 {
			raw = raw[i+1:]
		}
		if l, ok := parseReportLine(raw); ok {
			c.add(l)
		}
	}
	return c.finish(failed)
}

func readReportFile(path string, failed bool) []reportLine {
	f, err := os.Open(path)
	if err != nil {
		return nil
	}
	defer f.Close()
	return parseReportStream(f, failed)
}

// normalizeReportText shortens home paths and replaces wordy link phrases
// with arrows, so one report reads the same from every component.
func normalizeReportText(kind lineKind, text string) string {
	text = strings.TrimSpace(tildify(text))
	switch {
	case notLinkRE.MatchString(text):
		if m := notLinkRE.FindStringSubmatch(text); m != nil {
			text = m[1] + " ↛ " + m[2]
		}
	case alreadyLinkRE.MatchString(text):
		if m := alreadyLinkRE.FindStringSubmatch(text); m != nil {
			text = m[1] + " → " + m[2]
		}
	case linksRE.MatchString(text):
		if m := linksRE.FindStringSubmatch(text); m != nil {
			text = m[1] + " → " + m[2]
		}
	}
	text = strings.ReplaceAll(text, " -> ", " → ")
	if kind == lineChanged {
		if m := removedRE.FindStringSubmatch(text); m != nil {
			text = "− " + m[1]
		}
	}
	if m := atPathRE.FindStringSubmatch(text); m != nil {
		text = m[1] + " @ " + m[2]
	}
	return text
}

func isPathRunByte(b byte) bool {
	return b >= 'a' && b <= 'z' || b >= 'A' && b <= 'Z' || b >= '0' && b <= '9' || b == '.' || b == '_' || b == '-'
}

// tildify replaces $HOME with ~ when it appears as a complete path prefix,
// including in the middle of a line.
func tildify(s string) string {
	h, err := os.UserHomeDir()
	if err != nil || h == "" || h == "/" {
		return s
	}
	h = strings.TrimSuffix(h, "/")
	var b strings.Builder
	for {
		i := strings.Index(s, h)
		if i < 0 {
			b.WriteString(s)
			break
		}
		j := i + len(h)
		beforeOK := i == 0 || (!isPathRunByte(s[i-1]) && s[i-1] != '/')
		afterOK := j == len(s) || !isPathRunByte(s[j])
		if beforeOK && afterOK {
			b.WriteString(s[:i])
			b.WriteByte('~')
			s = s[j:]
		} else {
			b.WriteString(s[:j])
			s = s[j:]
		}
	}
	return b.String()
}

func (s styles) lineSymbol(k lineKind) string {
	switch k {
	case lineOK:
		return s.ok.Render("✓")
	case lineWarn:
		return s.warn.Render("!")
	case lineFail:
		return s.bad.Render("✗")
	case lineSkip:
		return s.faint.Render("–")
	case lineChanged:
		return s.changed.Render("◆")
	case lineNote:
		return s.faint.Render("·")
	default:
		return s.faint.Render("·")
	}
}

func (s styles) lineText(k lineKind, text string) string {
	switch k {
	case lineWarn:
		return s.warn.Render(text)
	case lineFail:
		return s.bad.Render(text)
	case lineSkip, lineNote, lineRaw:
		return s.faint.Render(text)
	case lineChanged:
		return s.changed.Render(text)
	default:
		return text
	}
}

// reportRow lays one result line into width columns; the text is truncated,
// never wrapped, so a bordered report stays aligned.
func (s styles) reportRow(l reportLine, width, indent int) string {
	if width < 1 {
		width = defaultHelpWidth
	}
	pad := strings.Repeat(" ", indent)
	textW := width - indent - 2
	if textW < 1 {
		textW = 1
	}
	text := fit(l.text, textW)
	if text == "" {
		return pad + s.lineSymbol(l.kind)
	}
	return pad + s.lineSymbol(l.kind) + " " + s.lineText(l.kind, text)
}

func reportCounts(lines []reportLine) (ok, changed, skip, warn, fail int) {
	for _, l := range lines {
		switch l.kind {
		case lineOK:
			ok++
		case lineChanged:
			changed++
		case lineSkip:
			skip++
		case lineWarn:
			warn++
		case lineFail:
			fail++
		}
	}
	return
}

// shortName keeps the final path component, so summaries stay readable
// without repeating full home-directory paths.
func shortName(p string) string {
	p = strings.TrimSpace(strings.Trim(p, "`'\""))
	if i := strings.LastIndex(p, "/"); i >= 0 {
		p = p[i+1:]
	}
	return p
}

// cleanOKPhrase removes paths, the component name and filler words from an
// ok line so its reason can fit in a compact summary.
func cleanOKPhrase(text, component string, drop ...string) string {
	skip := map[string]bool{"is": true}
	for _, w := range drop {
		skip[w] = true
	}
	var kept []string
	for _, w := range strings.Fields(text) {
		clean := strings.Trim(w, "`'\"(),")
		if strings.Contains(w, "/") || clean == component || skip[strings.ToLower(clean)] {
			continue
		}
		kept = append(kept, w)
	}
	return strings.TrimSpace(strings.Join(kept, " "))
}

// healthReason condenses passing health checks into a short phrase that says
// what was actually verified, e.g. links, files present and syntax.
func healthReason(lines []reportLine, component string) string {
	var tools, links, present, other, syntax []string
	seen := make(map[string]bool)
	seenCat := make(map[string]bool)
	var order []string
	add := func(dst *[]string, cat, key, value string) {
		if value == "" || seen[key] {
			return
		}
		seen[key] = true
		if !seenCat[cat] {
			seenCat[cat] = true
			order = append(order, cat)
		}
		*dst = append(*dst, value)
	}
	for _, l := range lines {
		if l.kind != lineOK {
			continue
		}
		text := strings.TrimSpace(l.text)
		low := strings.ToLower(text)
		switch {
		case strings.Contains(text, " → "):
			left := strings.SplitN(text, " → ", 2)[0]
			add(&links, "links", "link:"+shortName(left), shortName(left))
		case strings.HasSuffix(low, " exists"):
			left := strings.TrimSpace(text[:len(text)-len(" exists")])
			add(&present, "present", "present:"+shortName(left), shortName(left))
		case strings.Contains(low, "syntax"):
			add(&syntax, "syntax", "syntax", "syntax ok")
		case strings.Contains(low, "readable"):
			phrase := cleanOKPhrase(text, component)
			add(&other, "other", "other:"+phrase, phrase)
		case strings.Contains(text, " @ ") && !strings.Contains(low, "found") && !strings.Contains(low, "theme"):
			prefix := strings.SplitN(text, " @ ", 2)[0]
			if fields := strings.Fields(prefix); len(fields) > 0 {
				add(&tools, "tools", "tool:"+fields[0], fields[0])
			}
		case strings.Contains(low, "permissions are"):
			add(&other, "other", "permissions", "permissions ok")
		case strings.Contains(low, "configured"):
			phrase := cleanOKPhrase(text, component)
			add(&other, "other", "other:"+phrase, phrase)
		default:
			if len(other) < 3 {
				phrase := cleanOKPhrase(text, component, "in", "at")
				add(&other, "other", "other:"+phrase, phrase)
			}
		}
	}
	var parts []string
	for _, cat := range order {
		switch cat {
		case "tools":
			parts = append(parts, strings.Join(tools, "/"))
		case "links":
			if len(links) > 4 {
				parts = append(parts, fmt.Sprintf("%d links", len(links)))
			} else {
				parts = append(parts, strings.Join(links, "/")+" linked")
			}
		case "present":
			if len(present) > 4 {
				parts = append(parts, fmt.Sprintf("%d present", len(present)))
			} else {
				parts = append(parts, strings.Join(present, "/")+" present")
			}
		case "other":
			parts = append(parts, other...)
		case "syntax":
			parts = append(parts, syntax...)
		}
	}
	return strings.Join(parts, " · ")
}

func changedNames(lines []reportLine) []string {
	var names []string
	seen := make(map[string]bool)
	for _, l := range lines {
		if l.kind != lineChanged {
			continue
		}
		text := strings.TrimSpace(strings.TrimPrefix(l.text, "− "))
		if i := strings.Index(text, " → "); i > 0 {
			text = text[:i]
		}
		if name := shortName(text); name != "" && !seen[name] {
			seen[name] = true
			names = append(names, name)
		}
	}
	return names
}

func reportSummary(op, component string, lines []reportLine, code, width int, s styles) string {
	ok, changed, skip, warn, fail := reportCounts(lines)
	if code == 130 {
		content := s.warn.Render("■") + " interrupted"
		return "  " + fit(content, width-2)
	}
	if code != 0 && fail == 0 {
		fail = 1
	}
	mark := s.ok.Render("✓")
	if fail > 0 {
		mark = s.bad.Render("✗")
	} else if warn > 0 {
		mark = s.warn.Render("!")
	}
	var detail string
	if fail > 0 {
		var parts []string
		parts = append(parts, fmt.Sprintf("%d failed", fail))
		if warn > 0 {
			parts = append(parts, fmt.Sprintf("%d %s", warn, plural(warn, "warning", "warnings")))
		}
		if skip > 0 {
			parts = append(parts, fmt.Sprintf("%d skipped", skip))
		}
		if changed > 0 {
			parts = append(parts, fmt.Sprintf("%d %s", changed, plural(changed, "change", "changes")))
		}
		if ok > 0 {
			parts = append(parts, fmt.Sprintf("%d ok", ok))
		}
		detail = strings.Join(parts, " · ")
	} else {
		detail = healthReason(lines, component)
		if detail == "" {
			if names := changedNames(lines); len(names) > 0 {
				verb := "changed"
				switch op {
				case "install":
					verb = "installed"
				case "uninstall":
					verb = "removed"
				}
				if len(names) > 4 {
					detail = fmt.Sprintf("%d links %s", len(names), verb)
				} else {
					detail = verb + " " + strings.Join(names, "/")
				}
			}
		}
		if detail == "" {
			switch {
			case skip > 0:
				detail = fmt.Sprintf("%d skipped", skip)
			case op == "install":
				detail = "already up to date"
			case op == "uninstall":
				detail = "nothing to remove"
			case op == "health":
				detail = "checks passed"
			default:
				detail = "done"
			}
		}
		if warn > 0 {
			detail += fmt.Sprintf(" · %d %s", warn, plural(warn, "warning", "warnings"))
		}
	}
	content := mark + " " + detail
	if width <= 2 {
		return fit(content, width)
	}
	return "  " + fit(content, width-2)
}

// renderSingleReport prints only the result lines that need attention plus a
// one-line summary. Passing health checks are condensed into that summary
// rather than printed as a full list.
func renderSingleReport(op, component string, lines []reportLine, code, width int, s styles, hideOK bool) string {
	if width < 1 {
		width = defaultHelpWidth
	}
	var b strings.Builder
	for _, l := range lines {
		if hideOK && l.kind == lineOK {
			continue
		}
		b.WriteString(s.reportRow(l, width, 2))
		b.WriteByte('\n')
	}
	b.WriteString(reportSummary(op, component, lines, code, width, s))
	return b.String()
}

type reportActivityMsg struct {
	text string
}

type reportDoneMsg struct {
	code  int
	lines []reportLine
}

type reportModel struct {
	s         styles
	op        string
	component string
	width     int
	spin      spinner.Model
	msgs      chan tea.Msg
	args      []string

	activity    string
	lines       []reportLine
	code        int
	done        bool
	interrupted bool
	hideOK      bool
	env         []string

	mu   sync.Mutex
	proc *os.Process
}

func (m *reportModel) Init() tea.Cmd {
	go m.runCommand()
	return tea.Batch(m.spin.Tick, m.wait())
}

func (m *reportModel) wait() tea.Cmd {
	return func() tea.Msg { return <-m.msgs }
}

func (m *reportModel) runCommand() {
	c := exec.Command(m.args[0], m.args[1:]...)
	c.Stdin = os.Stdin
	if m.env != nil {
		c.Env = m.env
	}
	pr, pw, err := os.Pipe()
	if err != nil {
		m.msgs <- reportDoneMsg{code: 1}
		return
	}
	c.Stdout, c.Stderr = pw, pw
	c.SysProcAttr = &syscall.SysProcAttr{Setpgid: true}
	if err := c.Start(); err != nil {
		pw.Close()
		pr.Close()
		m.msgs <- reportActivityMsg{text: normalizeReportText(lineFail, err.Error())}
		m.msgs <- reportDoneMsg{code: 1, lines: []reportLine{{lineFail, normalizeReportText(lineFail, err.Error())}}}
		return
	}
	pw.Close()
	m.mu.Lock()
	m.proc = c.Process
	m.mu.Unlock()

	var collector lineCollector
	sc := bufio.NewScanner(pr)
	sc.Buffer(make([]byte, 64*1024), 1024*1024)
	lastActivity := time.Time{}
	for sc.Scan() {
		raw := sc.Text()
		if i := strings.LastIndex(raw, "\r"); i >= 0 {
			raw = raw[i+1:]
		}
		l, ok := parseReportLine(raw)
		if !ok {
			continue
		}
		collector.add(l)
		if l.kind != lineRaw || time.Since(lastActivity) >= 100*time.Millisecond {
			lastActivity = time.Now()
			m.msgs <- reportActivityMsg{text: l.text}
		}
	}
	pr.Close()
	err = c.Wait()
	code := 0
	if err != nil {
		if ee, ok := err.(*exec.ExitError); ok {
			code = ee.ExitCode()
			if code == 0 {
				code = 1
			}
		} else {
			code = 1
		}
		m.mu.Lock()
		interrupted := m.interrupted
		m.mu.Unlock()
		if interrupted {
			code = 130
		}
	}
	m.msgs <- reportDoneMsg{code: code, lines: collector.finish(code != 0)}
}

func (m *reportModel) kill() {
	m.mu.Lock()
	defer m.mu.Unlock()
	if m.proc != nil {
		_ = syscall.Kill(-m.proc.Pid, syscall.SIGTERM)
	}
}

func (m *reportModel) Update(msg tea.Msg) (tea.Model, tea.Cmd) {
	switch msg := msg.(type) {
	case tea.WindowSizeMsg:
		if msg.Width > 0 {
			m.width = msg.Width
		}
		return m, nil
	case tea.InterruptMsg:
		m.interrupted = true
		m.kill()
		return m, nil
	case tea.KeyPressMsg:
		if msg.String() == "ctrl+c" {
			m.interrupted = true
			m.kill()
		}
		return m, nil
	case spinner.TickMsg:
		var cmd tea.Cmd
		m.spin, cmd = m.spin.Update(msg)
		return m, cmd
	case reportActivityMsg:
		m.activity = msg.text
		return m, m.wait()
	case reportDoneMsg:
		m.lines = msg.lines
		m.code = msg.code
		if m.interrupted {
			m.code = 130
		}
		m.done = true
		// Let the empty View paint once so the live frame is cleared before
		// the final report is printed below it.
		return m, tea.Tick(20*time.Millisecond, func(time.Time) tea.Msg { return quitMsg{} })
	case quitMsg:
		return m, tea.Quit
	}
	return m, nil
}

// stripTerminalQueries removes the capability queries Bubble Tea writes when
// it starts. The report keeps input disabled so child prompts still work, so
// nothing would consume the terminal's replies; without this filter they echo
// at the shell prompt as garbage after the report exits.
func stripTerminalQueries(s string) string {
	s = strings.ReplaceAll(s, ansi.RequestModeSynchronizedOutput, "")
	s = strings.ReplaceAll(s, ansi.RequestModeUnicodeCore, "")
	s = strings.ReplaceAll(s, ansi.RequestKittyKeyboard, "")
	return s
}

// queryFreeOutput keeps the real terminal file (for size and colour
// detection) while filtering out terminal capability queries.
type queryFreeOutput struct {
	*os.File
}

func (w queryFreeOutput) Write(p []byte) (int, error) {
	filtered := stripTerminalQueries(string(p))
	if filtered == "" {
		return len(p), nil
	}
	if _, err := w.File.Write([]byte(filtered)); err != nil {
		return 0, err
	}
	return len(p), nil
}

func (m *reportModel) View() tea.View {
	if m.done {
		return tea.NewView("")
	}
	width := m.width
	if width <= 0 {
		width = defaultHelpWidth
	}
	activity := m.activity
	if m.interrupted {
		activity = "stopping…"
	}
	status := "  " + m.spin.View() + " " + m.s.faint.Render(m.op+"…")
	if activity != "" {
		status = "  " + m.spin.View() + " " + m.s.faint.Render(fit(activity, width-4))
	}
	v := tea.NewView(fit(status, width))
	v.AltScreen = true
	return v
}

// reportMain runs one component command under a Bubble Tea status header and
// prints the finished report. On a non-terminal it streams the command
// unchanged so pipes and tests keep plain output.
func reportMain(args []string) int {
	fs := flag.NewFlagSet("report", flag.ContinueOnError)
	op := fs.String("op", "", "operation, e.g. health")
	component := fs.String("component", "", "component name")
	if fs.Parse(args) != nil || *op == "" || *component == "" || fs.NArg() == 0 {
		fmt.Fprintln(os.Stderr, "usage: run report -op OP -component NAME -- COMMAND...")
		return 2
	}
	cmdArgs := fs.Args()
	if !term.IsTerminal(os.Stdout.Fd()) {
		c := exec.Command(cmdArgs[0], cmdArgs[1:]...)
		c.Stdin, c.Stdout, c.Stderr = os.Stdin, os.Stdout, os.Stderr
		if err := c.Run(); err != nil {
			if ee, ok := err.(*exec.ExitError); ok {
				return ee.ExitCode()
			}
			fmt.Fprintln(os.Stderr, "run:", err)
			return 1
		}
		return 0
	}
	env := os.Environ()
	hideOK := false
	if *op == "health" && os.Getenv("DOTFILES_HEALTH_VERBOSE") == "" {
		// Health is quiet by default; the report needs its passing checks to
		// explain the result in one line, without printing them as rows.
		env = append(env, "DOTFILES_HEALTH_VERBOSE=1")
		hideOK = true
	}
	m := &reportModel{
		s: newStyles(), op: *op, component: *component,
		width: helpWidth(os.Stdout), msgs: make(chan tea.Msg, 128), args: cmdArgs,
		hideOK: hideOK, env: env,
	}
	m.spin = spinner.New(spinner.WithSpinner(spinner.Dot), spinner.WithStyle(m.s.accent))
	out := queryFreeOutput{File: os.Stdout}
	if _, err := tea.NewProgram(m, tea.WithInput(nil), tea.WithOutput(out)).Run(); err != nil {
		fmt.Fprintln(os.Stderr, "run:", err)
		return 1
	}
	if _, err := lipgloss.Println(renderSingleReport(*op, *component, m.lines, m.code, m.width, m.s, m.hideOK)); err != nil {
		fmt.Fprintln(os.Stderr, "run:", err)
		return 1
	}
	return m.code
}
