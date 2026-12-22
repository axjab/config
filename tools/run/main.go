// Command run runs one operation in several directories at once and shows
// a live status line per directory, after Bubble Tea's package-manager
// example: a finished directory prints a permanent line above, a running
// one shows a spinner, its elapsed time and the last line of its log.
// Every job's output goes to its own log file; nothing else reaches the
// terminal.
//
// The root justfile calls it after asking its one question, only when the
// output is a terminal and the binary has been built (`just build`):
//
//	run -op install -logs DIR -j 5 -cmd 'CMD' NAME...
//
// Each job runs `bash -c 'CMD "$1"' run NAME` with stdin closed and its
// output in DIR/<op>-<NAME>.log. The exit status is 0 when every job
// succeeded, 1 when any failed and 130 when interrupted with Ctrl+C.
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

type model struct {
	op, logs, command string
	max               int
	jobs              []*job
	spin              spinner.Model
	width             int
	begin             time.Time
	interrupted       bool
}

var (
	green  = lipgloss.NewStyle().Foreground(lipgloss.Color("2"))
	yellow = lipgloss.NewStyle().Foreground(lipgloss.Color("3"))
	red    = lipgloss.NewStyle().Foreground(lipgloss.Color("1"))
	faint  = lipgloss.NewStyle().Faint(true)
	ansiRE = regexp.MustCompile(`\x1b\[[0-9;?]*[ -/]*[@-~]`)
)

func main() {
	op := flag.String("op", "", "operation, e.g. install")
	logs := flag.String("logs", "", "directory for the log files")
	max := flag.Int("j", 5, "how many jobs run at once")
	command := flag.String("cmd", "", "shell command; the job name is appended as an argument")
	flag.Parse()
	if *op == "" || *logs == "" || *command == "" || *max < 1 || flag.NArg() == 0 {
		fmt.Fprintln(os.Stderr, "usage: run -op OP -logs DIR [-j N] -cmd 'CMD' NAME...")
		os.Exit(2)
	}
	if err := os.MkdirAll(*logs, 0o755); err != nil {
		fmt.Fprintln(os.Stderr, "run:", err)
		os.Exit(1)
	}
	m := &model{op: *op, logs: *logs, command: *command, max: *max, width: 80, begin: time.Now()}
	m.spin = spinner.New(spinner.WithSpinner(spinner.Dot))
	for _, name := range flag.Args() {
		m.jobs = append(m.jobs, &job{name: name, log: filepath.Join(*logs, *op+"-"+name+".log")})
	}
	if _, err := tea.NewProgram(m, tea.WithInputTTY()).Run(); err != nil {
		m.stopAll()
		fmt.Fprintln(os.Stderr, "run:", err)
		os.Exit(1)
	}
	os.Exit(m.summary())
}

func tick() tea.Cmd {
	return tea.Tick(150*time.Millisecond, func(time.Time) tea.Msg { return tickMsg{} })
}

func (m *model) Init() tea.Cmd {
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
func (m *model) launch(i int) tea.Cmd {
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

func (m *model) Update(msg tea.Msg) (tea.Model, tea.Cmd) {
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
		switch {
		case msg.err != nil:
			j.st = failed
		default:
			j.warn = firstWarning(j.log)
			if j.warn != "" {
				j.st = warned
			} else {
				j.st = succeeded
			}
		}
		cmds := []tea.Cmd{tea.Println(m.final(j))}
		for i, next := range m.jobs {
			if next.st == waiting {
				cmds = append(cmds, m.launch(i))
				break
			}
		}
		if m.finished() == len(m.jobs) {
			return m, tea.Sequence(tea.Println(m.final(j)), tea.Quit)
		}
		return m, tea.Batch(cmds...)
	}
	return m, nil
}

func (m *model) View() string {
	if m.interrupted || m.finished() == len(m.jobs) {
		return ""
	}
	var b strings.Builder
	for _, j := range m.jobs {
		if j.st != running {
			continue
		}
		head := fmt.Sprintf("%s %-8s %-8s %6s  ", strings.TrimSpace(m.spin.View()), j.name, m.op, took(time.Since(j.start)))
		b.WriteString(head + faint.Render(fit(j.last, m.width-lipgloss.Width(head)-1)) + "\n")
	}
	foot := fmt.Sprintf("  %d/%d done", m.finished(), len(m.jobs))
	if n := m.count(waiting); n > 0 {
		foot += fmt.Sprintf(" · %d waiting", n)
	}
	b.WriteString(faint.Render(fit(foot+" · logs: "+m.logs, m.width-1)))
	return b.String()
}

// final is the permanent line printed when a job ends.
func (m *model) final(j *job) string {
	d := took(j.end.Sub(j.start))
	switch j.st {
	case succeeded:
		return green.Render("✓") + fmt.Sprintf(" %-8s %-8s %6s", j.name, m.op, d)
	case warned:
		return yellow.Render("!") + fmt.Sprintf(" %-8s %-8s %6s  ", j.name, m.op, d) + faint.Render(j.warn)
	}
	why := "failed after " + d
	if _, isExit := j.err.(*exec.ExitError); !isExit && j.err != nil {
		why += ": " + j.err.Error()
	}
	var tail []string
	for _, l := range lastLines(j.log, 10) {
		tail = append(tail, faint.Render("    "+l))
	}
	out := red.Render("✗") + fmt.Sprintf(" %-8s %-8s %s", j.name, m.op, why)
	if len(tail) > 0 {
		out += "\n" + strings.Join(tail, "\n")
	}
	return out + "\n  log: " + j.log
}

func (m *model) count(s status) int {
	n := 0
	for _, j := range m.jobs {
		if j.st == s {
			n++
		}
	}
	return n
}

func (m *model) finished() int {
	return m.count(succeeded) + m.count(warned) + m.count(failed)
}

// stopAll ends every running job's whole process group.
func (m *model) stopAll() {
	for _, j := range m.jobs {
		if j.cmd != nil && j.cmd.Process != nil {
			syscall.Kill(-j.cmd.Process.Pid, syscall.SIGTERM)
		}
	}
}

// summary prints the closing line and returns the exit status.
func (m *model) summary() int {
	total := took(time.Since(m.begin))
	if m.interrupted {
		fmt.Fprintf(os.Stderr, "Interrupted after %s; logs: %s\n", total, m.logs)
		return 130
	}
	var bad []string
	for _, j := range m.jobs {
		if j.st == failed {
			bad = append(bad, j.name)
		}
	}
	if len(bad) > 0 {
		fmt.Fprintf(os.Stderr, "%d/%d done in %s; failed: %s\n", len(m.jobs)-len(bad), len(m.jobs), total, strings.Join(bad, " "))
		return 1
	}
	fmt.Printf("%d/%d done in %s\n", len(m.jobs), len(m.jobs), total)
	return 0
}

func took(d time.Duration) string {
	s := int(d.Seconds())
	if s >= 60 {
		return fmt.Sprintf("%dm%02ds", s/60, s%60)
	}
	return fmt.Sprintf("%ds", s)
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
	s := bufio.NewScanner(f)
	s.Buffer(make([]byte, 64*1024), 1024*1024)
	for s.Scan() {
		if strings.HasPrefix(s.Text(), "warn:") {
			return s.Text()
		}
	}
	return ""
}
