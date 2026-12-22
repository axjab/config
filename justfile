# Root coordinator. Components own their behavior in <component>/justfile;
# this file only forwards to them or discovers them. See docs/architecture.md.

# List the root recipes (default when running `just` with no arguments)
help:
    @just --justfile {{ quote(justfile()) }} --list
