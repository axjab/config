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

	"github.com/charmbracelet/bubbles/progress"
	"github.com/charmbracelet/bubbles/spinner"
	tea "github.com/charmbracelet/bubbletea"
	"github.com/charmbracelet/lipgloss"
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
	s := newStyles(lipgloss.NewRenderer(os.Stdout))
	m := &runModel{s: s, op: *op, logs: *logs, command: *command, max: *max, width: 80, begin: time.Now()}
	m.spin = spinner.New(spinner.WithSpinner(spinner.Dot), spinner.WithStyle(s.accent))
	// A loosely damped spring: the bar springs to each new value and
	// overshoots a little before it settles.
	m.bar = progress.New(progress.WithGradient(string(purple), string(pink)), progress.WithWidth(30),
		progress.WithoutPercentage(), progress.WithSpringOptions(10, 0.35))
	for _, name := range fs.Args() {
		m.jobs = append(m.jobs, &job{name: name, log: filepath.Join(*logs, *op+"-"+name+".log")})
	}
	n := len(m.jobs)
	fmt.Println(s.header(*op, fmt.Sprintf("%d %s", n, plural(n, "directory", "directories"))))
	if _, err := tea.NewProgram(m, tea.WithInputTTY()).Run(); err != nil {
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
	case tea.KeyMsg:
		if msg.String() == "ctrl+c" {
			m.interrupted = true
			m.stopAll()
			return m, tea.Quit
		}
	case progress.FrameMsg:
		bar, cmd := m.bar.Update(msg)
		m.bar = bar.(progress.Model)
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
				j.last = lastLine(j.log)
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

func (m *runModel) View() string {
	if m.interrupted || m.quitting {
		return ""
	}
	s := m.s
	var b strings.Builder
	for _, j := range m.jobs {
		if j.st != running {
			continue
		}
		head := m.spin.View() + " " + s.name.Render(pad(j.name, 8)) + " " +
			s.faint.Render(pad(m.op, 8)) + " " + fmt.Sprintf("%6s", took(time.Since(j.start))) + "  "
		b.WriteString(head + s.faint.Render(fit(j.last, m.width-lipgloss.Width(head)-1)) + "\n")
	}
	done, total := m.finished(), len(m.jobs)
	count := fmt.Sprintf("%d/%d", done, total)
	if n := m.count(waiting); n > 0 {
		count += fmt.Sprintf(" · %d waiting", n)
	}
	b.WriteString("\n  " + m.bar.View() + "  " + s.faint.Render(count) + "\n")
	b.WriteString("  " + s.faint.Render(fit("ctrl+c stop · logs "+home(m.logs), m.width-3)))
	return b.String()
}

// final is the permanent line printed when a job ends.
func (m *runModel) final(j *job) string {
	s := m.s
	cols := func(mark string) string {
		return mark + " " + s.name.Render(pad(j.name, 8)) + " " + s.faint.Render(pad(m.op, 8)) + " " +
			fmt.Sprintf("%6s", took(j.end.Sub(j.start)))
	}
	switch j.st {
	case succeeded:
		return cols(s.ok.Render("✓"))
	case warned:
		return cols(s.warn.Render("!")) + "  " + s.warn.Render(j.warn)
	}
	why := "failed"
	if _, isExit := j.err.(*exec.ExitError); !isExit && j.err != nil {
		why += ": " + j.err.Error()
	}
	out := cols(s.bad.Render("✗")) + "  " + s.bad.Render(why)
	for _, l := range lastLines(j.log, 10) {
		out += "\n" + s.faint.Render("    │ "+fit(l, m.width-7))
	}
	return out + "\n" + s.faint.Render("    log "+home(j.log))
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
	s := m.s
	total := took(time.Since(m.begin))
	n := len(m.jobs)
	if m.interrupted {
		fmt.Println(s.box.BorderForeground(amber).Render(
			s.warn.Render("■") + fmt.Sprintf(" interrupted after %s", total) + "\n" + s.faint.Render("logs "+home(m.logs))))
		return 130
	}
	var bad []string
	for _, j := range m.jobs {
		if j.st == failed {
			bad = append(bad, j.name)
		}
	}
	if len(bad) > 0 {
		fmt.Println(s.box.BorderForeground(red).Render(
			s.bad.Render("✗") + fmt.Sprintf(" %d/%d done in %s · failed: %s", n-len(bad), n, total, strings.Join(bad, " ")) +
				"\n" + s.faint.Render("logs "+home(m.logs))))
		return 1
	}
	text := s.ok.Render("✓") + fmt.Sprintf(" %d/%d done in %s", n, n, total)
	if w := m.count(warned); w > 0 {
		text += s.warn.Render(fmt.Sprintf(" · %d with warnings", w))
	}
	fmt.Println(s.box.BorderForeground(mint).Render(text))
	return 0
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
