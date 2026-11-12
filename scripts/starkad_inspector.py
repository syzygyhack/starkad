#!/usr/bin/env python3
"""Open a Starkad plugin inspector in a small WebKit window.

This is intentionally optional: distributions that do not have python3-gi and
WebKitGTK fall back to the user's default browser. The host only passes the
localhost URL issued by the Elgato bridge.
"""

import os
import subprocess
import sys
import urllib.parse

# NVIDIA/X11 WebKitGTK can fail to create a DMA-BUF renderer and leave the
# window blank or absent. The software path is slower but reliable for a small
# settings inspector; users can override this explicitly.
os.environ.setdefault("WEBKIT_DISABLE_DMABUF_RENDERER", "1")


def fallback(url):
    try:
        subprocess.Popen(
            ["xdg-open", url],
            stdin=subprocess.DEVNULL,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
        return 0
    except OSError:
        return 3


def main(argv):
    if len(argv) not in (2, 4) or (len(argv) == 4 and argv[2] != "--parent"):
        return 2
    url = argv[1]
    parsed = urllib.parse.urlparse(url)
    if parsed.scheme != "http" or parsed.hostname not in ("127.0.0.1", "localhost"):
        return 2
    parent_pid = None
    if len(argv) == 4:
        try:
            parent_pid = int(argv[3])
        except ValueError:
            return 2

    try:
        import gi
        gi.require_version("Gtk", "3.0")
        gi.require_version("WebKit2", "4.1")
        from gi.repository import GLib, Gtk, WebKit2
    except Exception:
        return fallback(url)

    window = Gtk.Window(title="Plugin Inspector")
    window.set_default_size(760, 620)
    window.set_position(Gtk.WindowPosition.CENTER)
    window.set_icon_name("starkad")
    view = WebKit2.WebView()
    window.add(view)
    window.connect("destroy", Gtk.main_quit)
    view.connect("close", lambda _view: window.close())
    view.load_uri(url)
    window.show_all()

    def parent_alive():
        if parent_pid is None:
            return True
        try:
            os.kill(parent_pid, 0)
            return True
        except OSError:
            window.destroy()
            return False

    if parent_pid is not None:
        GLib.timeout_add_seconds(1, parent_alive)
    Gtk.main()
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
