# Contributing

Starkad is an alpha-stage Linux desktop application. Small, focused fixes and
bug reports are more useful than broad rewrites while the plugin and hardware
surface is still settling.

## Build and test

The supported development environment is Debian 13 or Ubuntu 24.04, X11, Odin
`dev-2026-11a`, SDL2 and the runtime libraries listed in the README.

```sh
./build.sh
sh tests/run_all.sh
odin check src -collection:starkad=src -vet
```

The regression suite uses temporary configuration and cache directories. Do
not run tests against your live config. Hardware, audio and other
system-changing probes are opt-in; see `docs/ALPHA.md` and `docs/REFERENCE.md`.
On Debian, the MPRIS test also needs `python3-dbus` and `dbus`; display-based
checks need Xvfb when no desktop session is available.

## Pull requests

- Keep a change focused and explain the user-visible behaviour it changes.
- Add or update a test when changing parsing, ownership, installation, plugin
  lifecycle or another failure-prone path.
- Run the build, regression suite and `odin check` before opening a pull
  request. If a test cannot run on your machine, say which one and why.
- Do not commit credentials, tokens, personal paths, generated caches, logs or
  private configuration. Plugin and command output can contain either.
- Keep the documentation set small: update `README.md`, `docs/ALPHA.md`,
  `docs/REFERENCE.md` or `THIRD_PARTY.md` only when the change makes an existing
  statement wrong.

## Plugins and security

Plugins and command actions run with your user permissions. Remote plugin
sources must use HTTPS; installs can run npm lifecycle or build scripts. Report
a vulnerability through the private advisory flow described in `SECURITY.md`,
not in a public issue.

By contributing, you agree that your contribution is licensed under the
project's MIT License.
