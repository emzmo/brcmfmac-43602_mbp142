#!/usr/bin/env bash
# verify.sh — wrapper around the top-level verify.sh battery (sourced).

# run_verify [country]: run scripts/verify.sh and report 6/6 vs not.
run_verify() {
    local cc="${1:-IE}"
    step "Verifying installation (verify.sh $cc)"
    local script="$SCRIPT_DIR/verify.sh"
    if [ "${DRY_RUN}" = "1" ]; then
        log "  [dry-run] bash $script $cc"
        return 0
    fi
    local out
    out="$(bash "$script" "$cc" 2>&1)"
    printf '%s\n' "$out"
    if grep -q 'ALL GOOD' <<< "$out"; then
        ok "verify: ALL GOOD (6/6 PASS)"
        return 0
    fi
    warn "verify: not 6/6 — see output above"
    return 1
}
