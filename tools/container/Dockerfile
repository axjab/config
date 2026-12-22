# Disposable Debian 13 box for trying this repo's recipes. Run via `just shell`.
#
# The repo is mounted read-only at /src, so recipes run against it but can
# only change the container: its home directory, packages and the rest are
# discarded when the shell exits. The user `tester` has sudo (password: test).
FROM debian:trixie-slim

# just runs the recipes; vim is the editor. git, ca-certificates and g++
# let the helix component fetch and build tree-sitter grammars once hx is
# added with `sudo apt-get install hx`. Package lists are kept so
# `sudo apt-get install` works without `apt-get update`.
RUN apt-get update \
    && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
        sudo just vim git ca-certificates g++ less \
    && useradd --create-home --shell /bin/bash --groups sudo tester \
    && echo 'tester:test' | chpasswd

USER tester
WORKDIR /src
CMD ["bash"]
