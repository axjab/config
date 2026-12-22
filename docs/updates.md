# Updates for the user

Running communication log: current work, completed commits, next steps, and
open questions. Newest first.

## 2026-12-22 — directory classes

- Added explicit directory classes in [../CONTEXT.md](../CONTEXT.md):
  components are immediate child directories with a `justfile`; workspace
  support is `_templates/`, `_tools/`, `docs/`, `tests/`, `tools/`, `zzz/`;
  the rest are legacy/unconverted shelves.
- Kept configuration components at the top level: distinction is dynamic
  (`justfile` presence), not a manifest or `components/` wrapper.
- Expanded roadmap Next to include all legacy/unconverted shelves awaiting an
  owner decision.

## 2026-12-22 — ICM entry router

- Rewrote [../AGENTS.md](../AGENTS.md) as a small routing entry file with a
  request-to-destination table and no payload.
- Added [../CONTEXT.md](../CONTEXT.md) for the component shelf and deliberate
  ICM deviations, plus [workflow.md](workflow.md),
  [component-requests.md](component-requests.md), the
  [config-component template](../_templates/config-component/justfile), and
  [../_tools/links.py](../_tools/links.py).
- Added `CLAUDE.md` and `GEMINI.md` one-line pointers to `AGENTS.md`.
- Routed prompts identified so far: component population, roadmap work,
  workflow policy, root/justfile behavior, architecture decisions, status
  updates, manual test suites, docs/naming, and plain questions/investigations.
- Verified `python3 -I _tools/links.py` passes and the template justfile
  parses (`just --summary`).

## 2026-12-22 — herdr validation

- `herdr` `edit` and `doctor` now use `herdr config check` when the binary is
  available, falling back to `python3` `tomllib` validation.
- `doctor` fails when `HERDR_CONFIG_PATH` points at a different file than
  `~/.config/herdr/config.toml`, matching the `GH_CONFIG_DIR` check in `gh`.
- Added a drafted test for the override; verified against the installed
  `herdr` binary and invalid TOML.

## 2026-12-22 — status and help cleanup

- Corrected the root help usage line to describe optional directories, one-dir
  `edit`, and the bare `pull`/`install` picker.
- Clarified README status and moved the remaining legacy-directory decision to
  the roadmap's Next item: `timewarrior`, `ly`, `prompt`, `charm`, `server`.
- Verified the updated help text directly (`just` output and check).

## 2026-12-22 — herdr component

- Populated [herdr/config.toml](../herdr/config.toml) from the host's
  `~/.config/herdr/config.toml`.
- Added [herdr/justfile](../herdr/justfile): links `config.toml` into
  `~/.config/herdr`, refuses foreign targets, validates TOML syntax in `edit`
  and `doctor` when `python3` has `tomllib`, and warns when `herdr` is absent.
- Recorded the new component-request route in `AGENTS.md`: populate the
  component and write its justfile directly, using informative placeholders
  for unknown subcommands.
- Drafted herdr tests and manual checks in `docs/manual-testing.md`; verified
  install, doctor, edit validation, uninstall, and foreign-target refusal in a
  temporary HOME.

## 2026-12-22 — build preflight

- `just build` now checks for Go before building `tools/run`: missing Go or
  Go older than 1.24 exits with a clear message that `pull` and `install` still
  work with plain output.
- Added tests in `tests/test_root.sh` for missing and old Go; verified the two
  preflight cases in isolation. The full root suite timed out at 300s before
  reaching them (pre-existing hang in this environment), so it was not counted
  as a pass.

## 2026-12-22 — ble component

- Added config-only `ble` component: links `ble/rc` to `~/.blerc`, warns in
  `doctor` if ble.sh is not installed, and adds `edit` with bash syntax check.
- Removed the stale `gotmpl` loose end from the roadmap: `helix/lang.toml`
  already points at the working `ngalaiko/tree-sitter-go-template` fork and
  `tools/container/Dockerfile` repeats the override.
- Drafted ble tests in `tests/test_components.sh` and manual checks in
  `docs/manual-testing.md`. All ble cases pass; only the three pre-existing
  fake-`pacman` Arch failures remain in the component suite.

## 2026-12-22 — loose ends cleanup

- Aligned `HELIX_RUNTIME` in [env/env.tmpl](../env/env.tmpl) with the helix
  component: it now points at `${XDG_CONFIG_HOME:-$HOME/.config}/helix/runtime`
  instead of `/data/helix`.
- Removed leftover files `bash/rc.old`, `claude/statusline.sh.bak`, and
  `starship/old.toml`.
- Kept [zzz/](../zzz/) for now (`aichat.tar`, `timewarrior.tar`,
  `yubikeys.yml`); needs your decision on keep/archive/remove.
- Manual checks for the latest components are in
  [manual-testing.md](manual-testing.md).

### Working tree notes

- `Hostfile` and `bash.d` still have uncommitted changes in the working tree:
  the `timewarrior` `Link` line is removed and the `bash.d` symlink is deleted.
  I left them untouched; tell me if they should be committed as the end of the
  Hostfile Link migration.

### Recently completed

- `gh`, `glow`, `jrnl`, and `claude` config components (`46b21ec`).
- Root `edit` forwarding and `aliases`/`env` components (`b1026fc`).
- Root help lists recipes in source order (`9f3ce3c`).

### Open roadmap decisions

- Git lifecycle (commit after operations + background publisher).
- `connect`, `update`, `sync`, `purge`, `add`/`new`, `rm`, `daemon`, `kindle`,
  and the optional CLI shortcut.
- Remaining legacy config directories (`ly`, `prompt`, `charm`, `server`) are
  not yet mapped into the component model.
