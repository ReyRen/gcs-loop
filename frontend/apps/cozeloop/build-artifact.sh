#!/usr/bin/env bash

set -ex

PKG_DIR=$(dirname "$0")
PKG_ABS_DIR=$(realpath "$PKG_DIR")
OUTPUT_DIR=$1
DIST_DIR="$PKG_ABS_DIR/../../dist/micro-app-prompt"

# switch cwd to the project folder
cd "$PKG_DIR"

# clear dist
rm -rf dist "$DIST_DIR"

# ensure rush is installed correctly
# install without hooks
rush install --to . --ignore-hooks

export BUILD_BRANCH=branch404

# rebuild with timeline and without rush hooks
rush rebuild --to . --ignore-hooks --timeline

# clear and recreate output directory
rm -rf "$OUTPUT_DIR"/* "$OUTPUT_DIR"/.[!.]* "$OUTPUT_DIR"/..?* || true
mkdir -p "$OUTPUT_DIR"

# copy build output to OUTPUT_DIR (support rsbuild distPath.root or legacy dist/)
if [ -s "$DIST_DIR/index.html" ]; then
  cp -a "$DIST_DIR/." "$OUTPUT_DIR/"
  rm -rf "$DIST_DIR"
elif [ -s "dist/index.html" ]; then
  cp -a dist/. "$OUTPUT_DIR/"
  rm -rf dist
else
  echo "ERROR: build output index.html not found in $DIST_DIR or $PKG_ABS_DIR/dist" >&2
  exit 1
fi
