# Component and host-environment architecture

## Status and scope

This document records the intended architecture and command model discussed for this repository. Most of it is still a design target. The root coordinator for `pull`, `install`, `uninstall`, `doctor` and `edit` is built and described in [What the root justfile does today](#what-the-root-justfile-does-today); [roadmap.md](roadmap.md) tracks which directories use it.

The legacy `.dsl/` machinery has been removed; all active directories use Justfiles. Archived material, including the old `Hostfile` in [`.old/Hostfile`](.old/Hostfile), documents the history and is not an architectural constraint. The goal is to reconsider the system around Justfiles and independently operable directories, not to preserve or wrap the old DSL. Do not delete or migrate archived or unconverted material as a side effect of unrelated work; make migration explicit and incremental.

The repository's purpose is to deploy personal configuration into the current user's environment. It is not primarily a software package installer and should not be confused with provisioning an entire machine.

## Core model

### A directory is the component

A component is a directory containing the files and behavior needed to manage one concern. Its own Justfile is its interface and its source of operational behavior.

For example:

```text
config/
├── justfile
├── aliases/
│   └── justfile
├── env/
│   └── justfile
├── shell/
│   └── justfile
├── helix/
│   └── justfile
├── apt/
│   └── justfile
└── hosts/
    └── justfile
```

The layout is illustrative, not a required inventory.

A component can define whichever recipes make sense for it. One component may implement `pull`, `install`, `uninstall`, `edit`, `health`, and `sync`; another may implement only `install` and `health`. There is no requirement that all components expose identical behavior.

The component must work when operated directly from its directory. Root-level convenience must not become a dependency for using it.

### The root is a coordinator, not a framework

The root Justfile provides convenience across components:

- Forward a named operation to one component.
- Apply an operation to all components that implement it.
- Limit concurrency and report failures.
- Keep any shared orchestration small and generic.

Do not add a mandatory central CLI, component registry, manifest, custom dispatcher framework, custom DSL, or Just module/import hierarchy. The user must be able to enter a component directory and operate it directly.

An optional CLI may be added later as a thin shortcut. (The owner now wants more than a shortcut: see the `cli` section of [planned.md](planned.md). Until that is discussed, the rules here stand.) For example, `environment edit env` could simply invoke the `edit` recipe in the `env` component. It must not contain the business logic or become the only interface.

## Justfile model

Use [Just](https://github.com/casey/just) as the command runner. Each component owns its Justfile and may use arbitrary shell commands or scripts appropriate to its behavior.

### Named component forwarding

At the root, a command such as:

```sh
just install aliases
just pull apt
```

should invoke the corresponding recipe in that component's Justfile. Conceptually:

```just
install component:
    just --justfile {{quote(component + "/justfile")}} install

pull component:
    just --justfile {{quote(component + "/justfile")}} pull
```

This is illustrative syntax. Validate the final Justfile against the installed Just version before adopting it.

### Aggregate operations

The root should support aggregate operations such as:

- `just install .` — install all eligible components.
- `just pull .` — update this repository, then pull dependencies for all eligible components.
- `just push` — publish this repository's commits.
- `just sync` — `pull .`, every component's own `sync`, then `push`.
- `just doctor` (alias `just health`) — run diagnostics for components that define `health`; the root only exposes `doctor`, and each component exposes `health`.

The key requirement is **discovery, not a maintained list**. A root operation should inspect immediate child directories for `justfile` files, ask each Justfile which public recipes it provides (for example, using `just --summary`), and run only those that implement the requested operation.

A component opts into an aggregate operation simply by defining that recipe. Components without the recipe are skipped. A recipe selected for aggregate execution should be callable without required positional arguments, or should provide defaults.

A possible discovery approach for a root recipe is:

```bash
find . -mindepth 2 -maxdepth 2 -type f -name justfile -print0
```

For each discovered file:

1. Run `just --justfile <path> --summary`.
2. Check whether the requested public recipe appears in the summary.
3. If present, run `just --justfile <path> <recipe>`.
4. Preserve each child's exit status and report failures.

A bounded concurrent implementation can use `xargs -0 -P N` or GNU Parallel. This is a mechanism, not a required dependency choice. Avoid searching recursively without a reason: the initial model is immediate child components, not every nested Justfile.

Do not treat the root's own Justfile as a component. Exclude repository metadata such as `.git` if the discovery pattern is broadened.

### Parallel execution and output

Just does **not** automatically execute every child Justfile concurrently merely because the root recipe is named `sync`.

There are two distinct models:

1. **Static Just dependencies:** Just's `[parallel]` attribute runs the dependencies of a recipe concurrently. For example:

   ```just
   [parallel]
   sync: sync-aliases sync-env sync-bash
   ```

   This requires maintaining the dependency list, which is not the desired discovery model.

2. **Dynamic discovery:** A root recipe discovers child Justfiles and launches matching recipes through a process tool such as `xargs -P N` or GNU Parallel. This avoids maintaining the component list and is the preferred direction here.

Set a sensible concurrency limit. Five simultaneous operations can be requested with a limit of five, for example. A component failure should cause the aggregate operation to report failure; it must not be hidden by a shell that only waits for the final child.

Concurrent output may interleave. If independent readable streams are important, GNU Parallel offers tagged or ungrouped output modes. A terminal progress display is not provided automatically by Just; any richer progress UI should be an explicit choice rather than an assumed feature. `tools/run` (below) is that choice for `pull` and `install`, and it is optional.

Only parallelize independent work. Serialize operations that mutate shared resources, including package-manager state, the same Git working tree, or the same target files. In particular, do not let multiple component jobs race to commit and push the same repository.

### What the root justfile does today

This records the implemented behavior of the root `justfile` (tested by `tests/test_root.sh`, against Just 1.60). Read the recipe comments for the details.

**Forwarding and discovery.** `just <op> <dir>` runs `<op>` in `<dir>/justfile` and fails with a list of candidates if the directory, its justfile or the recipe is missing. `just <op> .` finds immediate child directories with a `justfile`, keeps those whose `just --summary` lists `<op>`, and runs them. Root ops: `pull`, `install`, `uninstall`, `doctor` (alias `health`), `edit`. Root `doctor` forwards to each component's `health` recipe; components do not define `doctor`. Bare `just doctor` checks every directory that has `health`; naming one directory checks only it, and `doctor .` is refused. Root `install` runs the component's `install`, then invokes its `health` and fails the directory if that check fails; `install` itself only applies changes and prints only changes it made. `edit` only takes one named directory: there is no `.` aggregate because editor sessions are interactive. A bare `just uninstall` or `just edit` prints a one-line usage.

**Concurrency.** Directories run in parallel in a plain bash loop that starts one job per directory, up to `JOBS` at a time (default 5) with `wait -n`. Each failing directory is recorded, and the aggregate fails naming them. No GNU Parallel or `xargs` is needed.

**Order.** Directories are independent, except that an aggregate `install` first runs each directory whose justfile has a `first` recipe, one at a time, then the rest in parallel. The recipe is only a marker and is never run. If such a directory fails, the others still run, because most do not depend on it, and the whole run exits 1. `apt` uses it, because other directories install packages from the repositories it adds. `pull .` has no such order: on a new host, packages from those repositories can only be downloaded after `apt` is installed.

**Output.**
- On a terminal, `pull`, `install`, `doctor` and `uninstall` run through `tools/run`'s Bubble Tea status view when it is built. Each directory's output goes to `~/.local/state/dotfiles/logs/<op>-<dir>.log` (under `$XDG_STATE_HOME` when set) and the view prints a symbol row per finished directory (`✓`, `!`, `✗`). Warnings and failures are expanded as indented result lines, with home paths shortened to `~` and links shown as arrows; failures name their log. A single named `doctor` or `uninstall` forwards to the component's own report view instead of a one-row aggregate. The report view has no badge header, rule or summary box: it prints only warnings and failures, then one concise result line such as `✓ loader readable · .aliases linked · syntax ok` or `✗ 3 failed · 1 warning · 3 ok`. For `health`, the report runs with `DOTFILES_HEALTH_VERBOSE=1` internally so passing checks can be condensed into that line without printing them as rows; plain component `health` stays quiet by default, and `DOTFILES_HEALTH_VERBOSE=1` still shows the `ok:` rows when explicitly requested.
- Without a terminal (or without the runner), `pull` and `install` keep the per-directory logs and one-line shell fallback, while `doctor` and `uninstall` stream output as it comes. That keeps pipes plain and lets a package-manager prompt reach the user during `uninstall`. In the terminal status view, `uninstall` leaves the terminal in cooked mode and shares stdin with jobs for the same reason.
- The shell fallback uses `tools/palette.sh`, which mirrors the Charm palette in ANSI-256 (mint 36, amber 215, red 203, gray 243, pink 204). It honors `NO_COLOR`, `CLICOLOR=0` and non-terminal output, so plain runs stay plain and the fallback matches the status view without requiring Go.

**Choosing directories.** A bare `just pull` or `just install` on a terminal asks which directories to run: in the `tools/run` picker when it is built, otherwise as a numbered prompt. The picker tracks `WindowSizeMsg`, computes the directory-name column from the actual names, truncates package lists by display width, and stacks `needs ...` under each name below about 50 columns. An empty answer or cancelling changes nothing. With no terminal, a bare `pull` or `install` is the same as `.`.

**Host exclusions.** Root `exclusions` maps a short hostname (`hostname -s`, overridable with `DOTFILES_HOST`) to component names to skip on that host. Aggregate discovery, directory pickers and `sync` omit those components. Naming an excluded component explicitly is refused with a message; `DOTFILES_INCLUDE_EXCLUDED=1` allows it. `tools/host-exclude.sh` is the single parser for the root.

**Help.** `just` (and `just help`) prints the usage line and the root recipe list. On a terminal, when `tools/run` is built and not older than its sources, `run help` formats both to the terminal width (see `tools/run` above) and styles them with the Charm palette: a `dotfiles help · N recipes` badge header, a full-width rule, a pink `Usage:` label, bold recipe names, faint parameters, `#` and descriptions, and amber group section headers. The header replaces the plain `Available recipes:` heading, and group headings lose just's literal brackets. Root recipes are grouped as `daily` (`pull`, `push`, `sync`), `components` (`install`, `uninstall`, `doctor`, `edit`, `add`, `rm`) and `planned, not built`. Colour follows Lip Gloss's terminal detection (it is stripped by `NO_COLOR` or a pipe). Otherwise the recipe prints the usage line and `just --list --unsorted` unchanged.

**The `packages` recipe and one question.** A directory that installs system packages defines a read-only `packages` recipe. It prints the packages that `install` would add on this host, nothing when none are missing. `apt` prints `apt-repositories` instead of a package name, so the root also asks before adding repositories; `hostdr` prints `host-doctor` and `hosts` prints `hosts-entries` for the same reason. Before `pull` or `install`, the root collects them from every chosen directory and lists them.
- `install` asks once for all of them when run as `.` or via the bare numbered prompt (the picker already confirms them). Naming a single directory explicitly (for example `just install helix`) prints the packages and skips the question.
- `pull` only downloads, so it lists the packages without asking.

When there is no terminal to ask on, an aggregate `install` refuses unless `DOTFILES_YES=1` is set. After the answer (or directly for a named directory), the root runs `sudo -v` once and runs the jobs with `DOTFILES_YES=1`. A directory's justfile reads `DOTFILES_YES` to pass `-y` to apt-get or `--noconfirm` to pacman. Run directly, without the root, a directory leaves the package manager's own question in place.

**Shared package lock.** Every package-manager call in a directory runs under `flock $XDG_RUNTIME_DIR/dotfiles-packages.lock` (`/tmp` when `XDG_RUNTIME_DIR` is unset). Parallel directories therefore never run apt or pacman at the same time. This is the serialization of shared package-manager state required above.

**Clones.** A component that runs software from a git clone keeps it in `/opt/<repository>`. The clone belongs to the current user: creating its directory needs sudo, updating it does not.

**State.** Under `~/.local/state/dotfiles/` (`$XDG_STATE_HOME/dotfiles/`):
- `<dir>/pulled` records a successful `pull` run through the root. `install` through the root runs the directory's `pull` first when this file is missing, so install pulls only once.
- A directory may keep its own state beside it, for example `helix/packages` lists the packages helix's `install` added, so that `uninstall` removes only those.
- `logs/` holds the per-directory logs.

**`tools/run`: optional terminal interface.** A small Go program built with Bubble Tea v2, Bubbles v2 and Lip Gloss v2 (`charm.land/bubbletea/v2`, `charm.land/bubbles/v2`, `charm.land/lipgloss/v2`). `just build` compiles it into the gitignored `.cache/bin/run`; it needs Go 1.24.2 or newer. When it is built and output is a terminal, the root uses it for the directory picker (`run pick`), a live status view with a progress bar while jobs run, and `run help`, which lays `just --list --unsorted` out for the terminal width in the Charm palette (badge header, rule, coloured names and groups): descriptions wrap in their aligned column when it has room, stack below the recipe on narrow terminals, and every line is cut to the width so the terminal never wraps on its own. `run report` is the single-component view: it runs one command under a spinner header and then prints a badge header, rule, symbol rows and a rounded summary box. `tools/ui.sh` calls it from the `install`, `uninstall` and `health` recipes of every component (the root exposes `health` as `just doctor`) when stdout is a terminal, the runner is current, and `DOTFILES_UI_PLAIN` is not set; the root sets that variable while capturing jobs so component output stays in the log. The picker is width-aware too: it computes the name column from the data, truncates needs by display width, and stacks needs below the name below about 50 columns. The status view computes job-name and operation columns from the jobs (so `uninstall` keeps its 9 columns), derives the progress bar width from the terminal (dropping the count when there is no room), and wraps a long failed-directory list in the summary box. `run help` prints once and exits; it is not an interactive screen. It does no work of its own: each job is still `just _job <op> <dir>`, with output in the same logs. When `tools/run` is missing, or output is not a terminal, the root's plain shell output is used; `help` also falls back to `just --list --unsorted` when the build is older than its sources. The root warns when `tools/run` sources are newer than the build in `pull`, `install`, `doctor` and `uninstall`.

**Output vocabulary and palette.** Result lines across root tools and components use a small shared vocabulary:

| Prefix | Colour | Meaning |
|---|---|---|
| `ok:` | mint | succeeded or already in the desired state |
| `warn:` | amber | completed with a warning |
| `fail:` | red | failed; the operation did not complete |
| `skip:` | gray | left alone or not applicable |
| `note:` | gray | informational detail or advice |
| `changed:` | pink | created, updated, removed, published or relinked something |

The single-component report and aggregate status view use `✓` (mint), `!` (amber), `✗` (red), `–` (gray, skipped), `·` (gray, note/raw) and `◆` (pink, changed). Result text is shortened consistently: `$HOME` becomes `~`, `X links to Y` and `X already links to Y` become `X → Y`, `X is not a link to Y` becomes `X ↛ Y`, `X at /path` becomes `X @ /path`, and `removed X` becomes `− X`. The report also drops just's own `error: recipe … failed` banner and component `no problems found` / `N problem(s) found` summaries. Its single-line result condenses passing checks (tools, links, present files, permissions and syntax) into a short reason, such as `✓ shell · .bash.d/.profile/.bashrc linked · .aliases/.env present · syntax ok`; failures keep only counts and rows. Install and uninstall report `installed`/`removed` names, or `already up to date` / `nothing to remove`. The aggregate status view keeps its rounded closing summary. `tools/run/styles.go` defines the Charm truecolor palette; `tools/palette.sh` mirrors it in ANSI-256 for root scripts and the no-Go fallback and honors `NO_COLOR`, `CLICOLOR=0` and pipes. Component justfiles keep emitting the prefix vocabulary and never source the root palette helper; the report layer supplies the symbols, colour, tilde paths and per-directory status framing. The status view recognizes a `warn:` line in a log for its warning status.

**`just shell`** builds `tools/container` (Debian 13) and opens a throwaway shell with the repository mounted read-only at `/src`, for trying operations on a clean host.

## Command vocabulary and semantics

These names describe intended behavior. They do not imply every component must implement every operation.

### `connect`

Check Internet connectivity and reachability of the project's known hosts (for example, services under `alj.cx`). If connectivity fails, provide useful diagnostics and route troubleshooting through `axjab/host-doctor`.

A connectivity check should not make configuration changes.

`just connect` runs `tools/connect.sh`. It checks HTTPS to `www.debian.org` and `alj.cx`, and that `firelink` and `majula` resolve and answer on SSH port 22. The four checks run in parallel; on a terminal a spinner shows the completion count while they run, and piped or redirected output stays plain. It exits 1 when any check fails and points to `hostdr`.

### `pull`

Fetch dependencies and source material needed for later operations, without installing or configuring them.

Examples include downloading or refreshing package metadata, bootstrap assets, and host-doctor tooling. The exact dependency is component-specific.

`pull` should make later installation possible offline when the required material has already been fetched. It is not synonymous with `install`.

From the root, `pull` first updates this repository's checkout and then pulls the prerequisites of the chosen components (`tools/repo.sh pull`). It fetches and fast-forwards only. If upstream is unreachable, the branches have diverged, or an incoming file has local changes, the checkout stays as it is, the components are still pulled, and the run exits 1. Because linked configuration points into the checkout, an update takes effect immediately for linked files; `pull` names the components that changed. `pull` inside a component directory, and the `pull` that `install` runs for itself, do not touch the checkout.

### `install`

Apply a component to the current user's environment. It should not imply installing the repository as a system package or provisioning the entire machine.

Link-based configuration installs must accept an existing target whose content is already identical to the source without failing or prompting. When the content differs, ask before replacing it (or honor `DOTFILES_YES=1` when already confirmed) and move the old target to a timestamped `.bak` file before creating the link. `tools/install-links.sh` implements this policy for every link-based component; its `--check` mode confirms conflicts before packages or builds run. Each link component also exposes a private `preflight` recipe; the root runs those confirmations before its status view or job logs take over the terminal, then sets `DOTFILES_LINKS_CONFIRMED=1` so the install jobs do not ask again.

Intended forms:

- `just install` inside a component: operate on that component.
- `just install <component>` at the root: forward to that component.
- `just install .` at the root: operate on all eligible components.
- `just install` at the root with no argument: on a terminal, choose the directories; otherwise the same as `.`.

The design should support Debian and Arch Linux, with OS-specific implementation kept inside the component that owns the behavior.

### `uninstall`

Reverse the component's installation, as far as safely and reliably possible. Each component defines what reversal means. Avoid deleting user data or overwriting user modifications without explicit policy and confirmation.

### `health`

Run local diagnostics, using `host-doctor` where appropriate. Report findings and propose repairs. Do not silently install packages, rewrite configuration, or otherwise mutate the host as part of diagnosis. A repair should be a separate, explicit action. Each component exposes this as `health`; only the root exposes the user-facing `just doctor` wrapper. By default `health` prints failures, warnings and the summary, not every successful check; set `DOTFILES_HEALTH_VERBOSE=1` to include `ok:` rows.

### `daemon`

Inspect lifecycle state for managed services or components: whether required material is downloaded, installed, running, and healthy.

The `daemon/` component is a draft of this: a systemd user timer that runs `just sync` every hour. `just daemon [status|start|stop]` controls it. Installing it does not start it, because `sync` publishes to a public repository. It never commits, and a sync that would need to ask something fails instead. The basic component model does not depend on it.

### `add` / `new`

Create a new component directory and provide a small wizard or starter structure. The resulting component owns its own Justfile and implementation. Do not require registration in a central manifest.

`just add <name> <config-file>` (alias `new`) runs `tools/add.sh`. It copies `_templates/config-component/` for a component with one config file in `~/.config/<name>/`, refuses an existing name, asks nothing and commits nothing. Other kinds of component start from it or from a sibling and are edited by hand.

### `edit`

Run component-specific editing behavior. Examples include quickly editing aliases or environment configuration. The root forwards `just edit <dir>` directly to that component's `edit` recipe with the terminal attached; the component decides what to edit and validates the result (for example with `bash -n` after the editor exits). Every active component implements it; components with several config files ask which one to open, or take it as an argument (`just edit helix config.toml`). They declare their files and formats and share `tools/edit-files.sh` for choosing, opening and checking; without a terminal it only lists the files. When no validator is available, the recipe says validation was skipped and does not report the file as valid.

### `rm`

Provide a deliberate component removal workflow. Depending on the component, this may restore defaults, remove managed links/configuration, or archive the component. Do not assume that deleting the directory is equivalent to uninstalling it.

`just rm <name>` runs `tools/rm.sh`. After confirmation on a terminal it runs the component's `uninstall`, archives the directory as `zzz/<name>.tar`, compares the archive with the directory and only then deletes it. It refuses ignored files (the archive is meant to be committed and would hide them), an existing archive, and anything that is not a component. Untracked or modified files are listed before the question and archived as they are. It commits nothing.

### `push`

Publish this repository's existing commits to the upstream branch (`tools/repo.sh push`). It lists them, never commits, and never forces: when upstream has other commits, the push is refused.

### `sync`

`just sync` runs `just pull .`, then the `sync` recipe of each component that defines one, then `just push`. `just sync <dir>` runs only that component's recipe. The component decides what its data is and how to exchange it; `gopass` runs `gopass sync`, and skips when gopass or its store is absent. Component syncs run one at a time, because they may ask for a passphrase. A failed step does not stop the later ones, but the run exits 1. Pushing after a failure is safe because it cannot overwrite upstream. `sync` creates no commits in this repository.

OS package upgrades belong to none of these operations.

### `upgrade`

Upgrade installed OS packages without changing this repository or component installs. `just upgrade` runs `tools/upgrade.sh`. It selects `apt-get` on Debian or `pacman` on Arch, asks for confirmation on a terminal (honoring `DOTFILES_YES=1` when no terminal is available), refreshes sudo credentials, and holds the shared package lock for the whole transaction. On Debian it runs `apt-get update` then `apt-get upgrade`; on Arch it runs `pacman -Syu`; `-y` and `--noconfirm` are passed only with `DOTFILES_YES=1`. Output streams directly so package-manager prompts remain usable. It never reboots, runs `full-upgrade`, `dist-upgrade`, `autoremove`, or forces changes. `pull`, `install`, `sync`, and the daemon never invoke it, and it covers OS packages only; pipx and Go tools remain component operations.

Git operations that share a working tree must be serialized. A single worker should own commit/push operations for a given repository rather than allowing every concurrent component to race.

### `kindle`

Enroll and bootstrap a host. The intended bootstrap path is a script served from the Hosts of Embers project (eventually `https://hosts.alj.cx/kindle.sh`). Enrollment may establish host identity, connectivity, Tailscale, SSH, and HTTPS access. The exact bootstrap contract belongs with the host-enrollment project and should not be conflated with installing an individual user configuration component.

## Git and background publishing

The desired workflow is that managed operations do not leave repository changes disconnected from version control: when an operation changes tracked, managed repository content, those changes should be validated, committed, and queued for background publication. The user should not need to remember a separate manual Git push after every edit.

What exists today, for `edit` from the root (`tools/edit.sh`):

1. The component's edit recipe opens the file and validates it. A failed check ends here, uncommitted.
2. If the component had uncommitted changes before the edit, nothing is committed.
3. Otherwise the diff is shown and `Commit this? [Y/n]` asked. The repository is public, so this is the last look for secrets. Without a terminal, nothing is committed.
4. Only the tracked files changed in that component are committed. New files are listed, not included.
5. Publishing is a separate step: `just push` or `just sync`.

An edit run inside a component directory (`cd bat && just edit`) does not offer a commit.

### Boundaries and safeguards

- Stage only files owned by the operation or explicitly included in its change set.
- Never absorb unrelated pre-existing working-tree changes into an automatic commit. If the operation cannot isolate its changes safely, stop and ask the user to resolve or explicitly select the changes; a clean working tree may be a reasonable initial requirement.
- Do not create empty commits. An operation that only changes the host filesystem has no repository content to commit; record such state separately if an audit trail is needed.
- Do not let parallel component jobs concurrently mutate the same Git index or push the same branch.
- Use one serialized publisher/worker per repository so pushes do not race. It should retain pending work and retry when offline.
- If the remote has diverged, report the conflict and preserve local work. Do not force-push or silently overwrite either side.
- Distinguish clearly between committed, queued, pushed, and still-pending changes. Never report a push as successful before it succeeds.

### Background worker: dropped

An earlier proposal had a post-commit hook notify a queue and a background worker that pushes. The owner dropped it on 2026-12-22 in favour of `just push` and `just sync`, which the `daemon` component can run on a timer.

## Safety and implementation constraints

- No silent installs or configuration changes; ask before consequential changes unless the user explicitly authorized that exact change.
- Explain what a command changes, whether it persists, and how to reverse it when relevant.
- Diagnostics should be read-only; repairs should be explicit.
- Explain commands that change authentication, services, mounts, networking, or container behavior before applying them.
- Prefer one verifiable step at a time for risky host changes.
- Do not overwrite user data or stage unrelated working-tree changes.
- Protect credentials and private host details; never add secrets to tracked files.
- Components must not require access to unrelated private directories or deployment credentials.
- Keep deployment credentials out of agent-readable configuration.
- Do not bind host services to all external interfaces by default.
- Keep component logic local; share only genuinely common primitives.
- Keep the design small and understandable; avoid overengineering, duplicated orchestration layers, and speculative infrastructure.
- Prefer a small number of understandable shell commands over a custom framework.
- Preserve the distinction between user configuration deployment and whole-host provisioning.

## Decision history and rejected approaches

This section records how the current direction was reached. Rejected proposals are historical context, not alternatives to revive by default.

### 1. Central CLI and dispatcher: rejected

The initial proposal put a user-facing CLI in front of a central dispatcher, component metadata, and a Git worker. The dispatcher would resolve commands, discover components, and own their lifecycle.

The user rejected this because it made the central CLI a requirement for configuring a host. The governing correction is:

**The directory is the product, interface, and unit of operation. The CLI is only an optional shortcut.**

A user must be able to clone the repository, enter a component directory, and operate it there. Any optional command such as `environment edit env` may only forward to the existing component recipe; it must not contain business logic. Removing the shortcut must not remove functionality.

### 2. Executable files as the component interface: superseded

After rejecting the dispatcher, an intermediate design used conventional executable files inside each directory:

```text
config/
├── pull
├── install
├── uninstall
├── aliases/
│   ├── edit
│   ├── install
│   └── uninstall
└── env/
    ├── edit
    ├── install
    └── uninstall
```

The presence of an executable would indicate that the operation exists. The current directory would define scope, and root scripts would coordinate child directories.

This preserved directory autonomy but was superseded when the user chose Just. Do not implement a parallel executable-per-operation interface in addition to Justfiles unless explicitly requested.

### 3. Make: replaced by Just

GNU Make was initially considered as the command runner. The user chose Just instead, particularly because its positional and variadic argument handling better fits commands such as `just install <component>`; Make interprets additional words as targets rather than ordinary positional arguments.

Use Justfiles as the directory interface. This is not a request to build a Make-compatible abstraction.

### 4. Just modules/imports: explicitly rejected

A proposal suggested declaring every component in the root Justfile using `mod` or `import`. That would provide namespaced recipes, but it requires explicit declarations in the root. Adding a new component would therefore still require editing a central list.

The user rejected this as unnecessarily complicated and inconsistent with dynamic component discovery.

The preferred model is:
- Each component owns its own `justfile` and can be run directly.
- The root Justfile forwards named operations to a selected component.
- Aggregate operations discover child Justfiles and check which ones define the requested recipe.
- No module/import declaration or maintained component inventory is required.

### 5. Root coordination and dynamic discovery

The root Justfile is still useful, but only as a thin coordinator. A command such as `just install aliases` forwards to `aliases/justfile`; `just install .` aggregates across eligible components. A command such as `just sync` discovers child Justfiles that actually define `sync`.

Just does not automatically discover arbitrary child Justfiles or execute them in parallel. Dynamic discovery must be implemented by the root recipe (for example, inspecting each child with `just --summary` and launching matching recipes). Just's static `[parallel]` dependencies are not the desired mechanism because they require a maintained dependency list.

The exact implementation, process tool, concurrency limit, and output handling remain open. Do not confuse this discovery requirement with Just modules.

### 6. Git lifecycle proposals

The desired outcome is automatic versioning and background publication of managed repository changes. The edit workflow discussed was edit, validate, commit the operation's managed changes, then queue publication.

A shared post-commit hook notifying one serialized worker was proposed as a way to make publication independent of how the recipe was invoked. It remains only a candidate. The queue, worker, trigger, retry behavior, and conflict policy are not finalized.

The non-negotiable safety boundary is that unrelated working-tree changes must never be swept into an automatic commit, and host-only operations must not create empty commits.

### 7. Dependency pull versus repository update

`pull .` was first defined as acquiring prerequisites only, not as updating the repository's own checkout, and a separate `update` was planned. The user replaced this on 2026-12-22: `pull` is everything incoming (the checkout and component prerequisites), `push` is outgoing, and `sync` is both. There is no `update`. Upgrading system packages remains a distinct action.

## Open decisions

These were raised but not finalized:

1. Supported Just version. The root justfile is tested with Just 1.60; no minimum has been chosen.
2. Whether aggregate discovery should support opt-in deeper nesting. Today it inspects immediate child directories only.
3. Settled: terminal `doctor` and `uninstall` with `.` use the Bubble Tea status view and logs; non-terminal runs still stream and may interleave. (Concurrency is settled: a bash loop, `JOBS`, default 5.)
4. How to handle a component whose recipe requires arguments during aggregate execution.
5. Settled: `sync` covers component data as defined by each component's `sync` recipe.
6. Settled for `edit`: ask, then commit only that component. Whether other operations (such as `sync`) should commit local or untracked changes automatically is open.
7. Daemon versus cronjob and behavior beyond the draft timer: how failures are announced, and whether it should run without a login session.
8. Exact host enrollment contract with Hosts of Embers.

Do not treat open decisions as settled implementation requirements.
