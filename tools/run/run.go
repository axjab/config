package main

import (
	"bufio"
	"bytes"
	"flag"
	"fmt"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"strings"
	"syscall"
	"time"

	"charm.land/bubbles/v2/progress"
	"charm.land/bubbles/v2/spinner"
	tea "charm.land/bubbletea/v2"
	"charm.land/lipgloss/v2"
	"github.com/charmbracelet/x/ansi"
)

type status int

const (
	waiting status = iota
	running
	succeeded
	warned
	failed
)

type job struct {
	name, log  string
	st         status
	start, end time.Time
	last, warn string
	lines      []reportLine
	err        error
	cmd        *exec.Cmd
}

type doneMsg struct {
	i   int
	err error
}

type tickMsg struct{}

// quitMsg ends the program once the bar has settled at 100%.
type quitMsg struct{}

type runModel struct {
	s                 styles
	op, logs, command string
	max               int
	jobs              []*job
	spin              spinner.Model
	bar               progress.Model
	width             int
	begin             time.Time
	interrupted       bool
	quitting          bool
}

var ansiRE = regexp.MustCompile(`\x1b\[[0-9;?]*[ -/]*[@-~]`)

func runMain(args []string) int {
	fs := flag.NewFlagSet("run", flag.ContinueOnError)
	op := fs.String("op", "", "operation, e.g. install")
	logs := fs.String("logs", "", "directory for the log files")
	max := fs.Int("j", 5, "how many jobs run at once")
	command := fs.String("cmd", "", "shell command; the job name is appended as an argument")
	if fs.Parse(args) != nil || *op == "" || *logs == "" || *command == "" || *max < 1 || fs.NArg() == 0 {
		fmt.Fprintln(os.Stderr, "usage: run -op OP -logs DIR [-j N] -cmd 'CMD' NAME...")
		return 2
	}
	if err := os.MkdirAll(*logs, 0o755); err != nil {
		fmt.Fprintln(os.Stderr, "run:", err)
		return 1
	}
	s := newStyles()
	m := &runModel{s: s, op: *op, logs: *logs, command: *command, max: *max, width: 80, begin: time.Now()}
	m.spin = spinner.New(spinner.WithSpinner(spinner.Dot), spinner.WithStyle(s.accent))
	// A loosely damped spring: the bar springs to each new value and
	// overshoots a little before it settles.
	m.bar = progress.New(progress.WithColors(purple, pink), progress.WithWidth(30),
		progress.WithoutPercentage(), progress.WithSpringOptions(10, 0.35))
	for _, name := range fs.Args() {
		m.jobs = append(m.jobs, &job{name: name, log: filepath.Join(*logs, *op+"-"+name+".log")})
	}
	n := len(m.jobs)
	lipgloss.Println(s.header(*op, fmt.Sprintf("%d %s", n, plural(n, "directory", "directories"))))
	var opts []tea.ProgramOption
	if *op == "uninstall" {
		// Keep the terminal in cooked mode so a package manager can still
		// read an answer; Bubble Tea handles SIGINT itself.
		opts = append(opts, tea.WithInput(nil))
	}
	if _, err := tea.NewProgram(m, opts...).Run(); err != nil {
		m.stopAll()
		fmt.Fprintln(os.Stderr, "run:", err)
		return 1
	}
	return m.summary()
}

func plural(n int, one, many string) string {
	if n == 1 {
		return one
	}
	return many
}

func tick() tea.Cmd {
	return tea.Tick(150*time.Millisecond, func(time.Time) tea.Msg { return tickMsg{} })
}

func (m *runModel) Init() tea.Cmd {
	cmds := []tea.Cmd{m.spin.Tick, tick()}
	for i := range m.jobs {
		if i == m.max {
			break
		}
		cmds = append(cmds, m.launch(i))
	}
	return tea.Batch(cmds...)
}

// launch starts job i in its own process group, writing to its log.
func (m *runModel) launch(i int) tea.Cmd {
	j := m.jobs[i]
	j.st, j.start = running, time.Now()
	f, err := os.Create(j.log)
	if err != nil {
		return func() tea.Msg { return doneMsg{i, err} }
	}
	c := exec.Command("bash", "-c", m.command+` "$1"`, "run", j.name)
	c.Stdout, c.Stderr = f, f
	if m.op == "uninstall" {
		c.Stdin = os.Stdin
	}
	c.SysProcAttr = &syscall.SysProcAttr{Setpgid: true}
	if err := c.Start(); err != nil {
		f.Close()
		return func() tea.Msg { return doneMsg{i, err} }
	}
	j.cmd = c
	return func() tea.Msg {
		err := c.Wait()
		f.Close()
		return doneMsg{i, err}
	}
}

func (m *runModel) Update(msg tea.Msg) (tea.Model, tea.Cmd) {
	switch msg := msg.(type) {
	case tea.WindowSizeMsg:
		if msg.Width > 0 {
			m.width = msg.Width
		}
	case tea.KeyPressMsg:
		if msg.String() == "ctrl+c" {
			m.interrupted = true
			m.stopAll()
			return m, tea.Quit
		}
	case tea.InterruptMsg:
		m.interrupted = true
		m.stopAll()
		return m, tea.Quit
	case progress.FrameMsg:
		var cmd tea.Cmd
		m.bar, cmd = m.bar.Update(msg)
		return m, cmd
	case quitMsg:
		m.quitting = true
		return m, tea.Quit
	case spinner.TickMsg:
		var cmd tea.Cmd
		m.spin, cmd = m.spin.Update(msg)
		return m, cmd
	case tickMsg:
		for _, j := range m.jobs {
			if j.st == running {
				if l := lastLine(j.log); l != "" {
					j.last = normalizeReportText(lineRaw, l)
				}
			}
		}
		return m, tick()
	case doneMsg:
		j := m.jobs[msg.i]
		j.end, j.err, j.cmd = time.Now(), msg.err, nil
		if msg.err != nil {
			j.st = failed
		} else if j.warn = firstWarning(j.log); j.warn != "" {
			j.st = warned
		} else {
			j.st = succeeded
		}
		j.lines = readReportFile(j.log, j.st == failed)
		line := tea.Println(m.final(j))
		grow := m.bar.SetPercent(float64(m.finished()) / float64(len(m.jobs)))
		if m.finished() == len(m.jobs) {
			// Let the bar spring to 100% before the summary.
			settle := tea.Tick(900*time.Millisecond, func(time.Time) tea.Msg { return quitMsg{} })
			return m, tea.Batch(line, grow, settle)
		}
		cmds := []tea.Cmd{line, grow}
		for i, next := range m.jobs {
			if next.st == waiting {
				cmds = append(cmds, m.launch(i))
				break
			}
		}
		return m, tea.Batch(cmds...)
	}
	return m, nil
}

func (m *runModel) View() tea.View {
	if m.interrupted || m.quitting {
		return tea.NewView("")
	}
	s := m.s
	width := m.width
	if width <= 0 {
		width = defaultHelpWidth
	}
	nameW, opW := m.columns()
	var b strings.Builder
	for _, j := range m.jobs {
		if j.st != running {
			continue
		}
		head := m.spin.View() + " " + s.name.Render(pad(j.name, nameW)) + " " +
			s.faint.Render(pad(m.op, opW)) + " " + fmt.Sprintf("%6s", took(time.Since(j.start))) + "  "
		head = fit(head, width)
		b.WriteString(head + s.faint.Render(fit(j.last, width-lipgloss.Width(head)-1)) + "\n")
	}
	done, total := m.finished(), len(m.jobs)
	count := fmt.Sprintf("%d/%d", done, total)
	if n := m.count(waiting); n > 0 {
		count += fmt.Sprintf(" · %d waiting", n)
	}
	// Derive the bar from the terminal width; drop the count when the bar
	// would be squeezed below its minimum.
	const minBarW = 10
	barW := width - ansi.StringWidth(count) - 4
	showCount := barW >= minBarW
	if !showCount {
		barW = width - 2
		if barW < minBarW {
			barW = minBarW
		}
	}
	if width > 2 && barW > width-2 {
		barW = width - 2
	}
	if barW < 1 {
		barW = 1
	}
	m.bar.SetWidth(barW)
	line := "  " + m.bar.View()
	if showCount {
		line += "  " + s.faint.Render(count)
	}
	b.WriteString("\n" + line + "\n")
	b.WriteString("  " + s.faint.Render(fit("ctrl+c stop · logs "+home(m.logs), width-3)))
	return tea.NewView(b.String())
}

// columns returns the display widths of the job name and operation columns,
// computed from the jobs instead of assuming a fixed column width.
func (m *runModel) columns() (nameW, opW int) {
	for _, j := range m.jobs {
		if w := ansi.StringWidth(j.name); w > nameW {
			nameW = w
		}
	}
	return nameW, ansi.StringWidth(m.op)
}

// final is the permanent block printed when a job ends.
func (m *runModel) final(j *job) string {
	s := m.s
	width := m.width
	if width <= 0 {
		width = defaultHelpWidth
	}
	nameW, opW := m.columns()
	if j.lines == nil && j.log != "" {
		j.lines = readReportFile(j.log, j.st == failed)
	}
	cols := func(mark, extra string) string {
		line := mark + " " + s.name.Render(pad(j.name, nameW)) + " " +
			s.faint.Render(pad(m.op, opW)) + " " +
			fmt.Sprintf("%6s", took(j.end.Sub(j.start)))
		if extra != "" {
			line += "  " + extra
		}
		return fit(line, width)
	}
	single := len(m.jobs) == 1
	var out []string
	switch j.st {
	case succeeded:
		out = append(out, cols(s.ok.Render("✓"), ""))
		if single {
			out = m.appendDetails(out, j.lines, width)
		}
	case warned:
		out = append(out, cols(s.warn.Render("!"), ""))
		details := j.lines
		if !single {
			details = warnFailLines(j.lines, false)
		}
		if len(details) == 0 && j.warn != "" {
			details = []reportLine{{lineWarn, normalizeReportText(lineWarn, strings.TrimSpace(strings.TrimPrefix(j.warn, "warn:")))}}
		}
		out = m.appendDetails(out, details, width)
	case failed:
		why := "failed"
		if _, isExit := j.err.(*exec.ExitError); !isExit && j.err != nil {
			why += ": " + j.err.Error()
		}
		out = append(out, cols(s.bad.Render("✗"), s.bad.Render(why)))
		details := j.lines
		if !single {
			details = warnFailLines(j.lines, true)
		}
		if len(details) == 0 && why != "failed" {
			details = []reportLine{{lineFail, normalizeReportText(lineFail, why)}}
		}
		out = m.appendDetails(out, details, width)
		out = append(out, s.faint.Render(fit("    log "+home(j.log), width)))
	}
	return strings.Join(out, "\n")
}

// appendDetails indents parsed result lines under a completed job row.
func (m *runModel) appendDetails(out []string, lines []reportLine, width int) []string {
	for _, l := range lines {
		out = append(out, m.s.reportRow(l, width, 4))
	}
	return out
}

// warnFailLines selects the lines an aggregate row expands: warnings and
// failures (and raw failures when the command printed no fail: line).
func warnFailLines(lines []reportLine, failed bool) []reportLine {
	var out []reportLine
	for _, l := range lines {
		switch l.kind {
		case lineWarn, lineFail:
			out = append(out, l)
		}
	}
	if failed && len(out) == 0 {
		for _, l := range lines {
			if l.kind == lineRaw {
				out = append(out, reportLine{lineFail, l.text})
			}
		}
	}
	if len(out) > 12 {
		rest := len(out) - 12
		out = append(out[:12], reportLine{lineNote, fmt.Sprintf("… %d more", rest)})
	}
	return out
}

func (m *runModel) count(st status) int {
	n := 0
	for _, j := range m.jobs {
		if j.st == st {
			n++
		}
	}
	return n
}

func (m *runModel) finished() int {
	return m.count(succeeded) + m.count(warned) + m.count(failed)
}

// stopAll ends every running job's whole process group.
func (m *runModel) stopAll() {
	for _, j := range m.jobs {
		if j.cmd != nil && j.cmd.Process != nil {
			syscall.Kill(-j.cmd.Process.Pid, syscall.SIGTERM)
		}
	}
}

// summary prints the closing box and returns the exit status.
func (m *runModel) summary() int {
	text, code := m.summaryText()
	lipgloss.Println(text)
	return code
}

// summaryText builds the closing box and returns the exit status.
func (m *runModel) summaryText() (string, int) {
	s := m.s
	width := m.width
	if width <= 0 {
		width = defaultHelpWidth
	}
	// The rounded box takes one cell of border and one of padding per side.
	inner := width - 4
	if inner < 1 {
		inner = 1
	}
	total := took(time.Since(m.begin))
	n := len(m.jobs)
	if m.interrupted {
		text := fit(s.warn.Render("■")+fmt.Sprintf(" interrupted after %s", total), inner) +
			"\n" + s.faint.Render(fit("logs "+home(m.logs), inner))
		return s.box.BorderForeground(amber).Render(text), 130
	}
	var bad []string
	for _, j := range m.jobs {
		if j.st == failed {
			bad = append(bad, j.name)
		}
	}
	if len(bad) > 0 {
		head := s.bad.Render("✗") + fmt.Sprintf(" %d/%d done in %s · failed:", n-len(bad), n, total)
		names := strings.Join(bad, " ")
		content := head + " " + names
		if ansi.StringWidth(content) > inner {
			content = strings.Join(wrapPrefix(names, inner, head+" ", "  "), "\n")
		}
		content += "\n" + s.faint.Render(fit("logs "+home(m.logs), inner))
		return s.box.BorderForeground(red).Render(content), 1
	}
	text := s.ok.Render("✓") + fmt.Sprintf(" %d/%d done in %s", n, n, total)
	if w := m.count(warned); w > 0 {
		text += s.warn.Render(fmt.Sprintf(" · %d with warnings", w))
	}
	return s.box.BorderForeground(mint).Render(fit(text, inner)), 0
}

func took(d time.Duration) string {
	sec := int(d.Seconds())
	if sec >= 60 {
		return fmt.Sprintf("%dm%02ds", sec/60, sec%60)
	}
	return fmt.Sprintf("%ds", sec)
}

// lastLines returns up to n non-empty lines from the end of a log, with
// carriage-return progress updates and colour codes removed.
func lastLines(path string, n int) []string {
	f, err := os.Open(path)
	if err != nil {
		return nil
	}
	defer f.Close()
	if st, err := f.Stat(); err == nil && st.Size() > 16384 {
		f.Seek(st.Size()-16384, io.SeekStart)
	}
	data, _ := io.ReadAll(f)
	var out []string
	for _, l := range strings.Split(string(bytes.ReplaceAll(data, []byte("\r"), []byte("\n"))), "\n") {
		if l = strings.TrimSpace(ansiRE.ReplaceAllString(l, "")); l != "" {
			out = append(out, l)
		}
	}
	if len(out) > n {
		out = out[len(out)-n:]
	}
	return out
}

func lastLine(path string) string {
	if l := lastLines(path, 1); len(l) == 1 {
		return l[0]
	}
	return ""
}

func firstWarning(path string) string {
	f, err := os.Open(path)
	if err != nil {
		return ""
	}
	defer f.Close()
	sc := bufio.NewScanner(f)
	sc.Buffer(make([]byte, 64*1024), 1024*1024)
	for sc.Scan() {
		if strings.HasPrefix(sc.Text(), "warn:") {
			return sc.Text()
		}
	}
	return ""
}
