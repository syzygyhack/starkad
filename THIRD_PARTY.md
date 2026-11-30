# Third-party notices

Starkad itself is MIT-licensed (see `LICENSE`). These bundled components keep
their own licenses.

## Inter font

The files in `assets/fonts/` are Inter, Copyright (c) 2016 The Inter Project
Authors, licensed under the SIL Open Font License 1.1. The full license text is
in `assets/fonts/OFL.txt`.

## Elgato sample plugins and Stream Deck SDK

`plugins/com.elgato.hello-world.sdPlugin/` is an Elgato sample plugin. Its
bundled Stream Deck SDK and plugin code carry the MIT license notice,
Copyright (c) Corsair Memory Inc. It is included as a compatibility example and
is not required for Starkad to build or run.

## stb

Starkad uses Odin's vendored `stb_image`, `stb_image_write` and
`stb_truetype` libraries. stb is dual-licensed under MIT or the Unlicense;
see the headers in Odin's `vendor/stb` tree.

## System libraries

Starkad links against SDL2, X11, XTest, XScreenSaver, libpulse, D-Bus and ALSA
at build time and loads several of them at runtime. Those libraries are not
redistributed in the Starkad package; install them through your distribution.

## StreamController

No StreamController source code is included. Mirabox 293S packet constants and
behaviour were independently implemented from publicly documented protocol
facts and cross-checked against StreamController for interoperability.
