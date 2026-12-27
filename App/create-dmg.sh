#!/bin/bash
# Create a DMG for distribution
#
# A release needs the Developer ID identity and a working notarytool profile.
# The script stops before the build when one of them is missing. For a test DMG
# that stays on this Mac:
#   G9_LOCAL_DMG=1 ./create-dmg.sh

set -e

APP_NAME="G9 Helper"
DMG_NAME="G9.Helper"
BUILD_DIR="build"
DMG_DIR="${BUILD_DIR}/dmg"
VERSION="1.3.2"

# The README, the site and the Homebrew cask link to this file name.
DMG_FILE="${BUILD_DIR}/${DMG_NAME}-v${VERSION}.dmg"

SIGN_IDENTITY="${G9_SIGN_IDENTITY:-Developer ID Application: al najafi (D76ZAFG74A)}"
NOTARY_PROFILE="${G9_NOTARY_PROFILE:-g9-notary}"

HAVE_IDENTITY=0
if security find-identity -v -p codesigning | grep -q "${SIGN_IDENTITY}"; then
    HAVE_IDENTITY=1
fi

HAVE_NOTARY=0
if [ "${G9_LOCAL_DMG:-0}" = "1" ]; then
    DMG_FILE="${BUILD_DIR}/${DMG_NAME}-v${VERSION}-local.dmg"
    echo "Test DMG for this Mac only. Do not publish it."
elif [ "${HAVE_IDENTITY}" = "0" ]; then
    echo "Stopped: no Developer ID identity '${SIGN_IDENTITY}' in the keychain." >&2
    echo "For a test DMG on this Mac only: G9_LOCAL_DMG=1 ./create-dmg.sh" >&2
    exit 1
elif NOTARY_OUTPUT=$(xcrun notarytool history --keychain-profile "${NOTARY_PROFILE}" 2>&1); then
    HAVE_NOTARY=1
else
    echo "Stopped: the notarytool profile '${NOTARY_PROFILE}' does not work:" >&2
    echo "${NOTARY_OUTPUT}" >&2
    echo "For a test DMG on this Mac only: G9_LOCAL_DMG=1 ./create-dmg.sh" >&2
    exit 1
fi

# The DMG is made in a work folder and gets its place in the build folder only
# after every step passed. If the script stops, no DMG has the release name.
WORK_DIR="${BUILD_DIR}/unfinished"
WORK_DMG="${WORK_DIR}/$(basename "${DMG_FILE}")"
rm -rf "${WORK_DIR}"
rm -f "${DMG_FILE}"
mkdir -p "${WORK_DIR}"

echo "Creating DMG..."

# Build the app first
./build.sh

# Notarize the app bundle and staple the ticket to it BEFORE packaging, so the
# copy that ends up in /Applications carries its own ticket. Stapling only the
# DMG leaves the dragged-out app relying on Gatekeeper reaching Apple to look
# the ticket up, which fails on a machine that is offline the first time it
# runs the app. Requires a stored notarytool credential profile — create it
# once with:
#   xcrun notarytool store-credentials g9-notary \
#       --apple-id <apple-id> --team-id D76ZAFG74A --password <app-specific-password>
if [ "${HAVE_NOTARY}" = "1" ]; then
    APP_ZIP="${BUILD_DIR}/${DMG_NAME}-app.zip"
    echo "Notarizing the app bundle (profile: ${NOTARY_PROFILE})..."
    rm -f "${APP_ZIP}"
    # ditto keeps the bundle's symlinks and extended attributes intact; zip -r
    # would flatten them and invalidate the signature.
    /usr/bin/ditto -c -k --keepParent "${BUILD_DIR}/${APP_NAME}.app" "${APP_ZIP}"
    xcrun notarytool submit "${APP_ZIP}" --keychain-profile "${NOTARY_PROFILE}" --wait
    rm -f "${APP_ZIP}"
    xcrun stapler staple "${BUILD_DIR}/${APP_NAME}.app"
    xcrun stapler validate "${BUILD_DIR}/${APP_NAME}.app"
    echo "App notarized and stapled."
fi

# Create DMG directory
rm -rf "${DMG_DIR}"
mkdir -p "${DMG_DIR}"

# Copy app to DMG directory
cp -r "${BUILD_DIR}/${APP_NAME}.app" "${DMG_DIR}/"

# Create symlink to Applications
ln -s /Applications "${DMG_DIR}/Applications"

# Create README
cat > "${DMG_DIR}/README.txt" << 'EOF'
G9 Helper v1.3.2 - Free Software

Unlock crisp HiDPI (Retina) scaling on Samsung Odyssey G9
and other large monitors.

INSTALLATION
1. Drag "G9 Helper.app" to the Applications folder
2. Launch from Applications or Spotlight
3. Look for the display icon in your menu bar

USAGE
1. Click the display icon in your menu bar
2. Select your monitor type
3. Choose a resolution preset
4. Wait a few seconds for configuration

UPDATE
1. If a message of the app is open, close it with OK or Later. Then click
   the menu bar icon and select "Quit". If the old version opens again,
   quit it one more time
2. Drag the new app to the Applications folder and replace the old one
3. Launch it and choose your preset again

AUTO-START (Recommended)
For automatic startup and crash recovery, click the menu bar icon
and turn on Settings > Start at Login. It works from the next login.

UNINSTALL
1. Click the menu bar icon and turn off Settings > Start at Login
2. Click the menu bar icon and select "Quit"
3. Drag the app from Applications to Trash

More info: https://github.com/knightynite/HiDPIVirtualDisplay

---
Created with love by AL in Dallas
EOF

# Create the DMG
hdiutil create -volname "${APP_NAME}" \
    -srcfolder "${DMG_DIR}" \
    -ov -format UDZO \
    "${WORK_DMG}"

# Clean up
rm -rf "${DMG_DIR}"

# Sign the DMG itself. The in-app updater verifies this signature against the
# release Team ID before it opens a downloaded DMG, and refuses unsigned ones.
if [ "${HAVE_IDENTITY}" = "1" ]; then
    echo "Signing the DMG with: ${SIGN_IDENTITY}"
    codesign --force --timestamp --sign "${SIGN_IDENTITY}" "${WORK_DMG}"
    codesign --verify --strict --verbose=2 "${WORK_DMG}"
else
    echo "The DMG is NOT signed."
fi

# Notarize and staple the DMG as well, so the disk image itself opens without a
# prompt. The app inside already carries its own ticket from the step above.
if [ "${HAVE_NOTARY}" = "1" ]; then
    echo "Submitting the DMG for notarization..."
    xcrun notarytool submit "${WORK_DMG}" --keychain-profile "${NOTARY_PROFILE}" --wait
    echo "Stapling notarization ticket..."
    xcrun stapler staple "${WORK_DMG}"
    xcrun stapler validate "${WORK_DMG}"
    echo "DMG notarized and stapled."
else
    echo "The DMG is NOT notarized. Use it on this Mac only."
fi

mv "${WORK_DMG}" "${DMG_FILE}"
rm -rf "${WORK_DIR}"

echo ""
echo "DMG created: ${DMG_FILE}"
echo "File size: $(du -h "${DMG_FILE}" | cut -f1)"
