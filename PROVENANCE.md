# PROVENANCE — QK1505 kernel patch stack

This repository stores **only what we wrote**. The full kernel tree is
reconstructed at build time from a pinned external baseline plus the patch
series in [`patches/`](patches/). Clone size ~1 MiB instead of ~183 MiB.

## What is ours, and where it lives

| Content | Form in this repo | Count |
|---|---|---|
| QK1505 commit series | `patches/0001..0016.patch` (`git format-patch`) | 16 patches |
| Board files (DTS/defconfig) | **inside the patches** — the board files are new in 0001 and modified by 0002/0003/0006/0007/0010/0011/0012/0014/0015, so a separate `dts-qk1505/` copy would fight `git am` and drift from the patches (one fact, one home) | 10 board files |
| Applier | [`apply.sh`](apply.sh) | 1 script |
| This provenance record | `PROVENANCE.md` | 1 file |

Patches 0001–0008 are the pre-squash development history of the merged
commits `4035f7417251` → `a46f2b5d1a50` → `b1f65b35f193` on the former
full-tree `lineage-21.0` (display series = pre-squash PR
williamchenghu/android_kernel_360_QK1505#2); that 8-patch series' end
tree is **byte-identical** to the merged, hardware-verified v24 tip.
Patch 0009 (`mdss: default xlog panic_on_err to 0`) post-dates the
v24 hardware verification: it changes one baseline default so display
timeouts no longer panic→watchdog-bite the kernel (suspected mechanism
of the ~4300 s v18 recovery death, #36). Hardware-verified as v25:
boot-verified plus an 11.3 h overnight soak (0 dropouts, 0 underruns,
0 display faults — 9.5× past the v18 death point); no display timeout
occurred during the soak, so the panic path stayed unexercised.
Runtime re-enable via debugfs `/sys/kernel/debug/mdp/xlog/panic`.

## Pins

| Pin | Value | Meaning |
|---|---|---|
| Baseline commit | `f530a435324e72c0da8af27244bbc0ea807e7521` | zeelog/mido `mm: Restore vmcscan default swappiness value (60)`, 2024-09-15 |
| Baseline tree | `d3b2cf957760b1c5fb4ccb7f3f1e30dc74a1109e` | `apply.sh` verifies the checkout before patching |
| Tree after 0001–0008 (v24 tree) | `f951fe71be73ed0e815f5d1966dfb5637ca32591` | = former full-tree `lineage-21.0` tip `b1f65b35f193` tree; the **hardware-verified v24 tree** |
| Tree after patches (incl. 0016) | `4e3cb017028230d6d555d8ca49c060a4056297fa` | v24 tree + patches 0009–0016; what `apply.sh` verifies after `git am` |
| Tree after cull | `944ae9f4f1ef01a31504268586bbbe05381e4940` | end state of `apply.sh`; `CONFIG_MACH_XIAOMI_C6`'s dtb rule would be a no-op anyway — our defconfig never sets it |

## Baseline sources (in priority order)

1. **Primary**: `git fetch --depth 1 https://github.com/zeelog/android_kernel_xiaomi_mido f530a4353…`
2. **Fallback**: git bundle on our own repo — `releases/download/baseline-4.9.337-f530a4353/qk1505-baseline-f530a4353.bundle`
   (181 MiB, sha256 `a1338cb82802a831da90496837dde5c23f3002851fc5ab703653eb49f7aa1aba`, ref `refs/tags/qk1505-baseline-snapshot` → tree-identical snapshot commit `198d2528854d`) — protects against zeelog (a personal repo) vanishing.
   A bundle, not a tarball: the baseline contains 12 case-duplicate path pairs (`xt_TCPMSS.c`/`xt_tcpmss.c`, …) whose tar extraction **corrupts on case-insensitive filesystems** (macOS APFS), failing the tree pin. `git fetch` from the bundle checks out collision-free.

## Why image byte-compare is impossible (and what the real invariant is)

The Android kernel build embeds the building tree's git sha into the kernel
release string (`4.9.337-perf-g<sha>`, via `scripts/setlocalversion`), so
every rebuild from a different history produces a different `recovery.img`
even from an identical tree. The v24-verified image additionally was built
from a since-deleted 23-commit TEMP branch. The verified invariant is the
**tree**, not the binary: `apply.sh` pins and checks the tree shas above.
The issue's own escape hatch ("differences fully explained → compare trees
instead of binaries") applies.

## Hardware-verified lineage (per-patch verification version)

| Patch | Subject | Verified at |
|---|---|---|
| 0001 | QK1505: Port MSM8953 QRD SKU3 DTS, qk1505_defconfig, and FT8716 safety locks | v1–v13 (PR#1 era, boot-verified from `4035f7417`) |
| 0002 | arm64: dts: qk1505: restore stock Speed Bin 2 tables and reserved-memory | v13 (PR#1, `recovery-qk1505-bin2-memfix.img`, #29/#35 freeze fixed) |
| 0003 | dts: qk1505: route panel backlight PWM via PMI8950 LPG DTEST1 → MPP4 DTEST2 | v19 (backlight lit, user-verified) |
| 0004 | mdss: keep MDP on physical addresses and GDSC powered on lk2nd boots | verified only as part of the PR#2 series end-state (v23/v24); not individually bisected |
| 0005 | mdss_dsi: TPG FIFO command path and inherited-controller handling | verified only as part of the PR#2 series end-state (v23/v24); not individually bisected |
| 0006 | dts+mdss_fb: dedicated 16 MiB contiguous fb carveout heap | v23 (`recovery-v23-fbcarve.img`, UI/touch/keys user-verified) |
| 0007 | dts: qk1505: fix android fstab system dev path | v24 (`recovery-v24-fstab.img`) |
| 0008 | mdss: lk2nd ctl handoff hardening and register-level diagnostics | v24 |
| 0009 | mdss: default xlog panic_on_err to 0 (debugfs overridable) | v25 (`recovery-v25-xlogpanic0.img`, #36): boot-verified + 11.3 h overnight soak, 0 dropouts, 0 underruns, 0 display faults; `panic_on_err=0` confirmed live on hardware |
| 0010 | dts: qk1505: add lk2nd ramoops reservation | Hardware-verified on QK1505 (#23): captured full 212 KiB normal-boot console via `fastboot oem ramoops console` |
| 0011 | dts+defconfig: qk1505: back ION heap 25 with 256 MiB CMA and raise CMA_AREAS | Hardware-verified on QK1505 (#23): clean Android UI + `venus: Brought out of reset` + OMX HW codecs registered |
| 0012 | dts: qk1505: switch panel backlight PWM to PM8953 pwm@bc00 | Hardware-verified on QK1505 (#23, with 0013 + 0014): brightness slider and pitch-black screen-off working |
| 0013 | spmi: pmic-arb: allow APPS write to PM8953 PWM (PPID 0x1bc) on v2 | Hardware-verified on QK1505 (#23): zero SPMI errors; APPS PWM control working |
| 0014 | dts: qk1505: set pm8953_mpp4 output-low so PWM backlight is non-inverted | Hardware-verified on QK1505 (#23, `boot-m2a-pwm-v2-signed.img`): non-inverted brightness slider and pitch-black lock screen |
| 0015 | ASoC: qk1505: fix MBHC jack detection and drive 5-pulse external speaker PA | Hardware-verified on QK1505 (#23, `boot-m2a-audio3-signed.img`): ringtones and YouTube play cleanly through internal loudspeaker (3.5 mm headset untested) |
| 0016 | power: reset: msm-poweroff: route bootloader/lk2nd reboot to lk2nd 23.1 fastboot | Hardware-verified on QK1505 (#53): hands-free round-trip LineageOS 21 → `adb reboot bootloader` → `lk2nd 23.1` fastboot → `fastboot reboot` → LineageOS 21 (verified via 1-instruction equivalent patch; `aboot` escape hatch pending full rebuild) |

Full hardware evidence: williamchenghu/android_device_360_QK1505#36 (comments `7600832498` v23/v24; `7642223940` v25 boot + 11.3 h soak).

## Mido cull (Phase 3)

`apply.sh` deletes 9 xiaomi mido board DTS files after applying the patch series:
`arch/arm64/boot/dts/qcom/mido/` (8 `.dtsi`) + `msm8953-qrd-sku3-mido.dts`.
The issue estimated ~20 candidates; the measured set of board DTS files is 9.
Other mido-named content (`mido_defconfig`, `vendor/mido_defconfig`,
`fpc_mido/`, `goodix_mido/` fingerprint drivers) is **not** board DTS and
stays (out of the issue's cull scope). Nothing in the QK1505 include chain
references any culled file, and their dtb rule (`msm8953-qrd-sku3-mido.dtb`)
is guarded by `CONFIG_MACH_XIAOMI_C6`, never set by `qk1505_defconfig`.

## Safety locks (verified in the reconstructed tree)

- `FTS_AUTO_UPGRADE_EN 0` and `FTS_GESTURE_EN 0` (`focaltech_config.h`, patches 0001)
- `CONFIG_BUILD_ARM64_APPENDED_DTB_IMAGE_NAMES="qcom/msm8953-qrd-sku3-qk1505"` (defconfig)
- `dt_size=0` on all boot/recovery images (device-repo `BoardConfig.mk`)
- `boot.img < 63.5 MiB` (lk2nd 23.1 must stay within `/boot+0..512 KiB`)

## Cross-repo wiring

- Device repo `local_manifests/qk1505.xml` pins `kernel/360/QK1505` to `lineage-21.0` — unchanged (the patch-stack form lives on the same branch name).
- `TARGET_KERNEL_SOURCE := kernel/360/QK1505` (`BoardConfig.mk`) — unchanged.
- Build flow: `repo sync` → `apply.sh` → `lunch lineage_QK1505-ap2a-userdebug` → `m`. `apply.sh` is idempotent; re-run it after every `repo sync`.
- Issue #38 measured the series as "6 patches"; the actual pre-squash series is 8 (port + speed-bin + 6 display commits). This repo carried those 8; patches 0009–0016 are post-v24 additions (xlog panic default, ramoops, 256 MiB CMA ION heap 25 + `CONFIG_CMA_AREAS=16`, PM8953 `pwm@bc00`, SPMI `0x1bc` APPS write allow, MPP4 `output-low` non-inverted PWM, MBHC + 5-pulse external speaker PA, and hands-free `lk2nd 23.1` fastboot reboot routing), so the series is now 16.
