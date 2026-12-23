#!/usr/bin/env bash
# Exchange commits with this repository's upstream: repo.sh pull|push
# It never commits, merges diverged branches, or forces a push.
set -euo pipefail

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
readonly ROOT

main() {
    cd -- "$ROOT"
    case ${1:-} in
        pull)
            require_upstream
            fetch_upstream
            require_no_divergence
            fast_forward
            ;;
        push)
            require_upstream
            report_uncommitted_changes
            publish_commits
            ;;
        *)
            echo 'usage: repo.sh pull|push' >&2
            exit 2
            ;;
    esac
}

require_upstream() {
    if ! git rev-parse --verify --quiet '@{upstream}' >/dev/null 2>&1; then
        echo 'repository: the current branch has no upstream branch' >&2
        exit 1
    fi
}

fetch_upstream() {
    if ! git fetch --quiet; then
        echo 'repository: could not fetch; it was not updated' >&2
        exit 1
    fi
}

require_no_divergence() {
    local ahead behind
    ahead=$(git rev-list --count '@{upstream}..HEAD')
    behind=$(git rev-list --count 'HEAD..@{upstream}')
    if ((ahead > 0 && behind > 0)); then
        echo "repository: diverged ($ahead local, $behind upstream commits); not updated" >&2
        echo "Combine them yourself, for example with 'git pull --rebase', then run again." >&2
        exit 1
    fi
}

fast_forward() {
    local before after ahead
    before=$(git rev-parse HEAD)
    # Git refuses when an incoming file has local changes, and keeps them.
    if ! git merge --quiet --ff-only --no-autostash '@{upstream}'; then
        echo 'repository: could not fast-forward; it was not updated' >&2
        exit 1
    fi
    after=$(git rev-parse HEAD)
    if [[ $before == "$after" ]]; then
        echo 'ok: repository is up to date'
    else
        echo "updated: repository, $(git rev-list --count "$before..$after") new commit(s)"
        print_changed_components "$before" "$after"
    fi
    ahead=$(git rev-list --count '@{upstream}..HEAD')
    if ((ahead > 0)); then
        echo "note: $ahead local commit(s) not published; 'just push' publishes them"
    fi
}

print_changed_components() {
    local dir changed=
    while read -r dir; do
        if [[ -f $dir/justfile ]]; then
            changed+=" $dir"
        fi
    done < <(git diff --name-only "$1" "$2" | sed -n 's|/.*||p' | sort -u)
    if [[ -n $changed ]]; then
        echo "changed components:$changed (linked files are already live; 'just install <dir>' applies the rest)"
    fi
}

report_uncommitted_changes() {
    if [[ -n $(git status --porcelain) ]]; then
        echo 'note: uncommitted changes are not published'
    fi
}

publish_commits() {
    local branch remote ref commits
    commits=$(git log --oneline '@{upstream}..HEAD')
    if [[ -z $commits ]]; then
        echo 'ok: nothing to publish'
        return
    fi
    branch=$(git symbolic-ref --short HEAD)
    remote=$(git config "branch.$branch.remote")
    ref=$(git config "branch.$branch.merge")
    printf 'Publishing to %s:\n%s\n' "$remote" "$commits"
    # Without force, the remote refuses when it has commits we lack.
    if ! git push --quiet "$remote" "HEAD:$ref"; then
        echo "repository: not published; if upstream has new commits, run 'just pull' first" >&2
        exit 1
    fi
    echo "published: $(wc -l <<<"$commits") commit(s)"
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
    main "$@"
fi
