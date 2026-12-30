#!/bin/sh
set -eu
cd "$(dirname "$0")"
if command -v python3 >/dev/null 2>&1; then
    python3 -B ClassicTests.py
else
    echo "Skipping the Classic simulation. It needs Python 3 on the test machine."
fi
exec ./build.sh --test
