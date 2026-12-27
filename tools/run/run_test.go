package main

import (
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"strings"
	"testing"
	"time"

	"charm.land/bubbles/v2/progress"
	"charm.land/bubbles/v2/spinner"
	"github.com/charmbracelet/x/ansi"
)

var testANSI = regexp.MustCompile(`\x1b\[[0-9;?]*[ -/]*[@-~]`)

func plain(s string) string { return testANSI.ReplaceAllString(s, "") }

// testStyles builds the palette; output is compared after stripping colour.
func testStyles() styles { return newStyles() }

func write(t *testing.T, content string) string {
	t.Helper()
	p := filepath.Join(t.TempDir(), "job.log")
	if err := os.WriteFile(p, []byte(content), 0o644); err != nil {
		t.Fatal(err)
	}
	return p
}

func TestTook(t *testing.T) {
	for d, want := range map[time.Duration]string{
		0: "0s", 5 * time.Second: "5s", 59 * time.Second: "59s",
		60 * time.Second: "1m00s", 75 * time.Second: "1m15s", 125 * time.Minute: "125m00s",
	} {
		if got := took(d); got != want {
			t.Errorf("took(%v) = %q, want %q", d, got, want)
		}
	}
}

func TestFit(t *testing.T) {
	if got := fit("anything", 0); got != "" {
		t.Errorf("fit zero columns = %q, want empty", got)
	}
	if got := fit("short", 20); got != "short" {
		t.Errorf("fit short = %q", got)
	}
	got := fit("Building 219 grammars now", 10)
	if got != "Building …" || ansi.StringWidth(got) != 10 {
		t.Errorf("fit long = %q", got)
	}
	if got := fit("anything", 7); ansi.StringWidth(got) > 7 || !strings.HasSuffix(got, "…") {
		t.Errorf("fit narrow = %q", got)
	}
	if got := fit("漢字漢字漢字", 8); ansi.StringWidth(got) > 8 {
		t.Errorf("fit counts display columns, got %q (width %d)", got, ansi.StringWidth(got))
	}
}

func TestPad(t *testing.T) {
	if got := pad("hx", 5); got != "hx   " {
		t.Errorf("pad = %q", got)
	}
	if got := pad("toolongname", 4); got != "toolongname" {
		t.Errorf("pad never cuts, got %q", got)
	}
	if got := pad("漢", 5); ansi.StringWidth(got) != 5 {
		t.Errorf("pad counts display columns, got %q (width %d)", got, ansi.StringWidth(got))
	}
}

func TestHome(t *testing.T) {
	t.Setenv("HOME", "/home/tester")
	if got := home("/home/tester/.local/state/dotfiles/logs"); got != "~/.local/state/dotfiles/logs" {
		t.Errorf("home = %q", got)
	}
	if got := home("/tmp/logs"); got != "/tmp/logs" {
		t.Errorf("home outside $HOME = %q", got)
	}
}

func TestLastLines(t *testing.T) {
	p := write(t, "first\nReading package lists... 0%\rReading package lists... Done\n\x1b[31mred\x1b[0m line\n\n   \n")
	got := lastLines(p, 10)
	want := []string{"first", "Reading package lists... 0%", "Reading package lists... Done", "red line"}
	if strings.Join(got, "|") != strings.Join(want, "|") {
		t.Errorf("lastLines = %q, want %q", got, want)
	}
	if got := lastLines(p, 2); strings.Join(got, "|") != "Reading package lists... Done|red line" {
		t.Errorf("lastLines n=2 = %q", got)
	}
	if got := lastLine(p); got != "red line" {
		t.Errorf("lastLine = %q", got)
	}
	if got := lastLines(filepath.Join(t.TempDir(), "missing"), 3); got != nil {
		t.Errorf("missing log = %q", got)
	}
	if got := lastLine(write(t, "")); got != "" {
		t.Errorf("empty log = %q", got)
	}
}

func TestLastLinesLargeLog(t *testing.T) {
	var b strings.Builder
	for i := 0; i < 5000; i++ {
		b.WriteString("        grammar now on abcdef0123456789\n")
	}
	b.WriteString("Building 219 grammars\n")
	if got := lastLine(write(t, b.String())); got != "Building 219 grammars" {
		t.Errorf("lastLine of a large log = %q", got)
	}
}

func TestFirstWarning(t *testing.T) {
	if got := firstWarning(write(t, "x\nwarn: one\nwarn: two\n")); got != "warn: one" {
		t.Errorf("firstWarning = %q", got)
	}
	if got := firstWarning(write(t, "x\n  warn: indented is not a warning\n")); got != "" {
		t.Errorf("firstWarning without warn: = %q", got)
	}
	if got := firstWarning(filepath.Join(t.TempDir(), "missing")); got != "" {
		t.Errorf("firstWarning of a missing log = %q", got)
	}
}

func newTestRun(t *testing.T, command string, names ...string) *runModel {
	t.Helper()
	logs := t.TempDir()
	m := &runModel{s: testStyles(), op: "install", logs: logs, command: command, max: 5, width: 80, begin: time.Now()}
	m.spin = spinner.New(spinner.WithSpinner(spinner.Dot), spinner.WithStyle(m.s.accent))
	m.bar = progress.New(progress.WithColors(purple, pink), progress.WithWidth(30),
		progress.WithoutPercentage(), progress.WithSpringOptions(10, 0.35))
	for _, n := range names {
		m.jobs = append(m.jobs, &job{name: n, log: filepath.Join(logs, "install-"+n+".log")})
	}
	return m
}

func TestFinalLines(t *testing.T) {
	m := newTestRun(t, "true")
	start := time.Now()
	ok := &job{name: "tldr", st: succeeded, start: start, end: start.Add(14 * time.Second)}
	warn := &job{name: "helix", st: warned, start: start, end: start.Add(108 * time.Second), warn: "warn: some grammars could not be fetched"}
	var lines strings.Builder
	for i := 1; i <= 15; i++ {
		lines.WriteString("line " + strings.Repeat("x", i%3) + string(rune('a'+i)) + "\n")
	}
	exitErr := exec.Command("false").Run()
	bad := &job{name: "bad", st: failed, start: start, end: start.Add(time.Second), err: exitErr, log: write(t, lines.String())}
	startErr := &job{name: "gone", st: failed, start: start, end: start, err: os.ErrNotExist, log: write(t, "")}
	m.jobs = []*job{ok, warn, bad, startErr}
	// Name column is the longest name (helix, 5), operation column is install
	// (7): neither is a fixed 8.
	if got := plain(m.final(ok)); got != "✓ tldr  install    14s" {
		t.Errorf("✓ line = %q", got)
	}
	if got := plain(m.final(warn)); got != "! helix install  1m48s\n    ! some grammars could not be fetched" {
		t.Errorf("! block = %q", got)
	}
	got := plain(m.final(bad))
	rows := strings.Split(got, "\n")
	if rows[0] != "✗ bad   install     1s  failed" {
		t.Errorf("✗ first line = %q", rows[0])
	}
	if len(rows) != 12 || !strings.HasPrefix(rows[1], "    ✗ ") || !strings.HasPrefix(rows[11], "    log ") {
		t.Errorf("✗ block should be 1 + 10 log lines + log path, got %d rows:\n%s", len(rows), got)
	}
	if got := plain(m.final(startErr)); !strings.Contains(got, "failed: file does not exist") {
		t.Errorf("✗ with a start error should say why, got %q", got)
	}
}

// drive runs every job through launch and Update, as the program would.
func drive(t *testing.T, m *runModel) {
	t.Helper()
	for i := range m.jobs {
		msg := m.launch(i)()
		m.Update(msg)
	}
}

func TestJobsAndSummary(t *testing.T) {
	script := `f() { echo "job $1"; case $1 in warny) echo "warn: careful";; bad) echo boom; exit 3;; esac; }; f`
	m := newTestRun(t, script, "good", "warny", "bad")
	drive(t, m)
	want := map[string]status{"good": succeeded, "warny": warned, "bad": failed}
	for _, j := range m.jobs {
		if j.st != want[j.name] {
			t.Errorf("%s status = %v, want %v", j.name, j.st, want[j.name])
		}
		data, _ := os.ReadFile(j.log)
		if !strings.Contains(string(data), "job "+j.name) {
			t.Errorf("%s log = %q", j.name, data)
		}
	}
	if m.jobs[1].warn != "warn: careful" {
		t.Errorf("warn = %q", m.jobs[1].warn)
	}
	if got := m.summary(); got != 1 {
		t.Errorf("summary with a failure = %d, want 1", got)
	}
	// The view stays while the bar settles at 100%, then clears on quit.
	if v := m.View().Content; !strings.Contains(v, "3/3") {
		t.Errorf("View while settling = %q, want the 3/3 count", v)
	}
	if _, cmd := m.Update(quitMsg{}); cmd == nil {
		t.Error("quitMsg returned no command, want tea.Quit")
	}
	if v := m.View().Content; v != "" {
		t.Errorf("View after quitting = %q, want empty", v)
	}

	ok := newTestRun(t, `f() { echo "fine $1"; }; f`, "a", "b")
	drive(t, ok)
	if got := ok.summary(); got != 0 {
		t.Errorf("summary all ok = %d, want 0", got)
	}

	stopped := newTestRun(t, "true", "a")
	stopped.interrupted = true
	if got := stopped.summary(); got != 130 {
		t.Errorf("summary interrupted = %d, want 130", got)
	}
}

func TestJobStdinIsClosed(t *testing.T) {
	m := newTestRun(t, `f() { if read -r -t 2 x; then echo "read $x"; else echo "no stdin"; fi; }; f`, "in")
	drive(t, m)
	data, _ := os.ReadFile(m.jobs[0].log)
	if strings.TrimSpace(string(data)) != "no stdin" {
		t.Errorf("job stdin should be closed, log = %q", data)
	}
}

func TestViewWhileRunning(t *testing.T) {
	m := newTestRun(t, "true", "a", "b", "c")
	m.max = 1
	m.jobs[0].st, m.jobs[0].start, m.jobs[0].last = running, time.Now(), "Building 219 grammars"
	v := plain(m.View().Content)
	for _, want := range []string{"a ", "install", "Building 219 grammars", "0/3 · 2 waiting", "ctrl+c stop · logs "} {
		if !strings.Contains(v, want) {
			t.Errorf("View lacks %q:\n%s", want, v)
		}
	}
	if strings.Contains(v, "b  ") {
		t.Errorf("View shows a waiting job:\n%s", v)
	}
}

func TestViewNarrowDropsCountAndFits(t *testing.T) {
	m := newTestRun(t, "true", "a", "longer")
	m.width = 20
	m.jobs[0].st, m.jobs[0].start, m.jobs[0].last = running, time.Now(), "漢字漢字漢字漢字漢字"
	v := plain(m.View().Content)
	if strings.Contains(v, "0/2") {
		t.Errorf("narrow View should drop the count when the bar has no room:\n%s", v)
	}
	for i, line := range strings.Split(v, "\n") {
		if ansi.StringWidth(line) > 20 {
			t.Errorf("narrow View line %d is %d columns > 20: %q", i+1, ansi.StringWidth(line), line)
		}
	}
}

func TestViewBarGrowsWithWidth(t *testing.T) {
	wide := newTestRun(t, "true", "a")
	wide.width = 80
	narrow := newTestRun(t, "true", "a")
	narrow.width = 40
	wide.View()
	narrow.View()
	if wide.bar.Width() <= narrow.bar.Width() {
		t.Errorf("bar widths: wide %d, narrow %d; expected wide > narrow", wide.bar.Width(), narrow.bar.Width())
	}
	if wide.bar.Width() > 80-4 {
		t.Errorf("wide bar width %d overflows 80 columns", wide.bar.Width())
	}
}

func TestFinalUsesComputedColumns(t *testing.T) {
	m := newTestRun(t, "true", "a", "verylongname")
	m.op = "uninstall"
	start := time.Now()
	j := m.jobs[0]
	j.st, j.start, j.end = succeeded, start, start.Add(time.Second)
	want := "✓ " + pad("a", 12) + " " + pad("uninstall", 9) + " " + "    1s"
	if got := plain(m.final(j)); got != want {
		t.Errorf("computed columns = %q, want %q", got, want)
	}
}

func TestSummaryWrapsFailedNames(t *testing.T) {
	names := []string{"alpha", "beta", "gamma", "delta", "epsilon", "zeta", "eta", "theta"}
	m := newTestRun(t, "true", names...)
	m.width = 40
	for _, j := range m.jobs {
		j.st = failed
	}
	text, code := m.summaryText()
	if code != 1 {
		t.Errorf("summary exit = %d, want 1", code)
	}
	v := plain(text)
	for _, name := range names {
		if !strings.Contains(v, name) {
			t.Errorf("summary lacks failed name %q:\n%s", name, v)
		}
	}
	if strings.Count(v, "\n") < 2 {
		t.Errorf("summary should wrap many failed names:\n%s", v)
	}
	for i, line := range strings.Split(v, "\n") {
		if ansi.StringWidth(line) > 40 {
			t.Errorf("summary line %d is %d columns > 40: %q", i+1, ansi.StringWidth(line), line)
		}
	}
}
