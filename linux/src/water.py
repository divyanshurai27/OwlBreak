# The water break: the owl holds a glass and sips through a straw. A port of Water.cs (Windows).
import datetime
import math
import cairo

from scene import (Rect, clamp01, ease, ease_out_back, ease_in_back, color, ellipse_path, font, text_size,
                   plain, shadowed, BODY, FACE, PUPIL, BEAK, WING)
from support import L, _load, _save
from strings import S

LENGTH = 9.0
WATER, WATER_DEEP = (90, 180, 230), (52, 140, 205)
DONE, SKIPPED, SNOOZED = 'done', 'skipped', 'snoozed'


# ------------------------------------------------------------------ glasses of water today
class WaterStats:
    @staticmethod
    def today():
        d = _load('water.json')
        return d.get('count', 0) if d.get('day') == datetime.date.today().isoformat() else 0

    @staticmethod
    def add():
        _save('water.json', {'day': datetime.date.today().isoformat(), 'count': WaterStats.today() + 1})


def _level(t):
    return 0.9 - 0.82 * ease((t - 1.6) / 5.0)   # water left in the glass


def _pill(cr, r):
    rad = r.h / 2
    cr.new_sub_path()
    cr.arc(r.x + rad, r.y + rad, rad, math.pi / 2, 3 * math.pi / 2)
    cr.arc(r.x + r.w - rad, r.y + rad, rad, -math.pi / 2, math.pi / 2)
    cr.close_path()


class WaterScene:
    def __init__(self, area, compact, glasses, goal):
        ax0, ay0, aw, ah = area
        self.area = Rect(ax0, ay0, aw, ah)
        self.compact = compact
        self.glasses = glasses
        self.goal = max(1, goal)
        self.drank_at = None
        self.owl_h = ah * (0.46 if compact else 0.36)
        self.big_px = ah * 0.072 if compact else max(18, ah * 0.036)
        self.small_px = ah * 0.052 if compact else max(12, ah * 0.021)
        self.cx = ax0 + aw / 2
        self.cy = ay0 + ah * (0.47 if compact else 0.5)
        sp = self.small_px
        f = font(sp)
        drank_w = text_size(None, L.t(S.Drank), f)[0]
        if compact:
            s = sp * 1.8
            self.later = Rect(ax0 + sp * 0.4, ay0 + sp * 0.4, s * 1.6, s)    # "+10"
            self.close = Rect(ax0 + aw - s - sp * 0.4, ay0 + sp * 0.4, s, s)  # "×"
            pw = drank_w + sp * 1.8
            self.drank = Rect(ax0 + aw - pw - sp * 0.5, ay0 + ah - sp * 0.6 - s, pw, s)
        else:
            bw = max(drank_w, text_size(None, L.t(S.WaterLater), f)[0]) + sp * 2
            bh = sp * 2.1
            by = ay0 + ah - ah * 0.10
            self.drank = Rect(self.cx - sp / 2 - bw, by, bw, bh)
            self.later = Rect(self.cx + sp / 2, by, bw, bh)
            self.close = None   # Esc skips

    @property
    def is_drank(self):
        return self.drank_at is not None

    def duration(self):
        return self.drank_at + 2.0 if self.is_drank else LENGTH

    def end_result(self):
        return DONE if self.is_drank else SKIPPED   # only "Drank it" counts a glass

    def drink(self, t):
        if not self.is_drank:
            self.drank_at = t

    def hit(self, x, y, t):
        if not self.is_drank and self.drank.contains(x, y):
            self.drink(t)
            return None
        if self.close is not None and self.close.contains(x, y):
            return SKIPPED
        if not self.is_drank and self.later.contains(x, y):
            return SNOOZED
        return None

    def draw(self, cr, t):
        a = self.area
        H, W, end = a.h, a.w, self.duration()
        sp = self.small_px
        enter = 1 - ease_out_back(t / 1.1) if t < 1.1 else 0
        exit_ = ease_in_back(clamp01((t - (end - 0.9)) / 0.9)) if t > end - 0.9 else 0
        sipping = not self.is_drank and 1.6 <= t < 6.6
        level = _level(t)
        if self.is_drank:
            l0 = _level(self.drank_at)
            level = l0 - (l0 - 0.08) * ease((t - self.drank_at) / 0.5)   # quick last sip
        happy = self.is_drank or t >= 6.6
        joy = t - self.drank_at if self.is_drank else t - 6.6
        sip = 0.5 + 0.5 * math.sin(t * 6) if sipping else 0
        lid = 0
        for bt in (1.2, 7.2):
            if not happy and bt <= t < bt + 0.24:
                lid = math.sin((t - bt) / 0.24 * math.pi)

        w, h = self.owl_h * 100 / 125, self.owl_h
        x = self.cx
        y = self.cy + (enter * 0.65 + exit_ * 0.75) * H + math.sin(t * 2.6) * self.owl_h * 0.012
        tilt = math.sin(t * 1.5) * 3 if sipping else math.sin(t * 1.7) * 2
        cr.save()
        cr.translate(x, y + h / 2)
        cr.rotate(tilt * math.pi / 180)
        cr.translate(-w / 2, -h)
        cr.scale(w / 100, h / 125)
        draw_water_owl(cr, t, level, lid, happy, sip, sipping)
        cr.restore()

        if happy:   # a drop floats up when the glass is done
            draw_drop(cr, x + self.owl_h * 0.5, y - self.owl_h * 0.5 - joy * self.owl_h * 0.08,
                      self.owl_h * 0.16 * ease_out_back(clamp01(joy / 0.45)), clamp01((2.2 - joy) / 0.6))

        alpha = clamp01(t / 0.5) * clamp01((end - t) / 0.5)
        title = L.t(S.WaterDone if happy else S.WaterHoo if t < 1.6 else S.WaterSip)
        max_w = W - 2 * (self.later.w + sp * 0.8) if self.compact else W * 0.92
        tw = text_size(cr, title, font(self.big_px, True))[0]
        fit = min(1.0, max_w / tw) if tw > 0 else 1.0
        shadowed(cr, title, font(self.big_px * fit, True), alpha,
                 Rect(a.x, a.y + H * (0.05 if self.compact else 0.08), W, self.big_px * 1.8))

        # glasses today: filled drops are done
        shown = min(self.goal, self.glasses + (1 if self.is_drank else 0))
        d = sp * (0.85 if self.compact else 1.15)
        gap = d * 0.55
        row_w = self.goal * d + (self.goal - 1) * gap
        if self.compact:
            room = self.drank.x - a.x - sp * 3.8
            if row_w > room:
                k = room / row_w
                d, gap, row_w = d * k, gap * k, room
        rx = a.x + sp * 0.9 if self.compact else self.cx - row_w / 2
        ry = self.drank.cy if self.compact else a.y + H * 0.80
        for i in range(self.goal):
            dx = rx + i * (d + gap) + d / 2
            if i < shown:
                pop = self.is_drank and i == shown - 1
                s = d * (ease_out_back(clamp01(joy / 0.5)) if pop else 1)
                draw_drop(cr, dx, ry, s * 0.82, alpha)
            else:
                r = d * 0.41
                cr.set_source_rgba(1, 1, 1, 170 / 255 * alpha)
                cr.set_line_width(max(1.2, d * 0.08))
                ellipse_path(cr, dx - r * 0.85, ry - r * 0.75, r * 1.7, r * 1.7)
                cr.stroke()
        small = font(sp)
        if self.compact:
            shadowed(cr, '%d/%d' % (shown, self.goal), small, alpha,
                     Rect(rx + row_w + sp * 0.2, ry - sp * 0.85, sp * 2.8, sp * 1.7))
        else:
            shadowed(cr, L.f(S.Glasses, shown, self.goal), small, alpha, Rect(a.x, ry + d * 0.45, W, sp * 1.7))

        # buttons
        plate = 150 / 255 * alpha
        if self.compact:
            if not self.is_drank:
                cr.set_source_rgba(0, 0, 0, plate)
                _pill(cr, self.later)
                cr.fill()
                plain(cr, '+10', small, alpha, self.later)
                color(cr, WATER_DEEP, 235 / 255 * alpha)
                _pill(cr, self.drank)
                cr.fill()
                plain(cr, L.t(S.Drank), small, alpha, self.drank)
            k = self.close
            cr.set_source_rgba(0, 0, 0, plate)
            ellipse_path(cr, k.x, k.y, k.w, k.h)
            cr.fill()
            ix, iy = k.w * 0.32, k.h * 0.32
            cr.set_source_rgba(1, 1, 1, 230 / 255 * alpha)
            cr.set_line_width(sp * 0.12)
            cr.set_line_cap(cairo.LINE_CAP_ROUND)
            cr.move_to(k.x + ix, k.y + iy)
            cr.line_to(k.x + k.w - ix, k.y + k.h - iy)
            cr.move_to(k.x + k.w - ix, k.y + iy)
            cr.line_to(k.x + ix, k.y + k.h - iy)
            cr.stroke()
        elif not self.is_drank:
            color(cr, WATER_DEEP, 235 / 255 * alpha)
            cr.rectangle(self.drank.x, self.drank.y, self.drank.w, self.drank.h)
            cr.fill()
            plain(cr, L.t(S.Drank), small, alpha, self.drank)
            cr.set_source_rgba(0, 0, 0, plate)
            cr.rectangle(self.later.x, self.later.y, self.later.w, self.later.h)
            cr.fill()
            plain(cr, L.t(S.WaterLater), small, alpha, self.later)


# ------------------------------------------------------------------ the owl with its glass (100x125 box)
def _fill_ellipse(cr, rgb, x, y, w, h, a=1.0):
    color(cr, rgb, a)
    ellipse_path(cr, x, y, w, h)
    cr.fill()


def draw_water_owl(cr, t, level, lid, happy, sip, sipping):
    color(cr, BODY)
    for pts in (((14, 34), (6, 2), (40, 22)), ((86, 34), (94, 2), (60, 22))):
        cr.move_to(*pts[0])
        cr.line_to(*pts[1])
        cr.line_to(*pts[2])
        cr.close_path()
        cr.fill()
    _fill_ellipse(cr, BODY, 4, 12, 92, 86)
    _fill_ellipse(cr, FACE, 10, 28, 40, 40)
    _fill_ellipse(cr, FACE, 50, 28, 40, 40)
    blush = (90 + 60 * sip) / 255
    _fill_ellipse(cr, (255, 120, 140), 6, 64, 16, 8, blush)
    _fill_ellipse(cr, (255, 120, 140), 78, 64, 16, 8, blush)

    for ex in (30, 70):
        ey = 48
        if happy:   # ^ ^
            color(cr, PUPIL)
            cr.set_line_width(3.5)
            cr.set_line_cap(cairo.LINE_CAP_ROUND)
            for i in range(21):
                ang = (200 + 140 * i / 20) * math.pi / 180
                p = (ex + 9 * math.cos(ang), ey + 2 + 7 * math.sin(ang))
                cr.move_to(*p) if i == 0 else cr.line_to(*p)
            cr.stroke()
            continue
        _fill_ellipse(cr, (255, 255, 255), ex - 14, ey - 14, 28, 28)
        qx = ex + ((2.5 if ex < 50 else -2.5) if sipping else 0)   # looking down at the straw
        qy = ey + (4.5 if sipping else 0)
        _fill_ellipse(cr, PUPIL, qx - 7, qy - 7, 14, 14)
        _fill_ellipse(cr, (255, 255, 255), qx - 4, qy - 5, 4, 4)
        if lid > 0.01:
            cr.save()
            ellipse_path(cr, ex - 14.5, ey - 14.5, 29, 29)
            cr.clip()
            color(cr, BODY)
            cr.rectangle(ex - 15, ey - 15, 30, 30 * lid)
            cr.fill()
            cr.restore()

    # straw, then the beak over its end so the owl "holds" it
    cr.set_line_cap(cairo.LINE_CAP_ROUND)
    cr.set_line_join(cairo.LINE_JOIN_ROUND)
    color(cr, (255, 110, 140))
    cr.set_line_width(4.2)
    cr.move_to(57, 112)
    cr.line_to(60, 79)
    cr.line_to(52, 73)
    cr.stroke()
    cr.set_source_rgba(1, 1, 1, 160 / 255)
    cr.set_line_width(1.4)
    cr.move_to(58.2, 108)
    cr.line_to(60.6, 81)
    cr.stroke()
    color(cr, BEAK)
    cr.move_to(43, 64)
    cr.line_to(57, 64)
    cr.line_to(50, 78)
    cr.close_path()
    cr.fill()

    # the glass: tapered, see-through, with gently moving water and bubbles while sipping
    def glass():
        cr.move_to(29, 80)
        cr.line_to(71, 80)
        cr.line_to(66, 119)
        cr.line_to(34, 119)
        cr.close_path()
    glass()
    cr.set_source_rgba(1, 1, 1, 70 / 255)
    cr.fill()
    if level > 0.01:
        cr.save()
        glass()
        cr.clip()
        top = 119 - 37 * level
        cr.move_to(26, top + math.sin(t * 5) * 1.1)
        for i in range(1, 21):
            cr.line_to(26 + 48 * i / 20, top + math.sin(t * 5 + i * 0.6) * 1.1)
        cr.line_to(74, 122)
        cr.line_to(26, 122)
        cr.close_path()
        grad = cairo.LinearGradient(0, top - 2, 0, 122)
        grad.add_color_stop_rgb(0, WATER[0] / 255, WATER[1] / 255, WATER[2] / 255)
        grad.add_color_stop_rgb(1, WATER_DEEP[0] / 255, WATER_DEEP[1] / 255, WATER_DEEP[2] / 255)
        cr.set_source(grad)
        cr.fill()
        if sipping:
            cr.set_source_rgba(1, 1, 1, 190 / 255)
            for k in range(4):
                ph = (t * 0.9 + k * 0.27) % 1.0
                by = 117 - ph * (117 - top - 1)
                bx = 38 + k * 6 + math.sin(t * 4 + k) * 1.5
                r = 1.1 + (k % 2) * 0.6
                ellipse_path(cr, bx - r, by - r, 2 * r, 2 * r)
                cr.fill()
        cr.restore()
    glass()
    cr.set_source_rgba(1, 1, 1, 220 / 255)
    cr.set_line_width(1.6)
    cr.stroke()
    cr.set_source_rgba(1, 1, 1, 150 / 255)
    cr.set_line_width(2.2)
    cr.move_to(34.5, 86)
    cr.line_to(37, 112)
    cr.stroke()

    # wings wrap around the glass
    for wx, ang in ((11, -42), (89, 42)):
        cr.save()
        cr.translate(wx, 70)
        cr.rotate((ang + math.sin(t * 2.2) * 2) * math.pi / 180)
        _fill_ellipse(cr, WING, -8.5, -4, 17, 36)
        cr.restore()


def draw_drop(cr, cx, cy, size, alpha):
    if size < 1 or alpha <= 0:
        return
    alpha = min(1.0, alpha)
    r = size / 2
    cr.move_to(cx, cy - size * 1.1)
    cr.curve_to(cx + r * 0.2, cy - size * 0.5, cx + r * 1.1, cy - r * 0.4, cx + r, cy + r * 0.2)
    cr.arc(cx, cy + r * 0.2, r, 0, math.pi)
    cr.curve_to(cx - r * 1.1, cy - r * 0.4, cx - r * 0.2, cy - size * 0.5, cx, cy - size * 1.1)
    cr.close_path()
    color(cr, WATER, alpha)
    cr.fill()
    cr.set_source_rgba(1, 1, 1, alpha * 2 / 3)
    ellipse_path(cr, cx - r * 0.45, cy - r * 0.1, r * 0.35, r * 0.5)
    cr.fill()


def render_frames(out_dir):
    """Developer check: sample frames, including one where "Drank it" was tapped."""
    import os
    os.makedirs(out_dir, exist_ok=True)
    for small in (False, True):
        w, h = (340, 250) if small else (1280, 720)
        for t in (0.7, 3.0, 5.5, 7.4, -1.0):
            scene = WaterScene((0, 0, w, h), small, 3, 8)
            at = t
            if t < 0:
                scene.drink(3.0)   # tapped "Drank it" at 3 s
                at = 3.6
            surf = cairo.ImageSurface(cairo.FORMAT_ARGB32, w, h)
            cr = cairo.Context(surf)
            grad = cairo.LinearGradient(0, 0, w, h)
            grad.add_color_stop_rgb(0, 235 / 255, 240 / 255, 245 / 255)
            grad.add_color_stop_rgb(1, 60 / 255, 110 / 255, 170 / 255)
            cr.set_source(grad)
            cr.paint()
            scene.draw(cr, at)
            name = 'water_%s_%s.png' % ('small' if small else 'full', 'drank' if t < 0 else '%.1f' % t)
            surf.write_to_png(os.path.join(out_dir, name))
