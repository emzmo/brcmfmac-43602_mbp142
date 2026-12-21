#!/usr/bin/env bash
# uninstall.sh — reverse the install: dkms remove, rm firmware, rm config,
# disable the boot guard (sourced).

uninstall_all() {
    step "Uninstalling driver + firmware"

    # 1. DKMS module
    if dkms_registered; then
        if confirm "Remove the DKMS module ${DKMS_NAME}/${DKMS_VER}?"; then
            run_cmd dkms remove "${DKMS_NAME}/${DKMS_VER}" --all
        else
            warn "DKMS module left in place"
        fi
    else
        info "DKMS module not registered"
    fi

    # 2. firmware (back up before removing, so a rollback copy remains)
    if [ -e "$FW_TARGET_DIR/$FW_BIN" ] || [ -e "$FW_TARGET_DIR/$FW_TXT" ]; then
        if confirm "Remove installed firmware ($FW_BIN, $FW_TXT)?"; then
            backup_file "$FW_TARGET_DIR/$FW_BIN"
            backup_file "$FW_TARGET_DIR/$FW_TXT"
            run_cmd rm -f "$FW_TARGET_DIR/$FW_BIN" "$FW_TARGET_DIR/$FW_TXT"
        else
            warn "firmware left in place"
        fi
    else
        info "firmware not installed"
    fi

    # 3. config files (blacklist / autoload / debug)
    if confirm "Remove driver config + debug modprobe files?"; then
        run_cmd rm -f /etc/modprobe.d/brcmfmac-mbp142.conf \
            /etc/modules-load.d/brcmfmac-mbp142.conf \
            /etc/modprobe.d/brcmfmac-debug.conf
        ok "driver config removed"
    else
        warn "driver config left in place"
    fi

    # 4. boot guard
    remove_bootguard

    ok "uninstall complete — reboot to fully unload the module"
}
