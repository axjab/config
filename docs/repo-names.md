# Repository name candidates

The repository has grown beyond traditional dotfiles. It contains user configuration alongside package definitions, host setup, scripts, and system integration. A better name should describe the managed environment without implying that this is a full operating-system distribution or an opaque configuration-management framework.

| Candidate | Repository description |
|---|---|
| **environment** | Personal environment configuration and tools for deploying, maintaining, and synchronizing a user's setup across hosts. |
| **host-environment** | User configuration and host-environment components, each independently managed through its own Justfile. |
| **habitat** | A portable collection of personal configuration, dependencies, and host setup components. |
| **workstation** | Personal workstation configuration, setup components, and maintenance workflows. |
| **host-config** | Modular user and host configuration with per-component install, update, and sync operations. |
| **system-environment** | Configuration and supporting tools that shape a consistent user environment across Linux hosts. |
| **environment-kit** | A modular kit for setting up and maintaining a personal Linux environment. |
| **homebase** | Personal configuration and environment tooling shared across machines. |
| **setup** | Reusable configuration and setup components for personal Linux systems. |
| **config** | Personal configuration, deployment recipes, and host integration tools. |

## Decision

**`config`** was chosen as the repository name. It immediately communicates the repository's purpose on GitHub, stays short to type (`~/src/config`), and matches existing conventions (`~/.config`, `git config`).

GitHub description:

- `config`: “Personal configuration, deployment recipes, and host integration tools.”

The local checkout has been renamed to `config`. Existing runtime identifiers (`DOTFILES_YES`, `dotfiles-packages.lock`, `~/.local/state/dotfiles/`) and the `tools/run` badge/module still use `dotfiles` until renamed separately; the Git remote still needs to be updated once renamed on GitHub.

### Earlier recommendation

Earlier notes favored **`environment`** (or **`host-environment`** for cross-host specificity) as a broader label covering configuration, dependencies, and host integration. Those candidates are kept in the table above for reference.
