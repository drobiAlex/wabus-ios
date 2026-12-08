#!/bin/bash
# Push the current branch to the Mac build box and build it there.
#
#   scripts/remote-build.sh build              # Debug build for the iOS Simulator (compile check)
#   scripts/remote-build.sh status             # what the Mac is on right now
#
# The Mac builds what is pushed to it: this script pushes the current branch into the Mac's
# bare repository build/wabus.git (a scratch mirror only this script writes, so --force),
# then asks the Mac to `sync <branch>` and `build`. GitHub is not involved. The SSH key is
# pinned to a forced command on the Mac (source: agent-ops, mac/builder/wabus-remote), so
# that push, `sync`, `build` and `status` are the only things this machine can run there.
# Needs the SSH host alias `wabus-mac`.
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

git push -q --force wabus-mac:build/wabus.git "$branch"
run_remote sync "$branch"
run_remote build
