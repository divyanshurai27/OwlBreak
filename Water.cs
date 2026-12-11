// The water break: the owl holds a glass and sips through a straw. Drawn in code like the eye break.
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Drawing.Text;
using System.Globalization;
using System.IO;
using System.Windows.Forms;

namespace OwlBreak
{
    // What the break window plays: the eye break (Scene) or the water break (WaterScene).
    interface IBreakScene : IDisposable
    {
        double Duration { get; }   // seconds; the water break ends sooner once you tap "Drank it"
        int EndResult { get; }     // result when it plays to the end
        void Draw(Graphics g, double t);
        int Hit(Point p, double t);   // a click: Overlay.Skipped / Snoozed to end now, or -1 to keep playing
    }

    // ------------------------------------------------------------------ glasses of water today
    static class WaterStats
    {
        static readonly string file = Path.Combine(Paths.Data, "water.txt");
        static string Day() { return DateTime.Now.ToString("yyyy-MM-dd"); }

        public static int Today
        {
            get
            {
                try
                {
                    string[] p = File.ReadAllText(file).Trim().Split('|');
                    int n;
                    return p.Length == 2 && p[0] == Day() && int.TryParse(p[1], out n) ? n : 0;
                }
                catch { return 0; }
            }
        }

        public static void Add()
        {
            int n = Today + 1;
            try { Directory.CreateDirectory(Paths.Data); File.WriteAllText(file, Day() + "|" + n); } catch { }
        }
    }

    // ------------------------------------------------------------------ the water break animation
    class WaterScene : IBreakScene
    {
        public const double Length = 9.0;
        static readonly Color Water = Color.FromArgb(90, 180, 230), WaterDeep = Color.FromArgb(52, 140, 205);

        readonly Rectangle area;
        readonly bool compact;
        readonly int glasses, goal;
        readonly float owlH, bigPx, smallPx;
        readonly PointF c;
        readonly Font big, small;
        readonly RectangleF drankRect, laterRect, closeRect;
        double drankAt = -1;

        public WaterScene(Rectangle area, bool compact, int glasses, int goal)
        {
            this.area = area;
            this.compact = compact;
            this.glasses = glasses;
            this.goal = Math.Max(1, goal);
            float H = area.Height;
            owlH = H * (compact ? 0.46f : 0.36f);
            bigPx = compact ? H * 0.072f : Math.Max(18, H * 0.036f);
            smallPx = compact ? H * 0.052f : Math.Max(12, H * 0.021f);
            c = new PointF(area.X + area.Width / 2f, area.Y + H * (compact ? 0.47f : 0.5f));
            big = L.Font == "Segoe UI" ? new Font("Segoe UI Semibold", bigPx, GraphicsUnit.Pixel)
                                       : new Font(L.Font, bigPx, FontStyle.Bold, GraphicsUnit.Pixel);
            small = new Font(L.Font, smallPx, GraphicsUnit.Pixel);

            float drankW = TextRenderer.MeasureText(L.T(S.Drank), small).Width;
            if (compact)
            {
                float s = smallPx * 1.8f;
                laterRect = new RectangleF(area.X + smallPx * 0.4f, area.Y + smallPx * 0.4f, s * 1.6f, s);   // "+10"
                closeRect = new RectangleF(area.Right - s - smallPx * 0.4f, area.Y + smallPx * 0.4f, s, s);  // "×"
                float pw = drankW + smallPx * 1.8f;
                drankRect = new RectangleF(area.Right - pw - smallPx * 0.5f, area.Bottom - smallPx * 0.6f - s, pw, s);
            }
            else
            {
                float bw = Math.Max(drankW, TextRenderer.MeasureText(L.T(S.WaterLater), small).Width) + smallPx * 2, bh = smallPx * 2.1f;
                float by = area.Bottom - H * 0.10f;
                drankRect = new RectangleF(c.X - smallPx / 2 - bw, by, bw, bh);
                laterRect = new RectangleF(c.X + smallPx / 2, by, bw, bh);
                closeRect = RectangleF.Empty;   // Esc skips
            }
        }

        bool Drank { get { return drankAt >= 0; } }
        public double Duration { get { return Drank ? drankAt + 2.0 : Length; } }
        public int EndResult { get { return Drank ? Overlay.Done : Overlay.Skipped; } }   // only "Drank it" counts a glass

        public void Drink(double t) { if (!Drank) drankAt = t; }

        public int Hit(Point p, double t)
        {
            if (!Drank && drankRect.Contains(p)) { Drink(t); return -1; }
            if (closeRect.Contains(p)) return Overlay.Skipped;
            if (!Drank && laterRect.Contains(p)) return Overlay.Snoozed;
            return -1;
        }

        public void Draw(Graphics g, double time)
        {
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.InterpolationMode = InterpolationMode.HighQualityBicubic;
            g.TextRenderingHint = TextRenderingHint.AntiAlias;
            float t = (float)time, H = area.Height, W = area.Width, end = (float)Duration;

            float enter = t < 1.1f ? 1 - EaseOutBack(t / 1.1f) : 0;
            float exit = t > end - 0.9f ? EaseInBack(Clamp01((t - (end - 0.9f)) / 0.9f)) : 0;
            bool sipping = !Drank && t >= 1.6f && t < 6.6f;
            float level = Level(t);
            if (Drank) { float l0 = Level((float)drankAt); level = l0 - (l0 - 0.08f) * Ease((t - (float)drankAt) / 0.5f); }   // quick last sip
            bool happy = Drank || t >= 6.6f;
            float joy = Drank ? t - (float)drankAt : t - 6.6f;   // seconds since the owl got happy
            float sip = sipping ? (float)(0.5 + 0.5 * Math.Sin(t * 6)) : 0;
            float lid = 0;
            foreach (float bt in new[] { 1.2f, 7.2f }) if (!happy && t >= bt && t < bt + 0.24f) lid = (float)Math.Sin((t - bt) / 0.24f * Math.PI);

            float w = owlH * 100 / 125f, h = owlH;
            float x = c.X, y = c.Y + (enter * 0.65f + exit * 0.75f) * H + (float)Math.Sin(t * 2.6) * owlH * 0.012f;
            float tilt = sipping ? (float)Math.Sin(t * 1.5) * 3 : (float)Math.Sin(t * 1.7) * 2;
            var st = g.Save();
            g.TranslateTransform(x, y + h / 2);
            g.RotateTransform(tilt);
            g.TranslateTransform(-w / 2, -h);
            g.ScaleTransform(w / 100f, h / 125f);
            DrawOwl(g, t, level, lid, happy, sip, sipping);
            g.Restore(st);

            if (happy)   // a drop floats up when the glass is done
                DrawDrop(g, x + owlH * 0.5f, y - owlH * 0.5f - joy * owlH * 0.08f,
                         owlH * 0.16f * EaseOutBack(Clamp01(joy / 0.45f)), (int)(255 * Clamp01((2.2f - joy) / 0.6f)));

            float alpha = Clamp01(t / 0.5f) * Clamp01((end - t) / 0.5f);
            using (var sf = new StringFormat(StringFormatFlags.NoWrap) { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Center })
            using (var white = new SolidBrush(Color.FromArgb((int)(255 * alpha), Color.White)))
            using (var shadow = new SolidBrush(Color.FromArgb((int)(150 * alpha), Color.Black)))
            using (var plate = new SolidBrush(Color.FromArgb((int)(150 * alpha), Color.Black)))
            using (var blue = new SolidBrush(Color.FromArgb((int)(235 * alpha), WaterDeep)))
            {
                string title = L.T(happy ? S.WaterDone : t < 1.6f ? S.WaterHoo : S.WaterSip);
                float maxW = compact ? W - 2 * (laterRect.Width + smallPx * 0.8f) : W * 0.92f;
                float fit = Math.Min(1f, maxW / g.MeasureString(title, big).Width);
                using (var tf = new Font(big.FontFamily, bigPx * fit, big.Style, GraphicsUnit.Pixel))
                    Shadowed(g, title, tf, white, shadow, new RectangleF(area.X, area.Y + H * (compact ? 0.05f : 0.08f), W, bigPx * 1.8f), sf);

                // glasses today: filled drops are done
                int shown = Math.Min(goal, glasses + (Drank ? 1 : 0));
                float d = smallPx * (compact ? 0.85f : 1.15f), gap = d * 0.55f;
                float rowW = goal * d + (goal - 1) * gap;
                if (compact)
                {
                    float room = drankRect.X - area.X - smallPx * 3.8f;
                    if (rowW > room) { float k = room / rowW; d *= k; gap *= k; rowW = room; }
                }
                float rx = compact ? area.X + smallPx * 0.9f : c.X - rowW / 2;
                float ry = compact ? drankRect.Y + drankRect.Height / 2 : area.Y + H * 0.80f;
                for (int i = 0; i < goal; i++)
                {
                    float dx = rx + i * (d + gap) + d / 2;
                    if (i < shown)
                    {
                        bool pop = Drank && i == shown - 1;
                        float s = d * (pop ? EaseOutBack(Clamp01(joy / 0.5f)) : 1);
                        DrawDrop(g, dx, ry, s * 0.82f, (int)(255 * alpha));
                    }
                    else
                        using (var p = new Pen(Color.FromArgb((int)(170 * alpha), Color.White), Math.Max(1.2f, d * 0.08f)))
                        {
                            float r = d * 0.41f;
                            g.DrawEllipse(p, dx - r * 0.85f, ry - r * 0.75f, r * 1.7f, r * 1.7f);
                        }
                }
                if (compact)
                    Shadowed(g, shown + "/" + goal, small, white, shadow, new RectangleF(rx + rowW + smallPx * 0.2f, ry - smallPx * 0.85f, smallPx * 2.8f, smallPx * 1.7f), sf);
                else
                    Shadowed(g, L.F(S.Glasses, shown, goal), small, white, shadow, new RectangleF(area.X, ry + d * 0.45f, W, smallPx * 1.7f), sf);

                // buttons
                if (compact)
                {
                    if (!Drank)
                    {
                        using (var pill = Pill(laterRect)) g.FillPath(plate, pill);
                        g.DrawString("+10", small, white, laterRect, sf);
                        using (var pill = Pill(drankRect)) g.FillPath(blue, pill);
                        g.DrawString(L.T(S.Drank), small, white, drankRect, sf);
                    }
                    g.FillEllipse(plate, closeRect);
                    using (var x2 = new Pen(Color.FromArgb((int)(230 * alpha), Color.White), smallPx * 0.12f) { StartCap = LineCap.Round, EndCap = LineCap.Round })
                    {
                        RectangleF r = RectangleF.Inflate(closeRect, -closeRect.Width * 0.32f, -closeRect.Height * 0.32f);
                        g.DrawLine(x2, r.Left, r.Top, r.Right, r.Bottom);
                        g.DrawLine(x2, r.Right, r.Top, r.Left, r.Bottom);
                    }
                }
                else if (!Drank)
                {
                    g.FillRectangle(blue, drankRect);
                    g.DrawString(L.T(S.Drank), small, white, drankRect, sf);
                    g.FillRectangle(plate, laterRect);
                    g.DrawString(L.T(S.WaterLater), small, white, laterRect, sf);
                }
            }
        }

        static GraphicsPath Pill(RectangleF r)
        {
            var p = new GraphicsPath();
            float d = r.Height;
            p.AddArc(r.X, r.Y, d, d, 90, 180);
            p.AddArc(r.Right - d, r.Y, d, d, 270, 180);
            p.CloseFigure();
            return p;
        }

        static void Shadowed(Graphics g, string text, Font font, Brush fg, Brush shadow, RectangleF r, StringFormat sf)
        {
            float d = Math.Max(1.5f, font.Size * 0.06f);
            foreach (var o in new[] { new PointF(-d, 0), new PointF(d, 0), new PointF(0, -d), new PointF(0, d), new PointF(d, d) })
                g.DrawString(text, font, shadow, new RectangleF(r.X + o.X, r.Y + o.Y, r.Width, r.Height), sf);
            g.DrawString(text, font, fg, r, sf);
        }

        // ---------------------------------------------------------------- the owl with its glass (100x125 box)
        static readonly Color Body = Color.FromArgb(122, 82, 52), Face = Color.FromArgb(240, 218, 186),
            Pupil = Color.FromArgb(34, 26, 22), Beak = Color.FromArgb(246, 168, 40), Wing = Color.FromArgb(92, 60, 36);

        static void DrawOwl(Graphics g, float t, float level, float lid, bool happy, float sip, bool sipping)
        {
            using (var b = new SolidBrush(Body))
            {
                g.FillPolygon(b, new[] { new PointF(14, 34), new PointF(6, 2), new PointF(40, 22) });
                g.FillPolygon(b, new[] { new PointF(86, 34), new PointF(94, 2), new PointF(60, 22) });
                g.FillEllipse(b, 4, 12, 92, 86);
            }
            using (var b = new SolidBrush(Face)) { g.FillEllipse(b, 10, 28, 40, 40); g.FillEllipse(b, 50, 28, 40, 40); }
            using (var blush = new SolidBrush(Color.FromArgb((int)(90 + 60 * sip), 255, 120, 140))) { g.FillEllipse(blush, 6, 64, 16, 8); g.FillEllipse(blush, 78, 64, 16, 8); }

            foreach (float ex in new[] { 30f, 70f })
            {
                const float ey = 48;
                if (happy)
                {
                    using (var p = new Pen(Pupil, 3.5f) { StartCap = LineCap.Round, EndCap = LineCap.Round })
                        g.DrawArc(p, ex - 9, ey - 5, 18, 14, 200, 140);   // ^ ^
                    continue;
                }
                using (var b = new SolidBrush(Color.White)) g.FillEllipse(b, ex - 14, ey - 14, 28, 28);
                float qx = ex + (sipping ? (ex < 50 ? 2.5f : -2.5f) : 0), qy = ey + (sipping ? 4.5f : 0);   // looking down at the straw
                using (var b = new SolidBrush(Pupil)) g.FillEllipse(b, qx - 7, qy - 7, 14, 14);
                using (var b = new SolidBrush(Color.White)) g.FillEllipse(b, qx - 4, qy - 5, 4, 4);
                if (lid > 0.01f)
                    using (var path = new GraphicsPath())
                    using (var b = new SolidBrush(Body))
                    {
                        path.AddEllipse(ex - 14.5f, ey - 14.5f, 29, 29);
                        Region old = g.Clip;
                        g.SetClip(path, CombineMode.Intersect);
                        g.FillRectangle(b, ex - 15, ey - 15, 30, 30 * lid);
                        g.Clip = old;
                    }
            }

            // straw, then the beak over its end so the owl "holds" it
            using (var p = new Pen(Color.FromArgb(255, 110, 140), 4.2f) { StartCap = LineCap.Round, EndCap = LineCap.Round, LineJoin = LineJoin.Round })
                g.DrawLines(p, new[] { new PointF(57, 112), new PointF(60, 79), new PointF(52, 73) });
            using (var p = new Pen(Color.FromArgb(160, 255, 255, 255), 1.4f) { StartCap = LineCap.Round, EndCap = LineCap.Round })
                g.DrawLine(p, 58.2f, 108, 60.6f, 81);
            using (var b = new SolidBrush(Beak)) g.FillPolygon(b, new[] { new PointF(43, 64), new PointF(57, 64), new PointF(50, 78) });

            // the glass: tapered, see-through, with gently moving water and bubbles while sipping
            using (var gp = new GraphicsPath())
            {
                gp.AddPolygon(new[] { new PointF(29, 80), new PointF(71, 80), new PointF(66, 119), new PointF(34, 119) });
                using (var b = new SolidBrush(Color.FromArgb(70, 255, 255, 255))) g.FillPath(b, gp);
                if (level > 0.01f)
                {
                    Region old = g.Clip;
                    g.SetClip(gp, CombineMode.Intersect);
                    float top = 119 - 37 * level;
                    using (var wp = new GraphicsPath())
                    {
                        var pts = new List<PointF>();
                        for (int i = 0; i <= 20; i++) pts.Add(new PointF(26 + 48 * i / 20f, top + (float)Math.Sin(t * 5 + i * 0.6) * 1.1f));
                        pts.Add(new PointF(74, 122)); pts.Add(new PointF(26, 122));
                        wp.AddPolygon(pts.ToArray());
                        using (var b = new LinearGradientBrush(new RectangleF(26, top - 2, 48, 122 - top + 3), Water, WaterDeep, 90f)) g.FillPath(b, wp);
                    }
                    if (sipping)
                        using (var b = new SolidBrush(Color.FromArgb(190, 255, 255, 255)))
                            for (int k = 0; k < 4; k++)
                            {
                                double ph = (t * 0.9 + k * 0.27) % 1.0;
                                float by = 117 - (float)ph * (117 - top - 1), bx = 38 + k * 6 + (float)Math.Sin(t * 4 + k) * 1.5f;
                                float r = 1.1f + k % 2 * 0.6f;
                                g.FillEllipse(b, bx - r, by - r, 2 * r, 2 * r);
                            }
                    g.Clip = old;
                }
                using (var p = new Pen(Color.FromArgb(220, 255, 255, 255), 1.6f) { LineJoin = LineJoin.Round }) g.DrawPath(p, gp);
                using (var p = new Pen(Color.FromArgb(150, 255, 255, 255), 2.2f) { StartCap = LineCap.Round, EndCap = LineCap.Round })
                    g.DrawLine(p, 34.5f, 86, 37f, 112);   // shine
            }

            // wings wrap around the glass
            using (var b = new SolidBrush(Wing))
                foreach (var wing in new[] { new PointF(11, -42), new PointF(89, 42) })
                {
                    var s = g.Save();
                    g.TranslateTransform(wing.X, 70);
                    g.RotateTransform(wing.Y + (float)Math.Sin(t * 2.2) * 2);
                    g.FillEllipse(b, -8.5f, -4, 17, 36);
                    g.Restore(s);
                }
        }

        static void DrawDrop(Graphics g, float cx, float cy, float size, int alpha)
        {
            if (size < 1 || alpha <= 0) return;
            alpha = Math.Min(255, alpha);
            using (var p = new GraphicsPath())
            {
                float r = size / 2;
                p.AddBezier(cx, cy - size * 1.1f, cx + r * 0.2f, cy - size * 0.5f, cx + r * 1.1f, cy - r * 0.4f, cx + r, cy + r * 0.2f);
                p.AddArc(cx - r, cy - r * 0.8f, 2 * r, 2 * r, 0, 180);
                p.AddBezier(cx - r, cy + r * 0.2f, cx - r * 1.1f, cy - r * 0.4f, cx - r * 0.2f, cy - size * 0.5f, cx, cy - size * 1.1f);
                using (var b = new SolidBrush(Color.FromArgb(alpha, Water))) g.FillPath(b, p);
                using (var b = new SolidBrush(Color.FromArgb(alpha * 2 / 3, 255, 255, 255))) g.FillEllipse(b, cx - r * 0.45f, cy - r * 0.1f, r * 0.35f, r * 0.5f);
            }
        }

        static float Level(float t) { return 0.9f - 0.82f * Ease((t - 1.6f) / 5f); }   // water left in the glass
        static float Clamp01(float v) { return v < 0 ? 0 : v > 1 ? 1 : v; }
        static float Ease(float p) { p = Clamp01(p); return p * p * (3 - 2 * p); }
        static float EaseOutBack(float p) { const float c1 = 1.70158f, c3 = c1 + 1; float q = p - 1; return 1 + c3 * q * q * q + c1 * q * q; }
        static float EaseInBack(float p) { const float c1 = 1.70158f, c3 = c1 + 1; return c3 * p * p * p - c1 * p * p; }

        public void Dispose() { big.Dispose(); small.Dispose(); }

        // Developer check: sample frames, including one where "Drank it" was tapped.
        public static void RenderFrames(string dir)
        {
            Directory.CreateDirectory(dir);
            foreach (bool sm in new[] { false, true })
            {
                int w = sm ? 340 : 1280, h = sm ? 250 : 720;
                foreach (double t in new[] { 0.7, 3.0, 5.5, 7.4, -1.0 })
                    using (var scene = new WaterScene(new Rectangle(0, 0, w, h), sm, 3, 8))
                    using (var bmp = new Bitmap(w, h))
                    using (var g = Graphics.FromImage(bmp))
                    using (var desk = new LinearGradientBrush(new Rectangle(0, 0, w, h), Color.FromArgb(235, 240, 245), Color.FromArgb(60, 110, 170), 30f))
                    {
                        g.FillRectangle(desk, 0, 0, w, h);
                        double at = t;
                        if (t < 0) { scene.Drink(3.0); at = 3.6; }   // tapped "Drank it" at 3 s
                        scene.Draw(g, at);
                        string name = (sm ? "water_small_" : "water_full_") + (t < 0 ? "drank" : t.ToString("0.0", CultureInfo.InvariantCulture)) + ".png";
                        bmp.Save(Path.Combine(dir, name), ImageFormat.Png);
                    }
            }
        }
    }
}
