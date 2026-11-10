#!/usr/bin/env python3
"""KWin focus bridge for Starkad.

Owns com.starkad.FocusSink and exposes SetFocus(app_id, wm_class, instance). The KWin
script calls this method; the bridge emits FocusChanged on the same bus name,
which Starkad already knows how to consume.

Requires PyGObject (python3-gi), which is part of a normal KDE/GNOME desktop
Python installation. It does not need Qt or KWin libraries.
"""
import sys

try:
    import gi
    gi.require_version("Gio", "2.0")
    from gi.repository import Gio, GLib
except Exception as exc:  # pragma: no cover - dependency diagnosis
    print("starkad-focus-bridge: PyGObject/Gio unavailable:", exc, file=sys.stderr)
    sys.exit(2)

BUS_NAME = "com.starkad.FocusSink"
OBJECT_PATH = "/com/starkad/FocusSink"
IFACE = "com.starkad.FocusSink"

XML = """
<node>
  <interface name="com.starkad.FocusSink">
    <method name="SetFocus">
      <arg type="s" name="app_id" direction="in"/>
      <arg type="s" name="wm_class" direction="in"/>
    </method>
    <method name="SetFocusEx">
      <arg type="s" name="app_id" direction="in"/>
      <arg type="s" name="wm_class" direction="in"/>
      <arg type="s" name="wm_instance" direction="in"/>
    </method>
    <method name="GetFocus">
      <arg type="s" name="app_id" direction="out"/>
      <arg type="s" name="wm_class" direction="out"/>
      <arg type="s" name="wm_instance" direction="out"/>
    </method>
    <signal name="FocusChanged">
      <arg type="s" name="app_id"/>
      <arg type="s" name="wm_class"/>
      <arg type="s" name="wm_instance"/>
    </signal>
  </interface>
</node>
"""


class FocusSink:
    def __init__(self):
        self.app_id = ""
        self.wm_class = ""
        self.wm_instance = ""
        self.connection = None

    def emit(self, app_id, wm_class, wm_instance=""):
        self.app_id = app_id or ""
        self.wm_class = wm_class or ""
        self.wm_instance = wm_instance or ""
        if self.connection is None:
            return
        try:
            self.connection.emit_signal(
                None, OBJECT_PATH, IFACE, "FocusChanged",
                GLib.Variant("(sss)", [self.app_id, self.wm_class, self.wm_instance]),
            )
        except Exception as exc:
            print("starkad-focus-bridge: emit failed:", exc, file=sys.stderr)

    def on_method(self, connection, sender, path, iface, method, params, invocation):
        try:
            if method == "SetFocus":
                app_id, wm_class = params.unpack()
                self.emit(app_id, wm_class, "")
                invocation.return_value(None)
            elif method == "SetFocusEx":
                app_id, wm_class, wm_instance = params.unpack()
                self.emit(app_id, wm_class, wm_instance)
                invocation.return_value(None)
            elif method == "GetFocus":
                invocation.return_value(GLib.Variant("(sss)", [self.app_id, self.wm_class, self.wm_instance]))
            else:
                invocation.return_value(None)
        except Exception as exc:
            print("starkad-focus-bridge: method failed:", exc, file=sys.stderr)
            try:
                invocation.return_dbus_error("com.starkad.FocusSink.Error", str(exc))
            except Exception:
                pass


def main():
    sink = FocusSink()
    node = Gio.DBusNodeInfo.new_for_xml(XML)
    loop = GLib.MainLoop()

    def on_bus(connection, name):
        sink.connection = connection
        connection.register_object(OBJECT_PATH, node.interfaces[0], sink.on_method, None, None)
        print("starkad-focus-bridge: ready on", name, flush=True)

    def on_name_acquired(connection, name):
        sink.emit(sink.app_id, sink.wm_class, sink.wm_instance)

    def on_name_lost(connection, name):
        print("starkad-focus-bridge: name lost:", name, file=sys.stderr)
        loop.quit()

    Gio.bus_own_name(
        Gio.BusType.SESSION, BUS_NAME, Gio.BusNameOwnerFlags.NONE,
        on_bus, on_name_acquired, on_name_lost,
    )
    try:
        loop.run()
    except KeyboardInterrupt:
        pass
    return 0


if __name__ == "__main__":
    sys.exit(main())
