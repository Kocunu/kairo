#!/bin/sh
# Install the pinned upstream binary under .tools, without changing user PATH.
set -eu
cd "$(dirname "$0")/.."
case "$(uname -sm)" in
  'Darwin arm64') ;;
  *) echo "This bootstrap targets Apple Silicon macOS." >&2; exit 1 ;;
esac
xcrun --find clang >/dev/null
mkdir -p .tools
cd .tools
version=0.0.25
archive="blood-$version-macos-arm64.tar.gz"
hash=d480f13c805a11a829297fd5dcc9cb0cef71fbcbbacae87725dd3edaabdbe566
if ! ./blood/bin/blood --version 2>/dev/null | grep -q "^blood $version "; then
  curl -fsSL --retry 3 https://raw.githubusercontent.com/anomalyco/blood/427981f4d5a53da52eaa1f70b75170bd23c2de46/tools/install/install.sh -o install.sh
  echo '274a4dcb8b763c0f565110f77aa764f26b1d46dd071cbed569ecf195ede8adb3  install.sh' | shasum -a 256 -c -
  curl -fsSL --retry 3 "https://github.com/anomalyco/blood/releases/download/v$version/$archive" -o "$archive"
  echo "$hash  $archive" > kairo-checksums.txt
  shasum -a 256 -c kairo-checksums.txt
  sh install.sh --root "$PWD/blood" --version "$version" --archive "$PWD/$archive" --checksums "$PWD/kairo-checksums.txt"
fi
./blood/bin/blood --version
cd ../..
.tools/blood/bin/blood pkg fetch
