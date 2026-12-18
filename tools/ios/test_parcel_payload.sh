#!/usr/bin/env bash
# SEN-C-885: ParcelPayload.swift's checks on the Mac (Xcode's swiftc, no Mapbox, no simulator). Prints PARCEL PAYLOAD n/n.
set -euo pipefail
[[ $(uname -s) == Darwin ]] || { echo 'test_parcel_payload: macOS required' >&2; exit 1; }
here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/parcel-payload.XXXXXX")
trap 'rm -rf "$work"' EXIT
# main.swift: top-level code runs in the test file.
cp "$here/ParcelPayloadTests.swift" "$work/main.swift"
xcrun swiftc -O -o "$work/parcel-payload" "$here/ParcelPayload.swift" "$work/main.swift"
"$work/parcel-payload"
