[![Build status](https://ci.appveyor.com/api/projects/status/xncm5sx9s09ix771?svg=true)](https://ci.appveyor.com/project/Bytekeeper/sc-tm)

# sc-tm
Tournament module for sc-docker (basil fork) / bwaishotgun

# Includes BWAPI 3.7.5 .. 4.4.0
Allows compiliation of a TM using VS 2022 for (almost) all BWAPI versions.

# Building on Linux
`./build-linux.sh` builds all four DLLs into `Release/`. It needs `clang-cl`, `lld-link`, `curl`, `7z`, `wine`
and the x86 Windows libraries from [xwin](https://github.com/Jake-Shadle/xwin) in `~/.xwin`.
The first run downloads the VS 2013 and VS 2008 C++ libraries (about 135 MB) from Microsoft into `~/.cache/sc-tm`.
BWAPI 3.7.5 must be built with the VS 2008 libraries; a VS 2013 build crashes the game.
