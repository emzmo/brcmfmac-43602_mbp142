#!/usr/bin/env bash
# apply-patch.sh — prepare the brcmfmac-mbp142 out-of-tree build source.
#
# The driver is maintained as "base + patch + scaffolding":
#   base/     unmodified Linux brcm80211 subtree (pinned, see base/VERSION)
#   patches/  brcmfmac-mbp142.patch  — the semantic diff rebased onto base
#   build/    Kbuild, dkms.conf, stubs.c, d11.c, utils.c, include/ scaffolding
#
# This script:
#   1. checks the pinned base version against the running kernel (uname -r),
#      warning (and optionally refusing) on drift;
#   2. applies patches/brcmfmac-mbp142.patch to a copy of base/;
#   3. flattens base + scaffolding into a DKMS-ready out-of-tree build tree
#      (brcmfmac/*.c -> flat, brcmutil/{d11,utils}.c -> flat, include/, vendor
#      bca/cyw/wcc subdirs, plus Kbuild + dkms.conf + stubs.c).
#
# Output is a self-contained source directory that `dkms add` accepts.
#
# Usage: ./apply-patch.sh [TARGET_DIR]      (default: ./prepared)
set -euo pipefail

DRIVER_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BASE="$DRIVER_DIR/base"
PATCH="$DRIVER_DIR/patches/brcmfmac-mbp142.patch"
BUILD="$DRIVER_DIR/build"
TARGET="${1:-$DRIVER_DIR/prepared}"

info()  { printf 'apply-patch: %s\n' "$*"; }
warn()  { printf 'apply-patch: WARNING: %s\n' "$*" >&2; }
die()   { printf 'apply-patch: ERROR: %s\n' "$*" >&2; exit 1; }

for d in "$BASE" "$PATCH" "$BUILD"; do
	[ -e "$d" ] || die "missing $d"
done

# --- 1. base-vs-kernel version check -------------------------------------
PIN="$(sed -n 's/^VERSION=//p' "$BASE/VERSION" | tr -d '[:space:]')"
PIN="${PIN#v}"   # strip leading 'v' so "v7.3.6" -> "7.3.6"
KVER="$(uname -r)"
KMAJOR="$(printf '%s' "$KVER" | sed -E 's/-.*$//')"  # "7.3.6-17-omarchy" -> "7.3.6"

info "base pinned to v$PIN ; running kernel is $KVER"
if [ "$KMAJOR" = "$PIN" ]; then
	info "base version matches running kernel — proceeding"
elif [ "$KMAJOR" != "$PIN" ] && [ -n "${ALLOW_KERNEL_DRIFT:-}" ]; then
	warn "base pinned v$PIN but running kernel is $KVER (ALLOW_KERNEL_DRIFT set — continuing)"
else
	warn "base pinned v$PIN but running kernel is $KVER"
	warn "The patch is expressed against v$PIN; applying it to a different"
	warn "kernel may not compile or may misbehave."
	warn "To refresh the base: re-fetch drivers/net/wireless/broadcom/brcm80211"
	warn "at the running kernel's tag and update base/ + base/VERSION."
	printf 'Continue anyway? [y/N] ' ; read -r ans
	[ "$ans" = "y" ] || [ "$ans" = "Y" ] || die "aborted by user"
fi

# --- 2. apply the semantic patch to a copy of base/ ----------------------
WORK="$(mktemp -d "${TMPDIR:-/tmp}/brcmfmac-mbp142.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
cp -a "$BASE" "$WORK/patched"
( cd "$WORK/patched" && patch -p1 --forward < "$PATCH" )
info "patch applied to base copy"

# --- 3. scaffold the out-of-tree build tree (flatten + scaffolding) ------
rm -rf "$TARGET"
mkdir -p "$TARGET"

# brcmfmac/*.c *.h -> flat (these are the patched files)
cp "$WORK/patched"/brcmfmac/*.c "$TARGET"/
cp "$WORK/patched"/brcmfmac/*.h "$TARGET"/
# vendor plugin subdirs (only wcc is compiled; bca/cyw kept for completeness)
cp -a "$WORK/patched"/brcmfmac/bca  "$TARGET"/
cp -a "$WORK/patched"/brcmfmac/cyw  "$TARGET"/
cp -a "$WORK/patched"/brcmfmac/wcc  "$TARGET"/
# brcmutil -> flat (d11.c, utils.c)
cp "$WORK/patched"/brcmutil/d11.c   "$TARGET"/
cp "$WORK/patched"/brcmutil/utils.c  "$TARGET"/
# shared brcm80211 headers
cp -a "$WORK/patched"/include "$TARGET"/include
# build scaffolding (Kbuild + dkms.conf + stubs.c are the out-of-tree glue;
# d11.c/utils.c/include in build/ are verbatim copies kept for reference)
cp "$BUILD"/Kbuild    "$TARGET"/Kbuild
cp "$BUILD"/dkms.conf "$TARGET"/dkms.conf
cp "$BUILD"/stubs.c   "$TARGET"/stubs.c

info "scaffolded out-of-tree build tree at $TARGET"
info "ready — next:"
info "  sudo dkms add $TARGET"
info "  sudo dkms build brcmfmac-mbp142/1.0.0"
info "  sudo dkms install brcmfmac-mbp142/1.0.0"
