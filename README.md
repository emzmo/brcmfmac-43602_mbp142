# wifi_v3 — Full-feature WiFi for MacBookPro14,2 (BCM43602) on Arch Linux

**wifi_v3 = wifi_v2 + CLM patches (5GHz unlock) + boot guard (cold-boot self-heal).**

Ready-to-deploy package for the Broadcom BCM43602 (PCI `14e4:43ba`) in the
MacBook Pro 14,2. This is the final build: stable 2.4G with proper signal
(−51 dBm class), **5GHz unlocked** (UNII-1 ch36-48 working, UNII-3 ch149-165
authorized), and automatic cold-boot wedge recovery.

## What it changes vs wifi_v2

**1. The firmware `.bin`** — same embedded NVRAM block as v2 (boardtype 0x171,
ccode IE, boardflags2=0x800002 for RSSI, RF-control vars) **plus two CLM
patches applied to the embedded CLM data at offset 0x8A39C**:

| CLM patch | What | Effect |
|---|---|---|
| UNII-1 | Clear 0x8000 on 3 records (ch34-48) | 5GHz scanning enabled on non-DFS channels |
| UNII-3 | Repurpose 5 high-band records to ch149-165 | UNII-3 channels authorized in band table |

**2. A systemd boot guard** (`brcmfmac-wedge-recovery.service`) — 20s after
boot, checks if wlan0 is connected. If not, performs the PCIe remove/rescan
ritual automatically. Recovers the cold-boot TX wedge (caused by
boardflags2=0x800002) in ~45s with no user intervention. This is a
**fallback**; the in-driver wedge watchdog (driver-side B4) is the primary
self-heal.

**3. The driver** — a clean out-of-tree DKMS build (`brcmfmac-mbp142` 1.0.0)
maintained as "base + patch + scaffolding" (see `driver/apply-patch.sh`).

## Quick start

```bash
# one-command install (menu-driven)
sudo scripts/install.sh
#   -> select "2. Install everything"

# or, non-interactively:
sudo scripts/install.sh --install --yes

# reboot to activate
sudo systemctl reboot

# after reboot (~45s for the boot guard), verify:
sudo scripts/verify.sh IE
# expect: 6/6 PASS
```

## The installer

`scripts/install.sh` is a menu-driven, all-in-one installer with non-interactive
flags. No flags → interactive menu:

```
  1. Check prerequisites
  2. Install everything
  3. Advanced options
  4. Quit
```

`Advanced options` offers granular steps:

```
  1. Build & install driver only
  2. Patch & install firmware only
  3. Verify installation only
  4. Install/remove boot guard
  5. Uninstall driver + firmware
  6. Back
```

### Non-interactive flags

| Flag | Action |
|---|---|
| `--check` | Verify prerequisites (root, hardware, deps, firmware, driver, base-vs-kernel) |
| `--install` | check → driver → firmware → boot guard → verify |
| `--driver` | Build + install the DKMS driver only |
| `--firmware` | Install firmware only |
| `--verify` | Run `verify.sh` and report 6/6 |
| `--bootguard` | Install the wedge-recovery boot guard |
| `--uninstall` | Remove driver + firmware + config + boot guard |
| `--yes` | Assume yes to all confirmation prompts |
| `--debug` | Also write `debug=0x1F1000` modprobe conf |
| `--rebuild-firmware` | Re-patch the `.bin` from pristine before installing |
| `--dry-run` | Echo destructive commands instead of executing (also `DRY_RUN=1` env) |

Example:

```bash
sudo scripts/install.sh --check                # prerequisites, read-only
sudo scripts/install.sh --install --yes        # full install, unattended
sudo scripts/install.sh --uninstall --yes      # remove everything
```

### Hybrid base-vs-kernel refresh

The driver is pinned to a kernel base version (`driver/base/VERSION`). `--check`
compares the pin to `uname -r`:

- **Match** → nothing to do.
- **Mismatch** → it reports the drift; if a network link is up it **offers** to
  download the matching brcm80211 base from git.kernel.org and re-apply the
  patch; if offline it **prints** the exact manual download/extract/re-pin
  commands to run yourself.

### Idempotency & safety

- Re-running `--install` is safe: it detects an existing DKMS registration, an
  already-enabled boot guard, and already-installed firmware.
- Nothing is silently overwritten: the currently-installed firmware and module
  are **backed up** (timestamped `.bak`) before any write to `/lib/firmware`,
  DKMS, `/etc/modprobe.d`, or systemd.
- Every destructive step asks for confirmation (or requires `--yes`).

## Rebuilding from the pristine blob

```bash
python3 scripts/patch-firmware.sh --country IE --regrev 15 \
    --mac dc:a9:04:78:42:c8 --clm-all
# -> brcmfmac43602-pcie.bin (sha256 634e2a54…) + the .txt
```

Override with `--country`, `--mac`, `--boardflags2 stock`, `--no-clm` etc.
Run `python3 scripts/patch-firmware.sh --help` for all options.

## What works

| Feature | Status | Detail |
|---|---|---|
| 2.4 GHz STA | **WORKING** | −51 dBm, 68-89% signal, 0% loss |
| 5 GHz UNII-1 (ch36-48) | **WORKING** | validated −46 dBm, 600 Mbit/s on ch36 |
| 5 GHz UNII-3 (ch149-165) | **AUTHORIZED** | ht40allow HT40, no AP tested |
| Cold-boot stability | **AUTO-RECOVERS** | boot guard: ~45s, no user action |
| verify.sh | **6/6 PASS** | |
| WPA2-PSK | **WORKING** | 4-way handshake completes |
| AP mode | **WORKING** (radio level) | tested via NM hotspot |
| P2P | **WORKING** (mechanism) | p2p_find accepted, no peers nearby |

## What doesn't work

| Feature | Status | Reason |
|---|---|---|
| 5 GHz DFS (ch52-144) | **BLOCKED** | firmware 7.35 requires DFS state machine; clearing 0x8000 crashes PSM |
| Suspend/resume | **UNTESTED** | known system crasher on earlier builds (s2idle + WoWLAN) |
| Cold boot (first 20s) | **WEDGED** | boardflags2=0x800002 causes TX wedge; boot guard recovers automatically |

## Requirements

- MacBook Pro 14,2 with BCM43602 rev 2 (PCI `14e4:43ba`)
- Arch Linux (tested on kernel 7.2.4-arch1-2)
- `linux-headers` (matching your kernel), `dkms`, `networkmanager`,
  `wireless-regdb`
- `wpa_supplicant` (pulled by NetworkManager)

## Cold-boot behavior

On cold boot, the firmware comes up with a wedged TX path (caused by the
`BFL2_BT_SHARE_ANT0` flag in boardflags2=0x800002, which is the hardware
SROM-confirmed correct value but the 7.35 firmware doesn't handle it
correctly at cold init). The boot guard service detects this 20s after
boot and performs a PCIe remove/rescan, which re-downloads the firmware
and brings up the TX path correctly. Total recovery: ~45s. No user
intervention needed.

If the boot guard fails (rare), manual recovery:
```bash
echo 1 | sudo tee /sys/bus/pci/devices/0000:02:00.0/remove
sleep 2
echo 1 | sudo tee /sys/bus/pci/rescan
```

## Files

```
firmware/
  brcmfmac43602-pcie.bin           patched firmware (the actual fix)
  brcmfmac43602-pcie.bin.pristine  unmodified reference (for diffing)
  brcmfmac43602-pcie.txt           NVRAM — two-key 5G unlock
  SHA256SUMS                       integrity reference
driver/                           base + patches + scaffolding (see apply-patch.sh)
  base/                           pinned, unmodified brcm80211 subtree
  patches/brcmfmac-mbp142.patch   the semantic diff
  build/                          out-of-tree scaffolding (Kbuild, dkms.conf, …)
  apply-patch.sh                  check → patch → scaffold
scripts/
  install.sh                      menu-driven, all-in-one installer (entry)
  lib/common.sh                   colours, logging, root check, prompt/backup helpers
  lib/check.sh                    prerequisites + hybrid base-vs-kernel refresh
  lib/driver.sh                   apply-patch → dkms build/install → config
  lib/firmware.sh                 verify + (re-patch or pre-patched) install
  lib/verify.sh                   verify.sh wrapper (6/6 report)
  lib/bootguard.sh                install/remove the systemd wedge-recovery service
  lib/uninstall.sh                reverse the install
  patch-firmware.sh               build the .bin from pristine (+ CLM patches)
  verify.sh                       post-install verification battery
  brcmfmac-wedge-recovery.sh      boot guard script
INSTALL.md                        step-by-step fresh-install guide
HISTORY-dev.md                    every change and its evidence
```

## Legal note

Firmware blobs are Broadcom firmware as redistributed by `linux-firmware`
(same license terms). The `.txt`/NVRAM values are device-identity and
board-configuration data for interoperability. Driver sources: Linux
kernel brcmfmac (GPL) with local modifications.
