#!/usr/bin/env bash
# check.sh — prerequisite checks (sourced; defines check_prerequisites and the
# base-vs-kernel helpers used by the hybrid refresh flow).

# counters (reset per run)
CHECK_FAIL=0
CHECK_WARN=0

ck() {
    local label="$1" code="$2"
    case "$code" in
        0) ok "$label" ;;
        1) error "$label"; CHECK_FAIL=$((CHECK_FAIL + 1)) ;;
        2) warn "$label"; CHECK_WARN=$((CHECK_WARN + 1)) ;;
    esac
}

# base_pin: the pinned kernel version from driver/base/VERSION (e.g. "7.3.6").
base_pin() {
    sed -n 's/^VERSION=//p' "$DRIVER_DIR/base/VERSION" 2>/dev/null \
        | tr -d '[:space:]' | sed 's/^v//'
}

# base_matches_kernel: pure check, returns 0 when pin == running kernel major.
base_matches_kernel() {
    local pin kmajor
    pin="$(base_pin)"
    kmajor="$(uname -r | sed -E 's/-.*$//')"
    [ -n "$pin" ] && [ "$pin" = "$kmajor" ]
}

# link_up: returns 0 when any non-loopback interface is UP (network available).
link_up() {
    ip -br link show 2>/dev/null \
        | awk '$1 != "lo" && $2 ~ /UP/ {found=1} END {exit !found}'
}

# print_refresh_commands: the exact manual download/extract/re-pin commands.
print_refresh_commands() {
    local kver="$1"
    local url="https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/snapshot/linux-${kver}.tar.gz"
    local tmp="/tmp/brcmfmac-refresh-${kver}"
    log ""
    info "Manual refresh — run these commands, then re-run the installer:"
    cat <<EOF
  # 1. download the running kernel's brcm80211 subtree
  curl -L -o ${tmp}.tar.gz "$url"
  mkdir -p "$tmp"
  tar -xzf ${tmp}.tar.gz -C "$tmp" \\
      "linux-${kver}/drivers/net/wireless/broadcom/brcm80211" --strip-components=1
  # 2. replace the pinned base (keep the old pin as a backup)
  mv "$DRIVER_DIR/base" "$DRIVER_DIR/base.bak.\$(date +%Y%m%d-%H%M%S)"
  cp -a "$tmp/drivers/net/wireless/broadcom/brcm80211" "$DRIVER_DIR/base"
  printf 'VERSION=v%s\n' "$kver" > "$DRIVER_DIR/base/VERSION"
  # 3. re-apply the patch + scaffold, then rebuild
  "$DRIVER_DIR/apply-patch.sh"
  sudo "$SCRIPT_DIR/install.sh" --driver --yes
EOF
    log ""
}

# refresh_base: the online path — download + extract + re-pin + re-apply.
refresh_base() {
    local kver="$1"
    local url="https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/snapshot/linux-${kver}.tar.gz"
    local tmp tarball
    tmp="$(mktemp -d "${TMPDIR:-/tmp}/brcmfmac-refresh.XXXXXX")"
    trap 'rm -rf "$tmp"' RETURN
    tarball="${tmp}/linux-${kver}.tar.gz"
    info "downloading ${url}"
    if has_cmd curl; then
        run_cmd curl -L -o "$tarball" "$url"
    elif has_cmd wget; then
        run_cmd wget -O "$tarball" "$url"
    else
        die "need curl or wget to download the base"
    fi
    run_cmd mkdir -p "${tmp}/src"
    run_cmd tar -xzf "$tarball" -C "${tmp}/src" \
        "linux-${kver}/drivers/net/wireless/broadcom/brcm80211" --strip-components=1
    backup_file "$DRIVER_DIR/base"
    run_cmd cp -a "${tmp}/src/drivers/net/wireless/broadcom/brcm80211" "$DRIVER_DIR/base"
    run_cmd sh -c "printf 'VERSION=v%s\\n' '$kver' > '$DRIVER_DIR/base/VERSION'"
    ok "base refreshed to v$kver — re-run --driver to rebuild"
}

# check_base_vs_kernel: report pin-vs-kernel, offer/print the refresh on drift.
check_base_vs_kernel() {
    local pin kmajor kver
    pin="$(base_pin)"
    kver="$(uname -r)"
    kmajor="$(printf '%s' "$kver" | sed -E 's/-.*$//')"
    if [ "$pin" = "$kmajor" ]; then
        ck "base pinned v$pin matches running kernel $kver" 0
        return 0
    fi
    ck "base pinned v$pin but running kernel is $kver (DRIFT)" 2
    if link_up; then
        info "a network link is up — the base can be refreshed automatically"
        if confirm "Download the v$kmajor brcm80211 base and re-apply the patch?"; then
            refresh_base "$kmajor"
        else
            print_refresh_commands "$kmajor"
        fi
    else
        warn "no network link up — cannot auto-refresh"
        print_refresh_commands "$kmajor"
    fi
    return 0
}

# check_prerequisites: ordered prerequisite battery; returns 0 when all pass.
check_prerequisites() {
    step "Checking prerequisites"
    CHECK_FAIL=0; CHECK_WARN=0

    # 1. root
    if [ "$(id -u)" -eq 0 ]; then
        ck "running as root" 0
    else
        ck "running as root (uid $(id -u)) — install steps need sudo" 2
    fi

    # 2. hardware
    if grep -qi '14e4:43ba' <<< "$(lspci -nn 2>/dev/null)"; then
        ck "hardware: BCM43602 PCI 14e4:43ba present" 0
    else
        ck "hardware: BCM43602 PCI 14e4:43ba NOT found" 1
    fi

    # 3. distro deps
    if has_cmd dkms; then ck "dep: dkms" 0; else ck "dep: dkms missing" 1; fi
    if [ -d "/lib/modules/$(uname -r)/build" ]; then
        ck "dep: linux-headers for $(uname -r)" 0
    else
        ck "dep: linux-headers for $(uname -r) missing" 1
    fi
    if has_cmd python3; then ck "dep: python3" 0; else ck "dep: python3 missing" 1; fi
    if [ -f /usr/lib/firmware/regulatory.db ] || [ -f /lib/firmware/regulatory.db ]; then
        ck "dep: wireless-regdb (regulatory.db present)" 0
    else
        ck "dep: wireless-regdb (regulatory.db) missing" 1
    fi

    # 4. firmware files present + SHA256SUMS valid
    if ( cd "$FW_DIR" && sha256sum -c SHA256SUMS >/dev/null 2>&1 ); then
        ck "firmware files present + SHA256SUMS valid" 0
    else
        ck "firmware SHA256SUMS mismatch" 1
    fi

    # 5. driver base + patches + build present
    local missing=0 p
    for p in base "patches/brcmfmac-mbp142.patch" build apply-patch.sh; do
        if [ ! -e "$DRIVER_DIR/$p" ]; then
            error "  driver missing: $DRIVER_DIR/$p"
            missing=1
        fi
    done
    if [ "$missing" -eq 0 ]; then
        ck "driver base/ + patches/ + build/ present" 0
    else
        ck "driver base+patches+build incomplete" 1
    fi

    # 6. base version vs uname -r (hybrid refresh)
    check_base_vs_kernel

    log ""
    if [ "$CHECK_FAIL" -eq 0 ]; then
        ok "prerequisites: all passed ($CHECK_WARN warning(s))"
        return 0
    fi
    error "prerequisites: $CHECK_FAIL check(s) failed"
    return 1
}
