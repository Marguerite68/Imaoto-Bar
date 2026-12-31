#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
bash scripts/tests/build-harness.sh .build/notch-fullscreen-test/test Tests/Interface/NotchFullScreenHarness.swift
.build/notch-fullscreen-test/test
