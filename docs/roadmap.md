# Roadmap: what is built, what is next, and in what order

Status of the work toward the design in [architecture.md](architecture.md). Design and semantics live there; this file only tracks progress.

**Maintaining this file:** update it in the same commit that finishes, starts, adds or drops an item. Each item has one status: `done`, `next`, `planned` or `needs decision`. Move an item to Done when its commit lands, naming the commit. The order of Next and Planned is the intended order of work.

## Done

- `done` Root `justfile`: `help`, `shell` (throwaway Debian 13 container), `build`; `pull`, `install`, `uninstall` and `doctor` for one directory or `.` (`b399050`, `2218764`, `3d1998e`).
- `done` Parallel `pull` and `install` with `JOBS`, pull-before-install recorded in `~/.local/state/dotfiles/<dir>/pulled` (`1fed64e`).
- `done` One package question per run from each directory's `packages` recipe, `DOTFILES_YES`, the shared package lock, per-directory logs in `~/.local/state/dotfiles/logs` (`370f7d5`, `e581398`, `809f001`).
- `done` `tools/run`: Bubble Tea status view and directory picker in the Charm palette, with an animated progress bar; bare `pull` and `install` open the picker; `pull` never asks the package question (`9513f88`, `8371637`, `9771538`, `953d4f0`, `2535e72`).
- `done` Bubble Tea v2: migrated `tools/run` to `charm.land/bubbletea/v2`, `bubbles/v2` and `lipgloss/v2`; added `run help`, which formats `just` help to the terminal width (wrapped descriptions, stacked layout when narrow, explicit truncation); `just build` now requires Go 1.24.2+.
- `done` Output style pass: width-aware picker and status view (computed name/op columns, derived progress bar width, wrapped failed list), shared result vocabulary (`ok:`, `warn:`, `fail:`, `skip:`, `note:`, `changed:`) and ANSI-256 shell palette honoring `NO_COLOR`/`CLICOLOR=0`, help hierarchy without the duplicate heading or group brackets, faint descriptions, and root recipe groups (`daily`, `components`, `planned, not built`).
- `done` Terminal report view: Bubble Tea v2 `run report` renders one component's result lines with symbols, colour, `~` home paths and arrow links; `tools/ui.sh` routes every component's interactive `health`, `install` and `uninstall` through it, and root `doctor`/`uninstall` join `pull`/`install` in the status view on a terminal while non-terminal runs keep plain output.
- `done` Components expose `health` (root `doctor` forwards to it); `health` is quiet by default (only failures, warnings and summary), with `DOTFILES_HEALTH_VERBOSE=1` adding `ok:` rows.
- `done` Docs brought up to date: [../README.md](../README.md) states what is built; [architecture.md](architecture.md) records the `packages` recipe, `DOTFILES_YES`, the package lock, the log and state paths, `tools/run` and the picker (commit "Docs: record what the root justfile does today").
- `done` Directories converted: `helix` (packages, grammars, runtime directory; `b399050`, `cef44ca`, `780c3a5`), `tldr` (tealdeer; `8991c7b`), `bat` (user config in `~/.config/bat/config`, `bat`/`batcat`; `1956d71`), `yazi`, `starship`, `ghostty` (config only), `chroncal` (config only), `dtop` (config only), `gopass`, `xdg` (config only), `dux` (config only), `nb` (config only), `git` (config only), `gnupg` (config only), `ssh` (config only), `niri` (config only), `shell` (config only), `taskdog` (`pipx`: `taskdog-ui`, `taskdog-mcp`), `aliases` (config only; `shell/rc` imports `~/.aliases`), `env` (`env.tmpl` rendered to `~/.env` via `gopass process`), `gh`, `glow`, `claude` (config only; statusline.sh), `ble` (config only; rc linked to `~/.blerc`), `herdr` (config only; config.toml linked into `~/.config/herdr`, validated with `herdr config check`), `apt` (runs the installer published at `https://apt.alj.cx/install`; no uninstall), `hostdr` (host-doctor cloned into `/opt/host-doctor`, linked into `~/.local/bin`), `hosts` (service names in `/etc/hosts`, moved from the Hostfile), `omp` (config only; config.yml and models.yml linked into `~/.omp/agent`).
- `done` Shell startup is flat: thin `~/.bashrc` sources ordered `~/.bash.d/*.sh`; moved environment setup into `~/.bash.d/00-env.sh`; removed the shell DSL and ble installer; added startup timing/budgets and a shell QA checklist.
- `done` `edit`: `just edit <dir>` forwards to one component's `edit` recipe (no `.` aggregate); every active component implements it, validating shell, TOML, YAML, JSON, git config or ssh config syntax where applicable; multi-file components (`shell`, `ghostty`, `helix`, `niri`, `omp`, `xdg`, `yazi`) ask which file to open or take it as an argument (`tools/edit-files.sh`) (commit "Add edit forwarding and aliases/env components"; extended to all components).
- `done` `connect`: read-only check of the internet, `alj.cx`, `firelink` and `majula` (`tools/connect.sh`).
- `done` `add` (alias `new`): create a config-only component from the template (`tools/add.sh`).
- `done` `rm`: uninstall a component, archive it in `zzz/` and delete it (`tools/rm.sh`). Accepts untracked and modified files, still refuses ignored ones (commit "Let rm archive uncommitted components").
- `done` Saved `ask` forms in [../tools/forms/](../tools/forms/README.md) (commit "Save ask forms as standalone HTML").
- `done` `pull` also updates this repository; `push` publishes its commits; `sync` does both and runs each component's own `sync` recipe in between; `gopass` has one (`tools/repo.sh`). Replaces the planned `update`.
- `done` `upgrade`: explicit OS package upgrades with `apt-get` or `pacman` under the shared package lock (`tools/upgrade.sh`).
- `done` Git lifecycle for `edit`: show the diff, ask, and commit only that component (`tools/edit.sh`). The background worker is dropped.
- `done` `daemon`, first draft: an hourly systemd user timer for `just sync`, off until `just daemon start`.

## Next

Nothing is ready to start: every remaining item below needs a decision first.

## Planned, each needing a design discussion first

- `planned` `purge`: placeholder exists; see [planned.md](planned.md).
- `needs decision` Host-specific component targeting: the current `exclusions` denylist should evolve into host tags, conditions, or a combination; see [proposals/host-targeting.md](proposals/host-targeting.md).
- `needs decision` `kindle`: placeholder exists; waiting for the server.
- `needs decision` `cli`: placeholder exists; a portable extension rather than a shortcut, to be discussed.
- `needs decision` Template-rendered component files: only `env` renders `env.tmpl` through `gopass process`; whether a special filename suffix should trigger generic rendering (and how `sync` handles decrypted untracked changes) is undecided.
- `needs decision` `server`: placeholder exists; needs a serious design discussion with the owner. Leave [../server/](../server/) unchanged until then; `recipe.dsl` is a draft mixing shell commands, pseudo-directives and open questions, not a runnable script.

## Loose ends

- `needs decision` [../zzz/](../zzz/) contains `aichat.tar`, `ly.tar`, and `timewarrior.tar` backups: keep, archive, or remove them.
- `planned` A fresh host without Go 1.24.2+ gets the plain output; `just build` now explains the requirement clearly.
