# Component requests - populate or convert one component

Contract for requests such as "populate `<name>` with my host's configuration" or "write its justfile". Write the justfile as part of the request; do not wait for a separate ask.

## Inputs

- Working (this request): user-provided host configuration for `<component>`
- Reference (every run): [architecture.md](architecture.md), [workflow.md](workflow.md), [config-component template](../_templates/config-component/justfile)
- Reference (every run): neighboring component justfiles such as `herdr/justfile`, `gh/justfile`, `glow/justfile`

## Process

1. Inspect `<component>/` if it exists and compare with neighboring component patterns; do not overwrite unrelated files.
2. Copy the host configuration into `<component>/`; keep secrets out of tracked files.
3. Start with `just add <name> <config-file>`, which copies the template, or adapt a sibling justfile. Set the component/config path and implement the lifecycle recipes whose behavior is known.
4. If a subcommand's behavior is unknown, add an informative placeholder recipe instead of guessing or silently omitting it.
5. Add drafted tests to [tests/test_components.sh](../tests/test_components.sh), manual checks to [manual-testing.md](manual-testing.md), and update [roadmap.md](roadmap.md) and [updates.md](updates.md).
6. Run only small static checks in coding mode; execute the component tests at the milestone checkpoint as described in [workflow.md](workflow.md).

## Outputs

- `<component>/...` configuration files and `justfile`
- drafted tests, manual checks, and roadmap/update entries

## Check

- `just --justfile <component>/justfile --summary` lists the intended interface.
- Tests cover install, foreign-target refusal, uninstall, health, and edit when present; execute them at the checkpoint.
- `docs/updates.md` records the result and any open questions.
