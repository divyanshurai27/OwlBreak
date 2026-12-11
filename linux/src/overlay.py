# The break window: a transparent, always-on-top window that plays the Scene for 20 seconds.
import time
import cairo
from gi.repository import Gdk, GLib, Gtk

from scene import Scene

DONE, SKIPPED, SNOOZED = 'done', 'skipped', 'snoozed'


class Overlay:
    def __init__(self, compact, minutes, finished, make=None):
        """make(area, compact) builds what to play; default is the eye break."""
        make = make or (lambda area, small: Scene(area, small, minutes))
        self.compact = compact
        self.finished = finished
        self.timer = None
        self.start = 0.0

        display = Gdk.Display.get_default()
        monitor = display.get_primary_monitor() or display.get_monitor(0)
        geo, wa = monitor.get_geometry(), monitor.get_workarea()

        win = Gtk.Window(type=Gtk.WindowType.TOPLEVEL)
        self.win = win
        win.set_title('OwlBreak')
        win.set_decorated(False)
        win.set_app_paintable(True)
        win.set_keep_above(True)
        win.set_skip_taskbar_hint(True)
        win.set_skip_pager_hint(True)
        win.stick()
        screen = win.get_screen()
        visual = screen.get_rgba_visual()
        # Without a compositor windows can't be see-through: fall back to a dark backdrop.
        self.clear = visual is not None and screen.is_composited()
        if self.clear:
            win.set_visual(visual)

        if compact:
            w, h = 340, 250
            win.set_type_hint(Gdk.WindowTypeHint.NOTIFICATION)
            win.set_accept_focus(False)   # never steal focus from what you're typing in
            win.set_focus_on_map(False)
            win.set_default_size(w, h)
            win.set_resizable(False)
            win.move(wa.x + wa.width - w - 12, wa.y + wa.height - h - 12)
            area = (0, 0, w, h)
        else:
            win.set_default_size(geo.width, geo.height)
            win.move(geo.x, geo.y)
            win.fullscreen()
            # lay the owl, text and buttons out in the part not covered by panels and docks
            area = (wa.x - geo.x, wa.y - geo.y, wa.width, wa.height)
        self.scene = make(area, compact)

        win.add_events(Gdk.EventMask.BUTTON_PRESS_MASK | Gdk.EventMask.KEY_PRESS_MASK)
        win.connect('draw', self._draw)
        win.connect('button-press-event', self._click)
        win.connect('key-press-event', self._key)
        if not compact:
            win.connect('map-event', self._grab)
        win.connect('delete-event', lambda *a: (self.finish(SKIPPED), True)[1])

    def _grab(self, w, ev):
        # Full screen: take the keyboard so Esc reaches us even if the window manager kept focus elsewhere.
        try:
            seat = Gdk.Display.get_default().get_default_seat()
            seat.grab(w.get_window(), Gdk.SeatCapabilities.KEYBOARD, False, None, None, None)
        except Exception:
            pass
        return False

    def _draw(self, w, cr):
        cr.set_operator(cairo.OPERATOR_SOURCE)
        if self.clear:
            cr.set_source_rgba(0, 0, 0, 0)
        else:
            cr.set_source_rgb(0.12, 0.15, 0.2)
        cr.paint()
        cr.set_operator(cairo.OPERATOR_OVER)
        self.scene.draw(cr, time.monotonic() - self.start)
        return True

    def _click(self, w, ev):
        r = self.scene.hit(ev.x, ev.y, time.monotonic() - self.start)
        if r:
            self.finish(r)
        return True

    def _key(self, w, ev):
        if ev.keyval == Gdk.KEY_Escape:
            self.finish(SKIPPED)
        return True

    def play(self):
        self.start = time.monotonic()
        self.win.show_all()
        if not self.compact:
            self.win.present()
        self.timer = GLib.timeout_add(16, self._tick)

    def _tick(self):
        if time.monotonic() - self.start >= self.scene.duration():
            self.timer = None
            self.finish(self.scene.end_result())
            return False
        self.win.queue_draw()
        return True

    def abort(self):
        self.finish(SKIPPED)

    def finish(self, result):
        if self.win is None:
            return
        if self.timer:
            GLib.source_remove(self.timer)
            self.timer = None
        try:
            Gdk.Display.get_default().get_default_seat().ungrab()
        except Exception:
            pass
        self.win.destroy()
        self.win = None
        self.finished(result)
