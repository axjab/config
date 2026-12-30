# Manual test suite

Use a disposable HOME so these checks never touch your real configuration.
Run from the repository root:

```sh
repo=$PWD
tmp=$(mktemp -d)
export HOME=$tmp/home
export XDG_CONFIG_HOME=$HOME/.config
export XDG_STATE_HOME=$HOME/.local/state
mkdir -p "$HOME"
```

## gh

```sh
just --justfile gh/justfile install
readlink "$XDG_CONFIG_HOME/gh/config.yml"
just --justfile gh/justfile health
just --justfile gh/justfile uninstall
```

Observe: `install` prints `changed: ...`; `readlink` points into this repo's
`gh/config.yml`; `health` prints `no problems found` by default (with
`DOTFILES_HEALTH_VERBOSE=1` it also prints the link check; it warns if `gh` is
not on PATH); `uninstall` prints `changed: removed ...`
and the link disappears.

## glow

```sh
just --justfile glow/justfile install
readlink "$XDG_CONFIG_HOME/glow/glow.yml"
just --justfile glow/justfile health
just --justfile glow/justfile uninstall
```

Observe: the symlink points to `glow/config.yml`; `health` reports `no problems found`
(warning if `glow` is not on PATH); uninstall removes it.

## claude

```sh
just --justfile claude/justfile install
readlink "$HOME/.claude/statusline.sh"
just --justfile claude/justfile health
VISUAL=true just --justfile claude/justfile edit
just --justfile claude/justfile uninstall
```

Observe: the symlink points to `claude/statusline.sh`; `health` reports
`no problems found` (warning if `claude` is not on PATH; `DOTFILES_HEALTH_VERBOSE=1`
adds the jq, syntax and link rows); `edit` with `VISUAL=true` opens nothing and prints
`ok: .../statusline.sh has valid shell syntax`; uninstall removes the link.

## shell QA checklist

Run in the disposable HOME from the top. Use a minimal `.env` and the aliases
component, then install and diagnose the shell:

```sh
printf 'export QA_ENV=loaded\n' >"$HOME/.env"
just install shell
just install aliases
just doctor shell
```

Check each item:

- [ ] `health` reports links for `~/.bash.d`, `~/.profile` and `~/.bashrc`,
  reports `~/.aliases` and `~/.env`, and ends with one positive line:
  `no problems found`. By default it suppresses `ok:` rows;
  `DOTFILES_HEALTH_VERBOSE=1` shows them.
- [ ] `just install aliases` refuses unless shell is installed (the
  `~/.bash.d/20-aliases.sh` loader and `~/.bashrc` must exist); root
  `just install` runs the component's `health` after a successful install.
- [ ] Aliases load:
  `env -i HOME="$HOME" PATH="$PATH" TERM=dumb bash --noprofile --norc -ic 'source "$HOME/.bashrc"; alias g' 2>/dev/null`
  prints `alias g='git'`.
- [ ] Environment loads:
  `env -i HOME="$HOME" PATH="$PATH" TERM=dumb bash --noprofile --norc -ic 'source "$HOME/.bashrc"; printf "%s|%s\n" "${QA_ENV:-}" "${DOTFILES_ENV_LOADED:-}"' 2>/dev/null`
  prints `loaded|1`.
- [ ] Login profile loads the environment without interactive output:
  `env -i HOME="$HOME" PATH="$PATH" bash --noprofile --norc -c '. "$HOME/.profile"; printf "%s|%s\n" "$QA_ENV" "$DOTFILES_ENV_LOADED"'`
  prints `loaded|1`.
- [ ] A shell inheriting `DOTFILES_ENV_LOADED=1` still repairs PATH:
  `env -i HOME="$HOME" PATH="/usr/bin:/bin" DOTFILES_ENV_LOADED=1 bash --noprofile --norc -c '. "$HOME/.bash.d/00-env.sh"; printf "%s\n" "$PATH"'`
  includes `$HOME/.local/bin` and `$HOME/bin`.
- [ ] Startup timing prints on interactive start:
  `env -i HOME="$HOME" PATH="$PATH" TERM=dumb bash --noprofile --norc -ic 'source "$HOME/.bashrc"' 2>&1`
  includes one `shell startup: N ms  total` line; adding `BASH_STARTUP_TIMING=0`
  suppresses it, and `BASH_STARTUP_TIMING=1` adds a line per `bash.d` fragment.
- [ ] `just --justfile shell/justfile time` lists each `bash.d` file in order
  with milliseconds and a `total` line.
- [ ] Editing aliases is easy:
  `VISUAL=true just edit aliases` runs the aliases editor check and reports
  `valid shell syntax`.
- [ ] Editing environment is easy:
  `VISUAL=true just edit env` runs the environment editor check and reports
  `valid shell syntax`.

## herdr

```sh
just --justfile herdr/justfile install
readlink "$XDG_CONFIG_HOME/herdr/config.toml"
just --justfile herdr/justfile health
VISUAL=true just --justfile herdr/justfile edit
just --justfile herdr/justfile uninstall
```

Observe: the symlink points to `herdr/config.toml`; `health` reports
`no problems found` and warns if `herdr` is not on PATH.
`DOTFILES_HEALTH_VERBOSE=1` shows the config validation and link rows.
It also fails if `HERDR_CONFIG_PATH` points somewhere else. `edit` with
`VISUAL=true` validates the config; uninstall removes the link.

## omp

```sh
just --justfile omp/justfile packages
just --justfile omp/justfile install
readlink "$HOME/.omp/agent/config.yml" "$HOME/.omp/agent/models.yml"
just --justfile omp/justfile health
VISUAL=true just --justfile omp/justfile edit config.yml
just --justfile omp/justfile uninstall
```

Observe: `packages` prints `python3-yaml` (or `python-yaml` on Arch) while
`python3` cannot import `yaml`, and nothing otherwise; `install` installs that
package when missing, then links both files. `health` reports `no problems
found` and warns if `omp` is not on PATH. When `python3` still has no `yaml`
module, `health` prints a `note:` that YAML validation was skipped rather than
a warning.
`DOTFILES_HEALTH_VERBOSE=1` shows the YAML validation and link rows.
It also fails if `OMP_PROFILE` or `PI_PROFILE` names a non-default profile; set
`PI_CODING_AGENT_DIR` to link another agent directory. `edit` with
`VISUAL=true` validates YAML syntax; uninstall removes both links.

## edit

```sh
VISUAL=true just edit starship
VISUAL=true just edit gh
VISUAL=true just edit bat
just edit shell
```

Observe: `starship` prints `ok: ... has valid TOML syntax`; `gh` prints
`ok: ... has valid YAML syntax`, or only a `note: ... skipped YAML validation`
line when `python3` has no `yaml` module; `bat` notes that no format
validation is configured; `shell` lists its source files and opens no editor.

## apt

```sh
just --justfile apt/justfile health
just --justfile apt/justfile packages
just pull apt
just install apt
```

Observe on a configured Debian 13 host: `health` reports `no problems found`
(`DOTFILES_HEALTH_VERBOSE=1` lists each source's signing key); `packages`
prints nothing; `pull` and `install`
print `ok: repositories are already configured`. On a new Debian 13 host,
`pull` prints the installer's SHA-256 and `install` asks for sudo, adds the
repositories and runs `apt-get update`.

## hostdr

```sh
just pull hostdr
just install hostdr
just doctor hostdr
hostdr
just uninstall hostdr
```

Observe: the first `pull` asks for sudo and clones into `/opt/host-doctor`,
owned by you; a second `pull` updates it without sudo. `hostdr` prints its
health report. Uninstall removes the link and keeps the clone.

## hosts

Run this on a host where `firelink` and `majula` resolve.

```sh
just doctor hosts
just install hosts
getent hosts charm
just doctor hosts
just uninstall hosts
diff /etc/hosts ~/.local/state/dotfiles/hosts/hosts.bak
```

Observe: `install` shows the lines it changes and asks for sudo; `getent`
prints the address of `firelink`; `just doctor` then finds no problems. Uninstall
removes only lines tagged `# env:service`, so the final `diff` lists exactly
those.

## connect

```sh
just connect; echo "exit=$?"
```

Observe: one `ok:` or `fail:` line each for the internet, `alj.cx`, `firelink`
and `majula`. With all four reachable it ends with `ok: everything is
reachable` and `exit=0`. On a terminal the four checks run in parallel under a
spinner showing `checking connectivity (n/4)`; `just connect | cat` prints the
result lines without the spinner. Disconnect Tailscale and run it again: the
two hosts fail, it suggests `hostdr`, and exits 1.

## upgrade

Run on a disposable Debian or Arch container:

```sh
just upgrade
just upgrade | cat
DOTFILES_YES=1 just upgrade
```

Observe: without `DOTFILES_YES=1`, `upgrade` asks `Upgrade system packages with
apt-get?` (or `pacman?`) and a decline prints `Nothing changed.` and exits 1.
On a terminal with `y`, Debian runs `apt-get update` then `apt-get upgrade`, and
Arch runs `pacman -Syu`; `DOTFILES_YES=1` adds `-y` or `--noconfirm` and works
without a terminal. Package-manager output streams directly, and the shared
package lock prevents parallel component installs from running at the same time.

## add

```sh
just add demo demo.conf
just install demo
just add demo demo.conf
just new demo2 demo.conf
rm demo/justfile demo2/justfile && rmdir demo demo2
```

Observe: the first command creates a justfile in `demo` and prints the next steps;
`install` fails because `demo.conf` does not exist yet; the second `add`
refuses the existing name; `new` behaves like `add`.

## rm

```sh
just add demo demo.conf
echo x=1 >demo/demo.conf
just rm demo
```

Observe: `rm` lists the two untracked files, notes that the archive will include
them, and asks. Answering `y` leaves `demo.tar` in `zzz` and no `demo`
directory. Clean up with `rm zzz/demo.tar`.

## edit and commit

```sh
just edit bat
git show --stat
```

Observe: after you change and save the file, the diff appears with
`Commit this? [Y/n]`. Enter commits only that file; `n` keeps the edit
uncommitted. Without a change it says there is nothing to commit.

```sh
just edit helix
just edit helix lang.toml
just edit niri config.kdl
```

Observe: the first lists two files and asks for a number or name; an empty
answer changes nothing. The second opens `lang.toml` directly. `niri` and
`ghostty` files are checked by the program itself when it is installed.

## pull, push and sync

```sh
just pull xdg; just pull bat
git log --oneline '@{upstream}..HEAD'
just push
just sync
```

Observe: `pull` first reports on the repository; `xdg` then fails because it
has no `pull` recipe, while `bat` is pulled. `push` publishes exactly the
commits `git log` listed, or says there is nothing to publish. `sync` pulls
every component, runs `gopass sync`, and then pushes. `just sync gopass` does
only the password store.

## daemon

Run this in a desktop or SSH session with systemd.

```sh
just install daemon
just daemon
just daemon start
systemctl --user start dotfiles-sync.service; just daemon
just daemon stop
just uninstall daemon
```

Observe: after `install` the status says installed but not running. Starting
the service runs one real `just sync`, which publishes your commits; the status
then shows its result. `journalctl --user -u dotfiles-sync` has the output.

## help (width-aware)

```sh
just build
just
stty cols 50; just
stty cols 120
just help | cat
```

Observe: `just build` succeeds (Go 1.24.2+). In a wide terminal `just` shows
the `dotfiles help · N recipes` badge header, a full-width rule, and the
recipe groups `daily`, `components` and `planned, not built` as amber section
headers without literal brackets. The redundant `Available recipes:` heading
is gone because the header already names the view. Recipe names are bold,
parameters and `#` are faint, descriptions are faint, and `Usage:` is pink.
At 50 columns the usage line wraps, descriptions stack below their recipes
instead of running past the edge, and no line reaches the right edge; no line
is hard-wrapped by the terminal itself. `just help | cat` prints the plain
`just --list --unsorted` output, unchanged. `NO_COLOR=1 just` drops the
colours (same text and layout). After resizing back, run `stty cols 120` (or
open a fresh terminal) if your shell line editing looks odd.

```sh
just --justfile /dev/stdin --list --unsorted <<'EOF' | .cache/bin/run help -w 30
Available recipes:
    help                       # List recipes
    pull dir=""                # Update this repository, then fetch prerequisites (no dir: choose)
EOF
```

Observe: every line is at most 30 columns, the header and rule are present,
the plain `Available recipes:` heading is not repeated, the long description
is split under the recipe, and the pipe drops the ANSI colours.

## picker, status view and shell palette

```sh
just build
stty cols 40; just install
stty cols 100; just install
NO_COLOR=1 just connect
CLICOLOR=0 just connect
```

Observe: the picker computes its name column from the directory names; below
about 50 columns, each `needs ...` line sits under its directory instead of
running past the edge, and long package lists are cut with an ellipsis. The
live status view derives its progress bar width from the terminal (dropping
the count when there is no room), aligns job and operation columns to the
actual names (`uninstall` is not squeezed into 8 columns), and wraps the
failed directory list in the summary box. `just connect` uses `ok:`, `fail:`
and `note:` with mint, red and gray; `NO_COLOR=1` and `CLICOLOR=0` drop the
colours while keeping the same text. The plain shell fallback for `pull` and
`install` uses the same colours and vocabulary without requiring Go.

## omp report view

On a terminal (or under `script -qec`):

```sh
just build
just doctor omp
just doctor
just install omp
PI_CODING_AGENT_DIR="$(mktemp -d)" just --justfile omp/justfile install
```

Observe: the single-component report has no badge header, rule or summary box.
It prints only warnings/failures and one concise result line explaining the
outcome, for example `✓ loader readable · .aliases linked · syntax ok` or
`✓ shell · .bash.d/.profile/.bashrc linked · .aliases/.env present · syntax ok`.
`✓` is mint, `!` amber, `✗` red, `◆` pink, `–` and `·` gray. Paths under `$HOME`
print as `~`, links print as `A → B` or `A ↛ B`, and `links to` never appears.
`DOTFILES_HEALTH_VERBOSE=1` adds `ok` rows; the default report still summarizes
their reasons. `just doctor` groups each directory's result lines under its
row instead of interleaving them. Piping (`just doctor omp | cat`) keeps the
plain `ok:`/`warn:` output (and health stays quiet unless verbose).

## Refusal check

Install a foreign file, for example:

```sh
mkdir -p "$XDG_CONFIG_HOME/gh"
printf 'mine\n' >"$XDG_CONFIG_HOME/gh/config.yml"
just --justfile gh/justfile install
cat "$XDG_CONFIG_HOME/gh/config.yml"
```

Observe: `install` exits non-zero with `refusing to replace existing ...`,
and the file still contains `mine`.
