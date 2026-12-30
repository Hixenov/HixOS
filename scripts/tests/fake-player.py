#!/usr/bin/env python3
"""A music player that plays nothing, to test the island of HixOS Dock."""
import pathlib

import dbus
import dbus.mainloop.glib
import dbus.service
from gi.repository import GLib

ROOT, PLAYER = "org.mpris.MediaPlayer2", "org.mpris.MediaPlayer2.Player"
STATE = {
    ROOT: {"Identity": "Test Player", "CanQuit": False, "CanRaise": False, "HasTrackList": False,
           "SupportedUriSchemes": dbus.Array([], "s"), "SupportedMimeTypes": dbus.Array([], "s")},
    PLAYER: {"PlaybackStatus": "Playing", "Rate": 1.0, "MinimumRate": 1.0, "MaximumRate": 1.0, "Volume": 1.0,
             "Position": dbus.Int64(0), "CanGoNext": True, "CanGoPrevious": True, "CanPlay": True,
             "CanPause": True, "CanSeek": False, "CanControl": True,
             "Metadata": dbus.Dictionary({
                 "mpris:trackid": dbus.ObjectPath("/test/1"), "mpris:length": dbus.Int64(180_000_000),
                 "xesam:title": "Dotted Waves", "xesam:artist": dbus.Array(["HixOS"], "s")}, "sv")},
}


class Player(dbus.service.Object):
    @dbus.service.method(dbus.PROPERTIES_IFACE, "ss", "v")
    def Get(self, interface, name):
        return STATE[interface][name]

    @dbus.service.method(dbus.PROPERTIES_IFACE, "s", "a{sv}")
    def GetAll(self, interface):
        return STATE.get(interface, {})

    @dbus.service.signal(dbus.PROPERTIES_IFACE, "sa{sv}as")
    def PropertiesChanged(self, interface, changed, invalidated):
        pass

    @dbus.service.method(PLAYER)
    def PlayPause(self):
        status = "Paused" if STATE[PLAYER]["PlaybackStatus"] == "Playing" else "Playing"
        STATE[PLAYER]["PlaybackStatus"] = status
        # The test reads this file
        pathlib.Path("/home/hixos/player-status").write_text(status)
        self.PropertiesChanged(PLAYER, {"PlaybackStatus": status}, [])


dbus.mainloop.glib.DBusGMainLoop(set_as_default=True)
bus = dbus.SessionBus()
name = dbus.service.BusName("org.mpris.MediaPlayer2.hixostest", bus)
player = Player(bus, "/org/mpris/MediaPlayer2")
GLib.MainLoop().run()
