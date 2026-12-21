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

## Recommendation

**`environment`** is the strongest general-purpose name.

It is short, broad enough to cover configuration, dependencies, and host integration, and does not overstate the repository as a full provisioning system. Its main drawback is that it is generic and may be less distinctive in search results.

If a more descriptive name is preferred, use **`host-environment`**. It makes the cross-host purpose explicit while still covering more than dotfiles.

Possible GitHub descriptions:

- `environment`: “Personal environment configuration and tools for deploying, maintaining, and synchronizing a user's setup across hosts.”
- `host-environment`: “Modular user configuration and host-environment tooling, independently managed through Justfiles.”

These are naming proposals only. The repository has not been renamed.
