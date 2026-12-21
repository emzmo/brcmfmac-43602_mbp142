#!/usr/bin/env bash
# bootguard.sh — install/remove the systemd wedge-recovery boot guard (sourced).
#
# This is a FALLBACK. The in-driver wedge watchdog (cfg80211.c B4) is the
# primary self-heal; this systemd service is the belt-and-suspenders backstop
# for wedge states that precede CONNECTING. Do NOT remove the in-driver path.

BOOTGUARD_SVC="brcmfmac-wedge-recovery"
BOOTGUARD_BIN="/usr/local/sbin/brcmfmac-wedge-recovery.sh"
BOOTGUARD_UNIT="/etc/systemd/system/brcmfmac-wedge-recovery.service"

bootguard_unit() {
    cat <<'UNIT'
[Unit]
Description=BCM43602 wedged-TX recovery (cold-boot guard)
After=NetworkManager.service
Wants=NetworkManager.service

[Service]
Type=oneshot
ExecStart=/usr/local/sbin/brcmfmac-wedge-recovery.sh
RemainAfterExit=yes
SuccessExitStatus=0 1

[Install]
WantedBy=multi-user.target
UNIT
}

install_bootguard() {
    step "Installing boot guard (wedge recovery)"
    require_root
    if systemctl is-enabled --quiet "${BOOTGUARD_SVC}" 2>/dev/null; then
        info "boot guard already installed + enabled — idempotent no-op"
        return 0
    fi
    if ! confirm "Install the systemd wedge-recovery boot guard?"; then
        warn "boot guard skipped"
        return 0
    fi
    run_cmd install -m 0755 "$SCRIPT_DIR/brcmfmac-wedge-recovery.sh" "$BOOTGUARD_BIN"
    write_file "$BOOTGUARD_UNIT" "$(bootguard_unit)"
    run_cmd systemctl daemon-reload
    run_cmd systemctl enable "${BOOTGUARD_SVC}"
    ok "boot guard installed (fallback; the in-driver watchdog is primary)"
}

remove_bootguard() {
    step "Removing boot guard"
    require_root
    if grep -q "^${BOOTGUARD_SVC}" <<< "$(systemctl list-unit-files 2>/dev/null)"; then
        if ! confirm "Disable + remove the boot guard?"; then
            warn "boot guard removal skipped"
            return 0
        fi
        run_cmd systemctl disable --now "${BOOTGUARD_SVC}" 2>/dev/null || true
        run_cmd rm -f "$BOOTGUARD_UNIT"
        run_cmd systemctl daemon-reload
    else
        info "boot guard not installed"
    fi
    run_cmd rm -f "$BOOTGUARD_BIN"
    ok "boot guard removed"
}
