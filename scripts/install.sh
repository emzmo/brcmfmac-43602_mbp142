#!/usr/bin/env bash
# install.sh — menu-driven, all-in-one installer for brcmfmac43602
# (BCM43602 / MacBookPro14,2).
#
# Usage:
#   sudo scripts/install.sh                      # interactive menu
#   sudo scripts/install.sh --check              # prerequisites only
#   sudo scripts/install.sh --install --yes      # full install, non-interactive
#   sudo scripts/install.sh --driver --yes       # driver only
#   sudo scripts/install.sh --firmware --yes     # firmware only
#   sudo scripts/install.sh --verify             # verification battery
#   sudo scripts/install.sh --bootguard --yes    # install boot guard
#   sudo scripts/install.sh --uninstall --yes    # remove driver + firmware
#
# Flags:
#   --check --install --driver --firmware --verify --bootguard --uninstall
#   --yes             assume yes to all prompts (non-interactive)
#   --debug           also write debug=0x1F1000 modprobe conf
#   --rebuild-firmware  re-patch firmware from pristine at install time
#   --dry-run         echo destructive commands instead of executing
#                     (equivalent to DRY_RUN=1 env)

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PKG_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"

# behaviour flags from env (may be overridden by CLI flags below)
DRY_RUN="${DRY_RUN:-0}"
YES="${YES:-0}"
DEBUG="${DEBUG:-0}"
REBUILD_FIRMWARE="${REBUILD_FIRMWARE:-0}"

# source the libraries
. "$SCRIPT_DIR/lib/common.sh"
. "$SCRIPT_DIR/lib/check.sh"
. "$SCRIPT_DIR/lib/driver.sh"
. "$SCRIPT_DIR/lib/firmware.sh"
. "$SCRIPT_DIR/lib/verify.sh"
. "$SCRIPT_DIR/lib/bootguard.sh"
. "$SCRIPT_DIR/lib/uninstall.sh"

usage() {
    cat <<EOF
Usage: sudo $0 [flags]

No flags  -> interactive menu

Steps (non-interactive; run and exit):
  --check        verify prerequisites (root, hardware, deps, firmware, driver)
  --install      check -> driver -> firmware -> boot guard -> verify
  --driver       build + install the DKMS driver only
  --firmware     install firmware only
  --verify       run verify.sh and report 6/6
  --bootguard    install the systemd wedge-recovery boot guard
  --uninstall    remove driver + firmware + config + boot guard

Modifiers:
  --yes           assume yes to all confirmation prompts
  --debug         also write debug=0x1F1000 modprobe conf
  --rebuild-firmware  re-patch the .bin from pristine before installing
  --dry-run       echo destructive commands instead of executing them
  --help          this help
EOF
}

# ---- parse flags ---------------------------------------------------------
STEPS=()
while [ $# -gt 0 ]; do
    case "$1" in
        --check)     STEPS+=(check) ;;
        --install)   STEPS+=(install) ;;
        --driver)    STEPS+=(driver) ;;
        --firmware)  STEPS+=(firmware) ;;
        --verify)    STEPS+=(verify) ;;
        --bootguard) STEPS+=(bootguard) ;;
        --uninstall) STEPS+=(uninstall) ;;
        --yes|-y)    YES=1 ;;
        --debug)     DEBUG=1 ;;
        --rebuild-firmware) REBUILD_FIRMWARE=1 ;;
        --dry-run)   DRY_RUN=1 ;;
        --help|-h)   usage; exit 0 ;;
        *)           error "unknown argument: $1"; usage; exit 2 ;;
    esac
    shift
done

# ---- dispatch ------------------------------------------------------------
run_step() {
    local s="$1"
    case "$s" in
        check)     check_prerequisites ;;
        install)   install_everything ;;
        driver)    build_and_install_driver ;;
        firmware)  install_firmware ;;
        verify)    run_verify "${COUNTRY:-IE}" ;;
        bootguard) install_bootguard ;;
        uninstall) uninstall_all ;;
        *)         error "unknown step: $s"; return 1 ;;
    esac
}

run_steps() {
    local rc=0 s
    for s in "$@"; do
        run_step "$s" || rc=1
    done
    return $rc
}

reboot_guidance() {
    log ""
    step "Install complete"
    log "  Next steps:"
    log "    1. Reboot: sudo systemctl reboot"
    log "    2. After reboot (~45s for the boot guard), verify:"
    log "       sudo $SCRIPT_DIR/verify.sh ${COUNTRY:-IE}"
    log "    3. Expected: 6/6 PASS, -51 dBm on 2.4G, 5GHz visible in scans"
}

install_everything() {
    if ! check_prerequisites; then
        if ! confirm "Prerequisite checks failed — continue with install anyway?"; then
            warn "aborted"
            return 0
        fi
    fi
    build_and_install_driver
    install_firmware
    install_bootguard
    run_verify "${COUNTRY:-IE}" || true
    reboot_guidance
}

# ---- menus ---------------------------------------------------------------
bootguard_submenu() {
    local choice
    log ""
    log "  Boot guard:"
    log "    1. Install"
    log "    2. Remove"
    log "    3. Back"
    read -r -p "  Select [1-3]: " choice
    case "$choice" in
        1) install_bootguard ;;
        2) remove_bootguard ;;
        *) return 0 ;;
    esac
}

advanced_menu() {
    local choice
    while true; do
        log ""
        log "  Advanced options:"
        log "    1. Build & install driver only"
        log "    2. Patch & install firmware only"
        log "    3. Verify installation only"
        log "    4. Install/remove boot guard"
        log "    5. Uninstall driver + firmware"
        log "    6. Back"
        read -r -p "  Select [1-6]: " choice
        case "$choice" in
            1) build_and_install_driver ;;
            2) install_firmware ;;
            3) run_verify "${COUNTRY:-IE}" || true ;;
            4) bootguard_submenu ;;
            5) uninstall_all ;;
            6) return 0 ;;
            *) warn "invalid selection" ;;
        esac
    done
}

main_menu() {
    local choice
    while true; do
        log ""
        log "==============================================="
        log " brcmfmac43602 installer — BCM43602 / MacBookPro14,2"
        log "==============================================="
        log "  1. Check prerequisites"
        log "  2. Install everything"
        log "  3. Advanced options"
        log "  4. Quit"
        read -r -p "  Select [1-4]: " choice
        case "$choice" in
            1) check_prerequisites || true ;;
            2) install_everything ;;
            3) advanced_menu ;;
            4) log "Bye."; exit 0 ;;
            *) warn "invalid selection" ;;
        esac
    done
}

if [ "${#STEPS[@]}" -gt 0 ]; then
    run_steps "${STEPS[@]}"
    exit $?
fi

main_menu
