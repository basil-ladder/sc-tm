#!/usr/bin/env bash
# Builds TM_375, TM_412, TM_420 and TM_440 into Release/.
# Each DLL uses the C++ runtime its BWAPI version was built with, because the two exchange C++ library objects.
set -euo pipefail
cd "$(dirname "$0")"

XWIN=${XWIN_DIR:-$HOME/.xwin}
CACHE=${SC_TM_CACHE:-${XDG_CACHE_HOME:-$HOME/.cache}/sc-tm}
OUT=$PWD/Release
OBJ=$OUT/linux-obj
VS2013=https://download.microsoft.com/download/A/A/D/AAD1AA11-FF9A-4B3C-8601-054E89260B78/vs2013.5_ce_enu.iso
VS2008=https://download.microsoft.com/download/E/8/E/E8EEB394-7F42-4963-A2D8-29559B738298/VS2008ExpressWithSP1ENUX1504728.iso

die() { echo "error: $*" >&2; exit 1; }

for tool in clang-cl lld-link curl 7z wine winepath sha256sum; do
  command -v $tool >/dev/null || die "$tool is not installed"
done
[ -f "$XWIN/crt/lib/x86/msvcrt.lib" ] ||
  die "no x86 libraries in $XWIN. Run: xwin --accept-license --arch x86 splat --output $XWIN"

# Fetches one file out of an ISO, so the 5 GB VS 2013 image is not needed in full.
fetch() { # url offset size sha256 target
  if [ ! -f "$5" ] || ! echo "$4  $5" | sha256sum --check --status; then
    mkdir -p "$(dirname "$5")"
    curl -sSf --retry 3 -r "$2-$(($2 + $3 - 1))" -o "$5" "$1"
    echo "$4  $5" | sha256sum --check --quiet
  fi
}

unpack_msi() { # msi target
  mkdir -p "$2"
  WINEPREFIX=$CACHE/wine WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=" bash -c \
    'wine msiexec /a "$(winepath -w "$1")" /qn TARGETDIR="$(winepath -w "$2")"' _ "$1" "$2" 2>/dev/null
}

install_vc12() {
  local d=$CACHE/download/vc12
  fetch $VS2013 3466805248 4436397 294853a66c1b4e211f5eac7548b9fc7d71eac6783411eaaf77de54a62907c4a3 "$d/core/cab1.cab"
  fetch $VS2013 3471243264 11924707 87714b195a2f800a0155a9267ec25ad019124e5bbae790354844bed61806ec7c "$d/core/cab2.cab"
  fetch $VS2013 3483168768 7988422 4eef373d07b979547436cabd0c078c6aab42794d34598bdc86b9f8eee2137acd "$d/core/cab3.cab"
  fetch $VS2013 3491158016 1505365 a4b9ccd5279109207fbc7e2207a16cce59d6b6bb9566e016c60e3a0962c10953 "$d/core/cab4.cab"
  fetch $VS2013 3492665344 299008 bb39811fd9a70aee30c144f070e78bd08fed85c9faea246360d5438c52fc1243 "$d/core/core.msi"
  fetch $VS2013 5033224192 38891276 4838d2aa10501d4b3cfc74daca86a0302987718dcba777bc207cefaee96ae3c1 "$d/desktop/cab1.cab"
  fetch $VS2013 5072115712 8572554 72edc5f7799039e64cd14a05a06be994a2951500f4fdd98a3fd15717d77ccfb5 "$d/desktop/cab2.cab"
  fetch $VS2013 5080688640 126976 a6c67dd1af51c6014f332f16679e70a6bffa4248b3c3ba7be1277b5faff8376c "$d/desktop/desktop.msi"
  unpack_msi "$d/core/core.msi" "$CACHE/unpacked/vc12"
  unpack_msi "$d/desktop/desktop.msi" "$CACHE/unpacked/vc12"
  ln -sfn "unpacked/vc12/Program Files/Microsoft Visual Studio 12.0/VC" "$CACHE/vc12"
}

install_vc9() {
  local d=$CACHE/download/vc9
  fetch $VS2008 68831232 61621760 b9ee9acfbfea0043153788d2c31e172de4ac2465cdbae896e948d1294bbcca16 "$d/Ixpvc.exe"
  # 7z reports a harmless warning for this installer, so the files are checked instead of its exit code.
  7z x -y -o"$d" "$d/Ixpvc.exe" vs_setup.msi vs_setup.cab >/dev/null || true
  echo "94ec8c4396d3f7fc8e9b6534f3a7be34e13fef199369242a2e08cfd77ef5f3ef  $d/vs_setup.msi
fd4b327b2d9008eb97790fcfe88e35bceef821b80530b9010ad3fbfcb7f6f060  $d/vs_setup.cab" | sha256sum --check --quiet
  unpack_msi "$d/vs_setup.msi" "$CACHE/unpacked/vc9"
  local vc="$CACHE/unpacked/vc9/Program Files/Microsoft Visual Studio 9.0/VC"
  ln -sfn CodeAnalysis "$vc/include/codeanalysis"
  # The current Windows SDK needs newer annotation macros than VS 2008 has. They do not affect the binary.
  mkdir -p "$CACHE/vc9-sal"
  cp "$CACHE/vc12/include/sal.h" "$CACHE/vc12/include/ConcurrencySal.h" "$CACHE/vc9-sal/"
  ln -sfn "unpacked/vc9/Program Files/Microsoft Visual Studio 9.0/VC" "$CACHE/vc9"
}

SDK=(/imsvc"$XWIN/sdk/include/um" /imsvc"$XWIN/sdk/include/shared")
VC14=(/std:c++17 /imsvc"$XWIN/crt/include" /imsvc"$XWIN/sdk/include/ucrt")
VC12=(-fmsc-version=1800 /imsvc"$CACHE/vc12/include")
VC9=(-fmsc-version=1500 /imsvc"$CACHE/vc9-sal" /imsvc"$CACHE/vc9/include")

build() { # name bwapi-root bwapi-define library-dir compiler-flags...
  local name=$1 root=$2 define=$3 lib=$4 src pids=() pid; shift 4
  local obj=$OBJ/$name
  local flags=(/nologo --target=i686-pc-windows-msvc /c /O2 /MD /EHsc /w "/D$define" /DWIN32 /DNDEBUG
    /D_WINDOWS /D_USRDLL /D_WIN32_WINNT=0x0501 "$@" "${SDK[@]}"
    "/I$root/include" "/I$root" "/I$root/Util/Source" "/Fo$obj/")
  local link=()
  [ "$name" = TM_375 ] && link=(/manifest:embed "/manifestinput:TM/vc90.manifest")
  mkdir -p "$obj"
  local objects=("$obj/dllmain.obj")
  clang-cl "${flags[@]}" -- TM/dllmain.cpp & pids+=($!)
  for src in "$root"/BWAPILIB/*.cpp "$root"/BWAPILIB/Source/*.cpp; do
    [ -f "$src" ] || continue
    objects+=("$obj/$(basename "$src" .cpp).obj")
    clang-cl "${flags[@]}" /DNOMINMAX -- "$src" & pids+=($!)
    [ $((${#pids[@]} % $(nproc))) -ne 0 ] || { for pid in "${pids[@]}"; do wait "$pid"; done; pids=(); }
  done
  for pid in "${pids[@]}"; do wait "$pid"; done
  lld-link /nologo /dll /machine:x86 /subsystem:windows,5.01 "/out:$OUT/$name.dll" "/implib:$obj/$name.lib" "${link[@]}" \
    "/libpath:$lib" "/libpath:$XWIN/sdk/lib/um/x86" "/libpath:$XWIN/sdk/lib/ucrt/x86" "${objects[@]}" kernel32.lib user32.lib
  echo "built $OUT/$name.dll"
}

[ -f "$CACHE/vc12/lib/msvcprt.lib" ] || { echo "fetching VS 2013 libraries"; install_vc12; }
[ -f "$CACHE/vc9/lib/msvcprt.lib" ] || { echo "fetching VS 2008 libraries"; install_vc9; }

build TM_440 bwapi-4.4.0/bwapi BWAPI4 "$XWIN/crt/lib/x86" "${VC14[@]}"
build TM_420 bwapi-4.2.0/bwapi BWAPI4 "$XWIN/crt/lib/x86" "${VC14[@]}"
build TM_412 bwapi-4.1.2 BWAPI4 "$CACHE/vc12/lib" "${VC12[@]}"
build TM_375 bwapi-3.7.5/bwapi BWAPI3 "$CACHE/vc9/lib" "${VC9[@]}"
