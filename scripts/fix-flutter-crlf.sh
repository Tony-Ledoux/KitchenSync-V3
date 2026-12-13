#!/usr/bin/env bash
# Verwijder CRLF uit de bash-scripts van de Flutter SDK (Windows installatie
# met DOS line-endings; onder WSL faalt `flutter` dan op `shared.sh`).
set -euo pipefail
FLUTTER_ROOT="/mnt/c/dev/flutter"
fixed=0
while IFS= read -r -d '' f; do
  if grep -q $'\r' "$f" 2>/dev/null; then
    # /tmp = echt ext4 (zeker schrijfbaar); terugkopiëren daarna
    tr -d '\r' < "$f" > /tmp/_flutter_fix
    cp /tmp/_flutter_fix "$f"
    rm /tmp/_flutter_fix
    fixed=$((fixed+1))
  fi
done < <(find "$FLUTTER_ROOT/bin" -type f \( -name '*.sh' -o -name 'flutter' -o -name 'dart' \) -print0)
echo "fixed: $fixed"
