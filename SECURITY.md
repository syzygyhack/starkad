# Security policy

Starkad is a beta desktop application that can run user-installed plugins and
system commands with your user permissions. Treat plugins and command actions
as code you chose to trust.

## Reporting a vulnerability

Please use GitHub's private security advisory flow for
`syzygyhack/starkad`:

https://github.com/syzygyhack/starkad/security/advisories/new

Do not open a public issue for a suspected vulnerability, and do not attach
live credentials, tokens or an unsanitized configuration. A minimal reproducer
and the `--doctor` output are usually enough.

## Scope

In scope: path traversal or symlink escapes in plugin install/import, plugin
socket impersonation, inspector token leakage, unsafe archive extraction,
privilege boundaries, credential handling, and memory-safety defects reachable
from untrusted config or plugin input.

Out of scope: code execution that is the documented purpose of a plugin or a
user-authored command action; vulnerabilities in third-party plugins or system
libraries; and reports that require an attacker to already control the user's
session or config directory.
