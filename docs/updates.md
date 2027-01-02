# Updates for the user

Running communication log: current work, completed commits, next steps, and
open questions. Newest first.

## 2027-01-02 — omp roles balanced across Claude, DeepSeek and Vercel

- `6b41caa` moved omp from Vercel-only roles to three providers: Claude for
  engineering, direct DeepSeek for subagents and images, Vercel for small fast
  calls and review. omp now switches to a fallback model when a Claude limit
  has 10% left.
- The default model is now Claude Sonnet 5.6, with Opus 5.6 for plan mode only,
  so the Claude Pro allowance lasts longer.

## 2026-12-31 — repository cleanup

- Removed the unused legacy `.dsl/` machinery now that every active directory
  has a `justfile`; updated README, architecture, and the repository map.
- Removed stale backups and duplicates: `omp/bak-*`, `glow/old.yml`,
  `shell/bak-*`, `niri/justfile.disabled`, `niri/default.zip`,
  `starship/TODO.md`, and the old `.pkg` metapackage metadata.
- Dropped the stale `jrnl` host exclusion and fixed the
  `component-requests.md` neighbor example and an old updates link.

## 2026-12-29 — shell env repairs inherited stale PATH

- `~/.bash.d/00-env.sh` now ensures `~/bin` and `~/.local/bin` are on `PATH`
  on every source, including when `DOTFILES_ENV_LOADED=1` is inherited. The
  guard still prevents re-sourcing `~/.env`, `~/.cargo/env` and
  `~/.local/bin/env` in nested shells.
- Fixes nested shells and tmux panes inheriting a stale PATH from a session
  started before the directories or `~/.env` existed.
- Added a shell component test and manual check.

## 2026-12-28 — root cleanup and Hostfile notes applied

- Moved the repository map from root `CONTEXT.md` to [repository.md](repository.md); updated AGENTS, the docs catalog, and the links checker.
- Moved `install.sh` to `tools/install.sh` (README install URL updated) and archived the earlier `kindle.sh` draft at [kindle.sh](kindle.sh).
- Applied the Hostfile notes: recorded CLI details in [planned.md](planned.md), template rendering and automatic sync commits as open decisions, and archived the legacy Hostfile at [`.old/Hostfile`](.old/Hostfile).

## 2026-12-28 — just upgrade implements OS package upgrades

- `just upgrade` now runs `tools/upgrade.sh`: it asks before changing packages, refreshes sudo, and holds the shared package lock while running `apt-get update` + `apt-get upgrade` on Debian or `pacman -Syu` on Arch. `DOTFILES_YES=1` enables `-y`/`--noconfirm` for non-interactive runs.
- `pull`, `install`, `sync`, and the daemon do not invoke `upgrade`; OS package upgrades remain an explicit action.
- Removed the `upgrade` placeholder from `tools/planned.sh`, `docs/planned.md`, and the daemon placeholder test; added offline tests in `tests/test_upgrade.sh` and updated architecture/roadmap/manual testing.

## 2026-12-28 — connect shows a spinner while checks run in parallel

- `just connect` keeps its four checks running in parallel and now shows a terminal spinner with a completion count while they run. Piped or redirected output stays plain and the result lines and order are unchanged.
- Added offline tests asserting the checks start concurrently and the PTY view shows the spinner.

## 2026-12-28 — helix install recognizes incomplete grammar sources

- `helix install` no longer treats any nonempty `runtime/grammars/sources/` as fetched: it requires a checked-out `src/parser.c` (including subpath grammars) before skipping `hx --grammar fetch`.
- `_fetch` uses the same check, so empty git skeleton directories left by a failed fetch no longer pass as success and fall through to a build that cannot find sources.
- Updated the helix test fake to create git skeletons on failed fetches and added a regression case for sources containing only `.git`.

## 2026-12-28 — forge host exclusions added

- Added the `forge` exclusion list for components not used on that host.

## 2026-12-28 — jrnl component removed

- Removed `jrnl/jrnl.yaml` and `jrnl/justfile`, along with its test cases, manual-testing section, and roadmap listing.

## 2026-12-28 — claude status line uses the portable HUD renderer

- Replaced `claude/statusline.sh` with the portable HUD renderer reading `hud-state` v1 or Claude Code status line JSON.
- Kept the script self-contained with no `set -e`, configurable HUD options, and graceful per-segment failures.

## 2026-12-28 — glow config renamed to config.yml

- Renamed `glow/.yml` to `glow/config.yml`, refreshed the glow options, and updated `glow/justfile` to link the new source path.
- Updated the glow test and manual-testing paths.

## 2026-12-28 — omp installs PyYAML when missing

- `omp` now installs `python3-yaml` on Debian or `python-yaml` on Arch when `python3 -c 'import yaml'` fails. `install` does this before linking, `packages` lists the missing package for the root prompt, and `pull` downloads it without installing.
- `omp uninstall` removes only the config links and leaves PyYAML installed. Updated the component tests for Debian, Arch, `packages`, `pull`, and refusal before any package call.

## 2026-12-28 — omp health reports skipped YAML validation as a note

- `omp` health now prints `note: python3 yaml unavailable; skipped YAML validation` instead of a warning. A missing optional validator no longer marks `doctor` as warned; `edit` already used a note for the same condition.
- Added a regression check for the note in the `omp` doctor tests.

## 2026-12-28 — install link confirmations run before the status view

- Root `install` now runs each component's private `preflight` recipe before starting the Bubble Tea status view or job logs. Link conflict prompts appear cleanly on the terminal; approving exports `DOTFILES_LINKS_CONFIRMED=1` so jobs do not prompt again, and declining stops before any install runs.
- `tools/install-links.sh --check` honors `DOTFILES_LINKS_CONFIRMED=1`.
- Added root tests for preflight order, refusal, and aggregate preflight-before-install.

## 2026-12-27 — host targeting proposal recorded

- Added [proposals/host-targeting.md](proposals/host-targeting.md), a design
  proposal to replace the current hostname denylist with tags, conditions and
  combined rules.
- Added the proposal as a `needs decision` item in [roadmap.md](roadmap.md);
  no behavior changed.

## 2026-12-27 — bare `just doctor` checks everything

- `just doctor` now checks every component with a `health` recipe; `just doctor <component>` still checks one component.
- `just doctor .` is refused with a one-line error instead of being accepted.
- Added `just health` as an alias for `just doctor`.
- Aggregate failure output names `just doctor failed in:` without the removed dot.
- Updated root and helix tests, architecture, README and manual checks.

## 2026-12-27 — every link component relinks identical copies

- Switched every link-based component's `install` from inlined refusal to
  `tools/install-links.sh`, not only `shell` and `aliases`.
- Existing targets with content identical to the repository (for example
  copied `~/.config/yazi/*.toml` files) are relinked without prompting;
  differing targets still need confirmation or `DOTFILES_YES=1` and are
  backed up first.
- `install-links.sh --check` runs the conflict check before package installs
  or grammar builds; link application still happens last where a component
  already waited for those steps, and missing parent directories are created.
- The report view renders `relinked:` lines as changed.
- Added yazi tests for identical copied config files, post-relink health,
  and backup of a differing target.

## 2026-12-27 — ssh install normalizes config permissions

- `ssh install` now tightens the repository `ssh/config` to mode 600 when any
  group/other bit is set (e.g. 664 → 600, 644 → 600), and `ssh health` fails
  for any mode other than 600. Previously only group/other write bits were
  checked, so a 644 checkout passed health even though strict SSH permissions
  require 600.
- Added tests covering failure at 664 and 644, the mode change on install, and
  a clean health check afterward.

## 2026-12-27 — exclude components on specific hosts

- Added root `exclusions` and `tools/host-exclude.sh`.
- Format is `<host> <component> [component...]`, using `hostname -s`
  (override with `DOTFILES_HOST`).
- Aggregate `pull`, `install`, `uninstall`, `doctor` and `sync` skip excluded
  components for the current host; the picker and directory lists omit them too.
- Naming an excluded component explicitly is refused with a clear message;
  `DOTFILES_INCLUDE_EXCLUDED=1` overrides.
- Added `forge omp` as the initial host-specific exclusion and tests in
  `tests/test_root.sh`.

## 2026-12-27 — replace identical links and confirm differing targets

- Added `tools/install-links.sh` and switched `shell` and `aliases` install
  to it.
- Existing links or files with content identical to the repository are
  relinked and reported as `relinked: <target> -> <source>`; the install does
  not fail or prompt.
- Differing existing targets require confirmation on the terminal, or
  `DOTFILES_YES=1`; on approval the old target is moved to
  `<target>.<timestamp>.bak` before linking.
- Conflict confirmation runs outside the report UI so the prompt can read
  from the terminal.

## 2026-12-27 — shell: startup time on every interactive start

- `~/.bashrc` now prints `shell startup: N ms  total` to stderr at the end of
  every interactive shell start. `~/.profile` records the login-shell start so
  the report includes the profile's environment work too.
- `BASH_STARTUP_TIMING=0` disables the report; `BASH_STARTUP_TIMING=1` (used by
  `just --justfile shell/justfile time`) also lists each `~/.bash.d` fragment.
  Slow-fragment and total budget warnings are unchanged.
- Added tests for the default total-only report, the disable switch, and the
  login profile path; updated the shell QA checklist.

## 2026-12-27 — install change-only output and health handoff

- Root `install` now runs each component's `install`, then invokes its
  `health`; a failed health check fails that directory. Component `install`
  scripts contain no health logic of their own.
- Install recipes print only changes they make. No-op `ok:` messages
  (already linked, up to date, already installed) were removed.
- `aliases` install refuses unless the shell loader (`~/.bashrc` and
  `~/.bash.d/20-aliases.sh`) exists; `aliases health` fails if the loader is
  missing. Added tests for loader refusal/health and post-install health.
- Component `health` remains quiet by default while always printing one
  positive final line (`no problems found`) on success.

## 2026-12-27 — component health rename

- Renamed every component recipe from `doctor` to `health`; the root keeps
  `just doctor` and forwards to `health`. `tools/ui.sh` and `run report` now
  label component checks as `health`.
- Component `health` is quiet by default: it prints failures, warnings and the
  final summary; `DOTFILES_HEALTH_VERBOSE=1` includes the `ok:` rows.
- Renamed the daemon/hosts script subcommands and template recipe to `health`.

## 2026-12-27 — compact report output

- Removed the badge header, rule and rounded summary box from single-component
  reports. The report now prints only warnings/failures plus one concise result
  line that explains why: e.g. `✓ loader readable · .aliases linked · syntax ok`
  or `✓ shell · .bash.d/.profile/.bashrc linked · .aliases/.env present · syntax ok`.
- Health reports run with `DOTFILES_HEALTH_VERBOSE=1` internally to collect the
  passing checks for that summary, hiding the `ok` rows unless the user sets
  `DOTFILES_HEALTH_VERBOSE=1` themselves. Install/uninstall summaries name the
  installed/removed links or say `already up to date` / `nothing to remove`.
- Failure reports keep only failing/warning rows and count them, e.g.
  `✗ 3 failed · 1 warning · 3 ok`; root aggregate status keeps its closing box.

## 2026-12-27 — terminal report view

- Added `tools/run report` (Bubble Tea v2): a single-component view with a
  spinner while the command runs, then a badge header, faint rule, symbol rows
  and a rounded summary box. Result lines use `✓` mint, `!` amber, `✗` red,
  `◆` pink and `–`/`·` gray.
- Reports shorten `$HOME` to `~`, show links as `A → B` or `A ↛ B`, print
  binary locations as `X @ /path`, turn `removed X` into `− X`, and drop
  just's own `error: recipe … failed` lines and `N problem(s) found` summaries.
- Added `tools/ui.sh` and wrapped every component's `health` (root `doctor`),
  `install` and `uninstall` recipes (including the template) so interactive
  runs use the report view. Non-terminal runs, and the root's job captures
  (`DOTFILES_UI_PLAIN=1`), keep plain `ok:`/`warn:` output for logs and pipes.
- Root `doctor .` and `uninstall .` now use the same Bubble Tea status view and
  per-directory logs as `install .` on a terminal, grouping warnings and
  failures under each directory instead of interleaving raw output. Single
  named `doctor`/`uninstall` runs show the component report; `install` keeps
  the status view and expands details for a single directory.
- Filtered Bubble Tea terminal capability queries out of `run report` output:
  because the report keeps input disabled so child prompts still work, replies
  to the synchronized-output, Unicode-core and Kitty-keyboard queries used to
  echo at the shell prompt as `2026;2$y…` / `^[[?1u` garbage. A PTY test now
  drives a responding terminal and verifies no query or garbage is emitted.
- `tools/run` Go tests, `tests/test_components.sh`, `tests/test_root.sh` and
  `tests/test_add.sh` pass; PTY checks verified the direct, single-root and
  aggregate views plus the plain pipe fallback.

## 2026-12-27 — omp config component

- Added [../omp/](../omp/) with the host's `~/.omp/agent/config.yml` (model
  role map, fallback chains, UI settings) and `~/.omp/agent/models.yml` (Vaaya
  custom provider). API keys stay out of the repo; `~/.omp/agent/.env` remains
  untracked.
- [../omp/justfile](../omp/justfile) links both files into `~/.omp/agent` (or
  `$PI_CODING_AGENT_DIR`), refuses foreign files, checks YAML syntax in `edit`
  and `doctor`, and fails `doctor` when a non-default `OMP_PROFILE` or
  `PI_PROFILE` is set. `tools/edit-files.sh` gained YAML validation for
  multi-file components.
- Drafted `omp` tests in `tests/test_components.sh` and manual checks in
  [manual-testing.md](manual-testing.md). YAML accept/reject cases skip when
  `python3` has no `yaml` module, as on this host.
- Linked the live `~/.omp/agent/config.yml` and `models.yml` to this component;
  `just doctor omp` reports no problems.

## 2026-12-27 — shell: flat bash.d startup

- Replaced the `shell/rc` DSL loader and numbered modules with a thin
  `~/.bashrc` that sources ordered fragments from `~/.bash.d/`. Removed
  `shell/dsl/` and the dead ble installer (`shell/99-ble.sh`); aliases no
  longer depend on DSL helpers.
- Moved shared environment setup into `~/.bash.d/00-env.sh`, loaded by
  `~/.profile` and interactive Bash. `just install shell` now links
  `~/.bash.d`, `~/.profile` and `~/.bashrc`.
- Startup timing is opt-in with `BASH_STARTUP_TIMING=1` or
  `just --justfile shell/justfile time`; per-file and total budgets are
  configurable and warn when exceeded. External initializers use a 200 ms
  timeout.
- Added a shell QA checklist to `docs/manual-testing.md` covering aliases,
  environment variables and editing via CLI.

## 2026-12-27 — output style pass

- The directory picker is width-aware: it tracks terminal resizes, computes
  the name column from the actual directory names, truncates package lists by
  display width, and stacks `needs ...` under the name below 50 columns.
- The live status view computes job and operation columns from the jobs (so
  `uninstall` is not squeezed into 8 columns), derives the progress bar width
  from the terminal (dropping the count when there is no room), and wraps a
  long failed-directory list in the summary box. `fit`/`pad` now use display
  width, so wide characters do not overflow.
- Result lines use one vocabulary: `ok:`, `warn:`, `fail:`, `skip:`, `note:`,
  `changed:`. Root tools and the shell fallback share `tools/palette.sh`
  (ANSI-256 equivalents of the Charm palette) and honor `NO_COLOR`,
  `CLICOLOR=0` and pipes. Component justfiles follow the vocabulary
  independently and do not import the root helper.
- Help no longer repeats `Available recipes:` below its badge header, group
  headings lose their literal brackets and render as amber section headers,
  and descriptions are faint. The root recipes are grouped into `daily`,
  `components` and `planned, not built`.

## 2026-12-27 — width-aware help and Bubble Tea v2

- `just` (and `just help`) now fits the terminal width. Descriptions wrap in
  their aligned column when it has room, stack below the recipe on narrow
  terminals, and every line is cut to the width so the terminal never
  auto-wraps. The usage line wraps too. On a wide terminal the text is
  unchanged.
- On a terminal the help now wears the Charm palette: a `dotfiles help ·
  N recipes` badge header, a full-width faint rule, pink `Usage:` label and
  heading, bold recipe names, faint parameters and `#`, and amber group
  labels. Colour is dropped by `NO_COLOR` or when output is a pipe.
- The layout lives in a new `tools/run help` subcommand; the root `help`
  recipe pipes `just --list --unsorted` into it when the runner is built and
  fresh and stdout is a terminal. Otherwise it prints the plain listing as
  before (`just help | cat` is unchanged).
- `tools/run` now uses Bubble Tea, Bubbles and Lip Gloss v2
  (`charm.land/bubbletea/v2` v2.0.2, `charm.land/bubbles/v2` v2.0.0,
  `charm.land/lipgloss/v2` v2.0.0); the picker and the live status view were
  migrated to the v2 API. `just build` now requires Go 1.24.2+ (the minimum
  of those modules) and explains that when it is missing.

## 2026-12-27 — shell: login and interactive startup split

- Added `shell/profile` (linked to `~/.profile`) for login-only environment
  setup. It sources the shared `shell/env.sh`, adds user bin directories when
  needed, and loads `~/.bashrc` only for interactive Bash login shells.
- `shell/env.sh` loads `~/.env` and optional cargo/QMK environments, guarded
  once per session. `shell/rc` is interactive-only, starts with the
  non-interactive guard, and no longer prints startup messages or timing.
- Moved `HISTCONTROL`, `HISTSIZE` and `HISTFILESIZE` from `env/env.tmpl` to
  `shell/02-shell.sh`, since they are interactive-shell settings.
- `just install shell` now also links `~/.profile`; an existing foreign
  `~/.profile` is refused, like `~/.bashrc` and `~/.bash`.

## 2026-12-27 — bash component renamed to shell

- Renamed `bash/` to `shell/` before the startup configuration rewrite. It
  still links `~/.bash` and `~/.bashrc` for now.
- Updated current docs and tests; older entries keep the old name.

## 2026-12-27 — pending work committed

- Committed the changes left in the working tree since 2026-12-22: `rm` accepting
  uncommitted components, and the saved ask forms. Both have entries below.
- Progress stays in this repository: [roadmap.md](roadmap.md) for item status,
  this file for the log, and the repository-root `TODO.md` for saved tasks and
  the open steps of a running omp session (finished steps disappear from it).
- Nothing was pushed. Every item left on the roadmap still needs a decision.

## 2026-12-22 — file picker for edit

- `just edit` on `bash`, `ghostty`, `helix`, `niri`, `xdg` and `yazi` now asks
  which file to open, or takes it as an argument: `just edit helix lang.toml`.
- Their files are now checked after editing: shell and TOML syntax, and the
  `niri` and `ghostty` validators when installed. `portals.conf` has no check.
- The `niri` and `ghostty` checks were tested with fakes only.

## 2026-12-22 — daemon draft and placeholders

- Added a draft `daemon` component: an hourly systemd user timer that runs
  `just sync`. `just install daemon` does not start it; `just daemon start`
  does. Not yet run on a real session, only checked with `systemd-analyze`.
- Added placeholders for `kindle`, `server`, `purge`, `upgrade` and `cli`. They
  change nothing and exit 1. Intent and open questions are in
  [planned.md](planned.md).
- Recorded the direction for the CLI: a portable extension, not a shortcut.

## 2026-12-22 — edit offers a commit

- `just edit <dir>` now shows the diff after a valid edit and asks before
  committing only that component's changed files. It never publishes.
- It does not commit when the component already had uncommitted changes.
- Dropped the planned hook, queue and background push worker.
- `bash`, `ghostty`, `helix`, `niri`, `xdg` and `yazi` reach this step too; see
  the file picker entry above.

## 2026-12-22 — saved ask forms

- Saved the three interactive forms from the omp session as standalone HTML
  documents in [../tools/forms/](../tools/forms/README.md): `new-component.html`,
  `all-features.html` and `deck-demo.html`. Each wraps one verbatim `<form>`.
- To show one, ask the assistant to render the file in an interactive omp
  session; the assistant passes it to the `ask` tool. No shell command opens a
  form directly.

## 2026-12-22 — pull, push and sync

- From the root, `just pull` now updates this repository first, then pulls the
  chosen components. It only fast-forwards; otherwise it leaves the checkout
  alone, still pulls the components, and exits 1.
- Added `just push`, which publishes existing commits and never forces, and
  `just sync`, which runs `pull .` and then `push`. Neither commits anything.
- This replaces the planned `update` and an earlier decision that `pull` never
  touches the checkout.
- `sync` also runs each component's own `sync` recipe, between pull and push.
  `gopass` has the first one: it runs `gopass sync`, or skips when there is no
  store. `just sync gopass` runs only that.

## 2026-12-22 — rm accepts uncommitted components

- `just rm <name>` no longer refuses untracked or modified files. It lists them,
  notes that the archive will include them, and asks as usual.
- It still refuses ignored files: the archive is meant to be committed and would
  hide them.
- The suggested `git add` leaves out a directory that git never tracked.

## 2026-12-22 — repository install script

- Added [../tools/install.sh](../tools/install.sh): clones `https://github.com/axjab/config.git`
  into the current directory (override with `TARGET_DIR`), then installs the
  official native `just` 1.60.0 binary into `~/.local/bin` (override with
  `JUST_BIN_DIR`), verifying the release SHA-256. It asks for confirmation
  first when stdin is a terminal; piped/non-interactive runs proceed directly.
- It skips an existing git clone and an existing native `just` 1.60.0, and
  refuses to overwrite a non-empty non-git directory or a non-native `just`.
- It does not run `just install`; it prints those next steps.

## 2026-12-22 — rm

- Added `just rm <name>` ([../tools/rm.sh](../tools/rm.sh)): asks, uninstalls,
  archives the component in `zzz/`, checks the archive, then deletes the
  directory. It commits nothing.
- It refuses uncommitted and ignored files, so nothing private ends up in an
  archive by accident.

## 2026-12-22 — add

- Added `just add <name> <config-file>`, alias `new`
  ([../tools/add.sh](../tools/add.sh)): creates a config-only component from
  the template, with no wizard and no commit.
- The template's `install` now refuses when the config file is missing instead
  of creating a dangling link.

## 2026-12-22 — bootstrap dropped, history kept

- Removed the empty `bootstrap/` placeholder.
- Decided not to rewrite the Git history: the private details left in it are
  considered outdated.

## 2026-12-22 — private details removed

- Removed `docs/last-session.md` and `zzz/yubikeys.yml` from the repository;
  the owner has copies outside it. Both remain in the Git history.

## 2026-12-22 — connect

- Added `just connect` ([../tools/connect.sh](../tools/connect.sh)), a
  read-only check of the internet, `alj.cx`, `firelink` and `majula`.
- On this host only the internet check passes: `alj.cx` does not answer and the two
  hosts do not resolve. The success path is covered by offline tests only.

## 2026-12-22 — install order

- An aggregate `install` now finishes directories that have a `first` recipe
  before it starts the rest. `apt` has one, so a new host gets its
  repositories before other directories look for packages.
- If a `first` directory fails, the others still run and the whole run exits 1
  (changed because `apt.alj.cx` is down).
- `pull .` on a new host can still fail for packages from those repositories;
  use `install .`, which pulls each directory itself.

## 2026-12-22 — hostdr and hosts components

- Added [../hostdr/justfile](../hostdr/justfile): `pull` clones host-doctor
  into `/opt/host-doctor`, `install` links `hostdr` into `~/.local/bin`.
- Added [../hosts/justfile](../hosts/justfile): the six `Host service` entries
  moved from the Hostfile to [../hosts/services](../hosts/services).
- `hosts` manages only lines tagged `# env:service`, refuses conflicting lines
  and saves the previous file. A name that does not resolve is a warning.
- All component tests pass. Neither component is installed on this host:
  `firelink` and `majula` do not resolve here.
- `bootstrap` is left as a placeholder. `u2f_mappings` is dropped.

## 2026-12-22 — apt component

- Added [../apt/justfile](../apt/justfile): `pull` downloads the installer
  from `https://apt.alj.cx/install`, `install` runs it. The repository list
  stays in `pkgcli`; nothing is duplicated here.
- `install` skips a configured host, because the installer refuses files that
  differ from its own (here `gopass.sources`, now owned by a package).
- `uninstall` is not implemented and changes nothing.
- On a new host, `just install .` finishes `apt` before starting the others
  (see "install order" above).
- The real download was not tested: `apt.alj.cx` timed out from this host.
- Fixed the malformed `edit a` assertion in `tests/test_root.sh`, which could
  never pass.

## 2026-12-22 — legacy directory cleanup

- Removed the unused `charm`, `prompt` and `scripts` directories. `timewarrior`
  was already gone; its Hostfile link is now removed too.
- Moved `scripts/kindle.sh` to [kindle.sh](kindle.sh), unchanged;
  `scripts/update-submodules` is dropped.
- `server` stays as it is until we discuss its design.
- `apt`, `bootstrap`, `hostdr`, `hosts` and `u2f_mappings` stay as
  placeholders; populating them is the next roadmap item.
- Archived `ly` as `zzz/ly.tar` and removed the directory.

## 2026-12-22 — edit recipes: tests and validation fix

- Fixed 12 `edit` recipes (`herdr` and 11 of the new ones) that printed
  `ok: ... valid syntax` even when the validator was missing and the check
  had been skipped. They now print only the skip note.
- Added automated tests for the 21 new `edit` recipes, run on copies.
- Fixed the fake `pacman` in `tests/test_components.sh`, which made the Arch
  install tests for `yazi`, `starship` and `gopass` fail.
- `tests/test_components.sh` and `tests/test_helix.sh` pass. The YAML
  accept/reject cases (`dtop`, `gh`, `glow`, `jrnl`) were skipped: this host's
  `python3` has no `yaml` module.
- Added an `edit` section to [manual-testing.md](manual-testing.md).

## 2026-12-22 — docs catalog

- Added [CONTEXT.md](CONTEXT.md) as the internal router for the docs factory,
  listing each reference, contract, plan, and archive.
- Linked the catalog from root [repository.md](repository.md) and included it
  in `_tools/links.py`.

## 2026-12-22 — edit recipes for every component

- Added `edit` to the 21 active components that lacked it.
- Single-file components open their source in `${VISUAL:-${EDITOR:-vi}}` and
  validate where a checker exists: shell (`bash -n` for `nb`), TOML via
  `python3` `tomllib` (`chroncal`, `starship`, `taskdog`, `tldr`), JSON for
  `dux`, `git config --list` for `git`, `ssh -G` for `ssh`, and YAML via
  `python3` `yaml` when available (`dtop`, `gh`, `glow`, `jrnl`). `bat`,
  `gnupg` and `gopass` open the file and note that no validator is configured.
- Multi-file components (`bash`, `ghostty`, `helix`, `niri`, `xdg`, `yazi`)
  list their managed source paths and installed links instead of guessing.
- Verified all 21 parse and run with `VISUAL=true`, failure paths reject
  invalid TOML, JSON, shell, git and ssh config, and the multi-file recipes
  list their sources.

## 2026-12-22 — directory classes

- Added explicit directory classes in [repository.md](repository.md):
  components are immediate child directories with a `justfile`; workspace
  support is `_templates/`, `_tools/`, `docs/`, `tests/`, `tools/`, `zzz/`;
  the rest are legacy/unconverted shelves.
- Kept configuration components at the top level: distinction is dynamic
  (`justfile` presence), not a manifest or `components/` wrapper.
- Expanded roadmap Next to include all legacy/unconverted shelves awaiting an
  owner decision.

## 2026-12-22 — ICM entry router

- Rewrote [../AGENTS.md](../AGENTS.md) as a small routing entry file with a
  request-to-destination table and no payload.
- Added [repository.md](repository.md) for the component shelf and deliberate
  ICM deviations, plus [workflow.md](workflow.md),
  [component-requests.md](component-requests.md), the
  [config-component template](../_templates/config-component/justfile), and
  [../_tools/links.py](../_tools/links.py).
- Added `CLAUDE.md` and `GEMINI.md` one-line pointers to `AGENTS.md`.
- Routed prompts identified so far: component population, roadmap work,
  workflow policy, root/justfile behavior, architecture decisions, status
  updates, manual test suites, docs/naming, and plain questions/investigations.
- Verified `python3 -I _tools/links.py` passes and the template justfile
  parses (`just --summary`).

## 2026-12-22 — herdr validation

- `herdr` `edit` and `doctor` now use `herdr config check` when the binary is
  available, falling back to `python3` `tomllib` validation.
- `doctor` fails when `HERDR_CONFIG_PATH` points at a different file than
  `~/.config/herdr/config.toml`, matching the `GH_CONFIG_DIR` check in `gh`.
- Added a drafted test for the override; verified against the installed
  `herdr` binary and invalid TOML.

## 2026-12-22 — status and help cleanup

- Corrected the root help usage line to describe optional directories, one-dir
  `edit`, and the bare `pull`/`install` picker.
- Clarified README status and moved the remaining legacy-directory decision to
  the roadmap's Next item: `timewarrior`, `ly`, `prompt`, `charm`, `server`.
- Verified the updated help text directly (`just` output and check).

## 2026-12-22 — herdr component

- Populated [herdr/config.toml](../herdr/config.toml) from the host's
  `~/.config/herdr/config.toml`.
- Added [herdr/justfile](../herdr/justfile): links `config.toml` into
  `~/.config/herdr`, refuses foreign targets, validates TOML syntax in `edit`
  and `doctor` when `python3` has `tomllib`, and warns when `herdr` is absent.
- Recorded the new component-request route in `AGENTS.md`: populate the
  component and write its justfile directly, using informative placeholders
  for unknown subcommands.
- Drafted herdr tests and manual checks in `docs/manual-testing.md`; verified
  install, doctor, edit validation, uninstall, and foreign-target refusal in a
  temporary HOME.

## 2026-12-22 — build preflight

- `just build` now checks for Go before building `tools/run`: missing Go or
  Go older than 1.24 exits with a clear message that `pull` and `install` still
  work with plain output.
- Added tests in `tests/test_root.sh` for missing and old Go; verified the two
  preflight cases in isolation. The full root suite timed out at 300s before
  reaching them (pre-existing hang in this environment), so it was not counted
  as a pass.

## 2026-12-22 — ble component

- Added config-only `ble` component: links `ble/rc` to `~/.blerc`, warns in
  `doctor` if ble.sh is not installed, and adds `edit` with bash syntax check.
- Removed the stale `gotmpl` loose end from the roadmap: `helix/lang.toml`
  already points at the working `ngalaiko/tree-sitter-go-template` fork and
  `tools/container/Dockerfile` repeats the override.
- Drafted ble tests in `tests/test_components.sh` and manual checks in
  `docs/manual-testing.md`. All ble cases pass; only the three pre-existing
  fake-`pacman` Arch failures remain in the component suite.

## 2026-12-22 — loose ends cleanup

- Aligned `HELIX_RUNTIME` in [env/env.tmpl](../env/env.tmpl) with the helix
  component: it now points at `${XDG_CONFIG_HOME:-$HOME/.config}/helix/runtime`
  instead of `/data/helix`.
- Removed leftover files `bash/rc.old`, `claude/statusline.sh.bak`, and
  `starship/old.toml`.
- Kept [zzz/](../zzz/) for now (`aichat.tar`, `timewarrior.tar`,
  `yubikeys.yml`); needs your decision on keep/archive/remove.
- Manual checks for the latest components are in
  [manual-testing.md](manual-testing.md).

### Working tree notes

- `Hostfile` and `bash.d` still have uncommitted changes in the working tree:
  the `timewarrior` `Link` line is removed and the `bash.d` symlink is deleted.
  I left them untouched; tell me if they should be committed as the end of the
  Hostfile Link migration.

### Recently completed

- `gh`, `glow`, `jrnl`, and `claude` config components (`46b21ec`).
- Root `edit` forwarding and `aliases`/`env` components (`b1026fc`).
- Root help lists recipes in source order (`9f3ce3c`).

### Open roadmap decisions

- Git lifecycle (commit after operations + background publisher).
- `connect`, `update`, `sync`, `purge`, `add`/`new`, `rm`, `daemon`, `kindle`,
  and the optional CLI shortcut.
- Remaining legacy config directories (`ly`, `prompt`, `charm`, `server`) are
  not yet mapped into the component model.
