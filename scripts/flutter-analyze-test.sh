#!/usr/bin/env bash
# Analyseer + test de frontend (Flutter). Output: laatst ~40 regels per stap.
set -o pipefail
cd "$(dirname "$0")/.." || exit 1

echo "=== flutter analyze ==="
bash scripts/run-flutter.sh frontend analyze --no-pub 2>&1 | tail -40
analyze_status=${PIPESTATUS[0]}
echo "analyze exit: $analyze_status"

echo
echo "=== flutter test ==="
bash scripts/run-flutter.sh frontend test 2>&1 | tail -60
test_status=${PIPESTATUS[0]}
echo "test exit: $test_status"

if [ "$analyze_status" -eq 0 ] && [ "$test_status" -eq 0 ]; then
  echo "ALL GREEN"
else
  echo "FAILURES PRESENT"
  exit 1
fi
