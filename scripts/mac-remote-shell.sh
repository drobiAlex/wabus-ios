#!/bin/bash
# wabus-remote — forced command for the VPS build key on the owner's Mac (ADR-0010,
# agent-ops). Installed at /Users/builder/bin/wabus-remote and named in builder's
# ~/.ssh/authorized_keys. builder can rewrite both; builder is the sandbox, not this
# script. sshd passes the client's request in SSH_ORIGINAL_COMMAND.
#
# Verbs:
#   build <branch>              fetch the branch from the public GitHub repo, check it out,
#                               Debug build for the generic iOS Simulator
#   status                      checked-out commit and the last build result
# One build at a time; each build at most 30 minutes.
#
# The request is never evaluated or handed to a shell: it is matched against a fixed
# character set, split into words, and each word is checked before it is used.
set -euo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
REPO=/Users/builder/build/wabus
DERIVED=/Users/builder/build/wabus-derived
LOG=/Users/builder/build/wabus-last-build.log
LOCK=/Users/builder/build/wabus.lock
URL=https://github.com/drobiAlex/wabus-ios.git

limit() { /usr/bin/perl -e 'alarm shift; exec @ARGV' "$@"; }  # SIGALRM ends the exec'd command
refuse() { logger -t wabus-remote "refused: $1"; echo "refused: $1" >&2; exit 2; }

cmd=${SSH_ORIGINAL_COMMAND-}
re='^[A-Za-z0-9._/ -]{1,200}$'
[[ $cmd =~ $re ]] || refuse "request is empty, too long, or has a disallowed character"
logger -t wabus-remote "request: $cmd"
set -f
read -r verb branch udid extra <<< "$cmd"

check_branch() {
    [ -n "$branch" ] || refuse "missing branch"
    [[ $branch == [A-Za-z0-9]* ]] || refuse "branch must start with a letter or digit"
    git check-ref-format --branch "$branch" >/dev/null 2>&1 || refuse "not a valid branch name"
}

# checkout + xcodebuild under the lock
build() {
    local dest=$1; shift
    shlock -f "$LOCK" -p $$ || refuse "another build is running"
    trap 'rm -f "$LOCK"' EXIT
    limit 300 git -C "$REPO" fetch --no-tags "$URL" "+refs/heads/$branch:refs/remotes/origin/$branch"
    sha=$(git -C "$REPO" rev-parse "refs/remotes/origin/$branch")
    git -C "$REPO" checkout -q -f --detach "$sha"
    git -C "$REPO" clean -q -ffdx
    echo "building $branch @ $sha"
    local rc=0
    limit 1800 xcodebuild -project "$REPO/WaBus.xcodeproj" -scheme WaBus -configuration Debug \
        -destination "$dest" -derivedDataPath "$DERIVED" COMPILER_INDEX_STORE_ENABLE=NO \
        "$@" build > "$LOG" 2>&1 || rc=$?
    if [ "$rc" -eq 0 ]; then
        echo "BUILD SUCCEEDED $sha" | tee -a "$LOG"
        return 0
    fi
    grep -F 'error:' "$LOG" | awk '!seen[$0]++' | head -n 100 || true
    echo "BUILD FAILED $sha (exit $rc, log: $LOG)" | tee -a "$LOG"
    exit 1
}

case $verb in
status)
    [ -z "$branch" ] || refuse "status takes no arguments"
    git -C "$REPO" log -1 --format='%H %s'
    tail -n 1 "$LOG" 2>/dev/null || echo "no build yet"
    ;;
build)
    [ -z "$udid" ] || refuse "usage: build <branch>"
    check_branch
    build 'generic/platform=iOS Simulator'
    ;;
*)
    refuse "unknown verb"
    ;;
esac
