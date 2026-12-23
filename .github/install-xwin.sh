#!/usr/bin/env bash
# Puts the x86 Windows libraries into XWIN_DIR, which accepts Microsoft's license for them.
set -euo pipefail
[ ! -f "$XWIN_DIR/crt/lib/x86/msvcrt.lib" ] || exit 0

name=xwin-0.10.0-x86_64-unknown-linux-musl
tmp=$(mktemp -d)
curl -sSfL -o "$tmp/xwin.tar.gz" "https://github.com/Jake-Shadle/xwin/releases/download/0.10.0/$name.tar.gz"
echo "d870eb4b2f390878af6da1ccd3cf321d22fcb72720984853b4be732ae597fc88  $tmp/xwin.tar.gz" | sha256sum --check --quiet
tar -xzf "$tmp/xwin.tar.gz" -C "$tmp"
"$tmp/$name/xwin" --accept-license --arch x86 --cache-dir "$tmp/cache" splat --copy --output "$XWIN_DIR"
