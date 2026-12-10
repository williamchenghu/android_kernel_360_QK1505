# android_kernel_360_QK1505 (patch-stack form)

360 N4S Snapdragon (QK1505) kernel, **Linux 4.9.337**. This repo stores only
our work — an 8-patch series over a pinned zeelog/mido 4.9.337 baseline —
~1 MiB clone instead of a ~183 MiB full tree. The full tree is reconstructed
at build time by [`apply.sh`](apply.sh); every input is pinned and verified
by tree sha. Baseline sources, tree pins, per-patch hardware-verified
versions and safety locks: [`PROVENANCE.md`](PROVENANCE.md).

## Build

```bash
repo sync
kernel/360/QK1505/apply.sh          # or: ./apply.sh in a standalone clone
lunch lineage_QK1505-ap2a-userdebug
m
```

`apply.sh` is idempotent — re-run it after every `repo sync` (repo resets
this checkout back to patch-stack form). It:

1. fetches baseline `f530a4353` from `zeelog/android_kernel_xiaomi_mido`
   (falls back to a [Release git bundle](https://github.com/williamchenghu/android_kernel_360_QK1505/releases/tag/baseline-4.9.337-f530a4353) on this repo if that is gone),
2. `git am`s `patches/0001..0008.patch`,
3. culls the 9 unused xiaomi mido board DTS files,
4. verifies the final tree sha against the pin.

## Layout

```
patches/0001..0008.patch   our QK1505 series (board files live inside)
apply.sh                   baseline fetch → patch → cull → verify
PROVENANCE.md              pins, baseline sources, hardware-verified lineage
```
