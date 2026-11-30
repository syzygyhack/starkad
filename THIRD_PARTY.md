# Third-party notices

Starkad itself is MIT-licensed (see `LICENSE`). These bundled components keep
their own licenses.

## Inter font

The files in `assets/fonts/` are Inter, Copyright (c) 2016 The Inter Project
Authors, licensed under the SIL Open Font License 1.1. The upstream source is
<https://github.com/rsms/inter>; the bundled files report font version 4.001.
The full license text is in `assets/fonts/OFL.txt`.

## Elgato sample plugin and Stream Deck SDK

`plugins/com.elgato.hello-world.sdPlugin/` is Elgato's Hello World sample
plugin, manifest version `0.1.0.0`, SDK version 2, from the official Stream Deck
plugin samples. Its bundled Stream Deck SDK and plugin code carry the MIT
license notice, Copyright (c) Corsair Memory Inc., in `bin/plugin.js`. It is
included as a compatibility example and is not required for Starkad to build or
run.

## stb

Starkad uses Odin's vendored `stb_image` (v2.30), `stb_image_write` (v1.16) and
`stb_truetype` (v1.26) libraries. They are not redistributed as source in this
repository; they are compiled into the Starkad binary through the Odin
toolchain. stb is dual-licensed under MIT or the Unlicense. The MIT alternative
is reproduced below.

```
Copyright (c) 2017 Sean Barrett

Permission is hereby granted, free of charge, to any person obtaining a copy of
this software and associated documentation files (the "Software"), to deal in
the Software without restriction, including without limitation the rights to
use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies
of the Software, and to permit persons to whom the Software is furnished to do
so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

The Unlicense alternative is available at <https://unlicense.org/> and in the
headers of Odin's `vendor/stb/src` tree.

## System libraries

Starkad links against SDL2, X11, XTest and XScreenSaver at build time, and loads
libpulse, D-Bus, ALSA and libxkbcommon at runtime. Those libraries are not
redistributed in the Starkad package; install them through your distribution.

## StreamController

No StreamController source code is included. Mirabox 293S packet constants and
behaviour were independently implemented from publicly documented protocol
facts and cross-checked against StreamController for interoperability.
