#!/usr/bin/env bash
# Flutter-runner (Windows Flutter SDK via WSL — zie AGENTS.md).
# Gebruik: bash scripts/run-flutter.sh <werkdir-relatief-t.o.v.-repo> <flutter-args...>
#   bv. bash scripts/run-flutter.sh frontend test
#
# Waarom: de Flutter SDK is een **Windows**-SDK (`dart.exe`, `flutter.bat`);
# de bash-shims (`flutter`, `shared.sh`) zoeken `dart-sdk/bin/dart` (POSIX) die
# daar niet bestaat. Dus: `flutter.bat` via `cmd.exe`, als Windows-process.
set -euo pipefail

TARGET_DIR="${1:?gebruik: bash scripts/run-flutter.sh <dir> [flutter-args...]}"
shift

cd "$(dirname "$0")/../$TARGET_DIR"
exec cmd.exe /c "C:\dev\flutter\bin\flutter.bat" "$@"
