#!/usr/bin/env bash
cd /mnt/c/Users/tonyl/TM_AR_Mobile/KitchenSync-V3
bash scripts/run-flutter.sh frontend test test/ai_recipe_test.dart 2>&1 | tail -n 60
echo "EXIT=${PIPESTATUS[0]}"
