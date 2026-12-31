# config

My host configuration, broken into small self-contained directories. Each one
knows how to install itself, check itself, and remove itself; the root
`justfile` just points `just` at the right directory.

The goal is simple: make setting up a machine (another laptop, an Arch box, or
a headless server) close to brain-dead easy. Clone it, run `just install .`,
and the pieces apply themselves. Components handle their own Debian/Arch
differences, so the same checkout travels from host to host.

## Set up a new host

On a fresh machine, from an empty directory, run the installer. It clones this
repository into the current directory and installs the native `just` binary
into `~/.local/bin`:

```sh
curl -fsSL \
  https://raw.githubusercontent.com/axjab/config/master/tools/install.sh | bash
```

The installer checks with you first when you are at a terminal. Set
`TARGET_DIR` or `JUST_BIN_DIR` if you want a different clone location or
`just` install path. Then apply the configuration:

```sh
just install .
```

## Day-to-day use

From the repository root:

```sh
just install <component>   # one component, e.g. `just install helix`
just install .             # every component that implements install
just pull .                # update this repository, then fetch prerequisites
just push                  # publish this repository's commits
just sync                  # pull ., component syncs such as gopass, then push
just doctor                # read-only checks for every component (alias: health)
just doctor <component>    # read-only checks for one component
just uninstall <component> # reverse an install
just edit <component>      # edit a component's config, then offer to commit it
just edit helix lang.toml  # name the file when a component has several
just daemon                # hourly background sync: status, start or stop (draft)
just connect               # read-only internet and host reachability check
just upgrade               # explicit OS package upgrade (asks first)
```

A bare `just install` or `just pull` opens the directory picker. `install .`
asks once before installing missing packages; set `DOTFILES_YES=1` to agree in
advance and `JOBS=N` to change the default concurrency of 5.

Each component can also be run directly:

```sh
cd helix && just install
```

`just build` (Go 1.24.2+) builds the optional status view, picker and
width-aware, Charm-styled help formatter; `just shell` opens a throwaway
Debian 13 container. On a terminal, `just` wraps its recipe list to the
terminal width (with a badge header and palette) when that helper is built;
otherwise it prints just's own listing.

## What's in here

- `<component>/`: files and `justfile` for one concern; a directory becomes a
  component by having a `justfile`.
- `justfile`: points `just` at one component, or discovers the components that
  implement an operation.
- `exclusions`: host-specific component exclusions, one host per line:
  `host component [component...]`; aggregate operations skip them on that host.
- `docs/`: [architecture](docs/architecture.md),
  [roadmap](docs/roadmap.md), [updates](docs/updates.md), and working rules.
- `tests/`: offline tests; `tools/`: optional status view and container.
- Legacy material is archived under `docs/.old/`, including the old `Hostfile`
  and earlier prompt specifications; the earlier `kindle.sh` draft lives in
  `docs/kindle.sh`.

Agent routing and repository rules live in [AGENTS.md](AGENTS.md).
