#!/usr/bin/env bash
set -o pipefail

BASE="$(cd "$(dirname "$0")" && pwd)"
REV="79a45b35139313591bdf70ca36b6111057e5e653"
REPO="$BASE/repo"
LOGS="$BASE/logs"
FIX="/dev/shm/jm-linux-verify"
TMP_HOME="/tmp/jm-linux-verify-tmp-home"
mkdir -p "$LOGS"
cd "$BASE"

echo "=== toolchain ==="
uname -a
rustc --version
cargo --version
git --version
javac -version

if [ ! -d /dev/shm ]; then
    echo "/dev/shm is required for HOME-path fixtures"
    exit 1
fi

echo
echo "=== clone/checkout repo at $REV ==="
if [ ! -d "$REPO/.git" ]; then
    git clone https://github.com/TaimWay/java-manager.git "$REPO" || exit 1
fi
git -C "$REPO" fetch --all --tags
git -C "$REPO" checkout --force "$REV" || exit 1
echo "repo HEAD=$(git -C "$REPO" rev-parse HEAD)"

echo
echo "=== resolve JAVA_HOME ==="
if [ -z "$JAVA_HOME" ] || [ ! -x "$JAVA_HOME/bin/java" ]; then
    JAVA_BIN="$(command -v java || true)"
    if [ -n "$JAVA_BIN" ]; then
        JAVA_REAL="$(readlink -f "$JAVA_BIN")"
        JAVA_HOME="$(dirname "$(dirname "$JAVA_REAL")")"
    fi
fi
if [ -z "$JAVA_HOME" ] || [ ! -x "$JAVA_HOME/bin/java" ]; then
    echo "Could not determine JAVA_HOME; set JAVA_HOME and rerun"
    exit 1
fi
echo "JAVA_HOME=$JAVA_HOME"

echo
echo "=== build debug/release verification binaries ==="
cargo build --quiet || exit 1
cargo build --quiet --release || exit 1
BIN_DBG="$BASE/target/debug/jm-linux-verify"
BIN_REL="$BASE/target/release/jm-linux-verify"

echo
echo "=== compile Java fixtures ==="
rm -rf "$BASE/java-out"
mkdir -p "$BASE/java-out"
javac -d "$BASE/java-out" "$BASE/java/SignalApp.java" "$BASE/java/NonUtf8App.java" || exit 1

echo
echo "=== prepare fake JAVA_HOME and search fixtures ==="
rm -rf "$FIX" "$TMP_HOME"
mkdir -p "$FIX" "$TMP_HOME"

mk_home() {
    h="$1"
    mkdir -p "$h/bin"
    printf 'IMPLEMENTOR="TestVendor"\nJAVA_VERSION="17.0.1"\nOS_ARCH="x86_64"\n' > "$h/release"
}

mk_home "$FIX/flood"
cat > "$FIX/flood/bin/java" <<'SCRIPT'
#!/bin/sh
head -c "$FLOOD_BYTES" /dev/zero | tr '\0' 'x'
exit 0
SCRIPT
chmod +x "$FIX/flood/bin/java"

mk_home "$FIX/flooderr"
cat > "$FIX/flooderr/bin/java" <<'SCRIPT'
#!/bin/sh
head -c "$FLOOD_BYTES" /dev/zero | tr '\0' 'x' >&2
exit 0
SCRIPT
chmod +x "$FIX/flooderr/bin/java"

mk_home "$FIX/sig"
cat > "$FIX/sig/bin/java" <<'SCRIPT'
#!/bin/sh
kill -KILL $$
SCRIPT
chmod +x "$FIX/sig/bin/java"

mk_home "$FIX/echoargs"
cat > "$FIX/echoargs/bin/java" <<'SCRIPT'
#!/bin/sh
for a in "$@"; do printf 'ARG:%s\n' "$a" >&2; done
exit 0
SCRIPT
chmod +x "$FIX/echoargs/bin/java"

for name in jmhome cacheuser logan vendoruser; do
    h="$FIX/$name/.minecraft/runtime/java-runtime-gamma"
    mk_home "$h"
    printf '#!/bin/sh\necho fake\n' > "$h/bin/java"
    chmod +x "$h/bin/java"
done
h="$FIX/jmhome/.minecraft/runtime/zulu17"
mk_home "$h"
printf '#!/bin/sh\necho fake\n' > "$h/bin/java"
chmod +x "$h/bin/java"
h="$TMP_HOME/.minecraft/runtime/java-runtime-gamma"
mk_home "$h"
printf '#!/bin/sh\necho fake\n' > "$h/bin/java"
chmod +x "$h/bin/java"

echo
echo "=== candidate 1: unread pipe deadlock ==="
for n in 65536 65537; do
    echo "--- stdout FLOOD_BYTES=$n ---"
    FLOOD_BYTES=$n timeout 12 "$BIN_DBG" flood "$FIX/flood" 2>&1 | tee "$LOGS/flood-stdout-$n.log"
    echo "exit=$?"
done
for n in 65536 65537; do
    echo "--- stderr FLOOD_BYTES=$n ---"
    FLOOD_BYTES=$n timeout 12 "$BIN_DBG" flooderr "$FIX/flooderr" 2>&1 | tee "$LOGS/flood-stderr-$n.log"
    echo "exit=$?"
done

echo
echo "=== candidate 2: signal termination panic (fake + real JDK) ==="
echo "--- fake JAVA_HOME, JavaInfo::execute ---"
timeout 12 "$BIN_DBG" signal "$FIX/sig" 2>&1 | tee "$LOGS/signal-fake-info.log"
echo "exit=$?"
echo "--- fake JAVA_HOME, JavaRunner::execute ---"
timeout 12 "$BIN_DBG" signal_runner "$FIX/sig" 2>&1 | tee "$LOGS/signal-fake-runner.log"
echo "exit=$?"
echo "--- real JDK, JavaInfo::execute ---"
(cd "$BASE/java-out" && timeout 12 "$BIN_DBG" signal_real "$JAVA_HOME") 2>&1 | tee "$LOGS/signal-real-info.log"
echo "exit=$?"
echo "--- real JDK, JavaRunner::execute ---"
(cd "$BASE/java-out" && timeout 12 "$BIN_DBG" signal_runner_real "$JAVA_HOME") 2>&1 | tee "$LOGS/signal-real-runner.log"
echo "exit=$?"

echo
echo "=== candidate 3: invalid UTF-8 truncation (real JDK) ==="
(cd "$BASE/java-out" && timeout 12 "$BIN_DBG" nonutf8_real "$JAVA_HOME") 2>&1 | tee "$LOGS/nonutf8-real.log"
echo "exit=$?"

echo
echo "=== candidate 5: format_memory overflow ==="
echo "--- debug build ---"
timeout 12 "$BIN_DBG" overflow "$FIX/echoargs" 2>&1 | tee "$LOGS/overflow-debug.log"
echo "exit=$?"
echo "--- release build ---"
timeout 12 "$BIN_REL" overflow "$FIX/echoargs" 2>&1 | tee "$LOGS/overflow-release.log"
echo "exit=$?"
echo "--- JVM rejects -Xmx0m ---"
"$JAVA_HOME/bin/java" -Xmx0m -version 2>&1 | tee "$LOGS/jvm-xmx0m.log"
echo "exit=$?"

echo
echo "=== candidate 4: Linux full_search path filtering ==="
for name in jmhome cacheuser logan vendoruser; do
    echo "--- HOME=$FIX/$name ---"
    HOME="$FIX/$name" timeout 30 "$BIN_DBG" search 2>&1 | tee "$LOGS/search-$name.log"
    echo "exit=$?"
done
echo "--- HOME=$TMP_HOME ---"
HOME="$TMP_HOME" timeout 30 "$BIN_DBG" search 2>&1 | tee "$LOGS/search-tmp-home.log"
echo "exit=$?"

echo
echo "=== done. Logs are in $LOGS ==="
