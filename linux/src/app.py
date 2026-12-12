# Tray app: counts screen-on time and shows the owl break every N minutes.
import datetime
import importlib
import math
import os
import subprocess
import time

import gi
gi.require_version('Gtk', '3.0')
gi.require_version('Gdk', '3.0')
from gi.repository import Gio, GLib, Gtk

from overlay import DONE, SNOOZED, Overlay
from scene import write_icon
from strings import CODES, NAMES, S
from support import (APP_ID, ICON, L, LoginItem, Settings, Stats, Updater, hoot, hour_label,
                     in_call, write_launcher)
from version import VERSION
from water import WaterScene, WaterStats

INTERVALS = (15, 20, 30, 45)
WATER_INTERVALS = (30, 45, 60, 90)
GOALS = (6, 8, 10, 12)


def set_icon(win):
    try:
        win.set_icon_from_file(ICON)
    except GLib.Error:
        pass   # no icon is fine; never let it stop the app


def _indicator_module():
    for name in ('AyatanaAppIndicator3', 'AppIndicator3'):
        try:
            gi.require_version(name, '0.1')
            return importlib.import_module('gi.repository.' + name)
        except (ValueError, ImportError):
            continue
    return None


class App(Gtk.Application):
    def __init__(self, test, preview, updated, preview_water=False):
        flags = Gio.ApplicationFlags.NON_UNIQUE if (test or preview) else Gio.ApplicationFlags.FLAGS_NONE
        super().__init__(application_id=APP_ID, flags=flags)
        self.test, self.preview, self.updated = test, preview, updated
        self.preview_water = preview_water
        self.water_timer = None
        self.water_at = time.time()
        self.interval = (1 if test else max(1, int(Settings.interval))) * 60
        self.started = False
        self.timer = None
        self.next_at = time.time()
        self.paused = self.locked = self.asleep = False
        self.was_active = True
        self.overlay = None
        self.new_version = None
        self.ready_update = None
        self.indicator = self.status_icon = None
        self.window = None

    @property
    def active(self):
        return not self.locked and not self.asleep

    # ---------------------------------------------------------------- start-up
    def do_activate(self):
        if self.started:   # opened again from the app menu: show the small window
            self.show_window()
            return
        self.started = True
        self.hold()
        Updater.cleanup()
        try:
            os.makedirs(os.path.dirname(ICON), exist_ok=True)
            write_icon(ICON, 128)
            write_launcher()
        except OSError:
            pass

        if 'water' not in Settings._d:
            Settings.water = Settings.compact is None
        if Settings.compact is None:
            Settings.compact = self.ask_style()
        if not Settings.setupdone and not self.test and not self.preview:
            LoginItem.set(True)
            Settings.setupdone = True
        elif LoginItem.enabled():
            LoginItem.set(True)   # refresh the path in case the app moved

        self.make_tray()
        self.watch_screen()
        self.reset()
        self.reset_water()
        if self.preview:
            if self.preview_water:
                self.show_water()
            else:
                self.show_break()
        GLib.timeout_add_seconds(30, self.refresh)
        GLib.timeout_add_seconds(120, self.update_tick)

    def ask_style(self):
        d = Gtk.MessageDialog(message_type=Gtk.MessageType.QUESTION, buttons=Gtk.ButtonsType.NONE, text='OwlBreak')
        d.format_secondary_text(L.t(S.Ask))
        set_icon(d)
        d.add_button(L.t(S.Full), 1)
        d.add_button(L.t(S.Small), 2)
        d.set_default_response(1)
        r = d.run()
        d.destroy()
        return r == 2

    # ---------------------------------------------------------------- tray
    def make_tray(self):
        ai = _indicator_module()
        if ai:
            self.indicator = ai.Indicator.new(APP_ID, ICON, ai.IndicatorCategory.APPLICATION_STATUS)
            self.indicator.set_icon_full(ICON, 'OwlBreak')
            self.indicator.set_title('OwlBreak')
            self.indicator.set_status(ai.IndicatorStatus.ACTIVE)
            self.indicator.set_menu(self.build_menu())
        else:
            try:
                self.status_icon = Gtk.StatusIcon.new_from_file(ICON)
                self.status_icon.set_tooltip_text('OwlBreak')
                self.status_icon.connect('popup-menu', self._status_popup)
                self.status_icon.connect('activate', lambda i: self._status_popup(i, 0, Gtk.get_current_event_time()))
            except Exception:
                self.status_icon = None
        GLib.timeout_add_seconds(4, self._check_tray)

    def _status_popup(self, icon, button, when):
        self.status_menu = self.build_menu()
        self.status_menu.popup(None, None, Gtk.StatusIcon.position_menu, icon, button, when)

    def _check_tray(self):
        # GNOME without the AppIndicator extension (e.g. Fedora) has no tray: show the window instead.
        visible = False
        try:
            if self.indicator is not None:
                visible = bool(self.indicator.get_property('connected'))
            elif self.status_icon is not None:
                visible = self.status_icon.is_embedded()
        except Exception:
            visible = True
        if not visible:
            self.show_window()
        return False

    def rebuild(self):
        if self.indicator is not None:
            self.indicator.set_menu(self.build_menu())
        if self.window is not None and self.window.get_visible():
            self.fill_window()

    def refresh(self):
        self.rebuild()   # keeps "Next break in N min" current
        return True

    # ---------------------------------------------------------------- menu
    def status_text(self):
        if self.paused:
            return L.t(S.Paused)
        if not self.active:
            return L.t(S.ScreenOff)
        if self.overlay is not None:
            return L.t(S.InBreak)
        return L.f(S.Next, int(math.ceil(max(0, self.next_at - time.time()) / 60)))

    def _item(self, label, cb=None, checked=None, radio=False):
        if checked is None:
            it = Gtk.MenuItem(label=label)
        else:
            it = Gtk.CheckMenuItem(label=label)
            it.set_active(checked)
            it.set_draw_as_radio(radio)
        if cb is None:
            it.set_sensitive(False)
        else:
            it.connect('activate', lambda *_: GLib.idle_add(lambda: (cb(), self.rebuild(), False)[2]))
        return it

    def _sub(self, label, items):
        parent = Gtk.MenuItem(label=label)
        m = Gtk.Menu()
        for it in items:
            m.append(it)
        parent.set_submenu(m)
        return parent

    def build_menu(self):
        m = Gtk.Menu()
        add = m.append
        add(self._item(self.status_text()))
        add(self._item(L.f(S.Count, Stats.today(), Stats.total())))
        add(self._item(L.f(S.Streak, Stats.streak())))
        add(self._item(L.f(S.Week, Stats.week())))
        if Settings.water:
            add(self._item(L.f(S.WaterToday, WaterStats.today(), Settings.watergoal)))
        add(Gtk.SeparatorMenuItem())
        if self.new_version and not self.ready_update:
            add(self._item(L.f(S.Update, self.new_version), self.open_page))
        add(self._item(L.t(S.BreakNow), self.show_break))
        add(self._item(L.t(S.Resume if self.paused else S.Pause), self.toggle_pause))
        add(self._sub(L.t(S.Style), [
            self._item(L.t(S.Full), lambda: setattr(Settings, 'compact', False), not Settings.compact, True),
            self._item(L.t(S.Small), lambda: setattr(Settings, 'compact', True), bool(Settings.compact), True),
        ]))
        lang = L.t(S.Language) + ('' if L.code() == 'en' else ' (Language)')
        add(self._sub(lang, [self._item(n, (lambda c=c: setattr(Settings, 'lang', c)), c == L.code(), True)
                             for c, n in zip(CODES, NAMES)]))
        add(self.settings_menu())
        add(Gtk.SeparatorMenuItem())
        add(self._item(L.t(S.Exit), self.quit_app))
        m.show_all()
        return m

    def settings_menu(self):
        def set_every(mins):
            Settings.interval = mins
            if not self.test:
                self.interval = mins * 60
                if self.overlay is None:
                    self.reset()

        def toggle_calls():
            Settings.calls = not Settings.calls

        def toggle_hours():
            Settings.workhours = not Settings.workhours
            if self.overlay is None:
                self.reset()

        def toggle_water():
            Settings.water = not Settings.water
            if Settings.water:
                self.reset_water()
            else:
                self.cancel_water()

        def set_water_every(m):
            Settings.waterevery = m
            self.reset_water()

        def toggle_sound():
            Settings.sound = not Settings.sound
            if Settings.sound:
                hoot()

        every = self._sub(L.t(S.Every), [self._item(L.f(S.Min, m), (lambda m=m: set_every(m)),
                                                    m == Settings.interval, True) for m in INTERVALS])
        hours = self._item(L.f(S.Hours, hour_label(Settings.workstart), hour_label(Settings.workend)),
                           toggle_hours, bool(Settings.workhours))
        return self._sub(L.t(S.Settings), [
            every, Gtk.SeparatorMenuItem(),
            self._item(L.t(S.Calls), toggle_calls, bool(Settings.calls)), Gtk.SeparatorMenuItem(),
            hours, self.hour_menu(True), self.hour_menu(False), Gtk.SeparatorMenuItem(),
            self._item(L.t(S.Sound), toggle_sound, bool(Settings.sound)),
            self._item(L.t(S.Startup), lambda: LoginItem.set(not LoginItem.enabled()), LoginItem.enabled()),
            Gtk.SeparatorMenuItem(),
            self._item(L.t(S.Water), toggle_water, bool(Settings.water)),
            self._sub(L.t(S.WaterEvery), [self._item(L.f(S.Min, m), (lambda m=m: set_water_every(m)), m == Settings.waterevery, True)
                                          for m in WATER_INTERVALS]),
            self._sub(L.t(S.Goal), [self._item(L.f(S.GoalN, g), (lambda g=g: setattr(Settings, 'watergoal', g)), g == Settings.watergoal, True)
                                    for g in GOALS]),
            Gtk.SeparatorMenuItem(),
            self._item(L.t(S.AutoUpdate), lambda: setattr(Settings, 'autoupdate', not Settings.autoupdate),
                       bool(Settings.autoupdate)),
            self._item('OwlBreak v' + VERSION),
        ])

    def hour_menu(self, start):
        cur = Settings.workstart if start else Settings.workend

        def pick(h):
            setattr(Settings, 'workstart' if start else 'workend', h)
            if self.overlay is None:
                self.reset()   # re-check the schedule against the new hours
        title = L.t(S.StartAt if start else S.EndAt) + ': ' + hour_label(cur)
        return self._sub(title, [self._item(hour_label(h), (lambda h=h: pick(h)), h == cur, True) for h in range(24)])

    # ---------------------------------------------------------------- small window (no tray / opened again)
    def show_window(self):
        if self.window is None:
            w = Gtk.ApplicationWindow(application=self, title='OwlBreak')
            set_icon(w)
            w.set_resizable(False)
            w.set_border_width(14)
            w.connect('delete-event', lambda *a: (w.hide(), True)[1])
            self.window = w
        self.fill_window()
        self.window.present()

    def fill_window(self):
        w = self.window
        for c in w.get_children():
            w.remove(c)
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=8)
        lines = [self.status_text(), L.f(S.Count, Stats.today(), Stats.total()),
                 L.f(S.Streak, Stats.streak()), L.f(S.Week, Stats.week())]
        if Settings.water:
            lines.append(L.f(S.WaterToday, WaterStats.today(), Settings.watergoal))
        lab = Gtk.Label(label='\n'.join(lines))
        lab.set_xalign(0)
        box.pack_start(lab, False, False, 0)
        row = Gtk.Box(spacing=6)
        b1 = Gtk.Button(label=L.t(S.BreakNow))
        b1.connect('clicked', lambda *_: self.show_break())
        b2 = Gtk.Button(label=L.t(S.Resume if self.paused else S.Pause))
        b2.connect('clicked', lambda *_: (self.toggle_pause(), self.rebuild()))
        mb = Gtk.MenuButton(label=L.t(S.Settings) + ' ▾')
        mb.set_popup(self.build_menu())
        for b in (b1, b2, mb):
            row.pack_start(b, False, False, 0)
        box.pack_start(row, False, False, 0)
        w.add(box)
        w.show_all()

    # ---------------------------------------------------------------- screen lock and sleep
    # Either pauses the count; coming back starts fresh.
    def watch_screen(self):
        def lock(conn, sender, path, iface, signal, params):
            if iface and iface.endswith('ScreenSaver'):
                self.locked = bool(params.unpack()[0])
                self.active_changed()

        def sleep(conn, sender, path, iface, signal, params):
            self.asleep = bool(params.unpack()[0])
            self.active_changed()
        try:
            Gio.bus_get_sync(Gio.BusType.SESSION, None).signal_subscribe(
                None, None, 'ActiveChanged', None, None, Gio.DBusSignalFlags.NONE, lock)
        except GLib.Error:
            pass
        try:
            Gio.bus_get_sync(Gio.BusType.SYSTEM, None).signal_subscribe(
                'org.freedesktop.login1', 'org.freedesktop.login1.Manager', 'PrepareForSleep',
                '/org/freedesktop/login1', None, Gio.DBusSignalFlags.NONE, sleep)
        except GLib.Error:
            pass

    def active_changed(self):
        now = self.active
        if now == self.was_active:
            return
        self.was_active = now
        if not now:
            self.cancel_timer()
            self.cancel_water()
            if self.overlay:
                self.overlay.abort()
        else:
            self.reset()   # screen came back: eyes have rested, start fresh
            self.reset_water()
        self.rebuild()

    # ---------------------------------------------------------------- scheduling
    def cancel_timer(self):
        if self.timer:
            GLib.source_remove(self.timer)
            self.timer = None

    def reset(self):
        self.next_at = time.time() + self.interval
        self.arm()

    def arm(self):
        self.cancel_timer()
        if self.paused or not self.active or self.overlay is not None:
            return
        self.timer = GLib.timeout_add_seconds(max(1, int(self.next_at - time.time())), self.tick)

    def tick(self):
        self.timer = None
        if self.paused or not self.active or self.overlay is not None:
            return False
        now = time.time()
        if now < self.next_at - 2:
            self.arm()
        elif now - self.next_at > 180:
            self.reset()   # missed while asleep
        elif Settings.workhours and not Settings.in_work_hours(datetime.datetime.now()):
            start = Settings.next_work_start(datetime.datetime.now())
            self.next_at = start.timestamp() + self.interval
            self.arm()
        elif Settings.calls and in_call():   # in a call: ask again in 5 minutes
            self.next_at = now + 5 * 60
            self.arm()
        else:
            self.show_break()
        return False

    def show_break(self):
        if self.overlay is not None:
            return
        self.cancel_timer()
        self.overlay = Overlay(bool(Settings.compact), self.interval // 60, self.break_finished)
        if Settings.sound:
            hoot()
        self.overlay.play()
        self.rebuild()

    def break_finished(self, result):
        self.overlay = None
        if result == DONE:
            Stats.add()
        if self.ready_update:
            self.apply_update()   # a downloaded update waits for the break to end
        if result == SNOOZED:
            self.next_at = time.time() + 5 * 60
            self.arm()
        else:
            self.reset()   # next break a full interval after this one ends
        if self.water_at - time.time() < self.water_gap():
            self.water_at = time.time() + self.water_gap()   # not straight after
        self.arm_water()
        self.rebuild()

    # ---------------------------------------------------------------- water break
    def water_interval(self):
        return 120 if self.test else max(1, int(Settings.waterevery)) * 60

    def water_gap(self):   # keep the two owls apart
        return 15 if self.test else 180

    def cancel_water(self):
        if self.water_timer:
            GLib.source_remove(self.water_timer)
            self.water_timer = None

    def reset_water(self):
        self.water_at = time.time() + self.water_interval()
        self.arm_water()

    def arm_water(self):
        self.cancel_water()
        if not Settings.water or self.paused or not self.active or self.overlay is not None:
            return
        self.water_timer = GLib.timeout_add_seconds(max(1, int(self.water_at - time.time())), self.water_tick)

    def water_tick(self):
        self.water_timer = None
        if not Settings.water or self.paused or not self.active or self.overlay is not None:
            return False   # a finishing break re-arms it
        now = time.time()
        if now < self.water_at - 2:
            self.arm_water()
        elif now - self.water_at > 180:
            self.reset_water()   # missed while asleep
        elif Settings.workhours and not Settings.in_work_hours(datetime.datetime.now()):
            start = Settings.next_work_start(datetime.datetime.now())
            self.water_at = start.timestamp() + self.water_interval()
            self.arm_water()
        elif self.next_at - now < self.water_gap():   # the eye break is about to come: have the water after it
            self.water_at = self.next_at + 2 * self.water_gap()
            self.arm_water()
        elif Settings.calls and in_call():
            self.water_at = now + 5 * 60
            self.arm_water()
        else:
            self.show_water()
        return False

    def show_water(self):
        if self.overlay is not None:
            return
        self.cancel_timer()
        self.cancel_water()
        glasses, goal = WaterStats.today(), int(Settings.watergoal)
        self.overlay = Overlay(bool(Settings.compact), self.interval // 60, self.water_finished,
                               lambda area, small: WaterScene(area, small, glasses, goal))
        if Settings.sound:
            hoot()
        self.overlay.play()
        self.rebuild()

    def water_finished(self, result):
        self.overlay = None
        if result == DONE:
            WaterStats.add()
        if self.ready_update:
            self.apply_update()
        self.water_at = time.time() + (600 if result == SNOOZED else self.water_interval())
        self.arm_water()
        self.arm()   # the eye-break count carries on
        self.rebuild()

    def toggle_pause(self):
        self.paused = not self.paused
        if self.paused:
            self.cancel_timer()
            self.cancel_water()
        else:
            self.reset()
            self.reset_water()

    def open_page(self):
        try:
            subprocess.Popen(['xdg-open', Updater.PAGE], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        except OSError:
            pass

    def quit_app(self):
        self.cancel_water()
        if self.overlay:
            self.overlay.abort()
        self.release()
        self.quit()

    # ---------------------------------------------------------------- updates
    def update_tick(self):
        GLib.timeout_add_seconds(3600, self.update_tick)
        if self.ready_update:
            return False
        if not self.test and time.time() - float(Settings.updatecheck or 0) < 24 * 3600:
            return False
        Settings.updatecheck = time.time()

        def got(version, ready):
            self.new_version = version
            if ready:
                self.ready_update = ready
                if self.overlay is None:
                    self.apply_update()
            self.rebuild()
        Updater.check(bool(Settings.autoupdate) and not self.test, got)
        return False

    def apply_update(self):
        new, self.ready_update = self.ready_update, None
        Updater.apply_and_restart(new)   # only returns if it could not swap; the menu then offers the page
