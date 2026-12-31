# config - repository map

One job: manage personal host configuration as independently operable component directories. The repeating unit is a component, not a numbered pipeline; this repository is a shelf of components under a thin root Justfile coordinator.

## Layout

| Path | What it holds |
|---|---|
| `<component>/` | one component's files and its `justfile` interface |
| root `justfile` | coordinator: forward one component or discover an aggregate |
| [docs/](CONTEXT.md) | factory: architecture, roadmap, updates, workflow, manual checks, history |
| [`_templates/`](../_templates/) | blank starters; a new config component copies [config-component/](../_templates/config-component/) |
| [tests/](../tests/) | automated checks for the root and components |
| [tools/](../tools/) | optional Go status view, root scripts including bootstrap `install.sh`, and throwaway container; [saved ask forms](../tools/forms/README.md) |
| [`_tools/`](../_tools/) | workspace scripts such as `links.py` |

Legacy material is archived under [`.old/`](.old/), including the old `Hostfile`; unconverted shelves such as `server/` remain for reference. Do not delete or migrate archived or unconverted material as a side effect of unrelated work.

## Directory classes

| Class | Identification | Examples | Rule |
|---|---|---|---|
| Component (config directory) | immediate child with `justfile` | `herdr/`, `gh/`, `helix/`, `shell/` | participates in root forwarding/aggregation; discovers dynamically by `justfile` |
| Workspace / factory | support or reference, not a component | `_templates/`, `_tools/`, `docs/`, `tests/`, `tools/`, `zzz/` | not an aggregate target; route through [AGENTS.md](../AGENTS.md) |
| Legacy / unconverted shelf | no `justfile`, not workspace support | `server/` | not discovered; convert, archive, or drop only by explicit decision; leave `server/` alone until its design discussion |

Configuration directories are distinguished by behavior (`justfile` presence), not by a central list or manifest. Do not move components under a top-level `components` wrapper just to label them; their top-level paths are part of local operation and tests.

## Component contract

Each active component:

- owns its files and its `justfile`;
- defines only the lifecycle recipes it needs (`pull`, `install`, `uninstall`, `health`, `edit`, `sync`);
- supports invocation without required arguments when selected by an aggregate;
- states its purpose and recipes in the `justfile` header;
- checks itself through `health` (the root exposes `just doctor`, which forwards to it) and the drafted tests in [tests/](../tests/).

Status lives in [roadmap.md](roadmap.md), with the newest user communication in [updates.md](updates.md).

## Deliberate ICM deviations

- No numbered stage folders: the work is a component shelf, not a pipeline.
- Component contracts live in each `justfile` header rather than a separate `CONTEXT.md` per component until one outgrows a screen.
- `docs/` is the factory; there is no `_shared`. Copyable starters live in `_templates/`.
