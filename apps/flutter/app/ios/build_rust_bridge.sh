#!/bin/sh
set -eu

repo_root="$PROJECT_DIR/../../../.."
crate_dir="$repo_root/apps/flutter/native/operit-flutter-bridge"
out_dir="$PROJECT_DIR/Flutter/ephemeral/rust/$PLATFORM_NAME"
lib_name="liboperit_flutter_bridge.a"

if [ "${OPERIT_RUST_BRIDGE_PREBUILT:-0}" = "1" ]; then
  for arch in $ARCHS; do
    prebuilt="$out_dir/$arch/$lib_name"
    if [ ! -s "$prebuilt" ]; then
      echo "Expected prebuilt iOS Rust bridge is missing or empty: $prebuilt" >&2
      exit 1
    fi
    echo "[$(date -u +%FT%TZ)] Reusing prebuilt Rust bridge: $prebuilt"
  done
  exit 0
fi

echo "[$(date -u +%FT%TZ)] Rust bridge phase started (platform=$PLATFORM_NAME archs=$ARCHS)"

# Core embeds plugin assets at compile time. Prepare both built-in and optional
# official packages before Cargo runs, including on the first clean build.
"$repo_root/.venv/bin/python" "$repo_root/plugins/tools/sync_plugin_packages.py" \
  --source runtime --no-hot-reload

for arch in $ARCHS; do
  case "$PLATFORM_NAME:$arch" in
    iphoneos:arm64)
      rust_target="aarch64-apple-ios"
      ;;
    iphonesimulator:arm64)
      rust_target="aarch64-apple-ios-sim"
      ;;
    iphonesimulator:x86_64)
      rust_target="x86_64-apple-ios"
      ;;
    *)
      echo "Unsupported iOS Rust bridge target: platform=$PLATFORM_NAME arch=$arch" >&2
      exit 1
      ;;
  esac

  mkdir -p "$out_dir/$arch"
  echo "[$(date -u +%FT%TZ)] Preparing Rust target $rust_target"
  rustup target add "$rust_target"

  # A source-built jitless library, its embedded snapshot and bindings must match.
  # The common scheduler remains independent of Apple build policy.
  v8_env="$out_dir/$arch/v8.env"
  "$repo_root/.venv/bin/python" "$repo_root/tools/build_scripts/prepare_ios_v8.py" \
    --target "$rust_target" --env-file "$v8_env"
  . "$v8_env"

  echo "[$(date -u +%FT%TZ)] Compiling Rust bridge for $rust_target"
  "$repo_root/.venv/bin/python" "$repo_root/tools/build_scripts/cargo_build.py" cargo rustc \
    --manifest-path "$crate_dir/Cargo.toml" \
    --release \
    --target "$rust_target" \
    --crate-type staticlib

  cp "$crate_dir/target/$rust_target/release/$lib_name" "$out_dir/$arch/$lib_name"
  echo "[$(date -u +%FT%TZ)] Rust bridge ready: $out_dir/$arch/$lib_name"
done
