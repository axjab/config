#!/usr/bin/env bash
# Present a component lifecycle command through the Bubble Tea report view.
# Usage: ui.sh OP COMPONENT_DIR -- COMMAND...
#
# Called by component install/uninstall/health recipes. On a terminal with a
# current tools/run build it runs the command under `run report`; elsewhere,
# and whenever the root is capturing component output, it passes the command
# through unchanged. DOTFILES_UI_WRAPPED keeps the inner recipe from wrapping
# itself again.
set -euo pipefail

if [[ $# -lt 4 || $3 != -- ]]; then
    echo "usage: ui.sh OP COMPONENT_DIR -- COMMAND..." >&2
    exit 2
fi
op=$1 dir=$2
shift 3

root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
readonly root
export DOTFILES_UI_WRAPPED=1

if [[ -n ${DOTFILES_UI_PLAIN:-} || ! -t 1 ]]; then
    exec "$@"
fi

runner=$root/.cache/bin/run
if [[ ! -x $runner ]] ||
    [[ -n $(find "$root/tools/run" -newer "$runner" \( -name '*.go' -o -name 'go.*' \) 2>/dev/null | head -n1) ]]; then
    exec "$@"
fi

exec "$runner" report -op "$op" -component "$(basename -- "$dir")" -- "$@"
