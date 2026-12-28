#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
scripts/bootstrap.sh
mkdir -p build
for target in archive cloud rom; do
  clang -fobjc-arc -Wall -Wextra -Werror "native/$target.m" "tests/$target.m" \
      -framework AppKit -o "build/test-$target"
  "build/test-$target"
done
.tools/blood/bin/blood test --engine native
python3 tests/integration.py
