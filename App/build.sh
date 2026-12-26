#!/bin/bash
# Build script for HiDPI Display app

set -e

APP_NAME="G9 Helper"
BUNDLE_NAME="HiDPIDisplay"
BUILD_DIR="build"
APP_BUNDLE="${BUILD_DIR}/${APP_NAME}.app"
CONTENTS="${APP_BUNDLE}/Contents"
MACOS="${CONTENTS}/MacOS"
RESOURCES="${CONTENTS}/Resources"

# Source files
SWIFT_SOURCES="Sources/HiDPIDisplayApp.swift Sources/MonitorTools.swift Sources/StreamPresenter.swift"
OBJC_SOURCES="Sources/VirtualDisplayManager.m"
BRIDGING_HEADER="Sources/BridgingHeader.h"

echo "Building ${APP_NAME}..."

# Create app bundle structure. The app of an earlier build goes first, or a file
# that is no longer part of the app stays in the bundle and gets into the DMG.
rm -rf "${APP_BUNDLE}"
mkdir -p "${MACOS}"
mkdir -p "${RESOURCES}"

# Build a universal binary (arm64 + x86_64) so the app runs on both Apple
# Silicon and Intel Macs. Each arch is compiled and linked separately, then
# combined with lipo. Deployment target matches LSMinimumSystemVersion (12.0).
ARCHS="${ARCHS:-arm64 x86_64}"
DEPLOY_TARGET="12.0"
SLICES=""

for ARCH in ${ARCHS}; do
    TARGET="${ARCH}-apple-macosx${DEPLOY_TARGET}"

    echo "Compiling Objective-C (no ARC) for ${ARCH}..."
    clang -c -fno-objc-arc -fobjc-arc-exceptions \
        -target ${TARGET} \
        -framework Foundation \
        -framework CoreGraphics \
        ${OBJC_SOURCES} \
        -o "${BUILD_DIR}/VirtualDisplayManager-${ARCH}.o"

    echo "Compiling Swift and linking for ${ARCH}..."
    swiftc \
        -target ${TARGET} \
        -parse-as-library \
        ${SWIFT_SOURCES} \
        "${BUILD_DIR}/VirtualDisplayManager-${ARCH}.o" \
        -import-objc-header ${BRIDGING_HEADER} \
        -framework Foundation \
        -framework AppKit \
        -framework CoreGraphics \
        -framework IOKit \
        -framework SwiftUI \
        -o "${BUILD_DIR}/${BUNDLE_NAME}-${ARCH}"

    SLICES="${SLICES} ${BUILD_DIR}/${BUNDLE_NAME}-${ARCH}"
done

# Combine the per-arch executables into one universal binary
echo "Creating universal binary..."
lipo -create ${SLICES} -o "${MACOS}/${BUNDLE_NAME}"
lipo -info "${MACOS}/${BUNDLE_NAME}"

# Copy Info.plist
cp Info.plist "${CONTENTS}/"

# Copy app icon if it exists
if [ -f "Resources/AppIcon.icns" ]; then
    cp Resources/AppIcon.icns "${RESOURCES}/"
    echo "App icon copied"
fi

# Sign the app with entitlements. Signing failures must fail the build —
# an unsigned/mis-signed artifact used to slip through via `|| true`.
#
# Prefer a real Developer ID signature with the hardened runtime and a secure
# timestamp: that is what lets the app be notarized, so it installs by
# double-click on other Macs instead of tripping Gatekeeper. Fall back to an
# ad-hoc signature for local source builds that don't have the certificate.
echo "Signing..."
SIGN_IDENTITY="${G9_SIGN_IDENTITY:-Developer ID Application: al najafi (D76ZAFG74A)}"
if security find-identity -v -p codesigning | grep -q "${SIGN_IDENTITY}"; then
    echo "Signing with: ${SIGN_IDENTITY}"
    codesign --force --options runtime --timestamp \
        --sign "${SIGN_IDENTITY}" \
        --entitlements HiDPIVirtualDisplay.entitlements "${APP_BUNDLE}"
else
    echo "Developer ID identity not found — using ad-hoc signature (local build)"
    codesign --force --sign - \
        --entitlements HiDPIVirtualDisplay.entitlements "${APP_BUNDLE}"
fi
codesign --verify --strict --verbose=2 "${APP_BUNDLE}"

echo "Build complete: ${APP_BUNDLE}"
echo ""
echo "To install:"
echo "  cp -r \"${APP_BUNDLE}\" /Applications/"
echo ""
echo "To run:"
echo "  open \"${APP_BUNDLE}\""
