#!/usr/bin/env bash
# Runs INSIDE a bare container of the target release (as root), with the
# install prefix and the build dir bind-mounted at their host paths.
# Bundles every library the binary needs that this baseline does not
# ship, then proves Emacs starts there.
#
# Why a container and not the host running the role: in CI that host is
# a GitHub runner, which has many libraries a stock machine lacks
# (libgif, libwebp, ...).  Resolving there left them out of the tarball
# (#10).  A bare image plus a few baseline packages is a fixed, honest
# picture of what a target host has.
#
# usage: bundle-in-baseline.sh <prefix> <bundle-dir> <uid:gid> [package...]
#
# Each package argument may list alternatives separated by "|"; the
# first one apt can install wins (libgtk-3-0t64|libgtk-3-0 covers the
# t64 rename between 22.04 and 24.04).
set -euo pipefail

prefix=$1
bundle=$2
owner=$3
shift 3
here=$(cd "$(dirname "$0")" && pwd)

if [ $# -gt 0 ]; then
    export DEBIAN_FRONTEND=noninteractive
    echo "== baseline packages: $*"
    apt-get update -qq
    for alternatives in "$@"; do
        IFS='|' read -ra candidates <<<"$alternatives"
        installed=
        for pkg in "${candidates[@]}"; do
            if apt-get install -y -qq --no-install-recommends "$pkg" >/dev/null 2>&1; then
                echo "   installed $pkg"
                installed=1
                break
            fi
        done
        if [ -z "$installed" ]; then
            echo "none of '$alternatives' is installable in this baseline" >&2
            exit 1
        fi
    done
fi

echo "== bundle against the baseline"
rc=0
bash "$here/bundle-missing-libs.sh" "$prefix" "$bundle" || rc=$?
# Copied as root; hand them back to the user who owns the rest of the tree.
if [ -d "$prefix/lib" ]; then
    chown -R "$owner" "$prefix/lib"
fi
[ "$rc" -eq 0 ] || exit "$rc"

echo "== emacs starts in the baseline"
"$prefix/bin/emacs" --batch --eval '(princ (format "%s\n" (emacs-version)))'
