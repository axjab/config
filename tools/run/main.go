// Command run is the terminal interface of the root justfile's pull and
// install: a picker to choose directories, and a live status view that
// runs them in parallel. Both use the Charm palette (Bubble Tea, Bubbles,
// Lip Gloss). The root justfile only calls it on a terminal, after
// `just build`; without it, the root keeps its plain shell output.
//
//	run pick -op OP NAME[=PACKAGES]...
//	run -op OP -logs DIR [-j N] -cmd 'CMD' NAME...
//
// pick shows a checklist (packages each directory would add beside it)
// on stderr and prints the chosen names on stdout, one per line; it exits
// 1 when cancelled. Without a subcommand, each job runs
// `bash -c 'CMD "$1"' run NAME` with stdin closed and its output in
// DIR/<op>-<NAME>.log; the exit status is 0 when every job succeeded, 1
// when any failed and 130 when interrupted with Ctrl+C.
package main

import "os"

func main() {
	if len(os.Args) > 1 && os.Args[1] == "pick" {
		os.Exit(pickMain(os.Args[2:]))
	}
	os.Exit(runMain(os.Args[1:]))
}
