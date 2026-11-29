#!/usr/bin/env python3
import os
import signal
import subprocess
import sys

import gi

gi.require_version("Gtk", "3.0")
gi.require_version("GtkLayerShell", "0.1")
from gi.repository import Gtk, Gdk, GtkLayerShell, GLib

Gtk.init([])

STATE = "/tmp/waybar-calendar-popup.pid"


def cleanup():
    try:
        os.remove(STATE)
    except OSError:
        pass


def is_own(pid):
    try:
        with open(f"/proc/{pid}/cmdline", "rb") as f:
            return "calendar_popup.py" in f.read().replace(b"\0", b" ").decode()
    except OSError:
        return False


if os.path.exists(STATE):
    try:
        with open(STATE) as f:
            pid = int(f.read().strip())
        if is_own(pid):
            os.kill(pid, signal.SIGTERM)
    except (ValueError, OSError):
        pass
    cleanup()
    sys.exit(0)

with open(STATE, "w") as f:
    f.write(str(os.getpid()))

date_text = subprocess.check_output(
    ["date", "+%A, %d %B %Y  %H:%M"], text=True
).strip()
calendar_text = subprocess.check_output(["cal"], text=True).rstrip()
markup = "<b>{}</b>\n<tt>{}</tt>".format(
    GLib.markup_escape_text(date_text),
    GLib.markup_escape_text(calendar_text),
)

css = b"""
window {
    background-color: transparent;
}
.calendar {
    background-color: rgba(17, 17, 27, 0.95);
    border: 1px solid rgba(205, 214, 244, 0.18);
    border-radius: 12px;
}
.calendar label {
    color: #cdd6f4;
    font-family: "FiraCode Nerd Font Mono", monospace;
    font-size: 13px;
    padding: 12px;
}
"""
provider = Gtk.CssProvider()
provider.load_from_data(css)
Gtk.StyleContext.add_provider_for_screen(
    Gdk.Screen.get_default(), provider, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION
)

window = Gtk.Window(type=Gtk.WindowType.TOPLEVEL)
window.set_app_paintable(True)
window.set_decorated(False)
window.add_events(Gdk.EventMask.BUTTON_PRESS_MASK)

GtkLayerShell.init_for_window(window)
GtkLayerShell.set_layer(window, GtkLayerShell.Layer.TOP)
GtkLayerShell.set_anchor(window, GtkLayerShell.Edge.TOP, True)
GtkLayerShell.set_anchor(window, GtkLayerShell.Edge.LEFT, True)
GtkLayerShell.set_anchor(window, GtkLayerShell.Edge.RIGHT, True)
GtkLayerShell.set_anchor(window, GtkLayerShell.Edge.BOTTOM, True)
GtkLayerShell.set_margin(window, GtkLayerShell.Edge.TOP, 1)
GtkLayerShell.set_keyboard_mode(window, GtkLayerShell.KeyboardMode.NONE)

box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
box.set_halign(Gtk.Align.END)
box.set_valign(Gtk.Align.START)
box.set_margin_top(10)
box.set_margin_end(25)
box.get_style_context().add_class("calendar")
box.add_events(Gdk.EventMask.BUTTON_PRESS_MASK)

label = Gtk.Label()
label.set_markup(markup)
box.add(label)

overlay = Gtk.Overlay()
overlay.add_overlay(box)
window.add(overlay)


def close(_widget=None, _event=None):
    cleanup()
    Gtk.main_quit()


def keep_open(_widget, _event):
    return True


box.connect("button-press-event", keep_open)
window.connect("button-press-event", close)
window.connect("destroy", close)
window.show_all()
Gtk.main()
