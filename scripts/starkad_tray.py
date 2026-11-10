#!/usr/bin/env python3
"""Small StatusNotifier/AppIndicator host for Starkad.

Kept in a separate process because GTK and SDL both want the main loop. The
helper only owns the tray icon and menu; actions are forwarded to the running
editor through request files. It exits with the parent process.
"""
import argparse
import ctypes
import ctypes.util
import os
import sys

def write_request(path):
    try:
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "w", encoding="utf-8") as f:
            f.write("1")
    except OSError as e:
        print("starkad tray:", e, file=sys.stderr)

def gpointer(obj):
    try:
        cap = obj.__gpointer__
        return ctypes.pythonapi.PyCapsule_GetPointer(ctypes.py_object(cap), None)
    except Exception:
        return None

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--icon", required=True)
    ap.add_argument("--show-file", required=True)
    ap.add_argument("--quit-file", required=True)
    args = ap.parse_args()

    if not os.environ.get("DISPLAY") and not os.environ.get("WAYLAND_DISPLAY"):
        return 0
    try:
        import gi
        gi.require_version("Gtk", "3.0")
        from gi.repository import Gtk, GLib, Gio
    except Exception as e:
        print("starkad tray: Gtk/PyGObject unavailable:", e, file=sys.stderr)
        return 0

    try:
        Gtk.init_check(sys.argv)
    except Exception:
        pass

    def has_sni_watcher():
        try:
            bus = Gio.bus_get_sync(Gio.BusType.SESSION, None)
            reply = bus.call_sync("org.freedesktop.DBus", "/org/freedesktop/DBus",
                                  "org.freedesktop.DBus", "ListNames", None, None, 0, -1, None)
            names = reply.unpack()[0]
            return "org.kde.StatusNotifierWatcher" in names or "org.freedesktop.StatusNotifierWatcher" in names
        except Exception:
            return False

    menu = Gtk.Menu()
    show = Gtk.MenuItem(label="Show Starkad")
    quit_item = Gtk.MenuItem(label="Quit Starkad")
    show.connect("activate", lambda *_: write_request(args.show_file))
    quit_item.connect("activate", lambda *_: write_request(args.quit_file))
    menu.append(show)
    menu.append(quit_item)
    menu.show_all()

    indicator = None
    lib = None
    if os.environ.get("STARKAD_TRAY_FORCE_APPINDICATOR") or has_sni_watcher():
        for name in ("libayatana-appindicator3.so.1", "libappindicator3.so.1"):
            try:
                lib = ctypes.CDLL(name)
                break
            except OSError:
                lib = None
    if lib is not None:
        try:
            lib.app_indicator_new.restype = ctypes.c_void_p
            lib.app_indicator_new.argtypes = [ctypes.c_char_p, ctypes.c_char_p, ctypes.c_int]
            lib.app_indicator_set_status.argtypes = [ctypes.c_void_p, ctypes.c_int]
            lib.app_indicator_set_icon_full.argtypes = [ctypes.c_void_p, ctypes.c_char_p, ctypes.c_char_p]
            lib.app_indicator_set_icon_theme_path.argtypes = [ctypes.c_void_p, ctypes.c_char_p]
            lib.app_indicator_set_menu.argtypes = [ctypes.c_void_p, ctypes.c_void_p]
            lib.app_indicator_set_title.argtypes = [ctypes.c_void_p, ctypes.c_char_p]
            indicator = lib.app_indicator_new(b"starkad", b"starkad", 0)
            if indicator:
                lib.app_indicator_set_title(indicator, b"Starkad")
                icon_dir = os.path.dirname(os.path.abspath(args.icon))
                icon_name = os.path.splitext(os.path.basename(args.icon))[0]
                try:
                    lib.app_indicator_set_icon_theme_path(indicator, icon_dir.encode())
                except Exception:
                    pass
                lib.app_indicator_set_icon_full(indicator, icon_name.encode(), b"Starkad")
                lib.app_indicator_set_menu(indicator, gpointer(menu))
                # 1 == APP_INDICATOR_STATUS_ACTIVE
                lib.app_indicator_set_status(indicator, 1)
        except Exception as e:
            print("starkad tray: AppIndicator failed:", e, file=sys.stderr)
            indicator = None

    status_icon = None
    if indicator is None:
        # Legacy XEmbed tray. GNOME Shell still needs an extension, but XFCE,
        # MATE and Cinnamon can show this without AppIndicator support.
        print("starkad tray: no StatusNotifierWatcher; trying legacy tray", file=sys.stderr)
        try:
            status_icon = Gtk.StatusIcon.new_from_file(args.icon)
            status_icon.set_tooltip_text("Starkad")
            status_icon.set_visible(True)
            status_icon.connect("activate", lambda *_: write_request(args.show_file))
            def popup(icon, button, activate_time):
                menu.popup(None, None, Gtk.StatusIcon.position_menu, icon, button, activate_time)
            status_icon.connect("popup-menu", popup)
        except Exception as e:
            print("starkad tray: no tray backend:", e, file=sys.stderr)
            return 0

    parent = os.getppid()
    def watch_parent():
        if os.getppid() != parent:
            Gtk.main_quit()
            return False
        return True
    GLib.timeout_add_seconds(2, watch_parent)
    Gtk.main()
    return 0

if __name__ == "__main__":
    raise SystemExit(main())
