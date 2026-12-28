# config

Personal configuration and host-environment tooling: independently operable component directories, each with its own Justfile. The root Justfile only coordinates. Start with [docs/repository.md](docs/repository.md).

## Where things live

| Path | Role |
|---|---|
| [docs/repository.md](docs/repository.md) | repository map and deliberate ICM deviations |
| `<component>/justfile` | component behavior and local contract; read its header first |
| [docs/architecture.md](docs/architecture.md) | architecture, command semantics, safety constraints, decisions |
| [docs/roadmap.md](docs/roadmap.md) | done, next, planned, and decisions needed, in order |
| [docs/updates.md](docs/updates.md) | running communication log for the user; update at every milestone |
| [docs/workflow.md](docs/workflow.md) | coding/testing modes, manual checks, documentation rules |
| [docs/component-requests.md](docs/component-requests.md) | contract for populating or converting a component |
| [`_templates/config-component/`](_templates/config-component/) | starter copied for a new config-only component |
| [docs/manual-testing.md](docs/manual-testing.md) | copy-paste manual checks and observable expectations |
| [tests/](tests/) | offline tests for the root and components |
| [tools/](tools/) | optional status UI, root tool scripts and container tooling |
| [`_tools/`](_tools/) | routing check scripts such as `links.py` |

## Route by request

| If the user asks to | Read / edit | Finish with |
|---|---|---|
| populate a component from host config or write its justfile | [component requests](docs/component-requests.md), [template](_templates/config-component/justfile), target `<component>/` | host files, justfile, drafted tests, [updates](docs/updates.md) |
| continue roadmap work or implement a milestone | [roadmap](docs/roadmap.md), relevant component | code and drafted tests; run at checkpoint; update roadmap and updates |
| change workflow, testing policy, or AGENTS | [workflow](docs/workflow.md) | update workflow; keep this file a router |
| reorder or fix Justfile/root help behavior | root `justfile`, [tests/test_root.sh](tests/test_root.sh), [architecture](docs/architecture.md#what-the-root-justfile-does-today) | behavior, test, and updates entry |
| make or record an architecture decision | [architecture](docs/architecture.md), [roadmap](docs/roadmap.md) | record decision and status |
| ask for strategy evaluation or an honest comparison | relevant contracts and repo state | answer in chat; if accepted, record the policy in [workflow](docs/workflow.md) or architecture |
| ask for status or "keep me updated" | [updates](docs/updates.md) | newest-first entry with commits and open questions |
| ask for a manual test suite or validation | [manual testing](docs/manual-testing.md), [workflow](docs/workflow.md) | concrete commands and observable outcomes |
| rename or discuss repository naming | [repo names](docs/repo-names.md) | update only if the decision changes |
| ask a question or investigate ("are you able", "is this necessary", "why") | relevant contract or source | answer with evidence; edit only if asked |

## Rules

- Keep this file a router: put payload in its destination and link to it.
- Read [README.md](README.md), [docs/repository.md](docs/repository.md), and [docs/architecture.md](docs/architecture.md) before architectural changes.
- Update [docs/updates.md](docs/updates.md) whenever a milestone lands or the user asks to be kept up to date.
