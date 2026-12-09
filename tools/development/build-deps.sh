#!/bin/zsh

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"

IOS_DEPLOYMENT_TARGET="13.0"
THIRD_PARTY_DIR="$REPO_ROOT/browser/Reynard/ThirdParty"
BUILD_DIR="$(mktemp -d)"
trap 'rm -rf "$BUILD_DIR"' EXIT

IDEVICE_REVISION="d32c8189c51c2789496b0768039419c3705498c3" # idevice 0.1.68
IDEVICE_BUILD_DIR="$BUILD_DIR/idevice"
IDEVICE_OUTPUT_DIR="$THIRD_PARTY_DIR/idevice"

git init -q "$IDEVICE_BUILD_DIR"
git -C "$IDEVICE_BUILD_DIR" fetch -q --depth 1 https://github.com/jkcoxson/idevice.git "$IDEVICE_REVISION"
git -C "$IDEVICE_BUILD_DIR" checkout -q --detach FETCH_HEAD

IDEVICE_RUST_TARGET="aarch64-apple-ios"
IDEVICE_DEPLOYMENT_FLAG="-miphoneos-version-min=${IOS_DEPLOYMENT_TARGET}"

if ! rustup target list --installed | grep -Fxq "$IDEVICE_RUST_TARGET"; then
  rustup target add "$IDEVICE_RUST_TARGET"
fi

IPHONEOS_DEPLOYMENT_TARGET="$IOS_DEPLOYMENT_TARGET" \
RUSTFLAGS="${RUSTFLAGS:+$RUSTFLAGS }-C link-arg=${IDEVICE_DEPLOYMENT_FLAG}" \
  cargo build --manifest-path "$IDEVICE_BUILD_DIR/ffi/Cargo.toml" \
  --target-dir "$IDEVICE_BUILD_DIR/target" --release --locked \
  --target "$IDEVICE_RUST_TARGET" --no-default-features --features full,ring

mkdir -p "$IDEVICE_OUTPUT_DIR"
cp "$IDEVICE_BUILD_DIR/target/$IDEVICE_RUST_TARGET/release/libidevice_ffi.a" "$IDEVICE_OUTPUT_DIR/"

ZIPFOUNDATION_REVISION="e7048f0569f0ba37df26f8357f560b9d25e9a284" # ZIPFoundation 0.9.21
ZIPFOUNDATION_OUTPUT_DIR="$THIRD_PARTY_DIR/ZIPFoundation"
ZIPFOUNDATION_BUILD_DIR="$BUILD_DIR/ZIPFoundation"

git init -q "$ZIPFOUNDATION_BUILD_DIR"
git -C "$ZIPFOUNDATION_BUILD_DIR" fetch -q --depth 1 https://github.com/weichsel/ZIPFoundation.git "$ZIPFOUNDATION_REVISION"
git -C "$ZIPFOUNDATION_BUILD_DIR" checkout -q --detach FETCH_HEAD

xcrun --sdk iphoneos swiftc \
  -target "arm64-apple-ios${IOS_DEPLOYMENT_TARGET}" \
  -sdk "$(xcrun --sdk iphoneos --show-sdk-path)" \
  -swift-version 5 -module-name ZIPFoundation \
  -emit-library -static -emit-module \
  -emit-module-path "$ZIPFOUNDATION_BUILD_DIR/ZIPFoundation.swiftmodule" \
  -o "$ZIPFOUNDATION_BUILD_DIR/libZIPFoundation.a" \
  "$ZIPFOUNDATION_BUILD_DIR"/Sources/ZIPFoundation/*.swift

mkdir -p "$ZIPFOUNDATION_OUTPUT_DIR"
cp "$ZIPFOUNDATION_BUILD_DIR"/{libZIPFoundation.a,ZIPFoundation.swiftmodule} "$ZIPFOUNDATION_OUTPUT_DIR/"
