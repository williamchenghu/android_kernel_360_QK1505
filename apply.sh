#!/usr/bin/env bash
# QK1505 kernel patch-stack applier.
#
# Transforms this repository (patch-stack form: patches/ + apply.sh +
# PROVENANCE.md only) into the full QK1505 kernel tree:
#
#   1. fetch the pinned zeelog/mido 4.9.337 baseline (git fetch; git-bundle
#      fallback from our GitHub Release if zeelog is gone),
#   2. check it out, git-am the 9-patch QK1505 series,
#   3. cull the xiaomi mido board DTS files,
#   4. verify the final tree sha against the pin from PROVENANCE.md,
#   5. restore apply.sh/patches/PROVENANCE.md as untracked files so a
#      rerun works without a fresh clone.
#
# Run from the repository root (standalone clone, or kernel/360/QK1505
# after `repo sync`). Re-run after every `repo sync` (repo resets this
# checkout back to patch-stack form). Provenance and pins: PROVENANCE.md.
set -euo pipefail

readonly BASELINE_REPO="https://github.com/zeelog/android_kernel_xiaomi_mido"
readonly BASELINE_SHA="f530a435324e72c0da8af27244bbc0ea807e7521"
readonly BASELINE_TREE="d3b2cf957760b1c5fb4ccb7f3f1e30dc74a1109e"
readonly BASELINE_BUNDLE_URL="https://github.com/williamchenghu/android_kernel_360_QK1505/releases/download/baseline-4.9.337-f530a4353/qk1505-baseline-f530a4353.bundle"
readonly BASELINE_BUNDLE_SHA256="a1338cb82802a831da90496837dde5c23f3002851fc5ab703653eb49f7aa1aba"
readonly BASELINE_BUNDLE_REF="refs/tags/qk1505-baseline-snapshot"

# Tree pins (see PROVENANCE.md). Any mismatch aborts the apply.
readonly TREE_AFTER_PATCHES="ab690bf92bc067f5b825f4f9f9c5adf52ff18fc3"
readonly TREE_AFTER_CULL="c7ef27c0e688f1031fd19c9dd44be261ba596e7a"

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
    cp "$self_dir/PROVENANCE.md" "$stage/PROVENANCE.md"
    cp "$self_dir/README.md" "$stage/README.md"
    export QK1505_APPLY_STAGED=1
    info "staged applier to $stage"
    # no exec: the parent must stay alive so its EXIT trap cleans $stage
    bash "$stage/apply.sh" "$self_dir"
    exit $?
fi

# staged instance: this script (and patches/) lives in the staging dir.
# Clean it up on exit; the parent's trap does not survive into us.
stage=$(cd "$(dirname "$0")" && pwd)
trap 'rm -rf "$stage"' EXIT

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
# The zeelog baseline carries 12 case-duplicate path pairs (xt_TCPMSS.c /
# xt_tcpmss.c, ...) that collide on case-insensitive filesystems (macOS
# APFS): one file overwrites the other at checkout, and git status reports
# them modified forever. They are pre-existing baseline noise, not real
# local edits, so exclude those exact porcelain records from the dirty
# check (full ' M <path>' records, so other statuses on the same paths
# still count as dirty).
dirty=$(git status --porcelain --untracked-files=no | grep -Fvx -f <(printf '%s\n' "${CASE_DUPLICATE_FILES[@]}") || true)
[ -n "$dirty" ] && die "working tree not clean (excluding baseline case-duplicates); run 'repo sync' (or git reset --hard) first"

# git am / git commit need a complete identity. Fall back only if the
# host has neither a usable user.name nor a usable user.email configured
# (empty values count as missing); if only one is missing, fail loudly
# rather than half-overriding the host's identity.
git_name=$(git config user.name || true)
git_email=$(git config user.email || true)
if [ -z "${git_name}${git_email}" ]; then
    export GIT_AUTHOR_NAME="${GIT_AUTHOR_NAME:-QK1505 patch-stack}"
    export GIT_AUTHOR_EMAIL="${GIT_AUTHOR_EMAIL:-qk1505@localhost}"
    export GIT_COMMITTER_NAME="$GIT_AUTHOR_NAME"
    export GIT_COMMITTER_EMAIL="$GIT_AUTHOR_EMAIL"
fi

restore_stack() {
    # After the baseline checkout the tracked stack files are gone from
    # the worktree; put them back from the stage on ANY exit so a failed
    # apply never leaves the repo without a runnable apply.sh.
    cp "$stage/apply.sh" apply.sh 2>/dev/null && chmod +x apply.sh
    cp -R "$stage/patches" patches 2>/dev/null
    cp "$stage/PROVENANCE.md" PROVENANCE.md 2>/dev/null
    cp "$stage/README.md" README.md 2>/dev/null
}
trap 'restore_stack; rm -rf "$stage"' EXIT

# --- 1. baseline ---------------------------------------------------------
info "fetching baseline $BASELINE_SHA (primary: $BASELINE_REPO)"
if git fetch --quiet --depth 1 "$BASELINE_REPO" "$BASELINE_SHA" 2>/dev/null; then
    git checkout --quiet --detach FETCH_HEAD
    info "baseline checked out (git fetch)"
else
    info "git fetch failed; falling back to Release git bundle"
    bundle="$stage/baseline.bundle"
    curl -fsSL "$BASELINE_BUNDLE_URL" -o "$bundle" || die "cannot download $BASELINE_BUNDLE_URL"
    [ "$(sha256_of "$bundle")" = "$BASELINE_BUNDLE_SHA256" ] || die "bundle sha256 mismatch"
    git fetch --quiet "$bundle" "$BASELINE_BUNDLE_REF" \
        || die "cannot fetch baseline from bundle"
    git checkout --quiet --detach FETCH_HEAD
    info "baseline checked out (Release bundle)"
fi
[ "$(git rev-parse "HEAD^{tree}")" = "$BASELINE_TREE" ] || die "baseline tree mismatch: got $(git rev-parse "HEAD^{tree}"), expected $BASELINE_TREE"

# --- 2. patch series -----------------------------------------------------
info "applying patch series (9 patches)"
git am --quiet "$stage/patches"/*.patch || { git am --abort; die "git am failed"; }
[ "$(git rev-parse "HEAD^{tree}")" = "$TREE_AFTER_PATCHES" ] \
    || die "post-patch tree mismatch: got $(git rev-parse "HEAD^{tree}"), expected $TREE_AFTER_PATCHES"
info "post-patch tree verified: $TREE_AFTER_PATCHES (v24 tree + patch 0009: xlog panic_on_err default 0)"

# --- 3. cull mido board files ---------------------------------------------
info "culling ${#CULL_FILES[@]} xiaomi mido board DTS files"
git rm -q "${CULL_FILES[@]}"
git commit -q -m "QK1505: cull xiaomi mido board DTS files (unused by QK1505)"
[ "$(git rev-parse "HEAD^{tree}")" = "$TREE_AFTER_CULL" ] \
    || die "post-cull tree mismatch: got $(git rev-parse "HEAD^{tree}"), expected $TREE_AFTER_CULL"

info "done: QK1505 kernel tree ready (tree $TREE_AFTER_CULL)"

# The stack files are restored by the EXIT trap (on success and failure
# alike), so a bare rerun works without a fresh clone.
info "restored apply.sh, patches/, PROVENANCE.md, README.md (untracked)"
info "next: lunch lineage_QK1505-ap2a-userdebug && m"
