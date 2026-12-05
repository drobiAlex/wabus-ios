#!/bin/bash
#
# Gatekeeper for the WaBus build-box SSH key (forced command).
#
# This file is the SOURCE. The installed copy lives OUTSIDE the build checkout, because
# the checkout is reset from whatever gets pushed to GitHub: a gatekeeper living inside it
# could be rewritten by a push and would then enforce nothing.
#
# Install on the Mac, as the dedicated standard user (here: `builder`):
#
#   mkdir -p /Users/builder/bin /Users/builder/build
#   git clone https://github.com/drobiAlex/wabus-ios.git /Users/builder/build/wabus
#   cp /Users/builder/build/wabus/scripts/mac-remote-shell.sh /Users/builder/bin/wabus-remote
#   chmod 755 /Users/builder/bin/wabus-remote
#
# Pin the VPS key to it in /Users/builder/.ssh/authorized_keys (one line):
#
#   from="<vps-tailscale-ip>",restrict,command="/Users/builder/bin/wabus-remote" ssh-ed25519 <public-key> wabus-vps
#
# sshd then hands whatever the client asked for to this script in SSH_ORIGINAL_COMMAND;
# there is no shell, no pty, no forwarding. After changing this file in the repo, re-copy it
# by hand (a push must never be able to update it).
#
# Allowed verbs (exact match, nothing else):
#   sync <branch>     fetch origin, check out origin/<branch> detached, hard-reset + clean
#   build             Debug build for the generic iOS Simulator, compact result on stdout
#   status            commit, lock state, Xcode version, last build result
#   devices           paired physical devices (xcrun devicectl list devices)
#   device-run [id]   Debug build with automatic signing, install and launch on a device
#
# Code reaches the Mac only through the public GitHub repo (the VPS pushes to GitHub, `sync`
# pulls from it), so no git-receive-pack / git-upload-pack is ever allowed here.

set -euo pipefail
set -f                                  # no pathname expansion, ever
umask 077
export PATH="/usr/bin:/bin:/usr/sbin:/sbin:/usr/local/bin:/opt/homebrew/bin"

readonly BUILD_ROOT="/Users/builder/build"
readonly REPO_DIR="/Users/builder/build/wabus"
readonly DERIVED_DIR="/Users/builder/build/wabus-derived"
readonly LOG_DIR="/Users/builder/build/wabus-logs"
readonly LOCK_DIR="/Users/builder/build/wabus.lock"
readonly REQUEST_LOG="/Users/builder/build/wabus-logs/requests.log"
readonly PROJECT="WaBus.xcodeproj"
readonly SCHEME="WaBus"
readonly KEEP_LOGS=10

request="${SSH_ORIGINAL_COMMAND:-}"

log() {
    printf '%s\t%s\t%s\n' "$(date -u '+%Y-%m-%dT%H:%M:%SZ')" "$1" "${request//[^A-Za-z0-9 ._\/-]/?}" \
        >>"$REQUEST_LOG" 2>/dev/null || true
}

usage() {
    log REFUSED
    {
        echo "usage: sync <branch> | build | status | devices | device-run [udid]"
        echo "wabus-remote: request refused."
    } >&2
    exit 64
}

die() { echo "wabus-remote: $*" >&2; exit 1; }

mkdir -p "$BUILD_ROOT" "$LOG_DIR"

# --- parse the request (no eval, no shell, no re-expansion) ------------------------------
# Whole request must be plain words: letters, digits, space, . _ / -  (this also rules out
# newlines, quotes, $, `, ;, |, &, <, >, (, ), *, ?, ~, \ and every control character).
request_re='^[A-Za-z0-9 ._/-]+$'
[[ -n "$request" && "$request" =~ $request_re ]] || usage

read -r -a parts <<<"$request"
nparts=${#parts[@]}
verb="${parts[0]}"
arg1="${parts[1]:-}"

branch_re='^[A-Za-z0-9][A-Za-z0-9._/-]{0,99}$'
udid_re='^[A-Fa-f0-9-]{20,60}$'

is_branch() {
    [[ "$1" =~ $branch_re ]] || return 1
    [[ "$1" != *".."* && "$1" != *"//"* && "$1" != */ && "$1" != *".lock"* ]] || return 1
    git check-ref-format --branch "$1" >/dev/null 2>&1
}
is_udid() { [[ "$1" =~ $udid_re ]]; }

# --- lock (mkdir is atomic); status/devices never take it ---------------------------------
have_lock=0
cleanup() {
    if [[ "$have_lock" == 1 ]]; then
        rm -f "$LOCK_DIR/pid" 2>/dev/null || true
        rmdir "$LOCK_DIR" 2>/dev/null || true
    fi
}
trap cleanup EXIT
trap 'exit 130' HUP INT TERM

lock_held() {   # true if a live process owns the lock
    [[ -d "$LOCK_DIR" ]] || return 1
    local pid
    pid="$(cat "$LOCK_DIR/pid" 2>/dev/null || true)"
    [[ "$pid" =~ ^[0-9]+$ ]] && kill -0 "$pid" 2>/dev/null
}

acquire_lock() {
    if ! mkdir "$LOCK_DIR" 2>/dev/null; then
        if lock_held; then
            die "another build is already running (lock held by pid $(cat "$LOCK_DIR/pid"))."
        fi
        # stale lock from a dead process
        rm -f "$LOCK_DIR/pid" 2>/dev/null || true
        rmdir "$LOCK_DIR" 2>/dev/null || true
        mkdir "$LOCK_DIR" 2>/dev/null || die "could not take the build lock."
    fi
    have_lock=1
    echo "$$" >"$LOCK_DIR/pid"
}

require_repo() {
    [[ -d "$REPO_DIR/.git" ]] || die "$REPO_DIR is not a git checkout (clone it first)."
    [[ "$(git -C "$REPO_DIR" rev-parse --show-toplevel 2>/dev/null)" == "$REPO_DIR" ]] \
        || die "$REPO_DIR is not the top level of a git work tree."
}

prune_logs() {  # $1 = prefix (build|device); file names are ours, no odd characters
    local f
    # shellcheck disable=SC2012
    ls -1t "$LOG_DIR" 2>/dev/null | grep -E "^$1-[0-9]{8}-[0-9]{6}\.log$" | tail -n +$((KEEP_LOGS + 1)) |
        while read -r f; do rm -f -- "$LOG_DIR/$f"; done || true
}

timestamp() { date '+%Y%m%d-%H%M%S'; }

# Compact, actionable summary of an xcodebuild log. Does not rely on xcbeautify/xcpretty.
summarize() {   # $1 = log file, $2 = xcodebuild exit status
    local logf="$1" rc="$2" nerr nwarn
    echo "--- errors ---"
    { grep -E 'error:' "$logf" || true; } | sort -u | head -n 100
    nerr="$( { grep -E 'error:' "$logf" || true; } | sort -u | wc -l | tr -d ' ')"
    nwarn="$( { grep -E 'warning:' "$logf" || true; } | sort -u | wc -l | tr -d ' ')"
    echo "--- warnings: $nwarn (unique), errors: $nerr (unique) ---"
    if grep -q 'The following build commands failed' "$logf"; then
        grep -A 8 -B 1 'The following build commands failed' "$logf" | head -n 40 || true
    fi
    if [[ "$rc" -ne 0 && "$nerr" == 0 ]]; then
        echo "--- no 'error:' lines found; last 25 log lines ---"
        tail -n 25 "$logf"
    fi
    echo "full log: $logf"
}

# --- verbs -------------------------------------------------------------------------------
case "$verb" in
    status)
        [[ "$nparts" -eq 1 ]] || usage
        log ALLOWED
        require_repo
        echo "commit: $(git -C "$REPO_DIR" log -1 --format='%h %s' 2>/dev/null || echo unknown)"
        if lock_held; then echo "build lock: HELD (pid $(cat "$LOCK_DIR/pid"))"; else echo "build lock: free"; fi
        xcodebuild -version 2>&1 || echo "xcodebuild unavailable"
        last="$(ls -1t "$LOG_DIR" 2>/dev/null | grep -E '^(build|device)-[0-9]{8}-[0-9]{6}\.log$' | head -n 1 || true)"
        if [[ -n "$last" ]]; then
            echo "last log: $last"
            echo "last result: $(grep -E '^(BUILD|DEVICE-RUN) (SUCCEEDED|FAILED)' "$LOG_DIR/$last" | tail -n 1 || true)"
        else
            echo "last result: no build log yet"
        fi
        ;;

    devices)
        [[ "$nparts" -eq 1 ]] || usage
        log ALLOWED
        xcrun devicectl list devices
        ;;

    sync)
        [[ "$nparts" -eq 2 ]] || usage
        is_branch "$arg1" || usage
        log ALLOWED
        require_repo
        acquire_lock
        git -C "$REPO_DIR" fetch --prune -q origin
        sha="$(git -C "$REPO_DIR" rev-parse --verify --quiet "refs/remotes/origin/$arg1^{commit}" || true)"
        [[ "$sha" =~ ^[0-9a-f]{40}$ ]] || die "origin/$arg1 does not exist (was it pushed?)."
        git -C "$REPO_DIR" checkout -q -f --detach "$sha"
        git -C "$REPO_DIR" reset -q --hard "$sha"
        git -C "$REPO_DIR" clean -q -ffdx
        echo "synced $arg1 @ $(git -C "$REPO_DIR" rev-parse --short "$sha")"
        ;;

    build)
        [[ "$nparts" -eq 1 ]] || usage
        log ALLOWED
        require_repo
        acquire_lock
        logf="$LOG_DIR/build-$(timestamp).log"
        rc=0
        ( cd "$REPO_DIR" && xcodebuild -project "$PROJECT" -scheme "$SCHEME" -configuration Debug \
            -destination 'generic/platform=iOS Simulator' -derivedDataPath "$DERIVED_DIR" \
            CODE_SIGNING_ALLOWED=NO build ) >"$logf" 2>&1 || rc=$?
        if [[ "$rc" -eq 0 ]]; then result="BUILD SUCCEEDED"; else result="BUILD FAILED"; fi
        echo "$result" >>"$logf"
        prune_logs build
        summarize "$logf" "$rc"
        echo "$result"
        exit "$rc"
        ;;

    device-run)
        [[ "$nparts" -le 2 ]] || usage
        if [[ -n "$arg1" ]]; then is_udid "$arg1" || usage; fi
        log ALLOWED
        require_repo
        acquire_lock
        logf="$LOG_DIR/device-$(timestamp).log"
        fail() { echo "$*" | tee -a "$logf" >&2; echo "DEVICE-RUN FAILED" | tee -a "$logf"; prune_logs device; exit 1; }
        : >"$logf"

        udid="$arg1"
        if [[ -z "$udid" ]]; then
            # Pick the single paired, reachable iPhone from devicectl's JSON output.
            jsonf="$LOG_DIR/devices-$$.json"
            xcrun devicectl list devices --json-output "$jsonf" >/dev/null 2>&1 \
                || { rm -f "$jsonf"; fail "devicectl could not list devices."; }
            if ! command -v python3 >/dev/null 2>&1; then
                rm -f "$jsonf"; fail "python3 not found; pass an explicit udid (see: devices)."
            fi
            candidates="$(python3 -I -c '
import json, sys
d = json.load(open(sys.argv[1]))
for dev in d.get("result", {}).get("devices", []):
    hw = dev.get("hardwareProperties", {})
    cp = dev.get("connectionProperties", {})
    if hw.get("deviceType") == "iPhone" and cp.get("pairingState") == "paired" \
            and cp.get("tunnelState") != "unavailable" and hw.get("udid"):
        print(hw["udid"])
' "$jsonf" 2>/dev/null || true)"
            rm -f "$jsonf"
            count="$(printf '%s' "$candidates" | grep -c . || true)"
            if [[ "$count" -eq 0 ]]; then fail "no paired, reachable iPhone found (is it plugged in, unlocked and trusted?)."; fi
            if [[ "$count" -gt 1 ]]; then fail "several iPhones available; pass a udid explicitly:
$candidates"; fi
            udid="$candidates"
            is_udid "$udid" || fail "unexpected device identifier format: $udid"
        fi
        echo "target device: $udid" | tee -a "$logf"

        xb=(-project "$PROJECT" -scheme "$SCHEME" -configuration Debug -destination "id=$udid"
            -derivedDataPath "$DERIVED_DIR")
        rc=0
        ( cd "$REPO_DIR" && xcodebuild "${xb[@]}" -allowProvisioningUpdates build ) >>"$logf" 2>&1 || rc=$?
        if [[ "$rc" -ne 0 ]]; then
            summarize "$logf" "$rc"
            if grep -qE 'requires a development team|No Account for Team|Signing for .* requires|No profiles for' "$logf"; then
                echo "hint: signing team not set / no Apple ID or profile for it. Set DEVELOPMENT_TEAM in the project and sign in under Xcode > Settings > Accounts as this user." >&2
            fi
            if grep -qE 'errSecInternalComponent|User interaction is not allowed|keychain' "$logf"; then
                echo "hint: the login keychain is locked for this SSH session (security unlock-keychain on the Mac)." >&2
            fi
            if grep -qiE 'locked|not connected|unavailable|could not be unlocked' "$logf"; then
                echo "hint: the device may be locked, disconnected or untrusted." >&2
            fi
            prune_logs device
            echo "DEVICE-RUN FAILED" | tee -a "$logf"
            exit "$rc"
        fi

        settings="$( cd "$REPO_DIR" && xcodebuild "${xb[@]}" -showBuildSettings 2>/dev/null || true )"
        # Take the first target block that produces a .app wrapper.
        parsed="$(printf '%s\n' "$settings" | awk '
            function flush() { if (wrap == "app" && dir != "" && prod != "" && bid != "") { print dir "\t" prod "\t" bid; done = 1; exit } wrap=""; dir=""; prod=""; bid="" }
            /^Build settings for action/ { flush(); next }
            { line = $0; sub(/^[ \t]+/, "", line) }
            line ~ /^TARGET_BUILD_DIR = /            { dir = substr(line, 20) }
            line ~ /^FULL_PRODUCT_NAME = /           { prod = substr(line, 21) }
            line ~ /^PRODUCT_BUNDLE_IDENTIFIER = /   { bid = substr(line, 29) }
            line ~ /^WRAPPER_EXTENSION = /           { wrap = substr(line, 21) }
            END { if (!done) flush() }
        ' | head -n 1)"
        IFS=$'\t' read -r build_dir product bundle_id <<<"$parsed"
        [[ -n "${build_dir:-}" && -n "${product:-}" && -n "${bundle_id:-}" ]] \
            || fail "could not read app path / bundle id from -showBuildSettings."
        app_path="$build_dir/$product"
        bundle_re='^[A-Za-z0-9][A-Za-z0-9.-]*$'
        [[ "$bundle_id" =~ $bundle_re ]] || fail "unexpected bundle identifier: $bundle_id"
        case "$app_path" in "$DERIVED_DIR"/*.app) ;; *) fail "built app is outside DerivedData: $app_path" ;; esac
        [[ -d "$app_path" ]] || fail "built app not found at $app_path"

        echo "installing $app_path" | tee -a "$logf"
        rc=0
        xcrun devicectl device install app --device "$udid" "$app_path" >>"$logf" 2>&1 || rc=$?
        if [[ "$rc" -ne 0 ]]; then
            tail -n 20 "$logf" >&2
            echo "hint: install failed; the device may be locked, untrusted, or the profile does not include it." >&2
            prune_logs device; echo "DEVICE-RUN FAILED" | tee -a "$logf"; exit "$rc"
        fi
        echo "launching $bundle_id" | tee -a "$logf"
        rc=0
        xcrun devicectl device process launch --device "$udid" --terminate-existing "$bundle_id" >>"$logf" 2>&1 || rc=$?
        if [[ "$rc" -ne 0 ]]; then
            tail -n 20 "$logf" >&2
            echo "hint: launch failed; unlock the device (a locked phone refuses to launch apps)." >&2
            prune_logs device; echo "DEVICE-RUN FAILED" | tee -a "$logf"; exit "$rc"
        fi
        prune_logs device
        echo "DEVICE-RUN SUCCEEDED" | tee -a "$logf"
        ;;

    *)
        usage
        ;;
esac
