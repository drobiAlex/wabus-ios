#!/bin/bash
# Push the current branch to GitHub and build it on the Mac build box.
#
#   scripts/remote-build.sh build              # Debug build for the iOS Simulator (compile check)
#   scripts/remote-build.sh status             # what the Mac is on right now
#
# The Mac builds what is pushed to GitHub: this script pushes the current branch to origin
# (plain push, no force), then asks the Mac to `build <branch>`, which fetches that branch
# from GitHub and builds it. The SSH key is pinned to scripts/mac-remote-shell.sh (installed
# on the Mac as a forced command), so `build <branch>` and `status` are the only things this
# machine can run there. Needs the SSH host alias `wabus-mac`.
set -euo pipefail

action="${1:-build}"; shift || true
repo_root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$repo_root"

usage() {
    echo "Usage: scripts/remote-build.sh build|status" >&2
    exit 64
}

run_remote() { ssh -o BatchMode=yes wabus-mac "$@"; }

case "$action" in
    status)
        [[ $# -eq 0 ]] || usage
        run_remote status
        exit 0
        ;;
    build) [[ $# -eq 0 ]] || usage ;;
    *)     usage ;;
esac

branch="$(git rev-parse --abbrev-ref HEAD)"
if [[ "$branch" == "HEAD" ]]; then
    echo "Detached HEAD — switch to a branch first, the Mac builds a pushed branch." >&2
    exit 1
fi
if [[ -n "$(git status --porcelain --untracked-files=no)" ]]; then
    echo "Uncommitted changes on $branch — commit first, the Mac builds what is pushed." >&2
    exit 1
fi

git push -q origin "$branch"
run_remote build "$branch"
