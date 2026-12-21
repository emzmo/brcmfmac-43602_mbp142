#!/usr/bin/env bash
# driver.sh — build + install the patched driver via DKMS (sourced).

# write_driver_config: blacklist the stock module, autoload the WCC plugin,
# and (optionally) the debug conf. Idempotent (write_file overwrites in place).
write_driver_config() {
    step "Writing driver config (blacklist + autoload)"
    write_file "/etc/modprobe.d/brcmfmac-mbp142.conf" "blacklist brcmfmac"
    write_file "/etc/modules-load.d/brcmfmac-mbp142.conf" "brcmfmac-wcc"
    ok "driver config written"
    if [ "${DEBUG}" = "1" ]; then
        write_file "/etc/modprobe.d/brcmfmac-debug.conf" "options brcmfmac debug=0x1F1000"
        ok "debug conf written (debug=0x1F1000)"
    fi
}

# dkms_source_matches <dir>: 0 when the registered DKMS source tree
# (/usr/src/<name>-<ver>/) matches <dir> (source files only; dkms.conf is
# excluded because DKMS may rewrite it in place, and a byte-diff of it would
# otherwise report "changed" spuriously). Used to decide whether a re-`dkms add`
# is needed (a rebase changes the source but `dkms_registered` alone would
# wrongly skip re-registration and rebuild the stale tree).
dkms_source_matches() {
    local src="/usr/src/${DKMS_NAME}-${DKMS_VER}"
    local rc
    if [ ! -d "$src" ] || [ ! -d "$1" ]; then
        return 1
    fi
    diff -rq --exclude=dkms.conf "$src" "$1" >/dev/null 2>&1
    rc=$?
    if [ "$rc" -eq 2 ]; then
        # diff error (e.g. unreadable file) — surface it instead of silently
        # collapsing it to "changed". Return 1 (conservative: triggers rebuild).
        warn "diff error comparing DKMS source ($src vs $1) — treating as changed"
        return 1
    fi
    return "$rc"
}

# backup_live_modules: copy the currently-installed brcmfmac modules
# (brcmfmac, brcmfmac-wcc, brcmutil — any compression suffix) into a dedicated
# timestamped directory under /var/backups so a failed swap can be rolled back
# without a reboot. Called BEFORE any step that uninstalls them.
#
# NOTE: the backups deliberately do NOT live next to the module in
# /updates/dkms — `dkms install --force` / `dkms remove` run
# `rm -f .../brcmfmac.ko*` there (a glob) and would erase an in-place `.bak`
# copy. A separate directory under /var/backups is untouched by DKMS.
backup_live_modules() {
    local moddir="/lib/modules/$(uname -r)/updates/dkms"
    local dest="/var/backups/brcmfmac-mbp142/modules-live-$(date +%Y%m%d-%H%M%S)"
    local f
    info "Backing up live DKMS modules from $moddir"
    [ "${DRY_RUN}" = "1" ] || mkdir -p "$dest"
    for f in "$moddir"/brcmfmac.ko* "$moddir"/brcmfmac-wcc.ko* "$moddir"/brcmutil.ko*; do
        case "$f" in
            *.bak.*) continue ;;   # skip our own earlier backups
        esac
        [ -e "$f" ] || continue
        run_cmd cp -a "$f" "$dest/"
    done
    ok "live modules backed up to $dest"
    info "Rollback: sudo cp -a $dest/*.ko* $moddir/ && sudo depmod -a"
}

# build_and_install_driver: apply-patch -> dkms add/build/install -> config.
build_and_install_driver() {
    step "Building + installing driver (DKMS)"
    require_root

    # 0. base-vs-kernel guard (apply-patch.sh would otherwise prompt interactively)
    if base_matches_kernel; then
        info "base matches kernel — preparing source"
    elif [ "${ALLOW_KERNEL_DRIFT:-0}" = "1" ]; then
        warn "base/kernel drift — continuing (ALLOW_KERNEL_DRIFT=1)"
    else
        die "base does not match the running kernel — run 'sudo $SCRIPT_DIR/install.sh --check' to refresh, or set ALLOW_KERNEL_DRIFT=1 to force"
    fi

    # 1. prepare the out-of-tree source (apply semantic patch + scaffold)
    local target="$DRIVER_DIR/prepared"
    run_cmd env ALLOW_KERNEL_DRIFT=1 bash "$DRIVER_DIR/apply-patch.sh" "$target"

    # 2. decide whether the registered DKMS source is up to date. Cache the
    #    single `dkms status` lookup so we don't shell out to it twice.
    local registered=0
    dkms_registered && registered=1

    if [ "$registered" = 1 ] && dkms_source_matches "$target"; then
        info "DKMS source up to date: ${DKMS_NAME}/${DKMS_VER}"
    else
        # Source changed (or not yet registered): build the fresh tree BEFORE
        # touching the live module, then swap in only after a successful build.
        if [ "$registered" = 1 ]; then
            info "DKMS source changed — backing up live module, then rebuild"
            backup_live_modules
            # `dkms add` refuses to overwrite a registered name, and `dkms
            # remove --all` would uninstall the live module (leaving no working
            # brcmfmac if the rebuild then failed). Update the registered source
            # tree in place instead: this keeps the registration AND the live
            # module intact until the final `install --force` swap.
            run_cmd rsync -a --delete "$target/" "/usr/src/${DKMS_NAME}-${DKMS_VER}/"
        else
            run_cmd dkms add "$target"
        fi
    fi

    # 3. build (does NOT touch /updates/dkms — the live module survives a build
    #    failure) then install --force (the swap: uninstalls the old module and
    #    installs the freshly-built one).
    run_cmd dkms build "${DKMS_NAME}/${DKMS_VER}" --force
    run_cmd dkms install "${DKMS_NAME}/${DKMS_VER}" --force

    # 4. blacklist / autoload / debug config
    write_driver_config

    ok "driver installed — load with: modprobe brcmfmac-wcc (or reboot)"
}
