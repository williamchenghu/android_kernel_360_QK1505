#!/usr/bin/env bash
# QK1505 kernel patch-stack applier.
#
# Transforms this repository (patch-stack form: patches/ + apply.sh +
# PROVENANCE.md only) into the full QK1505 kernel tree:
#
#   1. fetch the pinned zeelog/mido 4.9.337 baseline (git fetch; tarball
#      fallback from our GitHub Release),
#   2. check it out, git-am the 8-patch QK1505 series,
#   3. cull the xiaomi mido board DTS files,
#   4. verify the final tree sha against the pin from PROVENANCE.md.
#
# Run from the repository root (standalone clone, or kernel/360/QK1505
# after `repo sync`). Re-run after every `repo sync` (repo resets this
# checkout back to patch-stack form). Provenance and pins: PROVENANCE.md.
set -euo pipefail

readonly BASELINE_REPO="https://github.com/zeelog/android_kernel_xiaomi_mido"
readonly BASELINE_SHA="f530a435324e72c0da8af27244bbc0ea807e7521"
readonly BASELINE_TREE="d3b2cf957760b1c5fb4ccb7f3f1e30dc74a1109e"
readonly BASELINE_TARBALL_URL="https://github.com/williamchenghu/android_kernel_360_QK1505/releases/download/baseline-4.9.337-f530a4353/qk1505-baseline-f530a4353.tar.xz"
readonly BASELINE_TARBALL_SHA256="ef4a9bb79a5393e57d58440cd0f2bcac439f17ba685f9a5991c1b1d47e40280d"

# Tree pins (see PROVENANCE.md). Any mismatch aborts the apply.
readonly TREE_AFTER_PATCHES="f951fe71be73ed0e815f5d1966dfb5637ca32591"
readonly TREE_AFTER_CULL="50ba6f109d3039e5a4fa831c3b1df3394c5b949b"

# xiaomi mido board DTS files carried by the baseline but unused by QK1505.
# Referenced only by Makefile rules under CONFIG_MACH_XIAOMI_C6, which
# qk1505_defconfig never sets; nothing in the QK1505 include chain uses them.
readonly CULL_FILES=(
    arch/arm64/boot/dts/qcom/mido/mido-gpu-oc.dtsi
    arch/arm64/boot/dts/qcom/mido/msm8953-audio-mido.dtsi
    arch/arm64/boot/dts/qcom/mido/msm8953-camera-sensor-qrd-mido.dtsi
    arch/arm64/boot/dts/qcom/mido/msm8953-display-mido.dtsi
    arch/arm64/boot/dts/qcom/mido/msm8953-general-mido.dtsi
    arch/arm64/boot/dts/qcom/mido/msm8953-memory-mido.dtsi
    arch/arm64/boot/dts/qcom/mido/msm8953-mido.dtsi
    arch/arm64/boot/dts/qcom/mido/msm8953-pinctrl-mido.dtsi
    arch/arm64/boot/dts/qcom/msm8953-qrd-sku3-mido.dts
)

# Case-duplicate paths in the zeelog baseline (both spellings tracked; they
# collide on case-insensitive filesystems). See the dirty check below.
readonly CASE_DUPLICATE_FILES=(
    " M include/uapi/linux/netfilter/xt_CONNMARK.h"
    " M include/uapi/linux/netfilter/xt_DSCP.h"
    " M include/uapi/linux/netfilter/xt_MARK.h"
    " M include/uapi/linux/netfilter/xt_RATEEST.h"
    " M include/uapi/linux/netfilter/xt_TCPMSS.h"
    " M include/uapi/linux/netfilter_ipv4/ipt_ECN.h"
    " M include/uapi/linux/netfilter_ipv4/ipt_TTL.h"
    " M include/uapi/linux/netfilter_ipv6/ip6t_HL.h"
    " M net/netfilter/xt_DSCP.c"
    " M net/netfilter/xt_HL.c"
    " M net/netfilter/xt_RATEEST.c"
    " M net/netfilter/xt_TCPMSS.c"
)

die() { echo "apply.sh: error: $*" >&2; exit 1; }
info() { echo ">>> $*"; }

sha256_of() {
    if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | cut -d' ' -f1
    else shasum -a 256 "$1" | cut -d' ' -f1; fi
}

# --- stage a copy of this script + patches out of the tree: checking out
# the baseline below replaces the working tree, which would delete us.
if [ -z "${QK1505_APPLY_STAGED:-}" ]; then
    self_dir=$(cd "$(dirname "$0")" && pwd) || die "cannot resolve script dir"
    ls "$self_dir"/patches/0001-*.patch >/dev/null 2>&1 || die "run from the patch-stack repo root (patches/ not found next to apply.sh)"
    stage=$(mktemp -d) || die "mktemp failed"
    trap 'rm -rf "$stage"' EXIT
    cp "$self_dir/apply.sh" "$stage/apply.sh"
    cp -R "$self_dir/patches" "$stage/patches"
    export QK1505_APPLY_STAGED=1
    info "staged applier to $stage"
    exec bash "$stage/apply.sh" "$self_dir"
fi

# staged instance: this script (and patches/) lives in the staging dir
stage=$(cd "$(dirname "$0")" && pwd)

repo_dir=${1:?internal: original repo dir}
cd "$repo_dir" || die "cannot cd to $repo_dir"
git rev-parse --show-toplevel >/dev/null 2>&1 || die "not a git repository"
toplevel=$(git rev-parse --show-toplevel)
[ "$(pwd -P)" = "$(cd "$toplevel" && pwd -P)" ] || die "run from the repo root ($toplevel)"

head_tree=$(git rev-parse "HEAD^{tree}" 2>/dev/null || echo none)
if [ "$head_tree" = "$TREE_AFTER_CULL" ]; then
    info "kernel tree already applied (tree $TREE_AFTER_CULL); nothing to do"
    exit 0
fi

# The zeelog baseline carries 12 case-duplicate path pairs (xt_TCPMSS.c /
# xt_tcpmss.c, ...) that collide on case-insensitive filesystems (macOS
# APFS): one file overwrites the other at checkout, and git status reports
# them modified forever. They are pre-existing baseline noise, not real
# local edits, so exclude them from the dirty check.
dirty=$(git status --porcelain | grep -Fvx -f <(printf '%s\n' "${CASE_DUPLICATE_FILES[@]}" | sed 's/^...//') || true)
[ -n "$dirty" ] && die "working tree not clean (excluding baseline case-duplicates); run 'repo sync' (or git reset --hard) first"

# git needs a committer identity; fall back if the build host has none.
if ! git config user.email >/dev/null 2>&1; then
    export GIT_AUTHOR_NAME="${GIT_AUTHOR_NAME:-QK1505 patch-stack}"
    export GIT_AUTHOR_EMAIL="${GIT_AUTHOR_EMAIL:-qk1505@localhost}"
    export GIT_COMMITTER_NAME="$GIT_AUTHOR_NAME"
    export GIT_COMMITTER_EMAIL="$GIT_AUTHOR_EMAIL"
fi

# --- 1. baseline ---------------------------------------------------------
info "fetching baseline $BASELINE_SHA from $BASELINE_REPO"
if git fetch --quiet --depth 1 "$BASELINE_REPO" "$BASELINE_SHA" 2>/dev/null; then
    git checkout --quiet --detach FETCH_HEAD
    info "baseline checked out (git fetch)"
else
    info "git fetch failed; falling back to Release tarball"
    tarball="$stage/baseline.tar.xz"
    curl -fsSL "$BASELINE_TARBALL_URL" -o "$tarball" || die "cannot download $BASELINE_TARBALL_URL"
    [ "$(sha256_of "$tarball")" = "$BASELINE_TARBALL_SHA256" ] || die "tarball sha256 mismatch"
    git branch -D qk1505-baseline >/dev/null 2>&1 || true
    git checkout --quiet --orphan qk1505-baseline
    git rm -rqf .
    tar -xf "$tarball" || die "tarball extraction failed"
    git add -A
    git commit -q -m "QK1505: import zeelog/mido baseline $BASELINE_SHA (from Release tarball)"
    info "baseline imported from tarball"
fi
[ "$(git rev-parse "HEAD^{tree}")" = "$BASELINE_TREE" ] || die "baseline tree mismatch: got $(git rev-parse "HEAD^{tree}"), expected $BASELINE_TREE"

# --- 2. patch series -----------------------------------------------------
info "applying patch series (8 patches)"
git am --quiet "$stage/patches"/*.patch || { git am --abort; die "git am failed"; }
[ "$(git rev-parse "HEAD^{tree}")" = "$TREE_AFTER_PATCHES" ] \
    || die "post-patch tree mismatch: got $(git rev-parse "HEAD^{tree}"), expected $TREE_AFTER_PATCHES"
info "post-patch tree verified: $TREE_AFTER_PATCHES (hardware-verified v24 tree)"

# --- 3. cull mido board files ---------------------------------------------
info "culling ${#CULL_FILES[@]} xiaomi mido board DTS files"
git rm -q "${CULL_FILES[@]}"
git commit -q -m "QK1505: cull xiaomi mido board DTS files (unused by QK1505)"
[ "$(git rev-parse "HEAD^{tree}")" = "$TREE_AFTER_CULL" ] \
    || die "post-cull tree mismatch: got $(git rev-parse "HEAD^{tree}"), expected $TREE_AFTER_CULL"

info "done: QK1505 kernel tree ready (tree $TREE_AFTER_CULL)"
info "next: lunch lineage_QK1505-ap2a-userdebug && m"
