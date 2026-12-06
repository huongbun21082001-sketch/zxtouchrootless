#!/bin/bash
set -e
cd "$(dirname "$0")"
T=/opt/theos/toolchain/linux/iphone/bin
S=/opt/theos/sdks/iPhoneOS16.5.sdk
"$T/clang" -target arm64-apple-ios15.0 -isysroot "$S" -fobjc-arc -O2 \
    -framework Foundation -framework Photos main.m -o bun-album
"$T/ldid" -S../bun-nhap/entitlements.plist bun-album
ls -la bun-album
