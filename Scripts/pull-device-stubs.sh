#!/usr/bin/env bash
set -euo pipefail

# pull-device-stubs.sh
# Pulls recorded stubs from a connected iOS device to the Mac project directory.
#
# StubRecorder runs inside the UI test runner process, not the app under test.
# Use the UI test runner's bundle ID (e.g. com.example.appUITests.xctrunner).
#
# Usage:
#   STUB_RECORDER_BUNDLE_ID=com.example.appUITests.xctrunner ./Scripts/pull-device-stubs.sh [DEVICE_UDID]
#
# Requirements:
#   - Xcode 15+ (provides xcrun devicectl)
#   - Device must be connected and paired
#   - STUB_RECORDER_BUNDLE_ID environment variable set to the UI test runner's bundle ID

BUNDLE_ID="${STUB_RECORDER_BUNDLE_ID:-}"
if [ -z "$BUNDLE_ID" ]; then
    echo "ERROR: Set STUB_RECORDER_BUNDLE_ID to the UI test runner's bundle ID."
    echo "  Example: STUB_RECORDER_BUNDLE_ID=com.example.appUITests.xctrunner ./Scripts/pull-device-stubs.sh"
    echo "  Note: Use the test runner's bundle ID, not the app under test."
    exit 1
fi

DEVICE_ID="${1:-}"

# Auto-discover device if not specified
if [ -z "$DEVICE_ID" ]; then
    echo "No device ID specified. Discovering connected devices..."
    DEVICE_ID=$(xcrun devicectl list devices 2>/dev/null \
        | grep -oE '[A-F0-9a-f-]{36}' \
        | head -1 || true)

    if [ -z "$DEVICE_ID" ]; then
        echo "ERROR: No connected iOS device found."
        echo "Connect a device and try again, or pass a device UDID as an argument."
        exit 1
    fi
    echo "Using device: $DEVICE_ID"
fi

# Create a temp directory to receive files
TEMP_DIR=$(mktemp -d)
trap 'rm -rf "$TEMP_DIR"' EXIT

echo "Pulling StubRecorder data from device..."

xcrun devicectl device copy from \
    --device "$DEVICE_ID" \
    --domain-type appDataContainer \
    --domain-identifier "$BUNDLE_ID" \
    --source "Documents/StubRecorder" \
    --destination "$TEMP_DIR/StubRecorder"

# Read the metadata to find the Mac destination
METADATA_FILE="$TEMP_DIR/StubRecorder/stub-recorder-metadata.json"
if [ ! -f "$METADATA_FILE" ]; then
    echo "ERROR: No stub-recorder-metadata.json found on device."
    echo "Make sure you ran the app in record mode on the device first."
    exit 1
fi

MAC_ROOT=$(python3 -c "import json,sys; print(json.load(open(sys.argv[1]))['macRecordRoot'])" "$METADATA_FILE")
echo "Destination on Mac: $MAC_ROOT"

mkdir -p "$MAC_ROOT"

rsync -av --exclude='stub-recorder-metadata.json' \
    "$TEMP_DIR/StubRecorder/" \
    "$MAC_ROOT/"

echo "Done! Stubs pulled to: $MAC_ROOT"
