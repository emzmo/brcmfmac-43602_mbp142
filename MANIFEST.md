# MANIFEST.md — brcmfmac43602 delivery integrity

SHA256 integrity reference for the delivered package. Verify with:

```sh
cd build/
sha256sum -c SHA256SUMS      # 16 files, must report OK
```

## Provenance pins

| Item | Pinned value |
|---|---|
| Driver base (kernel brcm80211 subtree) | `VERSION=v7.3.6` |
| Base tag object | `85d16ac9f18cce70f9eed48301ab2f4e293ade9f` |
| Base commit | `1a0388846138eda9f6eb4258ff227a223afc2f52` |
| Base repo | `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git` |
| Base subtree | `drivers/net/wireless/broadcom/brcm80211` |

See `driver/base/VERSION` for the full provenance record.

## Patched firmware build hash

| File | SHA256 | Meaning |
|---|---|---|
| `firmware/brcmfmac43602-pcie.bin` | `634e2a54…e627` | the patched build (byte-exact, 635,449 B) |
| `firmware/brcmfmac43602-pcie.bin.pristine` | `bf4cfc23…7862d` | unmodified upstream reference |
| `firmware/brcmfmac43602-pcie.txt` | `356e8b09…c44f7` | NVRAM (two-key 5G unlock) |

## Contents covered by SHA256SUMS

- `firmware/` — the three blobs above.
- `driver/patches/brcmfmac-mbp142.patch` — the semantic diff rebased onto v7.3.6.
- `driver/base/VERSION` — the provenance pin.
- `scripts/*.sh` + `scripts/lib/*.sh` — the hardened installer (8 scripts + 4 top-level).

## Loaded module (build result, not a hashed file)

- DKMS module: `brcmfmac-mbp142` 1.0.0, srcversion `D352FB11164117EEEB0DA23`.
- Rebuilding `apply-patch.sh` → `make` reproduces that exact srcversion.
