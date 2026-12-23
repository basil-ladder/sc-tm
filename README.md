# sc-tm
Tournament module for sc-docker (basil fork) / bwaishotgun

# Includes BWAPI 3.7.5 .. 4.4.0
Allows compiliation of a TM using VS 2022 for (almost) all BWAPI versions.

# Building on Linux
`./build-linux.sh` builds all four DLLs into `Release/`. It needs `clang-cl`, `lld-link`, `curl`, `7z`, `wine`
and the x86 Windows libraries from [xwin](https://github.com/Jake-Shadle/xwin) in `~/.xwin`.
The first run downloads the VS 2013 and VS 2008 C++ libraries (about 135 MB) from Microsoft into `~/.cache/sc-tm`.
BWAPI 3.7.5 must be built with the VS 2008 libraries; a VS 2013 build crashes the game.

# Testing
`./test-linux.sh [dll-dir]` plays a short real game with each DLL and checks what it logs. It needs docker, the
`starcraft:game` image and the scbw bots "Martin Rooijackers", "Andrew Smith", "Iron bot", "NiteKatT" and "BananaBrain" in `~/.scbw`.

GitHub Actions builds the DLLs on every push. Pushing a tag like `v1.0` also publishes them as a release. To run the games there too:
1. `docker login ghcr.io`, then `.github/make-test-image.sh ghcr.io/<owner>/sc-tm-test:1` and `docker push` that tag.
   Keep the package private: it contains StarCraft and other people's bots.
2. In the package settings, give this repository read access under "Manage Actions access".
3. Set the repository variable `TEST_IMAGE` to that tag.
