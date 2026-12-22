# Environment configuration

Personal configuration and host-environment tooling, organized around independently operable components.

This repository is named **config** (formerly **dotfiles**). Its scope includes user configuration, package definitions, host setup, scripts, and system-level integration. The naming decision and earlier candidates are recorded in [docs/repo-names.md](docs/repo-names.md).

> **Status:** The root `justfile` coordinator is built: `pull`, `install`, `uninstall` and `doctor` for one directory or every directory (`.`), and `edit` for one directory. Active configuration directories have their own justfiles; legacy Hostfile and `.dsl/` material remains for host notes and unconverted shelves. Progress is tracked in [docs/roadmap.md](docs/roadmap.md) and recent work in [docs/updates.md](docs/updates.md).

## Design principles

- **A directory is the unit of operation.** Each component owns its files, dependencies, and lifecycle.
- **The component directory is its interface.** Enter a component and run its own `just` recipes. A central CLI is optional, never required.
- **Root coordination stays thin.** The root Justfile forwards named operations or discovers components that implement an operation.
- **Capabilities are declared by behavior.** A component participates in `sync`, `install`, `pull`, or `doctor` by defining that recipe. No central component registry or maintained list.
- **Operations remain explicit.** Pulling dependencies is not installing them. Diagnostics do not silently mutate the host.
- **Keep implementation local.** Components may have different install, uninstall, edit, and sync logic without forcing a common internal framework.

## Intended layout

```text
config/
├── justfile
├── aliases/
│   └── justfile
├── env/
│   └── justfile
├── bash/
│   └── justfile
├── helix/
│   └── justfile
├── apt/
│   └── justfile
└── bootstrap/
    └── justfile
```

This is illustrative. Components are added as needed; the root does not maintain a list of them.

## Operations

The intended command vocabulary is documented in [the architecture guide](docs/architecture.md). In brief:

| Operation | Intent |
|---|---|
| `connect` | Check connectivity to the Internet and the project's hosts; diagnose connectivity failures. |
| `pull` | Fetch dependencies and source material without installing or configuring them. |
| `install` | Apply a component to the current user's environment. |
| `uninstall` | Reverse a component's installation. |
| `doctor` | Diagnose local state and report suggested repairs without silently applying them. |
| `daemon` | Inspect whether managed services are downloaded, installed, running, and healthy. |
| `add` / `new` | Create a component and its initial interface. |
| `edit` | Run a component's custom editing workflow. |
| `rm` | Restore defaults, remove, or archive a component. |
| `update` | Update repository and/or system state, with scope made explicit. |
| `sync` | Reconcile component data and repositories with their remotes. |
| `kindle` | Enroll and bootstrap a host. |

## Using Just

What works today:

- From a directory: `just install`, `just doctor`, and so on: `cd helix && just install`.
- From the root: `just install helix` forwards to `helix/justfile`.
- From the root: `just install .` runs `install` in every directory that has it, five at a time (`JOBS=N` to change), asking once for all the packages they need (`DOTFILES_YES=1` agrees in advance).
- From the root: a bare `just pull` or `just install` lets you choose the directories.
- From the root: `just edit aliases` or `just edit env` opens that component's file in your editor and checks shell syntax after you save. `edit` takes one directory; it has no `.` aggregate.
- `just build` (needs Go 1.24+) builds an optional live status view and picker; without it the output is plain text. `just shell` opens a throwaway Debian 13 container for trying things out.

`sync` and the other operations in the table above are not built yet.

Just is a command runner, not a configuration-management framework. Components own their recipes. The root only coordinates. The architecture guide also records why the central CLI, executable-per-operation interface, and Just module/import approach were rejected, so future changes do not accidentally reintroduce them. See [docs/architecture.md](docs/architecture.md) for discovery, concurrency, Git lifecycle, safety rules, and unresolved decisions.

## Agent guidance

Repository-specific instructions for coding agents are in [AGENTS.md](AGENTS.md).
