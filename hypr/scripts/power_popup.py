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

STATE = "/tmp/waybar-power-popup.pid"
ACTIONS = [
    ("Lock", ["loginctl", "lock-session"]),
    ("Sleep", ["systemctl", "suspend"]),
    ("Reboot", ["systemctl", "reboot"]),
    ("Shutdown", ["systemctl", "poweroff"]),
    ("Logout", ["hyprctl", "dispatch", "exit"]),
]


def cleanup():
    try:
        os.remove(STATE)
    except OSError:
        pass


def is_own(pid):
    try:
        with open(f"/proc/{pid}/cmdline", "rb") as f:
            return "power_popup.py" in f.read().replace(b"\0", b" ").decode()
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

css = b"""
window {
    background-color: transparent;
}
.power-menu {
    background-color: rgba(30, 30, 46, 0.88);
    border: 1px solid rgba(205, 214, 244, 0.12);
    border-radius: 14px;
    padding: 6px;
}
.power-menu button,
.power-menu button:hover,
.power-menu button:active,
.power-menu button:focus {
    color: #cdd6f4;
    background-color: transparent;
    background-image: none;
    box-shadow: none;
    border: none;
    outline: none;
    font-family: "FiraCode Nerd Font Mono", monospace;
    font-size: 13px;
    padding: 2px 14px;
    margin: 2px 0;
    border-radius: 10px;
}
.power-menu button:hover {
    background-color: rgba(205, 214, 244, 0.12);
    color: #f38ba8;
}
"""
provider = Gtk.CssProvider()
provider.load_from_data(css)
Gtk.StyleContext.add_provider_for_screen(
    Gdk.Screen.get_default(), provider, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION
)

menu_window = Gtk.Window(type=Gtk.WindowType.TOPLEVEL)
menu_window.set_app_paintable(True)
rgba_visual = Gdk.Screen.get_default().get_rgba_visual()
if rgba_visual is not None:
    menu_window.set_visual(rgba_visual)
menu_window.set_decorated(False)
menu_window.set_size_request(152, 185)
menu_window.add_events(Gdk.EventMask.BUTTON_PRESS_MASK)

GtkLayerShell.init_for_window(menu_window)
GtkLayerShell.set_namespace(menu_window, "power-popup")
GtkLayerShell.set_layer(menu_window, GtkLayerShell.Layer.OVERLAY)
GtkLayerShell.set_anchor(menu_window, GtkLayerShell.Edge.TOP, True)
GtkLayerShell.set_anchor(menu_window, GtkLayerShell.Edge.RIGHT, True)
GtkLayerShell.set_margin(menu_window, GtkLayerShell.Edge.TOP, 10)
GtkLayerShell.set_margin(menu_window, GtkLayerShell.Edge.RIGHT, 15)
GtkLayerShell.set_keyboard_mode(menu_window, GtkLayerShell.KeyboardMode.NONE)

catcher = Gtk.Window(type=Gtk.WindowType.TOPLEVEL)
catcher.set_app_paintable(True)
if rgba_visual is not None:
    catcher.set_visual(rgba_visual)
catcher.set_decorated(False)
catcher.add_events(Gdk.EventMask.BUTTON_PRESS_MASK)

GtkLayerShell.init_for_window(catcher)
GtkLayerShell.set_namespace(catcher, "power-popup-catcher")
GtkLayerShell.set_layer(catcher, GtkLayerShell.Layer.TOP)
for edge in (
    GtkLayerShell.Edge.TOP,
    GtkLayerShell.Edge.LEFT,
    GtkLayerShell.Edge.RIGHT,
    GtkLayerShell.Edge.BOTTOM,
):
    GtkLayerShell.set_anchor(catcher, edge, True)
GtkLayerShell.set_keyboard_mode(catcher, GtkLayerShell.KeyboardMode.NONE)

box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
box.set_halign(Gtk.Align.FILL)
box.set_valign(Gtk.Align.FILL)
box.set_border_width(6)
box.get_style_context().add_class("power-menu")
box.add_events(Gdk.EventMask.BUTTON_PRESS_MASK)

closing = False


def close(_widget=None, _event=None):
    global closing
    if closing:
        return True
    closing = True
    cleanup()
    catcher.destroy()
    menu_window.destroy()
    Gtk.main_quit()
    return True


def keep_open(_widget, _event):
    return True


def run_action(_button, command):
    close()
    subprocess.Popen(command)


for name, command in ACTIONS:
    button = Gtk.Button(label=name)
    button.set_size_request(140, -1)
    button.connect("clicked", run_action, command)
    box.add(button)

overlay = Gtk.Overlay()
overlay.add_overlay(box)
menu_window.add(overlay)

box.connect("button-press-event", keep_open)
catcher.connect("button-press-event", close)
menu_window.connect("button-press-event", close)
menu_window.connect("destroy", close)
catcher.show_all()
menu_window.show_all()
Gtk.main()
