#!/usr/bin/env bash
# firmware.sh — verify + install firmware (sourced).
#
# Firmware install choice (documented in reports/06-installer.md):
#   DEFAULT: install the pre-patched, vendored .bin + .txt (SHA256SUMS-verified).
#   OPTIONAL: --rebuild-firmware re-patches the .bin from .bin.pristine at
#   install time and requires the rebuilt hash to equal the pinned build hash.

verify_firmware_source() {
    step "Verifying firmware source integrity"
    if ( cd "$FW_DIR" && sha256sum -c SHA256SUMS >/dev/null 2>&1 ); then
        ok "firmware SHA256SUMS verified"
        return 0
    fi
    error "firmware SHA256SUMS mismatch — source blobs are corrupt"
    return 1
}

# rebuild_firmware: re-patch pristine -> patched .bin + .txt; stash the temp
# dir in REBUILD_DIR. Fails unless the rebuilt .bin equals the pinned build
# hash. (patch-firmware.sh writes to stdout, so the temp dir is passed via the
# global — never by stdout capture.)
REBUILD_DIR=""
rebuild_firmware() {
    local tmp out want
    tmp="$(mktemp -d "${TMPDIR:-/tmp}/brcmfmac-fw.XXXXXX")"
    out="${tmp}/${FW_BIN}"
    info "re-patching firmware from pristine ($FW_PRISTINE)"
    python3 "$SCRIPT_DIR/patch-firmware.sh" \
        --country "${COUNTRY:-IE}" --regrev "${REGREV:-15}" \
        --mac "${MAC:-dc:a9:04:78:42:c8}" --clm-all \
        --in "$FW_DIR/$FW_PRISTINE" --out "$out"
    want="$(awk -v f="$FW_BIN" '$2 == f {print $1}' "$FW_DIR/SHA256SUMS")"
    local got
    got="$(sha256sum "$out" | cut -d' ' -f1)"
    if [ "$got" = "$want" ]; then
        ok "rebuilt firmware matches pinned hash ($got)"
    else
        error "rebuilt firmware hash $got != pinned $want"
        return 1
    fi
    REBUILD_DIR="$tmp"
}

# install_firmware: verify -> (optional rebuild) -> backup -> install -> re-hash.
install_firmware() {
    step "Installing firmware"
    require_root
    verify_firmware_source || return 1

    if [ "${DRY_RUN}" = "1" ]; then
        log "  [dry-run] would install $FW_BIN + $FW_TXT to $FW_TARGET_DIR/"
        return 0
    fi

    local src_dir="$FW_DIR"
    if [ "${REBUILD_FIRMWARE}" = "1" ]; then
        rebuild_firmware || return 1
        src_dir="$REBUILD_DIR"
    fi

    if ! confirm "Back up then install firmware to $FW_TARGET_DIR/?"; then
        warn "firmware install skipped"
        return 0
    fi

    run_cmd mkdir -p "$FW_TARGET_DIR"
    backup_file "$FW_TARGET_DIR/$FW_BIN"
    backup_file "$FW_TARGET_DIR/$FW_TXT"
    run_cmd cp "$src_dir/$FW_BIN" "$FW_TARGET_DIR/$FW_BIN"
    run_cmd cp "$src_dir/$FW_TXT" "$FW_TARGET_DIR/$FW_TXT"

    local got want
    got="$(sha256sum "$FW_TARGET_DIR/$FW_BIN" | cut -d' ' -f1)"
    want="$(sha256sum "$src_dir/$FW_BIN" | cut -d' ' -f1)"
    if [ "$got" = "$want" ]; then
        ok "installed firmware hash verified ($got)"
    else
        warn "installed firmware hash differs from source — re-check"
    fi
}
