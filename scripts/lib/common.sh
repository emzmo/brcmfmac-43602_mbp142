#!/usr/bin/env bash
# common.sh — shared helpers for the brcmfmac43602 installer (sourced by install.sh).
#
# Expected to be sourced AFTER the entry script has set:
#   SCRIPT_DIR   absolute path to scripts/
#   PKG_DIR      absolute path to the package root (build/)
#
# Behaviour globals (pre-set by the entry script; also honoured from env):
#   DRY_RUN          "1" -> echo destructive commands instead of executing them
#   YES              "1" -> auto-confirm all prompts
#   DEBUG            "1" -> also write the debug modprobe conf
#   REBUILD_FIRMWARE "1" -> re-patch firmware from pristine at install time

set -Eeuo pipefail

# ---- derive layout -------------------------------------------------------
LIB_DIR="${SCRIPT_DIR}/lib"
FW_DIR="${PKG_DIR}/firmware"
DRIVER_DIR="${PKG_DIR}/driver"

# ---- behaviour globals ----------------------------------------------------
DRY_RUN="${DRY_RUN:-0}"
YES="${YES:-0}"
DEBUG="${DEBUG:-0}"
REBUILD_FIRMWARE="${REBUILD_FIRMWARE:-0}"

# ---- well-known paths / names --------------------------------------------
FW_BIN="brcmfmac43602-pcie.bin"
FW_TXT="brcmfmac43602-pcie.txt"
FW_PRISTINE="brcmfmac43602-pcie.bin.pristine"
FW_TARGET_DIR="/lib/firmware/brcm"

DKMS_NAME="brcmfmac-mbp142"
DKMS_VER="1.0.0"

# ---- colours (auto-disabled when not a TTY) ------------------------------
if [ -t 1 ] && [ -t 2 ]; then
    C_RESET=$'\033[0m'; C_BOLD=$'\033[1m'
    C_RED=$'\033[31m'; C_GREEN=$'\033[32m'; C_YELLOW=$'\033[33m'; C_CYAN=$'\033[36m'
else
    C_RESET=''; C_BOLD=''; C_RED=''; C_GREEN=''; C_YELLOW=''; C_CYAN=''
fi

# ---- logging -------------------------------------------------------------
log()   { printf '%s\n' "$*"; }
info()  { printf '  %s\n' "$*"; }
ok()    { printf '%s  OK: %s%s\n' "${C_GREEN}" "$*" "${C_RESET}"; }
warn()  { printf '%s  WARN: %s%s\n' "${C_YELLOW}" "$*" "${C_RESET}" >&2; }
error() { printf '%s  ERROR: %s%s\n' "${C_RED}" "$*" "${C_RESET}" >&2; }
die()   { error "$*"; exit 1; }
step()  { printf '\n%s=== %s ===%s\n' "${C_BOLD}${C_CYAN}" "$*" "${C_RESET}"; }

# ---- error trap (report the failing line, then exit) ----------------------
_on_error() {
    error "unexpected failure in ${BASH_SOURCE[1]:-?} (line ${BASH_LINENO[0]:-?})"
    exit 1
}
trap _on_error ERR

# ---- helpers -------------------------------------------------------------
has_cmd() { command -v "$1" >/dev/null 2>&1; }

# dkms_registered: 0 when DKMS_NAME/DKMS_VER is already in `dkms status`.
# (Captures output first — a bare `dkms status | grep -q` trips SIGPIPE under
# `set -o pipefail`, returning 141 and breaking idempotency detection.)
dkms_registered() {
    grep -q "^${DKMS_NAME}/${DKMS_VER}" <<< "$(dkms status 2>/dev/null)"
}

require_root() {
    [ "$(id -u)" -eq 0 ] || die "this operation requires root — re-run with sudo"
}

# run_cmd: dry-run aware. Echoes the command when DRY_RUN=1, else executes it.
run_cmd() {
    if [ "${DRY_RUN}" = "1" ]; then
        log "  [dry-run] $*"
        return 0
    fi
    "$@"
}

# write_file <path> <content>: dry-run aware file writer (creates parents).
write_file() {
    local path="$1" content="$2"
    if [ "${DRY_RUN}" = "1" ]; then
        log "  [dry-run] write $path:"
        while IFS= read -r line; do log "      | $line"; done <<< "$content"
        return 0
    fi
    mkdir -p "$(dirname "$path")"
    printf '%s\n' "$content" > "$path"
}

# confirm <msg>: prompt y/N. YES=1 auto-confirms; non-TTY without YES aborts.
confirm() {
    local msg="${1:-Proceed?}"
    [ "${YES}" = "1" ] && return 0
    if [ ! -t 0 ]; then
        error "confirmation required but no TTY — re-run with --yes to auto-confirm"
        return 1
    fi
    local ans
    read -r -p "  $msg [y/N] " ans
    case "$ans" in
        y|Y|yes|YES|Yes) return 0 ;;
        *) return 1 ;;
    esac
}

# backup_file <path>: timestamped copy of an existing file (firmware/module safety).
backup_file() {
    local path="$1"
    if [ ! -e "$path" ]; then
        log "  (no existing $path to back up)"
        return 0
    fi
    local ts backup
    ts="$(date +%Y%m%d-%H%M%S)"
    backup="${path}.bak.${ts}"
    run_cmd cp -a "$path" "$backup"
    ok "backed up: $path -> $backup"
}
