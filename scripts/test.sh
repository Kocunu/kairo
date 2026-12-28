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
clang -fobjc-arc -Wall -Wextra -Werror -I native native/{archive,cloud,rom,storage}.m tests/storage.m -framework AppKit -o build/test-storage
build/test-storage
clang -fobjc-arc -Wall -Wextra -Werror native/packs.m tests/packs.m -framework AppKit -o build/test-packs
build/test-packs
clang -fobjc-arc -Wall -Wextra -Werror -framework AppKit -framework Security -framework ImageIO native/catalog.m tests/catalog.m -o build/test-catalog
build/test-catalog
python3 tests/phase1.py
python3 tests/storage_session.py
clang -fobjc-arc -Wall -Wextra -Werror native/{archive,cloud,saveguard}.m tests/saveguard.m -framework AppKit -o build/test-saveguard
build/test-saveguard
python3 tests/native_profile.py
clang -fobjc-arc -Wall -Wextra -Werror native/nx.m tests/nx.m -framework AppKit -framework ImageIO -framework Security -o build/test-nx
build/test-nx
clang -fobjc-arc -Wall -Wextra -Werror native/{archive,cloud,vault}.m tests/vault.m -framework AppKit -o build/test-vault
build/test-vault
clang -fobjc-arc -Wall -Wextra -Werror -framework Foundation native/switchart.m tests/switchart.m -o build/test-switchart
build/test-switchart
python3 tests/unified.py
clang -fobjc-arc -Wall -Wextra -Werror native/{archive,cloud,share}.m tests/share.m -framework AppKit -framework ImageIO -o build/test-share
build/test-share
