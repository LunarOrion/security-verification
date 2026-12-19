#!/usr/bin/env bash
set -o pipefail
set -u

BASE="$(cd "$(dirname "$0")" && pwd)"
REV="79a45b35139313591bdf70ca36b6111057e5e653"
REPO="$BASE/repo"
REPO_BEHAVIOR="$BASE/repo-behavior"
LOGS="$BASE/logs"
mkdir -p "$LOGS"
cd "$BASE"

echo "=== toolchain ==="
uname -a
rustc --version
cargo --version
git --version

echo
echo "=== clone/checkout repo at $REV ==="
if [ ! -d "$REPO/.git" ]; then
    git clone https://github.com/TaimWay/java-manager.git "$REPO" || exit 1
fi
git -C "$REPO" fetch --all --tags
git -C "$REPO" checkout --force "$REV" || exit 1
echo "repo HEAD=$(git -C "$REPO" rev-parse HEAD)"

echo
echo "=== step 1: cargo check on main ($REV) ==="
(cd "$REPO" && cargo check 2>&1 | tee "$LOGS/macos-cargo-check-main.log")
echo "cargo check exit=$?"

echo
echo "=== step 2: behavior check after applying PR #2 type annotation ==="
if [ ! -d "$REPO_BEHAVIOR/.git" ]; then
    git clone "$REPO" "$REPO_BEHAVIOR" || exit 1
fi
git -C "$REPO_BEHAVIOR" checkout --force "$REV"
git -C "$REPO_BEHAVIOR" reset --hard "$REV"
git -C "$REPO_BEHAVIOR" clean -fd

if curl -fsSL https://github.com/TaimWay/java-manager/pull/2.diff -o "$LOGS/pr2.diff"; then
    if git -C "$REPO_BEHAVIOR" apply "$LOGS/pr2.diff"; then
        (cd "$REPO_BEHAVIOR" && cargo check 2>&1 | tee "$LOGS/macos-cargo-check-pr2.log")
        echo "pr2 cargo check exit=$?"
        (cd "$REPO_BEHAVIOR" && printf 'f\n' | cargo run --example search 2>&1 | tee "$LOGS/macos-full-search-after-pr2.log")
        echo "search example exit=$?"
    else
        echo "PR #2 diff apply failed; see $LOGS/pr2.diff"
    fi
else
    echo "failed to download PR #2 diff (network?)"
fi

echo
echo "=== done. Logs are in $LOGS ==="
