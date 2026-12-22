# Agent instructions

## Repository purpose

This repository manages personal configuration and related host-environment tooling. Its intended outcome is to deploy configuration into the current user's environment; it is not simply a package installer or an automatic whole-host provisioning framework.

Read [README.md](README.md) and [docs/architecture.md](docs/architecture.md) before making architectural changes.

## Architecture direction

- A component directory is the unit of operation and owns its own files and behavior.
- When the user asks to populate a component from their host configuration, read the host files into the component and write its justfile without waiting for a separate request.
- If a component subcommand's behavior is unknown while drafting its justfile, add an informative placeholder recipe instead of guessing or omitting it.
- Each component should be directly operable from inside its directory.
- Each component's Justfile is its local interface.
- The root Justfile is only a thin coordinator: forward a named recipe or discover child Justfiles that implement an operation.
- Components opt into operations by defining recipes such as `pull`, `install`, `uninstall`, `doctor`, `edit`, and `sync`.
- Aggregate operations should discover recipes dynamically. Do not maintain a central list of component names.
- Just is the command runner. Do not introduce a custom DSL, mandatory central CLI, manifest/registry, framework, or Just module/import architecture without an explicit request.
- Do not revive rejected designs: central dispatcher/mandatory CLI, executable-per-operation files as a second interface, or statically declared Just modules/imports for component discovery. See the decision history in `docs/architecture.md`.
- An optional CLI may be a thin alias to existing component recipes; it must not own business logic.

## Current tree versus target design

The current repository still contains legacy Hostfile and `.dsl/` machinery. The Justfile-based architecture is a target design documented in `docs/architecture.md`, not necessarily implemented yet.

Do not assume the legacy implementation must be preserved or wrapped. Do not delete or migrate it as a side effect of unrelated work. When asked to implement the new design, make the migration explicit and incremental.

## Operational semantics

- `pull` fetches prerequisites; it does not install or configure them. `pull .` aggregates component prerequisites; it does not update the root repository checkout.
- `install` applies a component to the current user's environment.
- `uninstall` reverses component installation carefully.
- `doctor` diagnoses and reports; it does not silently repair.
- `sync` discovers and synchronizes components that define `sync`.
- `connect` checks connectivity and reports useful diagnostics.
- `update` must keep repository updates and system package upgrades distinguishable.
- `kindle` concerns host enrollment/bootstrap, not ordinary component installation.

A component need not implement every operation. Aggregate execution should skip components that do not define the requested public recipe. Components selected for aggregate execution should support invocation without required arguments.

## Safety requirements

- Never silently install packages, change configuration, enable services, alter authentication, mount filesystems, or change network/container behavior.
- Ask before making consequential changes unless the user explicitly authorized that exact change.
- Explain what a command changes, whether it persists, and how to reverse it when relevant.
- Keep diagnostics read-only; make repairs explicit.
- Do not overwrite user data or stage unrelated working-tree changes.
- Do not create empty Git commits.
- Managed repository changes should be validated, committed without unrelated working-tree changes, and queued for background publication. Host-only operations do not get empty commits. The hook/worker mechanism remains undecided.
- Do not run concurrent Git mutations against the same working tree. A single serialized worker should own commit/push operations for a repository.
- Do not claim a background push succeeded until it has actually succeeded.
- Protect credentials and private host details. Never add secrets to tracked files.
- Avoid granting agents access to unrelated human home directories or deployment credentials.

## Engineering preferences

- Keep the design small and understandable.
- Prefer direct shell and Just recipes over custom abstractions.
- Avoid overengineering, duplicated orchestration layers, and speculative infrastructure.
- Explain non-obvious commands and test the exact behavior being changed.
- Validate Just syntax against the installed Just version.
- For concurrency, preserve child exit statuses and bound parallelism. Be explicit about interleaved output and shared-resource conflicts.
- Do not claim the proposed architecture is implemented until the corresponding files and behavior exist and have been tested.

## Work modes

Work proceeds in two modes, separated by a milestone checkpoint.

- **Coding mode:** Implement a milestone: one coherent vertical slice with explicit acceptance criteria and a bounded blast radius, not a feature count. Draft tests as actual test files or concrete deterministic cases, including edge and failure cases, but do not run the test suite repeatedly. Very fast static checks (syntax or typecheck, roughly under a second) may run after edits to catch errors early; they are not test runs.
- **Testing mode:** Pause feature work at the checkpoint. Finalize the drafted tests and run the narrowest relevant tests once. Fix failures, rerunning only the failing test after each fix, then rerun the milestone batch once at the end. Run the full suite only when shared or core contracts changed. Do not begin the next milestone until testing mode passes or remaining failures are reported explicitly. Prepare a manual test suite for the user with concrete commands and observable expected outcomes, validated through observation.

Choose milestones large enough to avoid repeated runs but small enough that failures stay attributable. Keep drafted tests executable and deterministic so testing mode does not reconstruct intent.

## Documentation

Keep README.md concise and oriented toward the repository's purpose and current status. Put detailed architecture and lifecycle semantics in `docs/architecture.md`. Track what is built and what is next in `docs/roadmap.md`, updated in the same commit that finishes, starts, adds or drops an item. Keep alternative repository names and paired descriptions in `docs/repo-names.md`. Update documentation when an architectural decision changes. Keep [docs/updates.md](docs/updates.md) as the running communication log for the user: current status, completed commits, next steps, and open questions.
