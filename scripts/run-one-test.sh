#!/usr/bin/env bash
# Eén widget-test draaien (filter-arg), ruwe output (laatste 100 regels).
set -o pipefail
cd "$(dirname "$0")/.." || exit 1
bash scripts/run-flutter.sh frontend test \
  "test/profile_page_test.dart" \
  --plain-name "Keyboard: sheet staat BOVEN" 2>&1 | tail -100
