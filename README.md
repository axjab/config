# Environment configuration

Personal configuration and host-environment tooling, organized around independently operable components.

This repository is currently named **dotfiles**, but its scope has grown beyond traditional dotfiles: it contains user configuration, package definitions, host setup, scripts, and system-level integration. Alternative repository names and descriptions are collected in [docs/repo-names.md](docs/repo-names.md).

> **Architecture status:** The Justfile-based design in [docs/architecture.md](docs/architecture.md) is the intended direction discussed for this repository. It is a design, not a claim that the current tree has already been migrated. The existing tree still contains legacy Hostfile and `.dsl/` tooling.

## Design principles

- **A directory is the unit of operation.** Each component owns its files, dependencies, and lifecycle.
- **The component directory is its interface.** Enter a component and run its own `just` recipes. A central CLI is optional, never required.
- **Root coordination stays thin.** The root Justfile forwards named operations or discovers components that implement an operation.
- **Capabilities are declared by behavior.** A component participates in `sync`, `install`, `pull`, or `doctor` by defining that recipe. No central component registry or maintained list.
- **Operations remain explicit.** Pulling dependencies is not installing them. Diagnostics do not silently mutate the host.
- **Keep implementation local.** Components may have different install, uninstall, edit, and sync logic without forcing a common internal framework.

## Intended layout

```text
environment/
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

The intended interface is local and composable:

- From a component directory: `just install`, `just edit`, `just sync`.
- From the repository root: `just install aliases` forwards to the component's Justfile.
- From the repository root: `just install .` applies all eligible components.
- From the repository root: `just sync` discovers child Justfiles that define `sync` and runs them concurrently.

Just is a command runner, not a configuration-management framework. Components own their recipes. The root only coordinates. The architecture guide also records why the central CLI, executable-per-operation interface, and Just module/import approach were rejected, so future changes do not accidentally reintroduce them. See [docs/architecture.md](docs/architecture.md) for discovery, concurrency, Git lifecycle, safety rules, and unresolved decisions.

## Agent guidance

Repository-specific instructions for coding agents are in [AGENTS.md](AGENTS.md).
