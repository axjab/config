# Component and host-environment architecture

## Status and scope

This document records the intended architecture and command model discussed for this repository. It is a design target, not a statement that the existing repository has already been migrated.

The repository currently contains legacy Hostfile and `.dsl/` machinery. Those files document the current tree; they are not architectural constraints. The goal is to reconsider the system around Justfiles and independently operable directories, not to preserve or wrap the old DSL.

The repository's purpose is to deploy personal configuration into the current user's environment. It is not primarily a software package installer and should not be confused with provisioning an entire machine.

## Core model

### A directory is the component

A component is a directory containing the files and behavior needed to manage one concern. Its own Justfile is its interface and its source of operational behavior.

For example:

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

The layout is illustrative, not a required inventory.

A component can define whichever recipes make sense for it. One component may implement `pull`, `install`, `uninstall`, `edit`, and `sync`; another may implement only `install` and `doctor`. There is no requirement that all components expose identical behavior.

The component must work when operated directly from its directory. Root-level convenience must not become a dependency for using it.

### The root is a coordinator, not a framework

The root Justfile provides convenience across components:

- Forward a named operation to one component.
- Apply an operation to all components that implement it.
- Limit concurrency and report failures.
- Keep any shared orchestration small and generic.

Do not add a mandatory central CLI, component registry, manifest, custom dispatcher framework, custom DSL, or Just module/import hierarchy. The user must be able to enter a component directory and operate it directly.

An optional CLI may be added later as a thin shortcut. For example, `environment edit env` could simply invoke the `edit` recipe in the `env` component. It must not contain the business logic or become the only interface.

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
- `just pull .` — pull dependencies for all eligible components.
- `just sync` — run every child component that defines `sync`.
- `just doctor` — run diagnostics for components that define `doctor`.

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

Concurrent output may interleave. If independent readable streams are important, GNU Parallel offers tagged or ungrouped output modes. A terminal progress display is not provided automatically by Just; any richer progress UI should be an explicit choice rather than an assumed feature.

Only parallelize independent work. Serialize operations that mutate shared resources, including package-manager state, the same Git working tree, or the same target files. In particular, do not let multiple component jobs race to commit and push the same repository.

## Command vocabulary and semantics

These names describe intended behavior. They do not imply every component must implement every operation.

### `connect`

Check Internet connectivity and reachability of the project's known hosts (for example, services under `alj.cx`). If connectivity fails, provide useful diagnostics and route troubleshooting through `axjab/host-doctor`.

A connectivity check should not make configuration changes.

### `pull`

Fetch dependencies and source material needed for later operations, without installing or configuring them.

Examples include downloading or refreshing package metadata, bootstrap assets, and host-doctor tooling. The exact dependency is component-specific.

`pull` should make later installation possible offline when the required material has already been fetched. It is not synonymous with `install`.

### `install`

Apply a component to the current user's environment. It should not imply installing the repository as a system package or provisioning the entire machine.

Intended forms:

- `just install` inside a component: operate on that component.
- `just install <component>` at the root: forward to that component.
- `just install .` at the root: operate on all eligible components.
- No component argument in an interactive context may offer a component selection experience.

The design should support Debian and Arch Linux, with OS-specific implementation kept inside the component that owns the behavior.

### `uninstall`

Reverse the component's installation, as far as safely and reliably possible. Each component defines what reversal means. Avoid deleting user data or overwriting user modifications without explicit policy and confirmation.

### `doctor`

Run local diagnostics, using `host-doctor` where appropriate. Report findings and propose repairs. Do not silently install packages, rewrite configuration, or otherwise mutate the host as part of diagnosis. A repair should be a separate, explicit action.

### `daemon`

Inspect lifecycle state for managed services or components: whether required material is downloaded, installed, running, and healthy.

A future daemon may perform background synchronization when it is running and connectivity is available. That is future behavior, not a prerequisite for the basic component model.

### `add` / `new`

Create a new component directory and provide a small wizard or starter structure. The resulting component owns its own Justfile and implementation. Do not require registration in a central manifest.

### `edit`

Run component-specific editing behavior. Examples include quickly editing aliases or environment configuration. The root may forward `just edit aliases`; the component decides what that means.

### `rm`

Provide a deliberate component removal workflow. Depending on the component, this may restore defaults, remove managed links/configuration, or archive the component. Do not assume that deleting the directory is equivalent to uninstalling it.

### `update`

Coordinate repository updates and, where explicitly requested, system updates. Keep these scopes distinguishable. Connecting, pulling Git changes, committing local changes, pushing changes, and running package-manager upgrades are different operations and should not be bundled invisibly.

The precise policy for system upgrades and Git update direction remains to be decided.

### `sync`

Synchronize component data and repositories with their remotes. The intended direction includes fetching remote changes and publishing local changes that belong to the managed repository.

A root `just sync` should discover all child Justfiles that define `sync`, then run those components concurrently when safe. Components without `sync` are not part of the operation.

Git operations that share a working tree must be serialized. A single worker should own commit/push operations for a given repository rather than allowing every concurrent component to race.

### `kindle`

Enroll and bootstrap a host. The intended bootstrap path is a script served from the Hosts of Embers project (eventually `https://hosts.alj.cx/kindle.sh`). Enrollment may establish host identity, connectivity, Tailscale, SSH, and HTTPS access. The exact bootstrap contract belongs with the host-enrollment project and should not be conflated with installing an individual user configuration component.

## Git and background publishing

The desired workflow discussed is that changes made through managed operations are committed and a background job is initiated to publish them.

This requires explicit boundaries:

- Commit only changes belonging to the managed repository or operation.
- Never stage unrelated user changes merely because an operation ran.
- Do not create empty commits for operations that changed nothing.
- Do not let parallel component jobs concurrently mutate the same Git index or push the same branch.
- Use one serialized publisher/worker per repository, with retry behavior when offline.
- Report whether a change was committed, queued for publishing, pushed, or left pending. Do not report a push as successful before it succeeds.

The exact trigger, queue, worker, conflict policy, and whether every operation should enqueue a push are not yet specified. Do not invent or silently implement them.

## Safety and implementation constraints

- No silent installs or configuration changes.
- Diagnostics should be read-only; repairs should be explicit.
- Explain commands that change authentication, services, mounts, networking, or container behavior before applying them.
- Prefer one verifiable step at a time for risky host changes.
- Components must not require access to unrelated private directories or credentials.
- Keep deployment credentials out of agent-readable configuration.
- Do not bind host services to all external interfaces by default.
- Keep component logic local; share only genuinely common primitives.
- Prefer a small number of understandable shell commands over a custom framework.
- Preserve the distinction between user configuration deployment and whole-host provisioning.

## Open decisions

These were raised but not finalized:

1. Exact root Justfile implementation and supported Just version.
2. Whether aggregate discovery should inspect only immediate child directories or support opt-in deeper nesting.
3. Whether to use GNU Parallel or `xargs -P`, and the default job limit/output mode.
4. How to handle a component whose recipe requires arguments during aggregate execution.
5. Exact meaning and direction of `update`.
6. Git commit policy, background queue/worker design, conflict handling, and offline retry.
7. Exact daemon behavior and whether it reconciles automatically or only reports state.
8. Exact host enrollment contract with Hosts of Embers.

Do not treat open decisions as settled implementation requirements.
