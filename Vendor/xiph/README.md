Static libraries used to play Speex recordings (Larousse and other MDict dictionaries ship
`.spx` files, which macOS cannot decode):

- libspeex 1.2.1 — © Xiph.Org Foundation, BSD licence (COPYING.speex)
- libogg 1.3.6 — © Xiph.Org Foundation, BSD licence (COPYING.libogg)

Both are the arm64 builds Homebrew installs (`brew install speex libogg`), copied from
/opt/homebrew. To refresh them, copy `libspeex.a`, `libogg.a` and the `speex/` and `ogg/`
header folders again.
