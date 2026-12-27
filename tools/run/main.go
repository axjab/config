// Command run is the terminal interface of the root justfile: a width-aware
// help listing, a picker to choose directories, and a live status view that
// runs them in parallel. It uses the Charm palette (Bubble Tea, Bubbles,
// Lip Gloss v2). The root justfile only calls it on a terminal, after
// `just build`; without it, the root keeps its plain shell output.
//
//	run help -usage TEXT [-w N] < listing
//	run pick -op OP NAME[=PACKAGES]...
//	run -op OP -logs DIR [-j N] -cmd 'CMD' NAME...
//
// help reads `just --list --unsorted` from stdin and prints it below the
// usage line, laid out for the terminal width (or -w). pick shows a
// checklist (packages each directory would add beside it) on stderr and
// prints the chosen names on stdout, one per line; it exits 1 when
// cancelled. Without a subcommand, each job runs
// `bash -c 'CMD "$1"' run NAME` with stdin closed and its output in
// DIR/<op>-<NAME>.log; the exit status is 0 when every job succeeded, 1
// when any failed and 130 when interrupted with Ctrl+C.
package main

import "os"

func main() {
	if len(os.Args) > 1 {
		switch os.Args[1] {
		case "help":
			os.Exit(helpMain(os.Args[2:]))
		case "pick":
			os.Exit(pickMain(os.Args[2:]))
		case "report":
			os.Exit(reportMain(os.Args[2:]))
		}
	}
	os.Exit(runMain(os.Args[1:]))
}
