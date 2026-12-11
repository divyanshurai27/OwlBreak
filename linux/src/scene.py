# The break animation: owl path, blinking, text, progress bar and buttons.
# A straight port of Scene/Art in the Windows and Mac apps. Top-left origin, like GDI.
import math
import cairo
import gi
gi.require_version('Pango', '1.0')
gi.require_version('PangoCairo', '1.0')
from gi.repository import Pango, PangoCairo

from support import L
from strings import S

LENGTH = 20.0
ACCENT = (94, 200, 168)


def clamp01(v):
    return 0.0 if v < 0 else 1.0 if v > 1 else v


def ease(p):
    p = clamp01(p)
    return p * p * (3 - 2 * p)


def ease_out_back(p):
    c1 = 1.70158
    c3 = c1 + 1
    q = p - 1
    return 1 + c3 * q * q * q + c1 * q * q


def ease_in_back(p):
    c1 = 1.70158
    return (c1 + 1) * p * p * p - c1 * p * p


def color(cr, rgb, a=1.0):
    cr.set_source_rgba(rgb[0] / 255, rgb[1] / 255, rgb[2] / 255, a)


def ellipse_path(cr, x, y, w, h):
    cr.save()
    cr.translate(x + w / 2, y + h / 2)
    cr.scale(w / 2, h / 2)
    cr.new_sub_path()
    cr.arc(0, 0, 1, 0, 2 * math.pi)
    cr.restore()


def font(px, bold=False):
    fd = Pango.FontDescription()
    fd.set_family('Sans')
    fd.set_absolute_size(max(1, px) * Pango.SCALE)
    if bold:
        fd.set_weight(Pango.Weight.SEMIBOLD)
    return fd


_measure = cairo.Context(cairo.ImageSurface(cairo.FORMAT_ARGB32, 1, 1))


def text_size(cr, s, fd):
    lay = PangoCairo.create_layout(cr or _measure)
    lay.set_font_description(fd)
    lay.set_text(s, -1)
    return lay.get_pixel_size()


class Rect:
    def __init__(self, x, y, w, h):
        self.x, self.y, self.w, self.h = x, y, w, h

    def contains(self, px, py):
        return self.x <= px <= self.x + self.w and self.y <= py <= self.y + self.h

    @property
    def cx(self):
        return self.x + self.w / 2

    @property
    def cy(self):
        return self.y + self.h / 2


class Scene:
    def __init__(self, area, compact, minutes):
        # area: (x, y, w, h) of the part of the window to lay out in
        ax0, ay0, aw, ah = area
        self.area = Rect(ax0, ay0, aw, ah)
        self.compact = compact
        self.done_text = L.t(S.Done).replace('20', str(minutes))
        self.cx = ax0 + aw / 2
        self.cy = ay0 + ah * 0.5
        if compact:
            self.owl_h = ah * 0.40
            self.ax = aw * 0.26
            self.ay = ah * 0.07
            self.big_px = ah * 0.072
            self.small_px = ah * 0.052
            s = self.small_px * 1.8
            self.skip = Rect(ax0 + aw - s - self.small_px * 0.4, ay0 + self.small_px * 0.4, s, s)   # "×"
            self.snooze = Rect(ax0 + self.small_px * 0.4, ay0 + self.small_px * 0.4, s * 1.5, s)    # "+5"
        else:
            self.owl_h = ah * 0.30
            self.ax = aw * 0.22
            self.ay = ah * 0.14
            self.big_px = max(18, ah * 0.036)
            self.small_px = max(12, ah * 0.021)
            f = font(self.small_px)
            sw = max(text_size(None, L.t(S.Skip), f)[0], text_size(None, L.t(S.Snooze), f)[0]) + self.small_px * 2
            sh = self.small_px * 2.1
            y0 = ay0 + ah - ah * 0.10
            gap = self.small_px
            self.skip = Rect(self.cx - gap / 2 - sw, y0, sw, sh)
            self.snooze = Rect(self.cx + gap / 2, y0, sw, sh)
        self.owl_w = self.owl_h

    def duration(self):
        return LENGTH

    def end_result(self):
        return 'done'

    def hit(self, x, y, t):
        if self.skip.contains(x, y):
            return 'skipped'
        if self.snooze.contains(x, y):
            return 'snoozed'
        return None

    def draw(self, cr, t):
        left = max(0.0, LENGTH - t)
        a = self.area

        enter = 1 - ease_out_back(t / 1.1) if t < 1.1 else 0
        exit_ = ease_in_back(clamp01((t - 19) / 0.9)) if t > 19 else 0
        px, py = owl_path(t)
        x = self.cx + px * self.ax
        y = self.cy + py * self.ay + (enter * 0.65 + exit_ * 0.75) * a.h + math.sin(t * 2.6) * self.owl_h * 0.015

        squash = 1.0
        if 15.6 <= t < 18:
            u = (t - 15.6) % 0.8
            squash = 1 - 0.08 * (math.sin(u / 0.4 * math.pi) if u < 0.4 else 0)
        w = self.owl_w * (2 - squash)
        h = self.owl_h * squash

        if 2.5 <= t < 9.6:
            lx, ly = px, py
        elif 9.6 <= t < 15.6:
            lx, ly = 0.8, -0.6
        else:
            lx, ly = math.sin(t * 1.3) * 0.2, 0.1
        lid = 0.0
        for b in (1.6, 6.2, 11.5, 13.8):
            if b <= t < b + 0.24:
                lid = math.sin((t - b) / 0.24 * math.pi)
        if 15.6 <= t < 18:
            u = (t - 15.6) % 0.8
            lid = math.sin(u / 0.5 * math.pi) if u < 0.5 else 0
        wave = max(clamp01((t - 0.4) / 0.3) * clamp01((2.6 - t) / 0.3),
                   clamp01((t - 18.2) / 0.3) * clamp01((19.4 - t) / 0.3))
        wing_r = -12 + wave * (-128 + math.sin(t * 13) * 22)
        tilt = px * 8 if 2.5 <= t < 9 else math.sin(t * 1.7) * 2

        cr.save()
        cr.translate(x, y + h / 2)   # tilt around the feet
        cr.rotate(tilt * math.pi / 180)
        cr.translate(-w / 2, -h)
        cr.scale(w / 100, h / 100)
        draw_owl(cr, lx, ly, lid, t >= 18, 12, wing_r)
        cr.restore()

        if t > 18:
            draw_heart(cr, x + self.owl_w * 0.42, y - self.owl_h * 0.45 - (t - 18) * self.owl_h * 0.06,
                       self.owl_h * 0.16 * ease_out_back(clamp01((t - 18) / 0.45)))

        # text
        alpha = clamp01(t / 0.5) * clamp01(left / 0.5)
        if t >= 18:
            title = self.done_text
        elif t < 2.6:
            title = L.t(S.Hoo)
        elif t < 9:
            title = L.t(S.Follow)
        elif t < 15.6:
            title = L.t(S.Far)
        else:
            title = L.t(S.Blink)
        max_w = a.w - 2 * (self.snooze.w + self.small_px * 0.8) if self.compact else a.w * 0.92
        tw = text_size(cr, title, font(self.big_px, True))[0]
        fit = min(1.0, max_w / tw) if tw > 0 else 1.0
        shadowed(cr, title, font(self.big_px * fit, True), alpha,
                 Rect(a.x, a.y + a.h * (0.05 if self.compact else 0.08), a.w, self.big_px * 1.8))

        # progress bar + seconds (dark track so it shows on light backgrounds too)
        small = font(self.small_px)
        bar_w = a.w * (0.6 if self.compact else 0.24)
        thick = self.small_px * 0.3
        bar_y = a.y + a.h - self.small_px * 1.3 if self.compact else self.skip.y - self.small_px * 2.4
        cr.set_line_cap(cairo.LINE_CAP_ROUND)
        cr.set_source_rgba(0, 0, 0, 130 / 255 * alpha)
        cr.set_line_width(thick + 3)
        cr.move_to(self.cx - bar_w / 2, bar_y)
        cr.line_to(self.cx + bar_w / 2, bar_y)
        cr.stroke()
        done = bar_w * left / LENGTH
        if done > 1:
            color(cr, ACCENT, alpha)
            cr.set_line_width(thick)
            cr.move_to(self.cx - bar_w / 2, bar_y)
            cr.line_to(self.cx - bar_w / 2 + done, bar_y)
            cr.stroke()
        shadowed(cr, '%d %s' % (math.ceil(left), L.t(S.Sec)), small, alpha,
                 Rect(a.x, bar_y - self.small_px * 2, a.w, self.small_px * 1.6))

        plate = 150 / 255 * alpha
        if self.compact:
            r = self.snooze.h / 2
            s = self.snooze
            cr.set_source_rgba(0, 0, 0, plate)
            cr.new_sub_path()
            cr.arc(s.x + r, s.y + r, r, math.pi / 2, 3 * math.pi / 2)
            cr.arc(s.x + s.w - r, s.y + r, r, -math.pi / 2, math.pi / 2)
            cr.close_path()
            cr.fill()
            plain(cr, '+5', small, alpha, s)
            k = self.skip
            cr.set_source_rgba(0, 0, 0, plate)
            ellipse_path(cr, k.x, k.y, k.w, k.h)
            cr.fill()
            ix, iy = k.w * 0.32, k.h * 0.32
            cr.set_source_rgba(1, 1, 1, 230 / 255 * alpha)
            cr.set_line_width(self.small_px * 0.12)
            cr.move_to(k.x + ix, k.y + iy)
            cr.line_to(k.x + k.w - ix, k.y + k.h - iy)
            cr.move_to(k.x + k.w - ix, k.y + iy)
            cr.line_to(k.x + ix, k.y + k.h - iy)
            cr.stroke()
        else:
            cr.set_source_rgba(0, 0, 0, plate)
            for r in (self.skip, self.snooze):
                cr.rectangle(r.x, r.y, r.w, r.h)
            cr.fill()
            plain(cr, L.t(S.Skip), small, alpha, self.skip)
            plain(cr, L.t(S.Snooze), small, alpha, self.snooze)


def plain(cr, s, fd, alpha, r, rgba=(1, 1, 1, 1)):
    """Centred text in a rectangle."""
    lay = PangoCairo.create_layout(cr)
    lay.set_font_description(fd)
    lay.set_text(s, -1)
    w, h = lay.get_pixel_size()
    cr.set_source_rgba(rgba[0], rgba[1], rgba[2], rgba[3] * alpha)
    cr.move_to(r.cx - w / 2, r.cy - h / 2)
    PangoCairo.show_layout(cr, lay)
    cr.new_path()


def shadowed(cr, s, fd, alpha, r):
    """Text with a soft dark outline so it reads on any wallpaper or window."""
    d = max(1.5, fd.get_size() / Pango.SCALE * 0.06)
    for ox, oy in ((-d, 0), (d, 0), (0, -d), (0, d), (d, d)):
        plain(cr, s, fd, alpha, Rect(r.x + ox, r.y + oy, r.w, r.h), (0, 0, 0, 150 / 255))
    plain(cr, s, fd, alpha, r)


def owl_path(t):
    """Owl offset in -1..1. 2.5-9 s: left, right, up, down, then 1.5 circles. Otherwise centred."""
    def lerp(x0, y0, x1, y1, k):
        return x0 + (x1 - x0) * k, y0 + (y1 - y0) * k
    if 2.5 <= t < 9:
        u = t - 2.5
        if u < 0.8:
            return lerp(0, 0, -1, 0, ease(u / 0.8))
        if u < 1.8:
            return lerp(-1, 0, 1, 0, ease(u - 0.8))
        if u < 2.6:
            return lerp(1, 0, 0, -1, ease((u - 1.8) / 0.8))
        if u < 3.6:
            return lerp(0, -1, 0, 1, ease(u - 2.6))
        ang = math.pi / 2 + (u - 3.6) / 2.9 * math.pi * 3
        return math.cos(ang), math.sin(ang)
    if 9 <= t < 9.6:
        return lerp(0, -1, 0, 0, ease((t - 9) / 0.6))
    return 0.0, 0.0


def draw_heart(cr, cx, cy, size):
    if size < 1:
        return
    r = size / 4
    color(cr, (255, 96, 124))
    ellipse_path(cr, cx - 2 * r, cy - r, 2 * r, 2 * r)
    ellipse_path(cr, cx, cy - r, 2 * r, 2 * r)
    cr.fill()
    cr.move_to(cx - 1.93 * r, cy + 0.45 * r)
    cr.line_to(cx + 1.93 * r, cy + 0.45 * r)
    cr.line_to(cx, cy + 2.5 * r)
    cr.close_path()
    cr.fill()


# ------------------------------------------------------------------ the owl itself
BODY, FACE, PUPIL = (122, 82, 52), (240, 218, 186), (34, 26, 22)
BEAK, WING, WHITE = (246, 168, 40), (92, 60, 36), (255, 255, 255)


def _ellipse(cr, rgb, x, y, w, h, a=1.0):
    color(cr, rgb, a)
    ellipse_path(cr, x, y, w, h)
    cr.fill()


def _poly(cr, rgb, pts):
    color(cr, rgb)
    cr.move_to(*pts[0])
    for p in pts[1:]:
        cr.line_to(*p)
    cr.close_path()
    cr.fill()


def _ears(cr):
    _poly(cr, BODY, [(14, 34), (6, 2), (40, 22)])
    _poly(cr, BODY, [(86, 34), (94, 2), (60, 22)])
    _ellipse(cr, BODY, 4, 12, 92, 86)


def _beak(cr):
    _poly(cr, BEAK, [(43, 64), (57, 64), (50, 78)])


def draw_owl(cr, look_x, look_y, lid, happy, wing_l, wing_r):
    """Built-in owl in a 100x100 box. look: -1..1, lid: 0 open..1 shut, wing angles in degrees."""
    for wx, angle in ((12, wing_l), (88, wing_r)):
        cr.save()
        cr.translate(wx, 62)
        cr.rotate(angle * math.pi / 180)
        _ellipse(cr, WING, -9, -4, 18, 34)
        cr.restore()
    _ears(cr)
    _ellipse(cr, FACE, 10, 28, 40, 40)
    _ellipse(cr, FACE, 50, 28, 40, 40)
    _ellipse(cr, (255, 120, 140), 8, 66, 14, 7, 90 / 255)
    _ellipse(cr, (255, 120, 140), 78, 66, 14, 7, 90 / 255)

    for ex in (30, 70):
        ey = 48
        if happy:   # ^ ^
            color(cr, PUPIL)
            cr.set_line_width(3.5)
            cr.set_line_cap(cairo.LINE_CAP_ROUND)
            for i in range(21):
                ang = (200 + 140 * i / 20) * math.pi / 180
                p = (ex + 9 * math.cos(ang), ey + 2 + 7 * math.sin(ang))
                if i == 0:
                    cr.move_to(*p)
                else:
                    cr.line_to(*p)
            cr.stroke()
            continue
        _ellipse(cr, WHITE, ex - 14, ey - 14, 28, 28)
        qx, qy = ex + look_x * 6, ey + look_y * 6
        _ellipse(cr, PUPIL, qx - 7, qy - 7, 14, 14)
        _ellipse(cr, WHITE, qx - 4, qy - 5, 4, 4)
        if lid > 0.01:
            cr.save()
            ellipse_path(cr, ex - 14.5, ey - 14.5, 29, 29)
            cr.clip()
            color(cr, BODY)
            cr.rectangle(ex - 15, ey - 15, 30, 30 * lid)
            cr.fill()
            cr.restore()
    _beak(cr)


def draw_face(cr, size):
    """Simple face for the tray icon."""
    cr.save()
    cr.scale(size / 100, size / 100)
    _ears(cr)
    _ellipse(cr, FACE, 10, 28, 40, 40)
    _ellipse(cr, FACE, 50, 28, 40, 40)
    _ellipse(cr, WHITE, 16, 34, 28, 28)
    _ellipse(cr, WHITE, 56, 34, 28, 28)
    _ellipse(cr, PUPIL, 23, 41, 14, 14)
    _ellipse(cr, PUPIL, 63, 41, 14, 14)
    _beak(cr)
    cr.restore()


def write_icon(path, size):
    surf = cairo.ImageSurface(cairo.FORMAT_ARGB32, size, size)
    draw_face(cairo.Context(surf), size)
    surf.write_to_png(path)


def render_frames(out_dir, lang=None):
    """Developer check: draw sample frames to PNG files without showing anything on screen."""
    import os
    if lang:
        L.use(lang)
    os.makedirs(out_dir, exist_ok=True)
    for small in (False, True):
        w, h = (340, 250) if small else (1280, 720)
        scene = Scene((0, 0, w, h), small, 20)
        for t in (0.6, 4.0, 6.0, 8.0, 12.0, 16.0, 18.6):
            surf = cairo.ImageSurface(cairo.FORMAT_ARGB32, w, h)
            cr = cairo.Context(surf)
            grad = cairo.LinearGradient(0, 0, w, h)   # stand-in for whatever is on screen behind the owl
            grad.add_color_stop_rgb(0, 235 / 255, 240 / 255, 245 / 255)
            grad.add_color_stop_rgb(1, 60 / 255, 110 / 255, 170 / 255)
            cr.set_source(grad)
            cr.paint()
            scene.draw(cr, t)
            surf.write_to_png(os.path.join(out_dir, '%s_%04.1f.png' % ('small' if small else 'full', t)))
