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

# Pre-built grammars: fetching and compiling every Helix grammar takes many
# minutes, so it is done once here (and cached) instead of on every
# `just install helix`. hx is installed only for this step and removed
# again, so install still installs it through apt; finding the sources
# already fetched and every grammar newer than its sources, install's
# `hx --grammar build` has nothing to do. A few grammar repositories are not
# public: their fetch fails without prompting, as in the helix component.
RUN DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends hx \
    && runuser -u tester -- env HOME=/home/tester GIT_TERMINAL_PROMPT=0 sh -c \
        'hx --grammar fetch </dev/null; hx --grammar build </dev/null; true' \
    && ls /home/tester/.config/helix/runtime/grammars/*.so >/dev/null \
    && apt-get purge -y --autoremove hx

USER tester
WORKDIR /src
CMD ["bash"]
