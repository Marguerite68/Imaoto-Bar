#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
bash scripts/tests/build-harness.sh .build/notch-motion/test -O Tests/Interface/NotchMotionHarness.swift
.build/notch-motion/test "$@"
