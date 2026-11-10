#!/usr/bin/env python3
"""Minimal MPRIS fake player for Starkad's private-bus regression test.

It owns org.mpris.MediaPlayer2.fakeplayer.instance1, implements the Player
methods Starkad calls, serves Properties.Get/GetAll, and emits real
PropertiesChanged signals. The custom org.starkad.Test.Quit method lets the
Odin test verify NameOwnerChanged removal deterministically.
"""

import os
import sys

import dbus
import dbus.mainloop.glib
import dbus.service
from gi.repository import GLib

BUS_NAME = "org.mpris.MediaPlayer2.fakeplayer.instance1"
PATH = "/org/mpris/MediaPlayer2"
PLAYER_IFACE = "org.mpris.MediaPlayer2.Player"
PROPS_IFACE = "org.freedesktop.DBus.Properties"

log_path = os.environ.get("STARKAD_MPRIS_TEST_LOG", "")


def log(message):
    if not log_path:
        return
    try:
        with open(log_path, "a", encoding="utf-8") as f:
            f.write(message + "\n")
    except OSError:
        pass


def metadata(title):
    return dbus.Dictionary(
        {
            "mpris:trackid": dbus.ObjectPath("/org/starkad/fake/track", variant_level=1),
            "xesam:title": dbus.String(title, variant_level=1),
            "xesam:artist": dbus.Array([dbus.String("Fake Artist")], signature="s", variant_level=1),
            "xesam:album": dbus.String("Fake Album", variant_level=1),
            "mpris:length": dbus.Int64(180000000, variant_level=1),
        },
        signature="sv",
    )


class FakePlayer(dbus.service.Object):
    def __init__(self, bus, loop):
        super().__init__(bus, PATH)
        self.bus = bus
        self.loop = loop
        self.status = "Paused"
        self.title = "Fake Track"
        self.position = dbus.Int64(0)
        self.name = dbus.service.BusName(BUS_NAME, bus)
        log("started")

    def changed(self, props, invalidated=None):
        self.PropertiesChanged(PLAYER_IFACE, props, invalidated or [])

    @dbus.service.method(PROPS_IFACE, in_signature="ss", out_signature="v")
    def Get(self, interface, prop):
        if interface != PLAYER_IFACE:
            raise dbus.exceptions.DBusException(
                "org.freedesktop.DBus.Error.InvalidArgs",
                "Unknown interface",
            )
        if prop == "PlaybackStatus":
            return dbus.String(self.status, variant_level=1)
        if prop == "Metadata":
            return metadata(self.title)
        if prop == "Position":
            return dbus.Int64(self.position, variant_level=1)
        raise dbus.exceptions.DBusException(
            "org.freedesktop.DBus.Error.InvalidArgs",
            "Unknown property %s" % prop,
        )

    @dbus.service.method(PROPS_IFACE, in_signature="s", out_signature="a{sv}")
    def GetAll(self, interface):
        if interface != PLAYER_IFACE:
            return dbus.Dictionary({}, signature="sv")
        return dbus.Dictionary(
            {
                "PlaybackStatus": dbus.String(self.status, variant_level=1),
                "Metadata": metadata(self.title),
                "Position": dbus.Int64(self.position, variant_level=1),
            },
            signature="sv",
        )

    @dbus.service.signal(PROPS_IFACE, signature="sa{sv}as")
    def PropertiesChanged(self, interface, changed, invalidated):
        pass

    def emit_status(self):
        self.changed(
            dbus.Dictionary(
                {"PlaybackStatus": dbus.String(self.status, variant_level=1)},
                signature="sv",
            )
        )

    @dbus.service.method(PLAYER_IFACE, in_signature="", out_signature="")
    def PlayPause(self):
        log("PlayPause")
        self.status = "Paused" if self.status == "Playing" else "Playing"
        self.emit_status()

    @dbus.service.method(PLAYER_IFACE, in_signature="", out_signature="")
    def Play(self):
        log("Play")
        self.status = "Playing"
        self.emit_status()

    @dbus.service.method(PLAYER_IFACE, in_signature="", out_signature="")
    def Pause(self):
        log("Pause")
        self.status = "Paused"
        self.emit_status()

    @dbus.service.method(PLAYER_IFACE, in_signature="", out_signature="")
    def Next(self):
        log("Next")
        self.title = "Next Track"
        self.changed(
            dbus.Dictionary(
                {"Metadata": metadata(self.title)},
                signature="sv",
            )
        )

    @dbus.service.method(PLAYER_IFACE, in_signature="", out_signature="")
    def Previous(self):
        log("Previous")
        self.title = "Previous Track"
        self.changed(
            dbus.Dictionary(
                {"Metadata": metadata(self.title)},
                signature="sv",
            )
        )

    @dbus.service.method(PLAYER_IFACE, in_signature="", out_signature="")
    def Stop(self):
        log("Stop")
        self.status = "Stopped"
        self.emit_status()

    @dbus.service.method("org.starkad.Test", in_signature="", out_signature="")
    def Quit(self):
        log("Quit")
        self.bus.release_name(BUS_NAME)
        GLib.timeout_add(150, self.loop.quit)


def main():
    dbus.mainloop.glib.DBusGMainLoop(set_as_default=True)
    bus = dbus.SessionBus()
    loop = GLib.MainLoop()
    FakePlayer(bus, loop)
    log("ready")
    loop.run()
    return 0


if __name__ == "__main__":
    sys.exit(main())
