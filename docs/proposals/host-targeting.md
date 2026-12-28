# Proposal: declarative component targeting for hosts

Status: **planned, not implemented**. Current behavior is the per-host denylist in
[root `exclusions`](../../exclusions) parsed by `tools/host-exclude.sh`.

## Why this exists

The current file maps a hostname to component names to skip:

```text
forge omp
```

That is sufficient for the first case, but it does not age well:

- Every new host repeats the same exclusions unless it is added to every
  relevant line.
- It cannot express positive intent such as "install the desktop-only
  components on desktop machines".
- It cannot describe a machine by role or capability (`desktop`, `laptop`,
  `server`, `work`, `arch`, `debian`, `has-gui`).
- It is all-or-nothing per hostname; conditions such as distro, OS, architecture
  or an environment fact have no place.
- Renaming a host silently changes which components run.

The goal is a small, inspectable targeting model that supports host tags,
condition-based checks, and combinations of the two without becoming a central
manifest, a custom DSL, or a framework.

## Design constraints

From [architecture.md](../architecture.md):

- A component remains independently operable from its directory.
- The root stays a thin coordinator and discovers components dynamically.
- No required component registry or generated central inventory.
- No arbitrary code or custom DSL for deciding what runs.
- Selection must be deterministic and explainable before any mutation.

## Proposed model

### 1. Host facts and tags

Separate facts from policy.

**Facts** are read when the root runs:

- hostname (`hostname -s`, or an explicit override for testing)
- OS and architecture (`uname -s`, `uname -m`)
- distro (`/etc/os-release` where present)
- optional explicit facts/tags from the current environment for cases that
  cannot be inferred safely

**Tags** are declarations about a host or machine role: `desktop`, `laptop`,
`server`, `work`, `gui`, `gpu`, `wm`, etc. A host can also get tags from
conditions, for example a `gui` tag when a graphical session is present.

Tags are stable metadata owned by the repository. Dynamic facts are evaluated at
command time and are visible in the explanation output.

### 2. Component selectors

Each component has a selector deciding whether it applies to the current host.
A selector is a small boolean expression over atoms:

```text
host(forge)
tag(desktop)
tag(gui)
not tag(server)
os(linux)
distro(debian)
arch(x86_64)
exists(/etc/...)
command(niri)
```

Operators: `not`, `and`, `or`, parentheses. There is no shell evaluation, no
command substitution, and no arbitrary predicate.

Illustrative selectors:

```text
omp     host(forge) ? exclude : include   # or: not host(forge)
niri    tag(gui) and os(linux)
apt     distro(debian) or distro(ubuntu)
server  tag(server)
```

The exact surface syntax is an open question below; the semantic requirement is
that the expression is a pure boolean over declared tags and read-only facts.

### 3. Where the selector lives

Two viable layouts:

**Central target file (recommended default):** one declarative file at the root
maps selectors to components or tags. This gives one place to inspect the whole
policy, keeps component Justfiles free of deployment policy, and avoids making
every component learn a metadata format.

**Component-local metadata (optional alternative):** each component owns an
`applies` declaration next to its Justfile. This fits component independence
but scatters host policy and adds metadata to every component.

The root must continue to work without any declaration: a component with no
selector defaults to **included**. That preserves the current behavior and
keeps dynamic discovery intact.

### 4. Evaluation and precedence

Recommended semantics:

1. Evaluate the selector for every discovered component.
2. Aggregate operations (`pull`, `install`, `uninstall`, `doctor`, `sync`) run
   only applicable components; pickers and expected-directory lists show only
   applicable ones or mark skipped entries with a reason.
3. Naming a component explicitly follows the existing exclusion rule: refuse
   with an explanation unless the override is requested
   (`DOTFILES_INCLUDE_EXCLUDED=1` or an explicit `--force`).
4. Unknown tags/facts are a hard error, not a silently false condition.
5. A host assertion override (for tests and dry runs) is required, for example
   `DOTFILES_HOST` plus explicit facts, so tests never depend on the real
   machine.

The selector evaluator is a single small shell helper. It should expose:

- list applicable components for the current facts;
- check one component;
- explain the result, showing facts, evaluated atoms and the deciding branch.

A `just targets` or `just doctor --explain` view can show what applies and why.

### 5. Example combined policy

```text
# host tags
tags forge       desktop arch work
tags laptop      laptop work
tags attic       server debian headless

# conditional tags
tag gui          when exists(/run/user/1000/wayland-0)
tag debian       when distro(debian)

# component selectors
omp        host(forge)          # only forge
niri       tag(gui) and os(linux)
apt        tag(debian)
kindle     tag(server)
server     tag(server)
```

This illustrates the intended expressiveness only; it is not a proposed
file format.

## Migration

1. Keep the current `exclusions` file and `tools/host-exclude.sh` unchanged
   until this proposal is accepted.
2. Give the new model an equivalent for `forge omp` and prove that existing
   aggregate behavior and explicit-name refusal remain identical.
3. Migrate `exclusions` entries into the chosen representation and keep a
   compatibility reader or a one-time migration path.
4. Add tests for tag matching, condition matching, combined expressions,
   explanation output, unknown atoms and override behavior.
5. Update [architecture.md](../architecture.md), the README, manual checks and
   the roadmap when implemented.

## Open questions

- Should policy live in one central target file or in per-component metadata?
- What file format should be used (simple line-based parse, TOML, or another
  format already used in the repository)?
- Which dynamic facts are allowed, and which should be captured as tags so
  results are reproducible across shells?
- Should untagged components be included by default (current behavior), or
  should explicit tags be required for certain operations?
- What is the exact syntax for conditional tags and component selectors?
- Should explicit names bypass selectors by default, or remain refused as they
  are with `exclusions` today?
- How should `pull`, `install`, `uninstall`, `doctor` and `sync` differ for a
  skipped component on a host?
