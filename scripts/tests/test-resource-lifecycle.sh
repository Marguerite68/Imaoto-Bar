#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
bash scripts/tests/build-harness.sh .build/resource-lifecycle/test Tests/Resources/ResourceLifecycleHarness.swift
output="$(.build/resource-lifecycle/test)"
printf '%s\n' "$output"
[[ "$output" == *"PASS: repeated details open/close releases hosting content and controller"* ]]
