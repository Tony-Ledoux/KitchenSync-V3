#!/usr/bin/env bash
# Maven-runner (zie AGENTS.md — géén PowerShell).
# Gebruik: bash scripts/run-mvn.sh <service-dir> [mvn-args...]
#   bv. bash scripts/run-mvn.sh auth-service verify
#
# Waarom dit script:
# - De outer-shell is PowerShell 5.1; spaces-in-paths en "$" binnen een
#   commando-string worden daar ge-split/opgegeten → inline `bash -c` faalt
#   willekeurig. Scriptbestanden zijn immune.
# - Maven draait als **Windows**-process (`run-mvn.bat` via `cmd.exe`):
#   de JDK is een Windows-JDK (Eclipse Temurin 21, `java.exe`) en Windows
#   leest alleen Windows-paths. De Windows-omgeving heeft een **kapotte**
#   JAVA_HOME (Microsoft/jdk-17.0.21.21-hotspot, bestaat niet) → de .bat
#   zet JAVA_HOME zelf, per proces.
# - `mvn` (POSIX-script, /mnt/c/Maven/bin/mvn) werkt NIET onder WSL: het
#   roept de Windows java.exe op met WSL-paths die die niet kan lezen.
set -euo pipefail

SERVICE="${1:?gebruik: bash scripts/run-mvn.sh <service-dir> [mvn-args...]}"
shift

cd "$(dirname "$0")/../backend/$SERVICE"
echo "== service: $SERVICE"
echo "== mvn:     $*"
exec cmd.exe /c "C:\Users\tonyl\TM_AR_Mobile\KitchenSync-V3\scripts\run-mvn.bat" "$@"
