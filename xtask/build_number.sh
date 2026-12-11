#!/usr/bin/env bash
# The build number of a release, one for every platform: the iPhone's and
# the Mac's CFBundleVersion (`just release`) and Android's versionCode
# (Gradle) are what this prints.
#
#   xtask/build_number.sh                  # the minutes since 2026-07-01 00:00 UTC
#   BUILD_NUMBER=2 xtask/build_number.sh   # 2: the environment's number
#   xtask/build_number.sh 1794832859       # the minute of that instant (Unix
#                                          # seconds), for the tests
#
# A store takes a build number once and only a higher one after it; Google
# Play takes 1 … 2 100 000 000, which the minutes reach in some 3 990 years.
# Any other number, or none, is refused for every platform.
set -euo pipefail

epoch=1782864000 # 2026-07-01T00:00:00Z
highest=2100000000

refuse() {
    echo "$1 is no build number: a whole number from 1 to $highest (Google Play's versionCode)." >&2
    exit 1
}

if [ -n "${BUILD_NUMBER:-}" ]; then
    case "$BUILD_NUMBER" in
        0* | *[!0-9]*) refuse "BUILD_NUMBER=$BUILD_NUMBER" ;;
    esac
    if [ "${#BUILD_NUMBER}" -gt "${#highest}" ] || [ "$BUILD_NUMBER" -gt "$highest" ]; then
        refuse "BUILD_NUMBER=$BUILD_NUMBER"
    fi
    echo "$BUILD_NUMBER"
    exit 0
fi

now="${1:-$(date +%s)}"
minutes=$(((now - epoch) / 60))
if [ "$now" -lt "$epoch" ] || [ "$minutes" -lt 1 ] || [ "$minutes" -gt "$highest" ]; then
    refuse "The minute count $minutes since 2026-07-01 00:00 UTC (at $now)"
fi
echo "$minutes"
