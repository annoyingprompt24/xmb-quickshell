#!/bin/sh
# Makes dist/xmb-quickshell-<version>.tar.gz: everything a user needs, including the prebuilt helper.
set -e
cd "$(dirname "$0")"
./build.sh
ver=$(cat VERSION)
out=dist/xmb-quickshell
rm -rf dist && mkdir -p "$out"
cp -r xmb deck shaders src docs tests LICENSE install.sh deck-install.sh custom.example.json README.md VERSION "$out"/
rm -rf "$out"/xmb/__pycache__
tar -C dist -czf "dist/xmb-quickshell-$ver.tar.gz" xmb-quickshell
(cd dist && sha256sum "xmb-quickshell-$ver.tar.gz" > SHA256SUMS)   # the updater verifies against this
cp "dist/xmb-quickshell-$ver.tar.gz" dist/xmb-quickshell.tar.gz   # stable name for .../releases/latest/download/
echo "dist/xmb-quickshell-$ver.tar.gz"
