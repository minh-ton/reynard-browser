#!/bin/sh

# Remakes engine/js.profdata, the profile iOS builds optimize the JS engine with.

set -euo pipefail

ROOT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)"
FIREFOX_DIR="$ROOT_DIR/engine/firefox"
JS="$FIREFOX_DIR/obj-js-profile/dist/bin/js"
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

# Used by the iOS JIT code, but not exported in shell builds.
mkdir -p "$TMP_DIR/mozilla/widget"
cp "$FIREFOX_DIR/widget/uikit/GeckoViewRuntimeSupport.h" "$TMP_DIR/mozilla/widget/"

cat > "$TMP_DIR/mozconfig" <<EOF
ac_add_options --enable-project=js
ac_add_options --enable-release
ac_add_options --disable-tests
ac_add_options --enable-bootstrap
ac_add_options --enable-jit
ac_add_options --enable-portable-baseline-interp
ac_add_options --enable-profile-generate
mk_add_options MOZ_OBJDIR=$FIREFOX_DIR/obj-js-profile
export CXXFLAGS="-mcpu=apple-a7 -mllvm -static-func-full-module-prefix=false -I$TMP_DIR"
EOF
cd "$FIREFOX_DIR"
MOZCONFIG="$TMP_DIR/mozconfig" ./mach build

export LLVM_PROFILE_FILE="$TMP_DIR/%p.profraw"
cd js/src/octane
"$JS" --fuzzing-safe --no-jit-backend run.js &
"$JS" --fuzzing-safe run.js
wait $!
"$HOME/.mozbuild/clang/bin/llvm-profdata" merge -o "$ROOT_DIR/engine/js.profdata" "$TMP_DIR"/*.profraw
