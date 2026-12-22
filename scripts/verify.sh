#!/usr/bin/env bash
set -euo pipefail
task_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$task_root"
python3 -m unittest discover -s scripts -p 'test_*.py'
cd "$task_root/backend"
mvn -B verify
cd "$task_root/mobile"
flutter pub get
flutter analyze
flutter test test
