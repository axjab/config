# Workflow and checks

Modes, testing cadence, and documentation rules for work in this repository.

## Work modes

Work proceeds in two modes, separated by a milestone checkpoint.

- **Coding mode:** Implement a milestone: one coherent vertical slice with explicit acceptance criteria and a bounded blast radius, not a feature count. Draft tests as actual test files or concrete deterministic cases, including edge and failure cases, but do not run the test suite repeatedly. Very fast static checks (syntax or typecheck, roughly under a second) may run after edits to catch errors early; they are not test runs.
- **Testing mode:** Pause feature work at the checkpoint. Finalize the drafted tests and run the narrowest relevant tests once. Fix failures, rerunning only the failing test after each fix, then rerun the milestone batch once at the end. Run the full suite only when shared or core contracts changed. Do not begin the next milestone until testing mode passes or remaining failures are reported explicitly. Prepare a manual test suite for the user with concrete commands and observable expected outcomes, validated through observation.

Choose milestones large enough to avoid repeated runs but small enough that failures stay attributable. Keep drafted tests executable and deterministic so testing mode does not reconstruct intent.

## Engineering checks

- Explain non-obvious commands and test the exact behavior being changed.
- Validate Just syntax against the installed Just version.
- For concurrency, preserve child exit statuses and bound parallelism. Be explicit about interleaved output and shared-resource conflicts.
- Do not claim the architecture is implemented until the corresponding files and behavior exist and have been tested.
- Manual checks live in [manual-testing.md](manual-testing.md); automated checks live in [../tests/](../tests/).

## Documentation

Keep [README.md](../README.md) concise and oriented toward the repository's purpose and current status. Put detailed architecture and lifecycle semantics in [architecture.md](architecture.md). Track what is built and what is next in [roadmap.md](roadmap.md), updated in the same commit that finishes, starts, adds, or drops an item. Keep alternative repository names and paired descriptions in [repo-names.md](repo-names.md). Keep [updates.md](updates.md) as the running communication log for the user: current status, completed commits, next steps, and open questions. Update documentation when an architectural decision changes.
