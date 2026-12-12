// OwlBreak: a tray app that shows a 20-second eye break every 20 minutes of screen-on time.
// Put owl.gif or owl.png next to OwlBreak.exe to choose the character.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Drawing.Text;
using System.Globalization;
using System.IO;
using System.Runtime.InteropServices;
using System.Threading;
using System.Windows.Forms;
using Microsoft.Win32;

// The app version. Bump this for every GitHub release, and tag the release "v" + this (e.g. v1.1).
[assembly: System.Reflection.AssemblyVersion("1.4.1")]
[assembly: System.Reflection.AssemblyTitle("OwlBreak")]

namespace OwlBreak
{
    static class Program
    {
        [DllImport("user32.dll")] static extern bool SetProcessDPIAware();

        [STAThread]
        static int Main(string[] args)
        {
            if (args.Length >= 2 && args[0] == "--make-icon") { Art.WriteIco(args[1]); return 0; }
            if (args.Length >= 2 && args[0] == "--render-frames")
            {
                if (args.Length >= 3) L.Use(args[2]);
                Scene.RenderFrames(args[1]);
                WaterScene.RenderFrames(args[1]);
                return 0;
            }

            // Self-check for releases: exit code 0 = file's signature is valid for this build's public key.
            if (args.Length >= 3 && args[0] == "--verify")
                return Signing.Verify(File.ReadAllBytes(args[1]), File.ReadAllText(args[2])) ? 0 : 1;
            if (args.Length >= 1 && args[0] == "--in-call") return CallDetector.InUse() ? 0 : 1;   // for testing

            bool test = Array.IndexOf(args, "--test") >= 0;
            bool preview = Array.IndexOf(args, "--preview") >= 0;
            bool updated = Array.IndexOf(args, "--updated") >= 0;

            if (!test && !preview) Legacy.Migrate();

            // Run from %LOCALAPPDATA%\OwlBreak so updates never need admin. Test runs stay where they are.
            if (!test && !preview && Updater.InstallIfNeeded()) return 0;

            bool created;
            using (var mutex = new Mutex(true, "OwlBreak.SingleInstance.v1", out created))
            {
                if (!created)
                {
                    // Just updated: the old copy is still closing, so wait for it instead of complaining.
                    bool got = false;
                    try { got = mutex.WaitOne(updated ? 15000 : 0); } catch (AbandonedMutexException) { got = true; }
                    if (!got)
                    {
                        if (!updated) MessageBox.Show(L.T(S.Already), "OwlBreak");
                        return 0;
                    }
                }
                Updater.Cleanup();
                try { SetProcessDPIAware(); } catch { }
                Application.EnableVisualStyles();
                Application.SetCompatibleTextRenderingDefault(false);
                Application.Run(new TrayApp(test, preview, updated, Array.IndexOf(args, "--water") >= 0));
            }
            return 0;
        }
    }

    // The app used to be called EyeBreak. Move its data over and retire the old copy, once.
    static class Legacy
    {
        const string Old = "EyeBreak";

        public static void Migrate()
        {
            // Close the old app, but only a copy we can tell is ours: in its install folder or its autostart path.
            string oldInstall = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), Old);
            string oldRun = null;
            try
            {
                using (var k = Registry.CurrentUser.OpenSubKey(@"Software\Microsoft\Windows\CurrentVersion\Run"))
                    if (k != null) oldRun = (k.GetValue(Old) as string ?? "").Trim('"');
            }
            catch { }
            try
            {
                foreach (var p in Process.GetProcessesByName(Old))
                {
                    try
                    {
                        string path = p.MainModule.FileName;
                        bool ours = path.StartsWith(oldInstall + "\\", StringComparison.OrdinalIgnoreCase) ||
                                    (!string.IsNullOrEmpty(oldRun) && string.Equals(path, oldRun, StringComparison.OrdinalIgnoreCase));
                        if (ours) { p.Kill(); p.WaitForExit(3000); }
                    }
                    catch { }
                }
            }
            catch { }

            string oldData = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), Old);
            try { if (Directory.Exists(oldData) && !Directory.Exists(Paths.Data)) Directory.Move(oldData, Paths.Data); } catch { }

            try
            {
                using (var k = Registry.CurrentUser.OpenSubKey(@"Software\Microsoft\Windows\CurrentVersion\Run", true))
                    if (k != null && k.GetValue(Old) != null)
                    {   // keep autostart on, now pointing at the new copy
                        k.DeleteValue(Old, false);
                        k.SetValue("OwlBreak", "\"" + Updater.InstallExe + "\"");
                    }
            }
            catch { }

            try { if (Directory.Exists(oldInstall)) Directory.Delete(oldInstall, true); } catch { }
        }
    }

    static class Paths
    {
        public static readonly string Data = Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "OwlBreak");
        public static string AppDir { get { return Path.GetDirectoryName(Application.ExecutablePath); } }
    }

    // ------------------------------------------------------------------ tray + scheduling
    class TrayApp : ApplicationContext
    {
        readonly bool test;
        TimeSpan interval;
        readonly NotifyIcon tray;
        readonly System.Windows.Forms.Timer mainTimer = new System.Windows.Forms.Timer();
        readonly PowerWatcher power;
        readonly Stats stats = new Stats();
        readonly ContextMenuStrip menu = new ContextMenuStrip();
        readonly ToolStripMenuItem miNext, miCount, miStreak, miWeek, miBreak, miPause, miStyle, miFull, miSmall, miGif, miDefault,
                                   miSettings, miEvery, miCalls, miHours, miStartAt, miEndAt, miSound, miStartup, miLang, miExit, miUpdate, miAuto, miNote;
        readonly System.Windows.Forms.Timer updateTimer = new System.Windows.Forms.Timer();
        string newVersion;
        bool updateReady;
        static readonly int[] Intervals = { 15, 20, 30, 45 };
        static readonly int[] WaterIntervals = { 30, 45, 60, 90 }, Goals = { 6, 8, 10, 12 };
        readonly System.Windows.Forms.Timer waterTimer = new System.Windows.Forms.Timer();
        readonly ToolStripMenuItem miWaterToday, miWater, miWaterEvery, miGoal;
        DateTime waterAt;
        DateTime nextAt;
        bool paused, locked, displayOff, suspended, wasActive = true;
        Overlay overlay;

        bool Active { get { return !locked && !displayOff && !suspended; } }

        public TrayApp(bool test, bool preview, bool updated, bool previewWater)
        {
            this.test = test;
            interval = TimeSpan.FromMinutes(test ? 1 : Settings.IntervalMin);
            if (!Settings.HasWater) Settings.Water = !Settings.HasStyle;   // new users: on; existing users: off until they turn it on

            // water break: today's glasses, on/off, how often, daily goal
            miWaterToday = new ToolStripMenuItem { Enabled = false };
            miWater = new ToolStripMenuItem { CheckOnClick = true, Checked = Settings.Water };
            miWater.CheckedChanged += delegate
            {
                Settings.Water = miWater.Checked;
                if (miWater.Checked) ResetWater(); else waterTimer.Stop();
                UpdateLabels();
            };
            miWaterEvery = ChoiceMenu(WaterIntervals, () => Settings.WaterEvery, v => { Settings.WaterEvery = v; ResetWater(); });
            miGoal = ChoiceMenu(Goals, () => Settings.WaterGoal, v => { Settings.WaterGoal = v; UpdateLabels(); });

            miNext = new ToolStripMenuItem { Enabled = false };
            miCount = new ToolStripMenuItem { Enabled = false };
            miStreak = new ToolStripMenuItem { Enabled = false };
            miWeek = new ToolStripMenuItem { Enabled = false };

            // Settings submenu
            miEvery = new ToolStripMenuItem();
            foreach (int m in Intervals)
            {
                int mins = m;
                var item = new ToolStripMenuItem { Tag = mins };
                item.Click += delegate
                {
                    Settings.IntervalMin = mins;
                    if (!test) { interval = TimeSpan.FromMinutes(mins); if (overlay == null) Reset(); }
                };
                miEvery.DropDownItems.Add(item);
            }
            miEvery.DropDownOpening += delegate
            {
                foreach (ToolStripMenuItem it in miEvery.DropDownItems) it.Checked = (int)it.Tag == Settings.IntervalMin;
            };
            miCalls = new ToolStripMenuItem { CheckOnClick = true, Checked = Settings.PauseInCalls };
            miCalls.CheckedChanged += delegate { Settings.PauseInCalls = miCalls.Checked; };
            miHours = new ToolStripMenuItem { CheckOnClick = true, Checked = Settings.WorkHoursOnly };
            miHours.CheckedChanged += delegate { Settings.WorkHoursOnly = miHours.Checked; };
            miStartAt = HourMenu(true);
            miEndAt = HourMenu(false);
            miSound = new ToolStripMenuItem { CheckOnClick = true, Checked = Settings.Sound };
            miSound.CheckedChanged += delegate { Settings.Sound = miSound.Checked; if (miSound.Checked) Hoot.Play(); };
            miStartup = new ToolStripMenuItem { CheckOnClick = true };
            miSettings = new ToolStripMenuItem();
            miSettings.DropDownItems.AddRange(new ToolStripItem[] { miEvery, new ToolStripSeparator(), miCalls, new ToolStripSeparator(), miHours, miStartAt, miEndAt, new ToolStripSeparator(), miSound, miStartup,
                new ToolStripSeparator(), miWater, miWaterEvery, miGoal });
            miBreak = new ToolStripMenuItem("", null, delegate { ShowBreak(); });
            miPause = new ToolStripMenuItem("", null, delegate { TogglePause(); });
            miFull = new ToolStripMenuItem("", null, delegate { Settings.Compact = false; });
            miSmall = new ToolStripMenuItem("", null, delegate { Settings.Compact = true; });
            miGif = new ToolStripMenuItem("", null, delegate { CustomOwl.Pick(); });
            miDefault = new ToolStripMenuItem("", null, delegate { CustomOwl.Reset(); });
            miStyle = new ToolStripMenuItem();
            miStyle.DropDownItems.AddRange(new ToolStripItem[] { miFull, miSmall, new ToolStripSeparator(), miGif, miDefault });
            miStyle.DropDownOpening += delegate
            {
                miFull.Checked = !Settings.Compact; miSmall.Checked = Settings.Compact;
                miDefault.Checked = CustomOwl.Path == null; miGif.Checked = !miDefault.Checked;
            };
            miLang = new ToolStripMenuItem();
            for (int i = 0; i < L.Codes.Length; i++)
            {
                string code = L.Codes[i];
                var item = new ToolStripMenuItem(L.Names[i]) { Tag = code };
                item.Click += delegate { L.Code = code; ApplyTexts(); };
                miLang.DropDownItems.Add(item);
            }
            miLang.DropDownOpening += delegate
            {
                foreach (ToolStripMenuItem it in miLang.DropDownItems) it.Checked = (string)it.Tag == L.Code;
            };
            miExit = new ToolStripMenuItem("", null, delegate { ExitThread(); });
            miUpdate = new ToolStripMenuItem("", null, delegate { OpenUpdatePage(); }) { Visible = false, Font = new Font("Nirmala UI", 9.5f, FontStyle.Bold) };
            var miVersion = new ToolStripMenuItem("OwlBreak v" + Updater.Version) { Enabled = false };
            miAuto = new ToolStripMenuItem { CheckOnClick = true, Checked = Settings.AutoUpdate };
            miAuto.CheckedChanged += delegate { Settings.AutoUpdate = miAuto.Checked; };
            miNote = new ToolStripMenuItem { CheckOnClick = true, Checked = Settings.UpdateNote };
            miNote.CheckedChanged += delegate { Settings.UpdateNote = miNote.Checked; };
            miSettings.DropDownItems.AddRange(new ToolStripItem[] { new ToolStripSeparator(), miAuto, miNote, miVersion });
            menu.Items.AddRange(new ToolStripItem[] {
                miUpdate, miNext, miCount, miStreak, miWeek, miWaterToday, new ToolStripSeparator(),
                miBreak, miPause, miStyle, miLang, miSettings, new ToolStripSeparator(),
                miExit
            });
            menu.Font = new Font("Nirmala UI", 9.5f);   // covers Latin and all Indian scripts in the list            menu.Opening += delegate { UpdateLabels(); };
            ApplyTexts();

            tray = new NotifyIcon { Icon = Art.TrayIcon(), Text = "OwlBreak", Visible = true, ContextMenuStrip = menu };
            tray.MouseMove += delegate { UpdateLabels(); };

            mainTimer.Tick += OnTick;
            waterTimer.Tick += OnWaterTick;

            power = new PowerWatcher();
            power.DisplayChanged += on => { displayOff = !on; ActiveChanged(); };
            power.LockChanged += l => { locked = l; ActiveChanged(); };
            power.SuspendChanged += s => { suspended = s; ActiveChanged(); };

            if (!Settings.HasStyle) Settings.Compact = StyleChooser.Ask();
            bool first = !test && Startup.FirstRunSetup();
            miStartup.Checked = Startup.IsEnabled;
            miStartup.CheckedChanged += delegate { Startup.Set(miStartup.Checked); };

            Reset();
            ResetWater();
            if (first || test)
                tray.ShowBalloonTip(6000, L.T(S.RunTitle) + (test ? " (test)" : ""), L.F(S.RunBody, interval.TotalMinutes), ToolTipIcon.Info);
            if (preview) { if (previewWater) ShowWater(); else ShowBreak(); }

            if (updated && Settings.UpdateNote)
                tray.ShowBalloonTip(5000, "OwlBreak", L.F(S.Updated, Updater.Version), ToolTipIcon.Info);

            // Update check: 2 minutes after start, then hourly ticks that only act once 24h have passed.
            var ui = SynchronizationContext.Current ?? new WindowsFormsSynchronizationContext();
            updateTimer.Interval = 2 * 60 * 1000;
            updateTimer.Tick += delegate
            {
                updateTimer.Interval = 60 * 60 * 1000;
                if (updateReady) return;
                if (!test && DateTime.Now - Settings.LastUpdateCheck < TimeSpan.FromHours(24)) return;
                Settings.LastUpdateCheck = DateTime.Now;
                Updater.CheckAsync(Settings.AutoUpdate && !test,
                    (v, ready) => ui.Post(delegate { OnNewVersion(v, ready); }, null));
            };
            if (Updater.Configured) updateTimer.Start();
        }

        // Auto-update: the new exe is downloaded and checked; swap it in now, or right after the break.
        // Otherwise (or if anything fails) just show "New update available" in the menu.
        void OnNewVersion(string v, bool ready)
        {
            newVersion = v;
            if (ready) { updateReady = true; if (overlay == null) ApplyUpdate(); return; }
            ShowUpdateAvailable();
        }

        void ApplyUpdate()
        {
            updateReady = false;
            if (Updater.ApplyAndRestart()) { ExitThread(); return; }   // the new version takes over
            ShowUpdateAvailable();
        }

        void ShowUpdateAvailable()
        {
            miUpdate.Visible = true;
            ApplyTexts();
            if (Settings.NotifiedVersion != newVersion)   // balloon once per version; the menu item stays
            {
                Settings.NotifiedVersion = newVersion;
                tray.BalloonTipClicked -= OnBalloonClicked;
                tray.BalloonTipClicked += OnBalloonClicked;
                tray.ShowBalloonTip(8000, "OwlBreak", L.F(S.Update, newVersion), ToolTipIcon.Info);
            }
        }

        void OnBalloonClicked(object s, EventArgs e) { if (miUpdate.Visible) OpenUpdatePage(); }

        static void OpenUpdatePage() { try { Process.Start(Updater.Page); } catch { } }

        void ActiveChanged()
        {
            bool now = Active;
            if (now == wasActive) return;
            wasActive = now;
            if (!now)
            {
                mainTimer.Stop();
                waterTimer.Stop();
                if (overlay != null) overlay.Abort();
            }
            else { Reset(); ResetWater(); }   // screen came back: eyes have rested, start fresh
        }


        void Reset() { nextAt = DateTime.Now + interval; Arm(); }

        void Arm()
        {
            mainTimer.Stop();
            if (paused || !Active || overlay != null) return;
            double ms = (nextAt - DateTime.Now).TotalMilliseconds;
            mainTimer.Interval = (int)Math.Max(1000, Math.Min(ms, int.MaxValue));
            mainTimer.Start();
        }

        // A submenu listing every hour; picking one sets the work-hours start or end.
        ToolStripMenuItem HourMenu(bool start)
        {
            var parent = new ToolStripMenuItem();
            for (int h = 0; h < 24; h++)
            {
                int hour = h;
                var item = new ToolStripMenuItem(Settings.HourLabel(hour)) { Tag = hour };
                item.Click += delegate
                {
                    if (start) Settings.WorkStart = hour; else Settings.WorkEnd = hour;
                    ApplyTexts();
                    if (overlay == null) Reset();   // re-check the schedule against the new hours
                };
                parent.DropDownItems.Add(item);
            }
            parent.DropDownOpening += delegate
            {
                int cur = start ? Settings.WorkStart : Settings.WorkEnd;
                foreach (ToolStripMenuItem it in parent.DropDownItems) it.Checked = (int)it.Tag == cur;
            };
            return parent;
        }

        void OnTick(object sender, EventArgs e)
        {
            mainTimer.Stop();
            if (paused || !Active || overlay != null) return;
            DateTime now = DateTime.Now;
            if (now < nextAt.AddSeconds(-2)) { Arm(); return; }
            if (now - nextAt > TimeSpan.FromMinutes(3)) { Reset(); return; }        // missed while asleep
            if (Settings.WorkHoursOnly && !Settings.InWorkHours(now))                     // outside work hours
            { nextAt = Settings.NextWorkStart(now) + interval; Arm(); return; }
            if (Native.FullscreenBusy()) { nextAt = now.AddMinutes(2); Arm(); return; } // game / presentation
            if (Settings.PauseInCalls && CallDetector.InUse()) { nextAt = now.AddMinutes(5); Arm(); return; } // video call
            ShowBreak();
        }

        void ShowBreak()
        {
            if (overlay != null) return;
            mainTimer.Stop();
            overlay = new Overlay(Settings.Compact, (int)interval.TotalMinutes);
            overlay.Finished += result =>
            {
                overlay = null;
                if (result == Overlay.Done) stats.Add();
                if (updateReady) ApplyUpdate();   // a downloaded update waits for the break to end
                if (result == Overlay.Snoozed) { nextAt = DateTime.Now.AddMinutes(5); Arm(); }
                else Reset();   // next break a full interval after this one ends
                if (waterAt - DateTime.Now < WaterGap) waterAt = DateTime.Now + WaterGap;   // not straight after
                ArmWater();
            };
            if (Settings.Sound) Hoot.Play();
            overlay.Play();
        }

        // ---------------------------------------------------------------- water break
        TimeSpan WaterInterval { get { return TimeSpan.FromMinutes(test ? 2 : Settings.WaterEvery); } }
        TimeSpan WaterGap { get { return test ? TimeSpan.FromSeconds(15) : TimeSpan.FromMinutes(3); } }   // keep the two owls apart

        void ResetWater() { waterAt = DateTime.Now + WaterInterval; ArmWater(); }

        void ArmWater()
        {
            waterTimer.Stop();
            if (!Settings.Water || paused || !Active || overlay != null) return;
            double ms = (waterAt - DateTime.Now).TotalMilliseconds;
            waterTimer.Interval = (int)Math.Max(1000, Math.Min(ms, int.MaxValue));
            waterTimer.Start();
        }

        void OnWaterTick(object sender, EventArgs e)
        {
            waterTimer.Stop();
            if (!Settings.Water || paused || !Active || overlay != null) return;   // a finishing break re-arms it
            DateTime now = DateTime.Now;
            if (now < waterAt.AddSeconds(-2)) { ArmWater(); return; }
            if (now - waterAt > TimeSpan.FromMinutes(3)) { ResetWater(); return; }   // missed while asleep
            if (Settings.WorkHoursOnly && !Settings.InWorkHours(now))
            { waterAt = Settings.NextWorkStart(now) + WaterInterval; ArmWater(); return; }
            // never two owls in a row: if the eye break is about to come, have the water after it
            if (nextAt - now < WaterGap) { waterAt = nextAt + WaterGap + WaterGap; ArmWater(); return; }
            if (Native.FullscreenBusy() || (Settings.PauseInCalls && CallDetector.InUse()))
            { waterAt = now.AddMinutes(5); ArmWater(); return; }
            ShowWater();
        }

        void ShowWater()
        {
            if (overlay != null) return;
            waterTimer.Stop();
            mainTimer.Stop();
            int goal = Settings.WaterGoal, today = WaterStats.Today;
            overlay = new Overlay(Settings.Compact, (area, small) => new WaterScene(area, small, today, goal));
            overlay.Finished += result =>
            {
                overlay = null;
                if (result == Overlay.Done) WaterStats.Add();
                if (updateReady) ApplyUpdate();
                waterAt = DateTime.Now + (result == Overlay.Snoozed ? TimeSpan.FromMinutes(10) : WaterInterval);
                ArmWater();
                Arm();   // the eye-break count carries on
            };
            if (Settings.Sound) Hoot.Play();
            overlay.Play();
        }

        // A submenu of numbers ("{0} min" / "{0} glasses"); the current one is ticked.
        static ToolStripMenuItem ChoiceMenu(int[] values, Func<int> current, Action<int> pick)
        {
            var parent = new ToolStripMenuItem();
            foreach (int v in values)
            {
                int val = v;
                var item = new ToolStripMenuItem { Tag = val };
                item.Click += delegate { pick(val); };
                parent.DropDownItems.Add(item);
            }
            parent.DropDownOpening += delegate
            {
                foreach (ToolStripMenuItem it in parent.DropDownItems) it.Checked = (int)it.Tag == current();
            };
            return parent;
        }

        void TogglePause()
        {
            paused = !paused;
            miPause.Text = L.T(paused ? S.Resume : S.Pause);
            if (paused) { mainTimer.Stop(); waterTimer.Stop(); } else { Reset(); ResetWater(); }
        }

        void ApplyTexts()
        {
            miBreak.Text = L.T(S.BreakNow);
            miPause.Text = L.T(paused ? S.Resume : S.Pause);
            miStyle.Text = L.T(S.Style);
            miFull.Text = L.T(S.Full);
            miSmall.Text = L.T(S.Small);
            miGif.Text = L.T(S.Gif);
            miDefault.Text = L.T(S.DefOwl);
            miLang.Text = L.T(S.Language) + (L.Code == "en" ? "" : " (Language)");
            miStartup.Text = L.T(S.Startup);
            miSettings.Text = L.T(S.Settings);
            miEvery.Text = L.T(S.Every);
            foreach (ToolStripMenuItem it in miEvery.DropDownItems) it.Text = L.F(S.Min, it.Tag);
            miCalls.Text = L.T(S.Calls);
            miHours.Text = L.F(S.Hours, Settings.HourLabel(Settings.WorkStart), Settings.HourLabel(Settings.WorkEnd));
            miStartAt.Text = L.T(S.StartAt) + ": " + Settings.HourLabel(Settings.WorkStart);
            miEndAt.Text = L.T(S.EndAt) + ": " + Settings.HourLabel(Settings.WorkEnd);
            miSound.Text = L.T(S.Sound);
            miExit.Text = L.T(S.Exit);
            miAuto.Text = L.T(S.AutoUpdate);
            miNote.Text = L.T(S.UpdateNote);
            miWater.Text = L.T(S.Water);
            miWaterEvery.Text = L.T(S.WaterEvery);
            foreach (ToolStripMenuItem it in miWaterEvery.DropDownItems) it.Text = L.F(S.Min, it.Tag);
            miGoal.Text = L.T(S.Goal);
            foreach (ToolStripMenuItem it in miGoal.DropDownItems) it.Text = L.F(S.GoalN, it.Tag);
            if (newVersion != null) miUpdate.Text = L.F(S.Update, newVersion);
            UpdateLabels();
        }

        void UpdateLabels()
        {
            string status;
            if (paused) status = L.T(S.Paused);
            else if (!Active) status = L.T(S.ScreenOff);
            else if (overlay != null) status = L.T(S.InBreak);
            else
            {
                int m = (int)Math.Ceiling(Math.Max(0, (nextAt - DateTime.Now).TotalMinutes));
                status = L.F(S.Next, m);
            }
            miNext.Text = status;
            miCount.Text = L.F(S.Count, stats.Today, stats.Total);
            miStreak.Text = L.F(S.Streak, stats.Streak);
            miWeek.Text = L.F(S.Week, stats.Week);
            miWaterToday.Text = L.F(S.WaterToday, WaterStats.Today, Settings.WaterGoal);
            miWaterToday.Visible = Settings.Water;
            if (tray == null) return;
            string tip = "OwlBreak" + (test ? " [TEST]" : "") + " - " + status;
            tray.Text = tip.Length > 63 ? tip.Substring(0, 63) : tip;
        }

        protected override void ExitThreadCore()
        {
            mainTimer.Stop();
            waterTimer.Stop();
            updateTimer.Stop();
            if (overlay != null) overlay.Abort();
            power.Dispose();
            tray.Visible = false;
            tray.Dispose();
            base.ExitThreadCore();
        }
    }

    // ------------------------------------------------------------------ update signatures
    // Releases are signed on the owner's PC with a private key that never goes to GitHub (sign.ps1).
    // The app carries only the public key, so even someone controlling the GitHub account
    // cannot push an update that installs itself. Empty key = auto-update off (notify only).
    static class Signing
    {
        // Filled in by newkey.ps1. Public half only: safe to publish.
        const string PublicKey = "<RSAKeyValue><Modulus>nQ9Ox+UD34podFqD65RLst010F6d7OMcJYsKp0DmP1ihEWR9GfSl5ORRMGjI4tl9EP6EvAWencmUR+ADRqO2ogeZZa+5klejJfn9b3TEjM8VMCLOpH0pzDUgfAsAt0RVKVgT5UrxY22Ouj83SPwyUSkcH3jGVlrXorGWsR0Jfl90TLN6MYWz3V0Wu3g8C/8Y3TdlnYMQN//ot/SvKVJOQbl2T8MiCy46vflVnjN1QXXywEfO4K96tCbWu5e/w1jSOktNToF5HuIx0q6TgmRYwwEYi/LtFdUJGqizy80JwZsxADmETvBZMsJIoANK5wolUUlxi88rahDwAB9suFBdMysBWNx3rQQKnwNOeR1iYLtpwwDorXAey54/kt62vfil3I5Tl6f/DvpcX/Gib4IT2L44UCwdKdXEuiVHQqsD7lAq8AgSIIfqrctH5k04F6n74GJ4hgpvGLVdMDOyYU5I/S5o2p051Df82DI5dcGqMWayD2vEfMhPPzl4hyEnTISZ</Modulus><Exponent>AQAB</Exponent></RSAKeyValue>";

        public static bool Enabled { get { return PublicKey.Length > 0; } }

        public static bool Verify(byte[] data, string signatureBase64)
        {
            try
            {
                byte[] sig = Convert.FromBase64String(signatureBase64.Trim());
                // Provider type 24 (RSA + AES) is needed for SHA-256 signatures on .NET Framework.
                using (var rsa = new System.Security.Cryptography.RSACryptoServiceProvider(
                           new System.Security.Cryptography.CspParameters(24)))
                {
                    rsa.PersistKeyInCsp = false;
                    rsa.FromXmlString(PublicKey);
                    return rsa.VerifyData(data, "SHA256", sig);
                }
            }
            catch { return false; }
        }
    }

    // ------------------------------------------------------------------ install + updates (GitHub Releases)
    // The app lives in %LOCALAPPDATA%\OwlBreak so it can always replace itself without admin rights.
    // Once a day it asks GitHub for the latest release. With auto-update on it downloads the new exe
    // next to itself (OwlBreak.new), checks it, and swaps it in after the current break.
    static class Updater
    {
        public const string Repo = "divyanshurai27/OwlBreak";   // GitHub "user/repo" that hosts the releases
        public static string Page { get { return "https://github.com/" + Repo + "/releases/latest"; } }
        public static bool Configured { get { return !Repo.StartsWith("OWNER/"); } }

        // Version comes from [assembly: AssemblyVersion] below, shown as "1.0" / "1.2.3".
        public static string Version { get { return Short(typeof(Updater).Assembly.GetName().Version); } }

        public static readonly string InstallDir = Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "OwlBreak");
        public static string InstallExe { get { return Path.Combine(InstallDir, "OwlBreak.exe"); } }
        static string NewExe { get { return Path.Combine(Paths.AppDir, "OwlBreak.new"); } }
        static string OldExe { get { return Path.Combine(Paths.AppDir, "OwlBreak.old"); } }

        static string Short(System.Version v)
        {
            if (v.Revision > 0) return v.ToString(4);
            if (v.Build > 0) return v.ToString(3);
            return v.ToString(2);
        }
        static System.Version Parse(string s)
        {
            System.Version v;
            if (!s.Contains(".")) s += ".0";
            return System.Version.TryParse(s.Trim('.'), out v) ? v : null;
        }

        // ---- first run from anywhere else: copy into the install folder and start from there.
        // Returns true if this process should exit (the installed copy is taking over).
        public static bool InstallIfNeeded()
        {
            try
            {
                string me = Path.GetFullPath(Application.ExecutablePath);
                if (string.Equals(me, Path.GetFullPath(InstallExe), StringComparison.OrdinalIgnoreCase)) return false;
                Directory.CreateDirectory(InstallDir);
                try { File.Copy(me, InstallExe, true); }
                catch { if (!File.Exists(InstallExe)) return false; }   // locked = installed copy is running
                Process.Start(InstallExe);
                return true;
            }
            catch { return false; }   // can't install: just run from where we are
        }

        // ---- start of every run: tidy up after an update.
        public static void Cleanup()
        {
            for (int i = 0; i < 10; i++)
            {
                try { if (File.Exists(OldExe)) File.Delete(OldExe); break; }
                catch { Thread.Sleep(300); }   // old process may still be closing
            }
            try { if (File.Exists(NewExe)) File.Delete(NewExe); } catch { }
        }

        // ---- daily check, on a worker thread.
        // onNewer(version, downloaded): downloaded = the new exe is ready to swap in.
        public static void CheckAsync(bool download, Action<string, bool> onNewer)
        {
            if (!Configured) return;
            var t = new Thread(() =>
            {
                try
                {
                    System.Net.ServicePointManager.SecurityProtocol |= (System.Net.SecurityProtocolType)3072; // TLS 1.2
                    using (var wc = new System.Net.WebClient())
                    {
                        wc.Headers.Add("User-Agent", "OwlBreak");
                        wc.Headers.Add("Accept", "application/vnd.github+json");
                        string json = wc.DownloadString("https://api.github.com/repos/" + Repo + "/releases/latest");
                        var tag = System.Text.RegularExpressions.Regex.Match(json, @"""tag_name""\s*:\s*""v?([0-9.]+)""");
                        if (!tag.Success) return;
                        var latest = Parse(tag.Groups[1].Value);
                        var mine = typeof(Updater).Assembly.GetName().Version;
                        if (latest == null || latest <= mine) return;

                        bool ready = false;
                        string exeUrl = Asset(json, "OwlBreak.exe"), sigUrl = Asset(json, "OwlBreak.exe.sig");
                        if (download && Signing.Enabled && exeUrl != null && sigUrl != null)
                        {
                            try
                            {
                                if (File.Exists(NewExe)) File.Delete(NewExe);
                                wc.Headers.Remove("Accept");
                                byte[] exe = wc.DownloadData(exeUrl);
                                string sig = wc.DownloadString(sigUrl);
                                // Only a file signed with the owner's private key is ever installed.
                                if (Signing.Verify(exe, sig))
                                {
                                    File.WriteAllBytes(NewExe, exe);
                                    ready = Valid(NewExe, latest);
                                    if (!ready) File.Delete(NewExe);
                                }
                            }
                            catch { try { File.Delete(NewExe); } catch { } }
                        }
                        onNewer(Short(latest), ready);
                    }
                }
                catch { }   // offline, rate-limited, no release yet: try again tomorrow
            });
            t.IsBackground = true;
            t.Start();
        }

        // Download link of a release file, accepted only from this repo's own GitHub release downloads.
        static string Asset(string json, string name)
        {
            string prefix = "https://github.com/" + Repo + "/releases/download/";
            foreach (System.Text.RegularExpressions.Match m in System.Text.RegularExpressions.Regex.Matches(json,
                         @"""browser_download_url""\s*:\s*""([^""]+)"""))
            {
                string url = m.Groups[1].Value;
                if (url.StartsWith(prefix, StringComparison.Ordinal) && url.EndsWith("/" + name, StringComparison.Ordinal))
                    return url;
            }
            return null;
        }

        // A real OwlBreak build of at least the advertised version, not a broken or partial file.
        static bool Valid(string file, System.Version expected)
        {
            try
            {
                if (new FileInfo(file).Length < 20 * 1024) return false;
                var name = System.Reflection.AssemblyName.GetAssemblyName(file);
                return name.Name == "OwlBreak" && name.Version >= expected;
            }
            catch { return false; }
        }

        // ---- swap the files and restart. Returns false (and leaves everything as it was) on failure.
        public static bool ApplyAndRestart()
        {
            string exe = Application.ExecutablePath;
            try
            {
                if (!File.Exists(NewExe)) return false;
                if (File.Exists(OldExe)) File.Delete(OldExe);
                File.Move(exe, OldExe);   // allowed while running
                try { File.Move(NewExe, exe); }
                catch { File.Move(OldExe, exe); return false; }
                try { Process.Start(exe, "--updated"); }
                catch
                {   // new one won't start: put the old one back
                    try { File.Delete(exe); File.Move(OldExe, exe); } catch { }
                    return false;
                }
                return true;
            }
            catch { return false; }
        }
    }

    // ------------------------------------------------------------------ screen on/off, lock, sleep
    class PowerWatcher : NativeWindow, IDisposable
    {
        public event Action<bool> DisplayChanged, LockChanged, SuspendChanged;
        static Guid DisplayState = new Guid("6fe69556-704a-47a0-8f24-c28d936fda47"); // GUID_CONSOLE_DISPLAY_STATE
        readonly IntPtr hPower;

        [DllImport("user32.dll")] static extern IntPtr RegisterPowerSettingNotification(IntPtr h, ref Guid g, int flags);
        [DllImport("user32.dll")] static extern bool UnregisterPowerSettingNotification(IntPtr h);
        [DllImport("wtsapi32.dll")] static extern bool WTSRegisterSessionNotification(IntPtr h, int flags);
        [DllImport("wtsapi32.dll")] static extern bool WTSUnRegisterSessionNotification(IntPtr h);

        public PowerWatcher()
        {
            CreateHandle(new CreateParams());
            hPower = RegisterPowerSettingNotification(Handle, ref DisplayState, 0);
            WTSRegisterSessionNotification(Handle, 0);
        }

        protected override void WndProc(ref Message m)
        {
            if (m.Msg == 0x0218) // WM_POWERBROADCAST
            {
                int wp = m.WParam.ToInt32();
                if (wp == 0x8013 && m.LParam != IntPtr.Zero) // PBT_POWERSETTINGCHANGE
                {
                    var g = (Guid)Marshal.PtrToStructure(m.LParam, typeof(Guid));
                    if (g == DisplayState) Raise(DisplayChanged, Marshal.ReadInt32(m.LParam, 20) != 0); // 0 off, 1 on, 2 dim
                }
                else if (wp == 0x4) Raise(SuspendChanged, true);                 // PBT_APMSUSPEND
                else if (wp == 0x7 || wp == 0x12) Raise(SuspendChanged, false);  // resume
            }
            else if (m.Msg == 0x02B1) // WM_WTSSESSION_CHANGE
            {
                int wp = m.WParam.ToInt32();
                if (wp == 7) Raise(LockChanged, true);
                else if (wp == 8) Raise(LockChanged, false);
            }
            base.WndProc(ref m);
        }

        static void Raise(Action<bool> a, bool v) { if (a != null) a(v); }

        public void Dispose()
        {
            if (hPower != IntPtr.Zero) UnregisterPowerSettingNotification(hPower);
            WTSUnRegisterSessionNotification(Handle);
            DestroyHandle();
        }
    }

    static class Native
    {
        [DllImport("shell32.dll")] static extern int SHQueryUserNotificationState(out int state);
        // 3 = full-screen Direct3D app (games), 4 = presentation mode
        public static bool FullscreenBusy()
        {
            try { int s; if (SHQueryUserNotificationState(out s) == 0) return s == 3 || s == 4; } catch { }
            return false;
        }
    }

    // ------------------------------------------------------------------ break count
    class Stats
    {
        readonly string file = Path.Combine(Paths.Data, "stats.txt");
        string day; int today, total;

        public Stats()
        {
            try
            {
                string[] p = File.ReadAllText(file).Trim().Split('|');
                day = p[0]; today = int.Parse(p[1]); total = int.Parse(p[2]);
            }
            catch { day = Now(); }
        }
        static string Now() { return DateTime.Now.ToString("yyyy-MM-dd"); }
        void Roll() { if (day != Now()) { day = Now(); today = 0; } }
        public int Today { get { Roll(); return today; } }
        public int Total { get { return total; } }
        public void Add()
        {
            Roll(); today++; total++;
            History[day] = today;
            try
            {
                Directory.CreateDirectory(Paths.Data);
                File.WriteAllText(file, day + "|" + today + "|" + total);
                var lines = new List<string>();
                foreach (var kv in History)
                    if (DateTime.ParseExact(kv.Key, "yyyy-MM-dd", CultureInfo.InvariantCulture) > DateTime.Today.AddDays(-400))
                        lines.Add(kv.Key + "|" + kv.Value);
                File.WriteAllLines(histFile, lines.ToArray());
            }
            catch { }
        }

        // ---- per-day history for streak and weekly total
        readonly string histFile = Path.Combine(Paths.Data, "history.txt");
        Dictionary<string, int> history;
        Dictionary<string, int> History
        {
            get
            {
                if (history == null)
                {
                    history = new Dictionary<string, int>();
                    try
                    {
                        foreach (string line in File.ReadAllLines(histFile))
                        {
                            string[] p = line.Split('|'); int n;
                            if (p.Length == 2 && int.TryParse(p[1], out n)) history[p[0]] = n;
                        }
                    }
                    catch { }
                    if (Today > 0) history[day] = today;   // carry over today's count from older versions
                }
                return history;
            }
        }
        int On(DateTime d) { int n; return History.TryGetValue(d.ToString("yyyy-MM-dd"), out n) ? n : 0; }

        // Days in a row with at least one break; today counts once you take one, and doesn't break the streak before that.
        public int Streak
        {
            get
            {
                DateTime d = DateTime.Today;
                if (On(d) == 0) d = d.AddDays(-1);
                int s = 0;
                while (On(d) > 0) { s++; d = d.AddDays(-1); }
                return s;
            }
        }
        public int Week { get { int sum = 0; for (int i = 0; i < 7; i++) sum += On(DateTime.Today.AddDays(-i)); return sum; } }
    }

    // ------------------------------------------------------------------ is a video call on? (camera or mic in use)
    static class CallDetector
    {
        const string Root = @"Software\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\";

        public static bool InUse() { return MicActive() || InUse("webcam") || InUse("microphone"); }

        // Asks the audio system whether any app is recording from a microphone right now.
        // Newer Windows builds stopped updating the registry record below, so this is the main check.
        // A muted call still counts: the call app keeps the microphone open while muted.
        static bool MicActive()
        {
            try
            {
                var en = (IMMDeviceEnumerator)new MMDeviceEnumerator();
                IMMDeviceCollection col;
                if (en.EnumAudioEndpoints(1 /* capture */, 1 /* active */, out col) != 0) return false;
                int n; col.GetCount(out n);
                Guid iid = typeof(IAudioSessionManager2).GUID;
                int me = Process.GetCurrentProcess().Id;
                for (int i = 0; i < n; i++)
                {
                    IMMDevice dev; object o; IAudioSessionEnumerator se; int c;
                    if (col.Item(i, out dev) != 0 || dev.Activate(ref iid, 23, IntPtr.Zero, out o) != 0) continue;
                    if (((IAudioSessionManager2)o).GetSessionEnumerator(out se) != 0) continue;
                    se.GetCount(out c);
                    for (int j = 0; j < c; j++)
                    {
                        IAudioSessionControl2 s; int state, pid;
                        if (se.GetSession(j, out s) != 0) continue;
                        s.GetState(out state); s.GetProcessId(out pid);
                        if (state == 1 /* active */ && pid != 0 && pid != me) return true;
                    }
                }
            }
            catch { }
            return false;
        }

        [ComImport, Guid("BCDE0395-E52F-467C-8E3D-C4579291692E")] class MMDeviceEnumerator { }

        [ComImport, Guid("A95664D2-9614-4F35-A746-DE8DB63617E6"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
        interface IMMDeviceEnumerator { [PreserveSig] int EnumAudioEndpoints(int dataFlow, int stateMask, out IMMDeviceCollection devices); }

        [ComImport, Guid("0BD7A1BE-7A1A-44DB-8397-CC5392387B5E"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
        interface IMMDeviceCollection
        {
            [PreserveSig] int GetCount(out int count);
            [PreserveSig] int Item(int index, out IMMDevice device);
        }

        [ComImport, Guid("D666063F-1587-4E43-81F1-B948E807363F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
        interface IMMDevice { [PreserveSig] int Activate(ref Guid iid, int clsCtx, IntPtr p, [MarshalAs(UnmanagedType.IUnknown)] out object o); }

        [ComImport, Guid("77AA99A0-1BD6-484F-8BC7-2C654C9A9B6F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
        interface IAudioSessionManager2
        {
            [PreserveSig] int GetAudioSessionControl(IntPtr a, int b, out IntPtr c);
            [PreserveSig] int GetSimpleAudioVolume(IntPtr a, int b, out IntPtr c);
            [PreserveSig] int GetSessionEnumerator(out IAudioSessionEnumerator e);
        }

        [ComImport, Guid("E2F5BB11-0570-40CA-ACDD-3AA01277DEE8"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
        interface IAudioSessionEnumerator
        {
            [PreserveSig] int GetCount(out int count);
            [PreserveSig] int GetSession(int index, out IAudioSessionControl2 s);
        }

        [ComImport, Guid("BFB7FF88-7239-4FC9-8FA2-07C950BE9C6D"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
        interface IAudioSessionControl2
        {
            [PreserveSig] int GetState(out int state);
            [PreserveSig] int GetDisplayName(out IntPtr a);
            [PreserveSig] int SetDisplayName(IntPtr a, IntPtr b);
            [PreserveSig] int GetIconPath(out IntPtr a);
            [PreserveSig] int SetIconPath(IntPtr a, IntPtr b);
            [PreserveSig] int GetGroupingParam(out Guid g);
            [PreserveSig] int SetGroupingParam(IntPtr a, IntPtr b);
            [PreserveSig] int RegisterAudioSessionNotification(IntPtr a);
            [PreserveSig] int UnregisterAudioSessionNotification(IntPtr a);
            [PreserveSig] int GetSessionIdentifier(out IntPtr a);
            [PreserveSig] int GetSessionInstanceIdentifier(out IntPtr a);
            [PreserveSig] int GetProcessId(out int pid);
        }

        static bool InUse(string device)
        {
            try { using (var k = Registry.CurrentUser.OpenSubKey(Root + device)) return k != null && Scan(k); }
            catch { return false; }
        }

        // Windows records start/stop times per app; an app with a start time and no stop time is using the device now.
        static bool Scan(RegistryKey key)
        {
            foreach (string name in key.GetSubKeyNames())
                using (var sub = key.OpenSubKey(name))
                {
                    if (sub == null) continue;
                    if (name == "NonPackaged") { if (Scan(sub)) return true; continue; }
                    object start = sub.GetValue("LastUsedTimeStart"), stop = sub.GetValue("LastUsedTimeStop");
                    if (start is long && (long)start != 0 && stop is long && (long)stop == 0) return true;
                }
            return false;
        }
    }

    // ------------------------------------------------------------------ soft "hoo hoo", made in code (no sound file)
    static class Hoot
    {
        static byte[] wav;

        public static void Play()
        {
            try
            {
                if (wav == null) wav = Make();
                new System.Media.SoundPlayer(new MemoryStream(wav)).Play();   // async, returns at once
            }
            catch { }
        }

        static byte[] Make()
        {
            const int rate = 22050;
            var samples = new List<short>();
            Tone(samples, rate, 0.32, 430, 390);
            for (int i = 0; i < rate * 0.12; i++) samples.Add(0);
            Tone(samples, rate, 0.50, 410, 340);

            using (var ms = new MemoryStream())
            using (var w = new BinaryWriter(ms))
            {
                int bytes = samples.Count * 2;
                w.Write(new[] { 'R', 'I', 'F', 'F' }); w.Write(36 + bytes); w.Write(new[] { 'W', 'A', 'V', 'E' });
                w.Write(new[] { 'f', 'm', 't', ' ' }); w.Write(16); w.Write((short)1); w.Write((short)1);
                w.Write(rate); w.Write(rate * 2); w.Write((short)2); w.Write((short)16);
                w.Write(new[] { 'd', 'a', 't', 'a' }); w.Write(bytes);
                foreach (short s in samples) w.Write(s);
                return ms.ToArray();
            }
        }

        // A soft owl-like hoot: gliding pitch, slight vibrato, smooth fade in/out.
        static void Tone(List<short> outp, int rate, double secs, double f0, double f1)
        {
            int n = (int)(rate * secs);
            double phase = 0;
            for (int i = 0; i < n; i++)
            {
                double p = (double)i / n;
                double f = f0 + (f1 - f0) * p + 6 * Math.Sin(2 * Math.PI * 5.5 * i / rate);
                phase += 2 * Math.PI * f / rate;
                double env = Math.Sin(Math.PI * Math.Min(1, p * 1.6)) * (1 - p * 0.3);
                if (p > 0.6) env *= (1 - p) / 0.4;
                double v = (Math.Sin(phase) + 0.25 * Math.Sin(2 * phase)) * env * 0.30;
                outp.Add((short)(v * short.MaxValue));
            }
        }
    }

    // ------------------------------------------------------------------ full screen or small popup
    static class Settings
    {
        // ---- simple key=value settings
        static readonly string ini = Path.Combine(Paths.Data, "settings.ini");
        static Dictionary<string, string> vals;
        static string Get(string k, string d)
        {
            if (vals == null)
            {
                vals = new Dictionary<string, string>();
                try
                {
                    foreach (string line in File.ReadAllLines(ini))
                    {
                        int i = line.IndexOf('=');
                        if (i > 0) vals[line.Substring(0, i)] = line.Substring(i + 1);
                    }
                }
                catch { }
            }
            string v; return vals.TryGetValue(k, out v) ? v : d;
        }
        static void Put(string k, string v)
        {
            Get(k, null); vals[k] = v;
            try
            {
                Directory.CreateDirectory(Paths.Data);
                var lines = new List<string>();
                foreach (var kv in vals) lines.Add(kv.Key + "=" + kv.Value);
                File.WriteAllLines(ini, lines.ToArray());
            }
            catch { }
        }
        static bool Flag(string k, bool d) { return Get(k, d ? "1" : "0") == "1"; }
        static void SetFlag(string k, bool v) { Put(k, v ? "1" : "0"); }

        public static bool AutoUpdate { get { return Flag("autoupdate", true); } set { SetFlag("autoupdate", value); } }
        public static bool UpdateNote { get { return Flag("updatenote", true); } set { SetFlag("updatenote", value); } }

        public static DateTime LastUpdateCheck
        {
            get { long v; return long.TryParse(Get("updatecheck", "0"), out v) ? new DateTime(v) : DateTime.MinValue; }
            set { Put("updatecheck", value.Ticks.ToString()); }
        }
        public static string NotifiedVersion { get { return Get("updatenotified", ""); } set { Put("updatenotified", value); } }

        public static int IntervalMin
        {
            get { int v; return int.TryParse(Get("interval", "20"), out v) && v > 0 ? v : 20; }
            set { Put("interval", value.ToString()); }
        }
        public static bool PauseInCalls { get { return Flag("calls", true); } set { SetFlag("calls", value); } }
        public static bool WorkHoursOnly { get { return Flag("workhours", false); } set { SetFlag("workhours", value); } }
        public static bool Sound { get { return Flag("sound", false); } set { SetFlag("sound", value); } }

        // Water break: on for new users; people updating from an older version find it off in Settings.
        public static bool HasWater { get { return Get("water", null) != null; } }
        public static bool Water { get { return Flag("water", true); } set { SetFlag("water", value); } }
        public static int WaterEvery
        {
            get { int v; return int.TryParse(Get("waterevery", "60"), out v) && v > 0 ? v : 60; }
            set { Put("waterevery", value.ToString()); }
        }
        public static int WaterGoal
        {
            get { int v; return int.TryParse(Get("watergoal", "8"), out v) && v > 0 && v <= 20 ? v : 8; }
            set { Put("watergoal", value.ToString()); }
        }

        // Work hours, whole hours 0–23. Default 9 AM to 7 PM. Start after end means overnight (e.g. 10 PM – 6 AM).
        public static int WorkStart { get { return Hour("workstart", 9); } set { Put("workstart", value.ToString()); } }
        public static int WorkEnd { get { return Hour("workend", 19); } set { Put("workend", value.ToString()); } }
        static int Hour(string k, int d) { int v; return int.TryParse(Get(k, d.ToString()), out v) && v >= 0 && v < 24 ? v : d; }

        public static bool InWorkHours(DateTime t)
        {
            int s = WorkStart, e = WorkEnd, h = t.Hour;
            if (s == e) return true;                       // same hour = all day
            return s < e ? h >= s && h < e : h >= s || h < e;
        }
        public static DateTime NextWorkStart(DateTime t)
        {
            DateTime start = t.Date.AddHours(WorkStart);
            return t < start ? start : start.AddDays(1);
        }
        public static string HourLabel(int h) { return new DateTime(2000, 1, 1, h, 0, 0).ToString("h tt", CultureInfo.InvariantCulture); }

        // ---- break style (kept in its own file for older versions)
        static readonly string file = Path.Combine(Paths.Data, "style.txt");
        public static bool HasStyle { get { return File.Exists(file); } }
        public static bool Compact
        {
            get { try { return File.ReadAllText(file).Trim() == "small"; } catch { return false; } }
            set { try { Directory.CreateDirectory(Paths.Data); File.WriteAllText(file, value ? "small" : "full"); } catch { } }
        }
    }

    // A user-chosen GIF/PNG, copied into the app's data folder so the original can be moved or deleted.
    static class CustomOwl
    {
        public static string Path
        {
            get
            {
                foreach (string ext in new[] { ".gif", ".png" })
                {
                    string p = System.IO.Path.Combine(Paths.Data, "custom" + ext);
                    if (File.Exists(p)) return p;
                }
                return null;
            }
        }

        public static void Pick()
        {
            using (var dlg = new OpenFileDialog
            {
                Title = L.T(S.PickTitle),
                Filter = "GIF / PNG (*.gif;*.png)|*.gif;*.png"
            })
            {
                if (dlg.ShowDialog() != DialogResult.OK) return;
                try { using (Image.FromFile(dlg.FileName)) { } }
                catch { MessageBox.Show(L.T(S.PickBad), "OwlBreak"); return; }
                Reset();
                Directory.CreateDirectory(Paths.Data);
                File.Copy(dlg.FileName, System.IO.Path.Combine(Paths.Data, "custom" + System.IO.Path.GetExtension(dlg.FileName).ToLowerInvariant()));
                MessageBox.Show(L.T(S.PickOk), "OwlBreak");
            }
        }

        public static void Reset()
        {
            foreach (string ext in new[] { ".gif", ".png" })
                try { File.Delete(System.IO.Path.Combine(Paths.Data, "custom" + ext)); } catch { }
        }
    }

    // Asked once on first launch; can be changed later from the tray menu.
    static class StyleChooser
    {
        public static bool Ask()
        {
            using (var f = new Form())
            {
                float k; using (var g = f.CreateGraphics()) k = g.DpiX / 96f;
                f.Text = "OwlBreak";
                f.Icon = Art.TrayIcon();
                f.FormBorderStyle = FormBorderStyle.FixedDialog;
                f.MaximizeBox = f.MinimizeBox = false;
                f.StartPosition = FormStartPosition.CenterScreen;
                f.ClientSize = new Size((int)(420 * k), (int)(190 * k));
                f.Font = new Font(L.Font, 10f);
                f.TopMost = true;

                var label = new Label
                {
                    Text = L.T(S.Ask),
                    Bounds = new Rectangle((int)(20 * k), (int)(16 * k), (int)(380 * k), (int)(80 * k))
                };
                bool compact = false;
                var full = new Button { Text = L.T(S.Full), Bounds = new Rectangle((int)(20 * k), (int)(110 * k), (int)(180 * k), (int)(56 * k)) };
                var small = new Button { Text = L.T(S.Small), Bounds = new Rectangle((int)(220 * k), (int)(110 * k), (int)(180 * k), (int)(56 * k)) };
                full.Click += delegate { compact = false; f.Close(); };
                small.Click += delegate { compact = true; f.Close(); };
                f.Controls.AddRange(new Control[] { label, full, small });
                f.ShowDialog();
                return compact;
            }
        }
    }

    // ------------------------------------------------------------------ start with Windows
    static class Startup
    {
        const string RunKey = @"Software\Microsoft\Windows\CurrentVersion\Run", Name = "OwlBreak";

        public static bool IsEnabled
        {
            get { using (var k = Registry.CurrentUser.OpenSubKey(RunKey)) return k != null && k.GetValue(Name) != null; }
        }

        public static void Set(bool on)
        {
            try
            {
                using (var k = Registry.CurrentUser.CreateSubKey(RunKey))
                {
                    if (on) k.SetValue(Name, "\"" + Application.ExecutablePath + "\"");
                    else k.DeleteValue(Name, false);
                }
            }
            catch { }
        }

        // First launch turns autostart on. Later launches refresh the path in case the exe moved.
        public static bool FirstRunSetup()
        {
            string marker = Path.Combine(Paths.Data, "setup-done");
            if (!File.Exists(marker))
            {
                Set(true);
                try { Directory.CreateDirectory(Paths.Data); File.WriteAllText(marker, "1"); } catch { }
                return true;
            }
            if (IsEnabled) Set(true);
            return false;
        }
    }

    // ------------------------------------------------------------------ the break window
    class Overlay : Form
    {
        public const int Done = 0, Skipped = 1, Snoozed = 2;
        public event Action<int> Finished;
        readonly IBreakScene scene;
        readonly Stopwatch sw = new Stopwatch();
        readonly System.Windows.Forms.Timer anim = new System.Windows.Forms.Timer { Interval = 33 };
        readonly bool compact;
        readonly Color clear;   // background colour of each frame
        Bitmap frame;
        bool done;

        // ---- per-pixel transparent window (UpdateLayeredWindow)
        [StructLayout(LayoutKind.Sequential)] struct PT { public int X, Y; public PT(int x, int y) { X = x; Y = y; } }
        [StructLayout(LayoutKind.Sequential)] struct SZ { public int W, H; public SZ(int w, int h) { W = w; H = h; } }
        [StructLayout(LayoutKind.Sequential, Pack = 1)] struct BLEND { public byte Op, Flags, Alpha, Format; }
        [DllImport("user32.dll")] static extern bool UpdateLayeredWindow(IntPtr hwnd, IntPtr hdcDst, ref PT dst, ref SZ size, IntPtr hdcSrc, ref PT src, int key, ref BLEND blend, int flags);
        [DllImport("user32.dll")] static extern IntPtr GetDC(IntPtr h);
        [DllImport("user32.dll")] static extern int ReleaseDC(IntPtr h, IntPtr dc);
        [DllImport("gdi32.dll")] static extern IntPtr CreateCompatibleDC(IntPtr dc);
        [DllImport("gdi32.dll")] static extern bool DeleteDC(IntPtr dc);
        [DllImport("gdi32.dll")] static extern IntPtr SelectObject(IntPtr dc, IntPtr obj);
        [DllImport("gdi32.dll")] static extern bool DeleteObject(IntPtr obj);

        public Overlay(bool compact, int minutes) : this(compact, (area, small) => new Scene(area, small, minutes)) { }

        // make: builds what to play for the given area (full screen or popup).
        public Overlay(bool compact, Func<Rectangle, bool, IBreakScene> make)
        {
            this.compact = compact;
            // Small popup: fully see-through, clicks pass through empty areas.
            // Full screen: looks see-through (alpha 1/255) but still catches clicks during the break.
            clear = Color.FromArgb(compact ? 0 : 1, 0, 0, 0);
            anim.Interval = compact ? 33 : 40;
            FormBorderStyle = FormBorderStyle.None;
            ShowInTaskbar = false;
            TopMost = true;
            StartPosition = FormStartPosition.Manual;
            KeyPreview = true;
            if (compact)
            {
                // small card in the bottom-right corner, above the taskbar
                float k; using (var g = Graphics.FromHwnd(IntPtr.Zero)) k = g.DpiX / 96f;   // not CreateGraphics: that creates the window too early
                Rectangle wa = Screen.PrimaryScreen.WorkingArea;
                int w = (int)(340 * k), h = (int)(250 * k), m = (int)(16 * k);
                Bounds = new Rectangle(wa.Right - w - m, wa.Bottom - h - m, w, h);
                scene = make(new Rectangle(0, 0, w, h), true);
            }
            else
            {
                Rectangle v = SystemInformation.VirtualScreen, p = Screen.PrimaryScreen.Bounds;
                Bounds = v;
                scene = make(new Rectangle(p.X - v.X, p.Y - v.Y, p.Width, p.Height), false);
            }
            anim.Tick += OnAnim;
        }

        // The small popup never takes keyboard focus, so typing is not interrupted.
        protected override bool ShowWithoutActivation { get { return compact; } }
        protected override CreateParams CreateParams
        {
            get
            {
                var cp = base.CreateParams;
                cp.ExStyle |= 0x80 | 0x80000;                // WS_EX_TOOLWINDOW (not in Alt+Tab) | WS_EX_LAYERED
                if (compact) cp.ExStyle |= 0x08000000;       // WS_EX_NOACTIVATE
                return cp;
            }
        }

        public void Play()
        {
            frame = new Bitmap(Width, Height, PixelFormat.Format32bppArgb);
            if (!IsHandleCreated) CreateHandle();
            Render(0);
            Show();
            if (!compact) Activate();
            sw.Start();
            anim.Start();
        }
        public void Abort() { End(Skipped); }

        void OnAnim(object sender, EventArgs e)
        {
            double t = sw.Elapsed.TotalSeconds;
            if (t >= scene.Duration) { End(scene.EndResult); return; }
            Render(t);
        }

        void Render(double t)
        {
            double fade = Math.Max(0, Math.Min(1, Math.Min(t / 0.5, (scene.Duration - t) / 0.6)));
            using (var g = Graphics.FromImage(frame)) { g.Clear(clear); scene.Draw(g, t); }

            IntPtr screen = GetDC(IntPtr.Zero), mem = CreateCompatibleDC(screen);
            IntPtr bmp = frame.GetHbitmap(Color.FromArgb(0)), old = SelectObject(mem, bmp);
            try
            {
                var dst = new PT(Left, Top); var src = new PT(0, 0); var size = new SZ(frame.Width, frame.Height);
                var blend = new BLEND { Op = 0, Flags = 0, Alpha = (byte)(255 * fade), Format = 1 }; // AC_SRC_ALPHA
                UpdateLayeredWindow(Handle, screen, ref dst, ref size, mem, ref src, 0, ref blend, 2);     // ULW_ALPHA
            }
            finally
            {
                SelectObject(mem, old); DeleteObject(bmp); DeleteDC(mem); ReleaseDC(IntPtr.Zero, screen);
            }
        }

        // Drawing goes through UpdateLayeredWindow, not WM_PAINT.
        protected override void OnPaintBackground(PaintEventArgs e) { }
        protected override void OnPaint(PaintEventArgs e) { }

        protected override void OnKeyDown(KeyEventArgs e)
        {
            if (e.KeyCode == Keys.Escape) End(Skipped);
            base.OnKeyDown(e);
        }

        protected override void OnMouseClick(MouseEventArgs e)
        {
            int r = scene.Hit(e.Location, sw.Elapsed.TotalSeconds);
            if (r >= 0) End(r);
            base.OnMouseClick(e);
        }

        protected override void OnFormClosed(FormClosedEventArgs e)
        {
            base.OnFormClosed(e);
            if (!done) { done = true; anim.Stop(); if (Finished != null) Finished(Skipped); }
            scene.Dispose();
            if (frame != null) frame.Dispose();
        }

        void End(int result)
        {
            if (done) return;
            done = true;
            anim.Stop();
            Close();
            if (Finished != null) Finished(result);
        }
    }

    // ------------------------------------------------------------------ what the break looks like
    class Scene : IBreakScene
    {
        public const double Length = 20.0;
        public double Duration { get { return Length; } }
        public int EndResult { get { return Overlay.Done; } }
        public int Hit(Point p, double t)
        {
            if (SkipRect.Contains(p)) return Overlay.Skipped;
            if (SnoozeRect.Contains(p)) return Overlay.Snoozed;
            return -1;
        }
        public static readonly Color Bg = Color.FromArgb(11, 18, 32);
        static readonly Color Accent = Color.FromArgb(94, 200, 168), Muted = Color.FromArgb(150, 170, 185);

        public readonly Rectangle Area;
        public readonly RectangleF SkipRect, SnoozeRect;
        readonly PointF c;
        readonly float owlH, owlW, bigPx, smallPx, ax, ay;
        readonly Font big, small;
        readonly Image owl;
        readonly bool animated, compact;
        readonly string doneText;

        public Scene(Rectangle area, bool compact, int minutes)
        {
            Area = area;
            this.compact = compact;
            doneText = L.T(S.Done).Replace("20", minutes.ToString());
            owl = LoadOwl();
            animated = owl != null && ImageAnimator.CanAnimate(owl);
            if (animated) ImageAnimator.Animate(owl, delegate { });

            if (compact)
            {
                owlH = area.Height * 0.40f;
                ax = area.Width * 0.26f;
                ay = area.Height * 0.07f;
                bigPx = area.Height * 0.072f;
                smallPx = area.Height * 0.052f;
                c = new PointF(area.X + area.Width / 2f, area.Y + area.Height * 0.50f);
                float s = smallPx * 1.8f;
                SkipRect = new RectangleF(area.Right - s - smallPx * 0.4f, area.Y + smallPx * 0.4f, s, s);   // "×" corner button
                SnoozeRect = new RectangleF(area.X + smallPx * 0.4f, area.Y + smallPx * 0.4f, s * 1.5f, s);  // "+5" corner button
            }
            else
            {
                owlH = area.Height * 0.30f;
                ax = area.Width * 0.22f;   // how far the owl travels in the eye exercise
                ay = area.Height * 0.14f;
                bigPx = Math.Max(18, area.Height * 0.036f);
                smallPx = Math.Max(12, area.Height * 0.021f);
                c = new PointF(area.X + area.Width / 2f, area.Y + area.Height * 0.50f);
                // Skip and Snooze side by side, sized to the longer label
                float sw, sh = smallPx * 2.1f;
                using (var f = new Font(L.Font, smallPx, GraphicsUnit.Pixel))
                    sw = Math.Max(TextRenderer.MeasureText(L.T(S.Skip), f).Width, TextRenderer.MeasureText(L.T(S.Snooze), f).Width) + smallPx * 2;
                float y0 = area.Bottom - area.Height * 0.10f, gap = smallPx;
                SkipRect = new RectangleF(c.X - gap / 2 - sw, y0, sw, sh);
                SnoozeRect = new RectangleF(c.X + gap / 2, y0, sw, sh);
            }
            owlW = owl == null ? owlH : owlH * owl.Width / owl.Height;
            big = L.Font == "Segoe UI" ? new Font("Segoe UI Semibold", bigPx, GraphicsUnit.Pixel)
                                       : new Font(L.Font, bigPx, FontStyle.Bold, GraphicsUnit.Pixel);
            small = new Font(L.Font, smallPx, GraphicsUnit.Pixel);
        }

        // A custom GIF/PNG picked from the tray menu, else owl.gif/png next to the exe, else null (= built-in owl).
        static Image LoadOwl()
        {
            string custom = CustomOwl.Path;
            var candidates = new[] { custom, Path.Combine(Paths.AppDir, "owl.gif"), Path.Combine(Paths.AppDir, "owl.png") };
            foreach (string path in candidates)
            {
                if (path != null && File.Exists(path))
                {
                    try { return Image.FromStream(new MemoryStream(File.ReadAllBytes(path))); } catch { }
                }
            }
            return null;
        }

        public void Draw(Graphics g, double time)
        {
            float t = (float)time, left = (float)Math.Max(0, Length - time);
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.InterpolationMode = InterpolationMode.HighQualityBicubic;
            g.TextRenderingHint = TextRenderingHint.AntiAlias;   // grayscale AA: ClearType fringes on transparent windows

            // owl position: slide in, eye-exercise path, slide out
            float enter = t < 1.1f ? 1 - EaseOutBack(t / 1.1f) : 0;
            float exit = t > 19f ? EaseInBack(Clamp01((t - 19f) / 0.9f)) : 0;
            float px, py;
            OwlPath(t, out px, out py);
            float x = c.X + px * ax;
            float y = c.Y + py * ay + (enter * 0.65f + exit * 0.75f) * Area.Height + (float)Math.Sin(t * 2.6) * owlH * 0.015f;

            // blink phase: gentle squash so the owl "blinks" along with you
            float squash = 1;
            if (t >= 15.6f && t < 18f) { float u = (t - 15.6f) % 0.8f; squash = 1 - 0.08f * (u < 0.4f ? (float)Math.Sin(u / 0.4f * Math.PI) : 0); }

            float w = owlW * (2 - squash), h = owlH * squash;
            if (owl != null)
            {
                if (animated) ImageAnimator.UpdateFrames(owl);
                g.DrawImage(owl, x - w / 2, y - h / 2, w, h);
            }
            else
            {
                // built-in owl: looks where it is going, blinks, waves, happy eyes at the end
                float lx, ly;
                if (t >= 2.5f && t < 9.6f) { lx = px; ly = py; }
                else if (t >= 9.6f && t < 15.6f) { lx = 0.8f; ly = -0.6f; }
                else { lx = (float)Math.Sin(t * 1.3) * 0.2f; ly = 0.1f; }
                float lid = 0;
                foreach (float b in new[] { 1.6f, 6.2f, 11.5f, 13.8f })
                    if (t >= b && t < b + 0.24f) lid = (float)Math.Sin((t - b) / 0.24f * Math.PI);
                if (t >= 15.6f && t < 18f) { float u = (t - 15.6f) % 0.8f; lid = u < 0.5f ? (float)Math.Sin(u / 0.5f * Math.PI) : 0; }
                float wave = Math.Max(Clamp01((t - 0.4f) / 0.3f) * Clamp01((2.6f - t) / 0.3f),
                                      Clamp01((t - 18.2f) / 0.3f) * Clamp01((19.4f - t) / 0.3f));
                float wingR = -12 + wave * (-128 + (float)Math.Sin(t * 13) * 22);   // resting -12°, waving ~-140°
                float tilt = (t >= 2.5f && t < 9f) ? px * 8 : (float)Math.Sin(t * 1.7) * 2;

                var st = g.Save();
                g.TranslateTransform(x, y + h / 2);   // tilt around the feet
                g.RotateTransform(tilt);
                g.TranslateTransform(-w / 2, -h);
                g.ScaleTransform(w / 100f, h / 100f);
                Art.DrawOwl(g, lx, ly, lid, t >= 18f, 12, wingR);
                g.Restore(st);
            }

            if (t > 18f) DrawHeart(g, x + owlW * 0.42f, y - owlH * 0.45f - (t - 18f) * owlH * 0.06f,
                                   owlH * 0.16f * EaseOutBack(Clamp01((t - 18f) / 0.45f)));

            // text
            float alpha = Clamp01(t / 0.5f) * Clamp01(left / 0.5f);
            string title = t >= 18f ? doneText : L.T(t < 2.6f ? S.Hoo : t < 9f ? S.Follow : t < 15.6f ? S.Far : S.Blink);
            using (var sf = new StringFormat { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Center })
            using (var white = new SolidBrush(Color.FromArgb((int)(255 * alpha), Color.White)))
            using (var shadow = new SolidBrush(Color.FromArgb((int)(150 * alpha), Color.Black)))
            using (var plate = new SolidBrush(Color.FromArgb((int)(150 * alpha), Color.Black)))
            {
                // shrink the title if a language's sentence is too wide for the popup
                float maxW = compact ? Area.Width - 2 * (SnoozeRect.Width + smallPx * 0.8f) : Area.Width * 0.92f;   // keep clear of the × button
                float fit = Math.Min(1f, maxW / g.MeasureString(title, big).Width);
                using (var titleFont = new Font(big.FontFamily, bigPx * fit, big.Style, GraphicsUnit.Pixel))
                    Shadowed(g, title, titleFont, white, shadow, new RectangleF(Area.X, Area.Y + Area.Height * (compact ? 0.05f : 0.08f), Area.Width, bigPx * 1.8f), sf);

                // progress bar + seconds (dark track so it shows on light backgrounds too)
                float barW = Area.Width * (compact ? 0.6f : 0.24f), thick = smallPx * 0.3f;
                float barY = compact ? Area.Bottom - smallPx * 1.3f : SkipRect.Y - smallPx * 2.4f;
                using (var track = new Pen(Color.FromArgb((int)(130 * alpha), Color.Black), thick + 3) { StartCap = LineCap.Round, EndCap = LineCap.Round })
                    g.DrawLine(track, c.X - barW / 2, barY, c.X + barW / 2, barY);
                float done = barW * left / (float)Length;
                if (done > 1)
                    using (var bar = new Pen(Color.FromArgb((int)(255 * alpha), Accent), thick) { StartCap = LineCap.Round, EndCap = LineCap.Round })
                        g.DrawLine(bar, c.X - barW / 2, barY, c.X - barW / 2 + done, barY);
                Shadowed(g, Math.Ceiling(left) + " " + L.T(S.Sec), small, white, shadow, new RectangleF(Area.X, barY - smallPx * 2f, Area.Width, smallPx * 1.6f), sf);

                if (compact)
                {
                    // "+5" snooze pill (top-left) and round "×" close button (top-right)
                    using (var pill = new GraphicsPath())
                    {
                        float r = SnoozeRect.Height;
                        pill.AddArc(SnoozeRect.X, SnoozeRect.Y, r, r, 90, 180);
                        pill.AddArc(SnoozeRect.Right - r, SnoozeRect.Y, r, r, 270, 180);
                        pill.CloseFigure();
                        g.FillPath(plate, pill);
                    }
                    g.DrawString("+5", small, white, SnoozeRect, sf);
                    g.FillEllipse(plate, SkipRect);
                    using (var x2 = new Pen(Color.FromArgb((int)(230 * alpha), Color.White), smallPx * 0.12f) { StartCap = LineCap.Round, EndCap = LineCap.Round })
                    {
                        RectangleF r = RectangleF.Inflate(SkipRect, -SkipRect.Width * 0.32f, -SkipRect.Height * 0.32f);
                        g.DrawLine(x2, r.Left, r.Top, r.Right, r.Bottom);
                        g.DrawLine(x2, r.Right, r.Top, r.Left, r.Bottom);
                    }
                }
                else
                {
                    g.FillRectangle(plate, SkipRect);
                    g.DrawString(L.T(S.Skip), small, white, SkipRect, sf);
                    g.FillRectangle(plate, SnoozeRect);
                    g.DrawString(L.T(S.Snooze), small, white, SnoozeRect, sf);
                }
            }
        }

        // Text with a soft dark outline so it reads on any wallpaper or window.
        static void Shadowed(Graphics g, string text, Font font, Brush fg, Brush shadow, RectangleF r, StringFormat sf)
        {
            float d = Math.Max(1.5f, font.Size * 0.06f);
            foreach (var o in new[] { new PointF(-d, 0), new PointF(d, 0), new PointF(0, -d), new PointF(0, d), new PointF(d, d) })
                g.DrawString(text, font, shadow, new RectangleF(r.X + o.X, r.Y + o.Y, r.Width, r.Height), sf);
            g.DrawString(text, font, fg, r, sf);
        }

        // Owl offset in -1..1. 2.5–9 s: left, right, up, down, then 1.5 circles. Otherwise centred.
        static void OwlPath(float t, out float x, out float y)
        {
            x = 0; y = 0;
            if (t >= 2.5f && t < 9f)
            {
                float u = t - 2.5f;
                if (u < 0.8f) { Lerp2(0, 0, -1, 0, Ease(u / 0.8f), out x, out y); return; }
                if (u < 1.8f) { Lerp2(-1, 0, 1, 0, Ease(u - 0.8f), out x, out y); return; }
                if (u < 2.6f) { Lerp2(1, 0, 0, -1, Ease((u - 1.8f) / 0.8f), out x, out y); return; }
                if (u < 3.6f) { Lerp2(0, -1, 0, 1, Ease(u - 2.6f), out x, out y); return; }
                double a = Math.PI / 2 + (u - 3.6f) / 2.9f * Math.PI * 3;
                x = (float)Math.Cos(a); y = (float)Math.Sin(a);
                return;
            }
            if (t >= 9f && t < 9.6f) Lerp2(0, -1, 0, 0, Ease((t - 9f) / 0.6f), out x, out y);
        }

        static void DrawHeart(Graphics g, float cx, float cy, float size)
        {
            if (size < 1) return;
            float r = size / 4f;
            using (var b = new SolidBrush(Color.FromArgb(255, 96, 124)))
            {
                g.FillEllipse(b, cx - 2 * r, cy - r, 2 * r, 2 * r);
                g.FillEllipse(b, cx, cy - r, 2 * r, 2 * r);
                g.FillPolygon(b, new[] { new PointF(cx - 1.93f * r, cy + 0.45f * r), new PointF(cx + 1.93f * r, cy + 0.45f * r), new PointF(cx, cy + 2.5f * r) });
            }
        }

        static float Clamp01(float v) { return v < 0 ? 0 : v > 1 ? 1 : v; }
        static float Ease(float p) { p = Clamp01(p); return p * p * (3 - 2 * p); }
        static float EaseOutBack(float p) { const float c1 = 1.70158f, c3 = c1 + 1; float q = p - 1; return 1 + c3 * q * q * q + c1 * q * q; }
        static float EaseInBack(float p) { const float c1 = 1.70158f, c3 = c1 + 1; return c3 * p * p * p - c1 * p * p; }
        static void Lerp2(float x0, float y0, float x1, float y1, float k, out float x, out float y) { x = x0 + (x1 - x0) * k; y = y0 + (y1 - y0) * k; }

        public void Dispose()
        {
            if (animated) ImageAnimator.StopAnimate(owl, delegate { });
            if (owl != null) owl.Dispose();
            big.Dispose(); small.Dispose();
        }

        // Developer check: draw sample frames to PNG files without showing anything on screen.
        public static void RenderFrames(string dir)
        {
            Directory.CreateDirectory(dir);
            foreach (bool small in new[] { false, true })
            {
                int w = small ? 340 : 1280, h = small ? 250 : 720;
                using (var scene = new Scene(new Rectangle(0, 0, w, h), small, 20))
                    foreach (double t in new[] { 0.6, 4.0, 6.0, 8.0, 12.0, 16.0, 18.6 })
                        using (var bmp = new Bitmap(w, h))
                        using (var g = Graphics.FromImage(bmp))
                        using (var desk = new LinearGradientBrush(new Rectangle(0, 0, w, h), Color.FromArgb(235, 240, 245), Color.FromArgb(60, 110, 170), 30f))
                        {
                            g.FillRectangle(desk, 0, 0, w, h);   // stand-in for whatever is on screen behind the owl
                            scene.Draw(g, t);
                            bmp.Save(System.IO.Path.Combine(dir, (small ? "small_" : "full_") + t.ToString("00.0", CultureInfo.InvariantCulture) + ".png"), ImageFormat.Png);
                        }
            }
        }
    }

    // ------------------------------------------------------------------ placeholder owl + icons
    static class Art
    {
        static readonly Color Body = Color.FromArgb(122, 82, 52), Face = Color.FromArgb(240, 218, 186),
                              Pupil = Color.FromArgb(34, 26, 22), Beak = Color.FromArgb(246, 168, 40);

        static readonly Color Wing = Color.FromArgb(92, 60, 36);

        // Built-in owl in a 100×100 box. look: -1..1, lid: 0 open..1 shut, wing angles in degrees.
        public static void DrawOwl(Graphics g, float lookX, float lookY, float lid, bool happy, float wingL, float wingR)
        {
            using (var b = new SolidBrush(Wing))
            {
                foreach (var w in new[] { new PointF(12, 62), new PointF(88, 62) })
                {
                    var st = g.Save();
                    g.TranslateTransform(w.X, w.Y);
                    g.RotateTransform(w.X < 50 ? wingL : wingR);
                    g.FillEllipse(b, -9, -4, 18, 34);
                    g.Restore(st);
                }
            }
            using (var b = new SolidBrush(Body))
            {
                g.FillPolygon(b, new[] { new PointF(14, 34), new PointF(6, 2), new PointF(40, 22) });
                g.FillPolygon(b, new[] { new PointF(86, 34), new PointF(94, 2), new PointF(60, 22) });
                g.FillEllipse(b, 4, 12, 92, 86);
            }
            using (var b = new SolidBrush(Face)) { g.FillEllipse(b, 10, 28, 40, 40); g.FillEllipse(b, 50, 28, 40, 40); }
            using (var blush = new SolidBrush(Color.FromArgb(90, 255, 120, 140))) { g.FillEllipse(blush, 8, 66, 14, 7); g.FillEllipse(blush, 78, 66, 14, 7); }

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
                float qx = ex + lookX * 6, qy = ey + lookY * 6;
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
            using (var b = new SolidBrush(Beak)) g.FillPolygon(b, new[] { new PointF(43, 64), new PointF(57, 64), new PointF(50, 78) });
        }

        static void DrawFace(Graphics g, float size)
        {
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.ScaleTransform(size / 100f, size / 100f);
            using (var b = new SolidBrush(Body))
            {
                g.FillPolygon(b, new[] { new PointF(14, 34), new PointF(6, 2), new PointF(40, 22) });
                g.FillPolygon(b, new[] { new PointF(86, 34), new PointF(94, 2), new PointF(60, 22) });
                g.FillEllipse(b, 4, 12, 92, 86);
            }
            using (var b = new SolidBrush(Face)) { g.FillEllipse(b, 10, 28, 40, 40); g.FillEllipse(b, 50, 28, 40, 40); }
            using (var b = new SolidBrush(Color.White)) { g.FillEllipse(b, 16, 34, 28, 28); g.FillEllipse(b, 56, 34, 28, 28); }
            using (var b = new SolidBrush(Pupil)) { g.FillEllipse(b, 23, 41, 14, 14); g.FillEllipse(b, 63, 41, 14, 14); }
            using (var b = new SolidBrush(Beak)) g.FillPolygon(b, new[] { new PointF(43, 64), new PointF(57, 64), new PointF(50, 78) });
            g.ResetTransform();
        }

        public static Bitmap FaceBitmap(int size)
        {
            var bmp = new Bitmap(size, size, PixelFormat.Format32bppArgb);
            using (var g = Graphics.FromImage(bmp)) { g.Clear(Color.Transparent); DrawFace(g, size); }
            return bmp;
        }

        public static Icon TrayIcon()
        {
            using (var bmp = FaceBitmap(Math.Max(16, SystemInformation.SmallIconSize.Width)))
                return Icon.FromHandle(bmp.GetHicon());
        }

        // Writes a multi-size .ico (PNG entries) for the exe's file icon.
        public static void WriteIco(string path)
        {
            int[] sizes = { 16, 24, 32, 48, 64, 256 };
            var pngs = new byte[sizes.Length][];
            for (int i = 0; i < sizes.Length; i++)
                using (var bmp = FaceBitmap(sizes[i]))
                using (var ms = new MemoryStream()) { bmp.Save(ms, ImageFormat.Png); pngs[i] = ms.ToArray(); }

            using (var w = new BinaryWriter(File.Create(path)))
            {
                w.Write((short)0); w.Write((short)1); w.Write((short)sizes.Length);
                int offset = 6 + 16 * sizes.Length;
                for (int i = 0; i < sizes.Length; i++)
                {
                    byte d = (byte)(sizes[i] >= 256 ? 0 : sizes[i]);
                    w.Write(d); w.Write(d); w.Write((byte)0); w.Write((byte)0);
                    w.Write((short)1); w.Write((short)32); w.Write(pngs[i].Length); w.Write(offset);
                    offset += pngs[i].Length;
                }
                foreach (byte[] p in pngs) w.Write(p);
            }
        }
    }
}
