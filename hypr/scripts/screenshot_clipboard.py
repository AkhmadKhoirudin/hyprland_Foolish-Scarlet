#!/usr/bin/env python3
import sys

import gi

gi.require_version("Gtk", "3.0")
gi.require_version("Gdk", "3.0")
gi.require_version("GdkPixbuf", "2.0")
from gi.repository import Gdk, GdkPixbuf, GLib, Gtk

Gtk.init([])

data = sys.stdin.buffer.read()
loader = GdkPixbuf.PixbufLoader.new_with_type("png")
loader.write(data)
loader.close()
pixbuf = loader.get_pixbuf()

clipboard = Gtk.Clipboard.get(Gdk.SELECTION_CLIPBOARD)
clipboard.set_image(pixbuf)

GLib.timeout_add_seconds(300, Gtk.main_quit)
Gtk.main()
