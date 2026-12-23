# Planned commands

Placeholders for commands that are agreed in principle but not built. Each one
exists as a root recipe that explains itself, changes nothing and exits 1
(`tools/planned.sh`). Nothing here is a settled design; status and order live
in [roadmap.md](roadmap.md).

When one is built, replace its recipe, remove its section here and its line in
`tools/planned.sh`, and record the behavior in
[architecture.md](architecture.md).

## kindle

Enroll and bootstrap a host: identity, Tailscale, SSH and HTTPS access.

- Known: it is meant to be served from `https://hosts.alj.cx/kindle.sh` and run
  after `install`. An earlier draft is [../kindle.sh](../kindle.sh), which has
  known issues listed at its top. The placeholder does not run it.
- Waiting for: the server.
- Open: what the enrollment contract with Hosts of Embers is; what must work
  before a host has any credentials; how a failed enrollment is undone.

## server

Provision a server, as opposed to a personal machine.

- Known: [../server/recipe.dsl](../server/recipe.dsl) is a draft of the steps
  (users, SSH hardening, firewall, updates, VPN). It is not runnable. The
  directory stays unchanged until the design discussion.
- Open: whether this belongs in this repository; whether it runs on the server
  or from a client; how to avoid locking yourself out of SSH; which steps are
  safe to repeat.

## purge

Remove what `uninstall` deliberately keeps, such as helix grammars, tldr pages
and the host-doctor clone.

- Open: whether each component defines its own `purge` recipe; how to confirm;
  whether logs, state and backups count.

## upgrade

Upgrade system packages. It was part of `update` in the Hostfile and is kept
apart from `pull` and `sync`, because it carries different risks.

- Open: whether it covers only apt and pacman or also `pipx` and Go tools.

## cli

A standalone command, to be discussed. The owner's direction (2026-12-22):

- It is not only a shortcut but an extension. A shell alias is not enough,
  because other users and non-interactive scripts could not use it.
- Everything is bundled, so it is portable and does not depend on an existing
  configuration directory. It could create its own.
- Open: its name; its language and how it is distributed (the `apt.alj.cx`
  repository is one candidate); whether it embeds `just` or replaces it; how a
  bundled copy and a checkout stay in step.
- Conflict to resolve: [architecture.md](architecture.md) rejects a CLI that is
  required or holds business logic. Components must keep working without it
  unless that decision is changed.
