#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
bash scripts/tests/build-harness.sh .build/notch-test/test Tests/Interface/NotchHarness*.swift
.build/notch-test/test "$@"
