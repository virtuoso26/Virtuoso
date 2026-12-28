// Виртуоз — клавиатурный тренажёр. WinForms, один файл, C# 5, .NET Framework 4.x.
// Все файлы, которые создаёт программа (profiles.txt, crash.log), лежат рядом с exe.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Media;
using System.Runtime.InteropServices;
using System.Text;
using System.Windows.Forms;

static class App {
    // Папка, где лежит exe (а не текущая папка процесса)
    public static readonly string Dir = FindDir();
    static string FindDir() {
        try {
            var d = Path.GetDirectoryName(System.Reflection.Assembly.GetExecutingAssembly().Location);
            if (!string.IsNullOrEmpty(d)) return d;
        } catch { }
        return AppDomain.CurrentDomain.BaseDirectory;
    }

    // Значок окна и панели задач: logo.ico, вшитый в exe при сборке (/resource:logo.ico,logo.ico).
    // Значок самого файла в проводнике задаётся отдельно ключом /win32icon (см. build.bat).
    public static Icon LoadIcon() {
        try {
            using (var s = System.Reflection.Assembly.GetExecutingAssembly().GetManifestResourceStream("logo.ico"))
                return s == null ? null : new Icon(s);
        } catch { return null; }
    }

    // Любая необработанная ошибка: пишем crash.log рядом с exe и показываем текст
    public static void Fail(Exception ex) {
        string text = ex == null ? Lang.T("неизвестная ошибка", "unknown error") : ex.ToString();
        try { File.AppendAllText(Path.Combine(Dir, "crash.log"), DateTime.Now + Environment.NewLine + text + Environment.NewLine + Environment.NewLine, Encoding.UTF8); } catch { }
        try { MessageBox.Show(Lang.T("Ошибка в программе:", "Program error:") + "\n\n" + text + "\n\n" +
            Lang.T("Текст сохранён в crash.log рядом с Virtuoso.exe", "The details have been saved to crash.log next to Virtuoso.exe"),
            Lang.T("Виртуоз", "Virtuoso"), MessageBoxButtons.OK, MessageBoxIcon.Error); } catch { }
    }
}

// Язык интерфейса: общий для всех учеников, хранится в settings.txt рядом с exe
static class Lang {
    public static bool En;
    static string FilePath { get { return Path.Combine(App.Dir, "settings.txt"); } }
    public static string T(string ru, string en) { return En ? en : ru; }

    public static void Load() {
        try {
            if (File.Exists(FilePath)) { En = File.ReadAllText(FilePath).Contains("lang=en"); return; }
        } catch { }
        // Самый первый запуск (профилей ещё нет) - язык Windows; после обновления старой версии - русский
        Set(!File.Exists(Profile.FilePath) && CultureInfo.CurrentUICulture.TwoLetterISOLanguageName != "ru");
    }

    public static void Set(bool en) {
        En = en;
        try { File.WriteAllText(FilePath, "lang=" + (en ? "en" : "ru") + Environment.NewLine, new UTF8Encoding(false)); } catch { }
    }
}

class Lesson {
    public string Title = "", TitleEn = ""; public int Relief;
    public List<string> Info = new List<string>(), InfoEn = new List<string>(), Lines = new List<string>();
    public int Total { get { return Lines.Sum(l => l.Length); } }
    // Заголовок и пояснения на языке интерфейса; если английских строк в файле нет, показываются основные
    public string Heading { get { return Lang.En && TitleEn != "" ? TitleEn : Title; } }
    public string Help { get { return string.Join("\n", (Lang.En && InfoEn.Count > 0 ? InfoEn : Info).ToArray()); } }

    // Формат: заголовок, пояснения, [TITLE_EN:], [INFO_EN:], [RELIEF: P], TEXT:, строки, ENDEX.
    public static List<Lesson> Load(string path) {
        var res = new List<Lesson>(); Lesson l = null; bool text = false;
        foreach (var raw in File.ReadAllLines(path, Encoding.UTF8)) {
            var s = raw.Trim();
            if (s == "") continue;
            if (l == null) { l = new Lesson { Title = s }; text = false; }
            else if (s == "ENDEX.") { if (l.Lines.Count > 0) res.Add(l); l = null; }
            else if (s == "TEXT:") text = true;
            else if (text) l.Lines.Add(s);
            else if (s.StartsWith("TITLE_EN:")) l.TitleEn = s.Substring(9).Trim();
            else if (s.StartsWith("INFO_EN:")) l.InfoEn.Add(s.Substring(8).Trim());
            else if (s.StartsWith("RELIEF:")) { int r; if (int.TryParse(s.Substring(7).Trim(), out r)) l.Relief = r; }
            else l.Info.Add(s);
        }
        if (l != null && l.Lines.Count > 0) res.Add(l); // файл без завершающего ENDEX.
        return res;
    }
}

class Profile {
    public string Name = ""; public int Level = 1, Course; public bool Wait = true, Sound = true;
    public int[] Next = new int[3];
    public override string ToString() { return Name; }
    public static string FilePath { get { return Path.Combine(App.Dir, "profiles.txt"); } }

    static int Clamp(int v, int lo, int hi) { return Math.Max(lo, Math.Min(hi, v)); }

    public static List<Profile> LoadAll() {
        var res = new List<Profile>();
        try {
            if (File.Exists(FilePath))
                foreach (var line in File.ReadAllLines(FilePath, Encoding.UTF8)) {
                    try {
                        var a = line.Split(new[] { '|' });
                        if (a.Length < 8 || a[0].Trim() == "") continue;
                        res.Add(new Profile {
                            Name = a[0], Level = Clamp(int.Parse(a[1]), 0, 2), Course = Clamp(int.Parse(a[2]), 0, 2),
                            Wait = a[3] == "1", Sound = a[4] == "1",
                            Next = new[] { Math.Max(0, int.Parse(a[5])), Math.Max(0, int.Parse(a[6])), Math.Max(0, int.Parse(a[7])) }
                        });
                    } catch { }
                }
        } catch { }
        return res;
    }

    public static void SaveAll(List<Profile> all, Profile current) {
        try {
            var lines = all.OrderBy(p => p != current).Select(p => string.Join("|", new object[] {
                p.Name, p.Level, p.Course, p.Wait ? 1 : 0, p.Sound ? 1 : 0, p.Next[0], p.Next[1], p.Next[2] })).ToArray();
            File.WriteAllLines(FilePath, lines, new UTF8Encoding(false));
        } catch (Exception e) { MessageBox.Show(Lang.T("Не удалось сохранить профили в ", "Could not save the profiles to ") + FilePath + "\n" + e.Message); }
    }
}

// Правила восстановлены из VIRT.EXE. Уровни: 0 - слабое, 1 - среднее, 2 - высшее.
static class Rules {
    static readonly double[] LineE = { .04, .02, 0 }, LessonE = { .02, .01, .005 };
    static readonly int[] Spd = { 100, 150, 200 }, ArrT = { 20, 15, 10 };
    public static readonly int[] Jerk = { 40, 30, 20 };
    static readonly Random Rnd = new Random();
    static int[] R(double a, double b) {
        int lo = Math.Max(0, (int)(a + 1e-9)), hi = (int)(b + 1e-9);
        return new[] { lo, hi <= lo ? lo + 1 : hi };
    }
    public static int[] LineErr(int v) { return R(LineE[v] * 50, LineE[v] > 0 ? LineE[v] * 100 : .25); }
    public static int[] LessonErr(int v, int n) { return R(LessonE[v] * n, LessonE[v] * 1.5 * n); }
    public static int[] Arr(int v, int relief) { return R(ArrT[v] * (100 + relief) / 100.0, ArrT[v] * 1.5 * (100 + relief) / 100.0); }
    public static int[] Speed(int v, int relief) { return new[] { Spd[v] * 8 / 10 * (100 - relief) / 100, Spd[v] * (100 - relief) / 100 }; }
    // В жёлтой зоне порог выбирается случайно
    public static bool LowOk(double x, int[] r) { return x <= r[0] + Rnd.Next(r[1] - r[0] + 1); }
    public static bool SpeedOk(int x, int[] r) { return x > r[0] + Rnd.Next(r[1] - r[0] + 1); }
}

class Stat { public int Keys, Errs; public double Arr; }

// Сигнал ошибки - собственный короткий тон. SystemSounds.Beep не годится: он берётся из звуковой
// схемы Windows и молчит, если звук там не назначен или приглушены системные звуки.
static class ErrorSound {
    static readonly SoundPlayer Player = new SoundPlayer(new MemoryStream(Wav()));
    public static void Play() { try { Player.Play(); } catch { } }

    // WAV в памяти: PCM 16 бит, моно, 22050 Гц; тон 440 Гц, 0,15 с, с плавными краями (без щелчков)
    static byte[] Wav() {
        const int rate = 22050, n = rate * 15 / 100;
        var ms = new MemoryStream();
        var w = new BinaryWriter(ms);
        w.Write(Encoding.ASCII.GetBytes("RIFF")); w.Write(36 + n * 2);
        w.Write(Encoding.ASCII.GetBytes("WAVEfmt ")); w.Write(16);
        w.Write((short)1); w.Write((short)1); w.Write(rate); w.Write(rate * 2); w.Write((short)2); w.Write((short)16);
        w.Write(Encoding.ASCII.GetBytes("data")); w.Write(n * 2);
        for (int i = 0; i < n; i++) {
            double env = Math.Min(1.0, Math.Min(i / 110.0, (n - 1 - i) / 660.0));
            w.Write((short)(Math.Sin(2 * Math.PI * 440 * i / rate) * env * 12000));
        }
        w.Flush();
        return ms.ToArray();
    }
}

class MainForm : Form {
    [DllImport("user32.dll")] static extern bool SetProcessDPIAware();
    public static void EnableDpiAwareness() { try { SetProcessDPIAware(); } catch { } }

    const float StripW = 130f; // длина полосок строк урока: одинаковая для всех (как у строк первых уроков русского курса)
    static readonly Color Green = Color.FromArgb(34, 160, 90), Yellow = Color.FromArgb(230, 165, 0), Red = Color.FromArgb(215, 60, 55),
        Ink = Color.FromArgb(30, 36, 48), Grey = Color.FromArgb(125, 133, 148), Track = Color.FromArgb(218, 222, 230), Accent = Color.FromArgb(55, 105, 220);

    List<Profile> all = Profile.LoadAll(); Profile p; List<Lesson> course; Lesson L; int num, li, pos;
    Stat line = new Stat(), total = new Stat(), shown = new Stat();
    readonly Stopwatch sw = new Stopwatch();
    long t1, t2, lessonTicks; bool over; string msgRu = "", msgEn = ""; Color msgColor = Grey;
    readonly List<KeyValuePair<char, bool>> typed = new List<KeyValuePair<char, bool>>();
    readonly MenuStrip menu = new MenuStrip(); readonly ToolStripMenuItem sound, wait;
    readonly List<Action> texts = new List<Action>(); // обновление надписей при смене языка

    long Ticks { get { return (long)(sw.Elapsed.TotalMilliseconds / 54.9254); } } // такт таймера оригинала
    static int Cpm(Stat s, long ticks) { return ticks > 0 ? (int)((s.Keys - s.Errs) * 1092.0 / ticks) : 0; }

    void Say(Color c, string ru, string en) { msgColor = c; msgRu = ru; msgEn = en; }
    static string Names(params string[] a) { return string.Join(", ", a.Where(x => x != null).ToArray()); }

    ToolStripMenuItem Item(string ru, string en, Action click = null) {
        var it = new ToolStripMenuItem();
        texts.Add(() => it.Text = Lang.T(ru, en));
        if (click != null) it.Click += (s, e) => click();
        return it;
    }
    void ApplyLanguage() { foreach (var t in texts) t(); Invalidate(); }

    public MainForm() {
        var icon = App.LoadIcon(); if (icon != null) Icon = icon;
        float d = 1f;
        try { using (var gr = Graphics.FromHwnd(IntPtr.Zero)) d = gr.DpiX / 96f; } catch { }
        if (d < 1f || d > 4f) d = 1f;
        ClientSize = new Size((int)(1000 * d), (int)(630 * d));
        MinimumSize = new Size((int)(700 * d), (int)(480 * d));
        BackColor = Color.FromArgb(242, 244, 248); DoubleBuffered = true; ResizeRedraw = true; KeyPreview = true;
        StartPosition = FormStartPosition.CenterScreen;

        menu.Items.Add(Item("Профиль…", "Profile…", ChooseProfile));
        menu.Items.Add(Item("Урок заново", "Restart lesson", () => LoadLesson(num)));
        menu.Items.Add(Item("‹ Предыдущий урок", "‹ Previous lesson", () => LoadLesson(num - 1)));
        menu.Items.Add(Item("Следующий урок ›", "Next lesson ›", () => LoadLesson(num + 1)));
        // «Настройки»: звук и режим ошибок хранятся в профиле ученика, язык - общий
        sound = Item("Звук ошибки", "Error sound"); sound.CheckOnClick = true;
        sound.Click += (s, e) => {
            if (p == null) return;
            p.Sound = sound.Checked; Profile.SaveAll(all, p);
            if (p.Sound) ErrorSound.Play(); // при включении сразу слышно, работает ли звук
        };
        wait = Item("Ждать верной клавиши", "Wait for the correct key"); wait.CheckOnClick = true;
        wait.Click += (s, e) => { if (p != null) { p.Wait = wait.Checked; Profile.SaveAll(all, p); } };
        // названия языков всегда пишутся на самих этих языках
        var russian = new ToolStripMenuItem("Русский"); var english = new ToolStripMenuItem("English");
        russian.Click += (s, e) => { Lang.Set(false); ApplyLanguage(); };
        english.Click += (s, e) => { Lang.Set(true); ApplyLanguage(); };
        var language = Item("Язык интерфейса", "Interface language");
        language.DropDownItems.AddRange(new ToolStripItem[] { russian, english });
        var settings = Item("Настройки", "Settings");
        settings.DropDownItems.AddRange(new ToolStripItem[] { sound, wait, language });
        menu.Items.Add(settings);
        texts.Add(() => { Text = Lang.T("Виртуоз", "Virtuoso"); russian.Checked = !Lang.En; english.Checked = Lang.En; });
        ApplyLanguage();
        Controls.Add(menu); MainMenuStrip = menu;

        Shown += (s, e) => { if (all.Count == 0) ChooseProfile(); else Use(all[0]); };
        Activated += (s, e) => SetLayout();
        Deactivate += (s, e) => sw.Stop(); // пауза, пока окно неактивно
        FormClosing += (s, e) => { if (p != null) Profile.SaveAll(all, p); };
    }

    void ChooseProfile() {
        sw.Stop();
        using (var d = new ProfileDialog(all, p)) {
            if (d.ShowDialog(this) == DialogResult.OK) { Use(d.Result); return; }
        }
        if (p == null || !all.Contains(p)) { if (all.Count > 0) Use(all[0]); else Close(); }
    }

    void Use(Profile x) {
        p = x; sound.Checked = p.Sound; wait.Checked = p.Wait;
        var file = Path.Combine(Path.Combine(App.Dir, "lessons"), new[] { "ru.txt", "en.txt", "num.txt" }[p.Course]);
        try {
            if (!File.Exists(file)) throw new FileNotFoundException(Lang.T("Файл уроков не найден", "Lesson file not found"));
            course = Lesson.Load(file);
            if (course.Count == 0) throw new Exception(Lang.T("в файле нет уроков", "the file contains no lessons"));
        } catch (Exception e) {
            MessageBox.Show(Lang.T("Не удалось загрузить уроки.\n\nФайл: ", "Could not load the lessons.\n\nFile: ") + file + "\n" + e.Message + "\n\n" +
                Lang.T("Папка lessons с файлами ru.txt, en.txt, num.txt должна лежать рядом с Virtuoso.exe.",
                       "The lessons folder with ru.txt, en.txt and num.txt must be next to Virtuoso.exe."), Lang.T("Виртуоз", "Virtuoso"));
            course = null; L = null; Invalidate();
            return; // окно остаётся открытым: можно выбрать другой курс через «Профиль…»
        }
        LoadLesson(p.Next[p.Course]); SetLayout(); Profile.SaveAll(all, p);
    }

    void SetLayout() {
        if (p == null || p.Course == 2) return;
        try {
            var code = p.Course == 0 ? "ru" : "en";
            foreach (InputLanguage il in InputLanguage.InstalledInputLanguages)
                if (il.Culture.TwoLetterISOLanguageName == code) { InputLanguage.CurrentInputLanguage = il; return; }
        } catch { }
    }

    void LoadLesson(int n) {
        if (course == null || p == null) return;
        num = Math.Max(0, Math.Min(n, course.Count - 1)); L = course[num]; p.Next[p.Course] = num;
        li = pos = 0; line = new Stat(); total = new Stat(); shown = new Stat(); sw.Reset(); lessonTicks = 0; over = false; typed.Clear();
        t1 = t2 = 0;
        if (p.Course == 2) Say(Grey, "Печатайте правой рукой на цифровом блоке (NumLock включён)", "Type with your right hand on the numeric keypad (Num Lock on)");
        else Say(Grey, "Начните печатать", "Start typing");
        Invalidate();
    }

    protected override void OnKeyDown(KeyEventArgs e) {
        base.OnKeyDown(e);
        if (p == null || L == null) return;
        if (e.KeyCode == Keys.Enter && over) { e.SuppressKeyPress = true; LoadLesson(p.Next[p.Course]); return; }
        if (e.KeyCode == Keys.Escape) { e.SuppressKeyPress = true; RestartLine(); return; }
        if (p.Course != 2 || e.Control || e.Alt) return;
        var k = e.KeyCode; char c;
        if (k >= Keys.NumPad0 && k <= Keys.NumPad9) c = (char)('0' + (k - Keys.NumPad0));
        else if (k == Keys.Decimal) c = '.';
        else if (k == Keys.Add) c = '+';
        else if (k == Keys.Subtract) c = '-';
        else if (k == Keys.Multiply) c = '*';
        else if (k == Keys.Divide) c = '/';
        else if (k == Keys.Enter) c = '⏎';
        else {
            if (!IsKeyLocked(Keys.NumLock)) { Say(Red, "Включите NumLock", "Turn on Num Lock"); Invalidate(); }
            return;
        }
        e.SuppressKeyPress = true; Press(c);
    }

    // Esc: строка начинается заново. Статистика урока не сбрасывается: набранное остаётся в total
    // (как после неудачной попытки строки), время засчитывается до последнего нажатия.
    void RestartLine() {
        if (L == null || over || line.Keys == 0) return;
        lessonTicks += t1; sw.Reset(); t1 = t2 = 0;
        line = new Stat(); shown = new Stat(); typed.Clear(); pos = 0;
        Say(Grey, "Строка начата заново", "Line restarted");
        Invalidate();
    }

    protected override void OnKeyPress(KeyPressEventArgs e) {
        base.OnKeyPress(e);
        if (p != null && L != null && p.Course != 2 && e.KeyChar >= ' ') { e.Handled = true; Press(e.KeyChar); }
    }

    void Press(char c) {
        if (over || L == null) return;
        string s = L.Lines[li]; bool ok = c == s[pos];
        sw.Start(); long t = Ticks;
        line.Keys++; total.Keys++; msgRu = msgEn = "";
        if (!ok) { line.Errs++; total.Errs++; if (p.Sound) ErrorSound.Play(); }
        if (pos >= 2) { // аритмичность: соседние интервалы различаются более чем на 2 такта
            long d = Math.Abs((t - t1) - (t1 - t2)); int v = Cpm(line, t);
            if (v > 0 && d > 2 && d * 1092 * 100.0 / v > Rules.Jerk[p.Level]) { line.Arr += 100.0 / s.Length; total.Arr += 100.0 / L.Total; }
        }
        t2 = t1; t1 = t;
        if (ok || !p.Wait) { typed.Add(new KeyValuePair<char, bool>(s[pos], ok)); pos++; }
        if (pos == s.Length) EndLine();
        Invalidate();
    }

    void EndLine() {
        bool e = Rules.LowOk(line.Errs, Rules.LineErr(p.Level)), a = Rules.LowOk(line.Arr, Rules.Arr(p.Level, L.Relief));
        lessonTicks += Ticks; sw.Reset(); t1 = t2 = 0; shown = line; line = new Stat(); typed.Clear(); pos = 0;
        if (e && a) { li++; Say(Green, "Строка принята", "Line passed"); }
        else Say(Red, "Повторите строку: " + Names(e ? null : "ошибки", a ? null : "аритмичность"),
                      "Repeat the line: " + Names(e ? null : "errors", a ? null : "uneven rhythm"));
        if (li < L.Lines.Count) return;
        over = true;
        bool s = Rules.SpeedOk(Cpm(total, lessonTicks), Rules.Speed(p.Level, L.Relief));
        e = Rules.LowOk(total.Errs, Rules.LessonErr(p.Level, total.Keys)); a = Rules.LowOk(total.Arr, Rules.Arr(p.Level, L.Relief));
        if (s && e && a) {
            bool last = num == course.Count - 1;
            if (!last) p.Next[p.Course] = num + 1;
            if (last) Say(Green, "Поздравляю! Вы завершили курс!", "Congratulations! You have completed the course!");
            else Say(Green, "Урок выполнен. Enter — следующий урок", "Lesson passed. Press Enter for the next one");
        } else
            Say(Red, "Урок не засчитан: " + Names(s ? null : "скорость", e ? null : "ошибки", a ? null : "аритмичность") + ". Enter — заново",
                     "Lesson not passed: " + Names(s ? null : "speed", e ? null : "errors", a ? null : "uneven rhythm") + ". Press Enter to retry");
        Profile.SaveAll(all, p);
    }

    protected override void OnPaint(PaintEventArgs a) {
        base.OnPaint(a);
        if (L == null || p == null) {
            if (p == null || course == null) {
                using (var f0 = new Font("Segoe UI", 12f)) a.Graphics.DrawString(Lang.T("Выберите профиль: меню «Профиль…»", "Choose a profile: the “Profile…” menu"), f0, Brushes.Gray, 20, menu.Height + 20);
            }
            return;
        }
        var g = a.Graphics; int top = menu.Height;
        float k = Math.Min(ClientSize.Width / 1000f, (ClientSize.Height - top) / 600f);
        if (k <= 0.05f) return;
        g.TranslateTransform((ClientSize.Width - 1000 * k) / 2, top); g.ScaleTransform(k, k);
        g.TextRenderingHint = System.Drawing.Text.TextRenderingHint.AntiAliasGridFit;
        var center = new StringFormat { Alignment = StringAlignment.Center };
        using (var h = Px("Segoe UI", 22, FontStyle.Bold)) using (var f = Px("Segoe UI", 16)) using (var mono = Px("Consolas", 26)) using (var sym = Px("Segoe UI Symbol", 22)) {
            Draw(g, L.Heading, h, Ink, new RectangleF(0, 14, 1000, 32), center);
            Draw(g, L.Help, f, Grey, new RectangleF(40, 52, 920, 72), center);
            g.FillRectangle(Brushes.White, 40, 128, 920, 232);
            using (var pen = new Pen(Track, 2)) g.DrawLine(pen, 60, 232, 940, 232);
            var fmt = StringFormat.GenericTypographic;
            float cw = g.MeasureString(new string('0', 100), mono, 0, fmt).Width / 100, cx = 420;
            Action<char, float, float, Color> ch = (c, x, y, col) => Draw(g, c.ToString(), c == '⏎' ? sym : mono, col, new RectangleF(x, y, cw * 2, 36), fmt);
            for (int i = 0; i < typed.Count; i++) {
                float x = cx - (typed.Count - i) * cw;
                if (x >= 56) ch(typed[i].Key, x, 192, typed[i].Value ? Ink : Red);
            }
            if (!over && li < L.Lines.Count) {
                using (var b = new SolidBrush(Color.FromArgb(200, 218, 255))) g.FillRectangle(b, cx - 1, 244, cw + 2, 34);
                string s = L.Lines[li];
                for (int i = pos; i < s.Length && cx + (i - pos + 1) * cw < 950; i++) ch(s[i], cx + (i - pos) * cw, 248, Ink);
            }
            Draw(g, Lang.T(msgRu, msgEn), f, msgColor, new RectangleF(40, 318, 920, 28), center);

            // полоски строк урока
            float step = Math.Min(14f, 190f / L.Lines.Count);
            for (int i = 0; i < L.Lines.Count; i++)
                using (var b = new SolidBrush(i < li ? Green : i == li ? Accent : Track))
                    g.FillRectangle(b, 40, 385 + i * step, StripW, step * .6f);

            var cur = line.Keys > 0 ? line : shown;
            string errors = Lang.T("ошибки", "errors"), rhythm = Lang.T("аритмичность", "uneven rhythm");
            Draw(g, Lang.T("СТРОКА", "LINE"), f, Grey, new RectangleF(200, 405, 90, 30), fmt);
            Draw(g, Lang.T("УРОК", "LESSON"), f, Grey, new RectangleF(200, 515, 90, 30), fmt);
            Gauge(g, f, h, 530, 380, errors, cur.Errs, Rules.LineErr(p.Level), false, cur.Keys > 0);
            Gauge(g, f, h, 760, 380, rhythm, cur.Arr, Rules.Arr(p.Level, L.Relief), false, cur.Keys > 0);
            long ticks = lessonTicks + Ticks;
            Gauge(g, f, h, 300, 490, Lang.T("скорость", "speed"), Cpm(total, ticks), Rules.Speed(p.Level, L.Relief), true, total.Keys > 1);
            Gauge(g, f, h, 530, 490, errors, total.Errs, Rules.LessonErr(p.Level, over ? total.Keys : L.Total), false, total.Keys > 0);
            Gauge(g, f, h, 760, 490, rhythm, total.Arr, Rules.Arr(p.Level, L.Relief), false, total.Keys > 0);
            string status = Lang.En
                ? new[] { "beginner", "intermediate", "advanced" }[p.Level] + " level  ·  lesson " + (num + 1) + " of " + course.Count
                : new[] { "слабое", "среднее", "высшее" }[p.Level] + " мастерство  ·  урок " + (num + 1) + " из " + course.Count;
            Draw(g, p.Name + "  ·  " + status, f, Grey, new RectangleF(0, 574, 1000, 24), center);
        }
    }

    static Font Px(string name, float size, FontStyle st = FontStyle.Regular) { return new Font(name, size, st, GraphicsUnit.Pixel); }
    static void Draw(Graphics g, string s, Font f, Color c, RectangleF r, StringFormat fmt) {
        using (var b = new SolidBrush(c)) g.DrawString(s, f, b, r, fmt);
    }

    // зелёный - норма, жёлтый - на грани (решает случай), красный - переделывать
    void Gauge(Graphics g, Font f, Font big, float x, float y, string name, double v, int[] r, bool speed, bool has) {
        Color c = !has ? Grey : speed ? (v <= r[0] ? Red : v > r[1] ? Green : Yellow) : (v <= r[0] ? Green : v > r[1] ? Red : Yellow);
        float max = r[1] * (speed ? 1.25f : 1.6f), w = 190;
        Draw(g, name, f, Grey, new RectangleF(x, y + 8, 140, 24), StringFormat.GenericTypographic);
        Draw(g, v.ToString("0.#"), big, c, new RectangleF(x, y, w, 32), new StringFormat { Alignment = StringAlignment.Far });
        using (var t = new SolidBrush(Track)) g.FillRectangle(t, x, y + 40, w, 10);
        using (var z = new SolidBrush(Color.FromArgb(250, 228, 160))) g.FillRectangle(z, x + w * r[0] / max, y + 40, w * (r[1] - r[0]) / max, 10);
        using (var b = new SolidBrush(c)) g.FillRectangle(b, x, y + 42, (float)Math.Min(v / max, 1) * w, 6);
        var limits = Lang.T("норма", "target") + (speed ? " > " + r[1] : " ≤ " + r[0]);
        Draw(g, limits, f, Grey, new RectangleF(x, y + 54, w, 24), StringFormat.GenericTypographic);
    }
}

class ProfileDialog : Form {
    public Profile Result;
    public ProfileDialog(List<Profile> all, Profile current) {
        Text = Lang.T("Список учеников", "Students"); FormBorderStyle = FormBorderStyle.FixedDialog;
        var icon = App.LoadIcon(); if (icon != null) Icon = icon;
        MaximizeBox = MinimizeBox = false; ShowInTaskbar = false; StartPosition = FormStartPosition.CenterParent;
        AutoScaleMode = AutoScaleMode.Dpi; AutoScaleDimensions = new SizeF(96f, 96f);
        Font = new Font("Segoe UI", 9.5f);
        ClientSize = new Size(356, 462);

        var name = new TextBox { Left = 16, Top = 30, Width = 324 };
        var list = new ListBox { Left = 16, Top = 62, Width = 324, Height = 100 };
        var levels = Radios(Lang.T("Мастерство", "Skill level"), 172, Lang.T("Слабое", "Beginner"), Lang.T("Среднее", "Intermediate"), Lang.T("Высшее", "Advanced"));
        var courses = Radios(Lang.T("Курс", "Course"), 238, Lang.T("Русский", "Russian"), "English", Lang.T("Цифры", "Numpad"));
        var wait = new CheckBox { Left = 16, Top = 308, Width = 324, Height = 40, Text = Lang.T("Ждать верной клавиши (иначе пропускать опечатки)", "Wait for the correct key (otherwise typos are skipped)"), Checked = true };
        var info = new Label { Left = 16, Top = 354, Width = 324, Height = 40 };
        var ok = new Button { Text = "OK", Left = 16, Top = 410, Width = 100, Height = 34 };
        var del = new Button { Text = Lang.T("Удалить", "Delete"), Left = 128, Top = 410, Width = 100, Height = 34 };
        Controls.AddRange(new Control[] { new Label { Text = Lang.T("Имя", "Name"), Left = 16, Top = 8, AutoSize = true }, name, list, levels, courses, wait, info, ok, del });
        AcceptButton = ok;

        list.Items.AddRange(all.Cast<object>().ToArray());
        list.SelectedIndexChanged += (s, e) => {
            var p = list.SelectedItem as Profile; if (p == null) return;
            name.Text = p.Name; Set(levels, p.Level); Set(courses, p.Course); wait.Checked = p.Wait;
            info.Text = string.Format(Lang.T("Текущий урок: рус. {0}, англ. {1}, цифры {2}", "Current lesson: Russian {0}, English {1}, numpad {2}"),
                p.Next[0] + 1, p.Next[1] + 1, p.Next[2] + 1);
        };
        Set(levels, 1); Set(courses, 0);
        if (current != null && all.Contains(current)) list.SelectedItem = current;
        ok.Click += (s, e) => {
            var n = name.Text.Replace("|", "").Trim();
            if (n == "") { MessageBox.Show(Lang.T("Введите имя", "Please enter a name")); return; }
            Result = all.FirstOrDefault(p => p.Name == n);
            if (Result == null) { Result = new Profile { Name = n }; all.Add(Result); }
            Result.Level = Get(levels); Result.Course = Get(courses); Result.Wait = wait.Checked;
            DialogResult = DialogResult.OK;
        };
        del.Click += (s, e) => {
            var p = list.SelectedItem as Profile;
            if (p == null || MessageBox.Show(string.Format(Lang.T("Удалить «{0}»?", "Delete “{0}”?"), p.Name), Lang.T("Профиль", "Profile"), MessageBoxButtons.YesNo) != DialogResult.Yes) return;
            all.Remove(p); list.Items.Remove(p); name.Clear(); Profile.SaveAll(all, current);
        };
    }
    static GroupBox Radios(string title, int top, params string[] items) {
        var box = new GroupBox { Text = title, Left = 16, Top = top, Width = 324, Height = 62 };
        for (int i = 0; i < items.Length; i++)
            box.Controls.Add(new RadioButton { Text = items[i], Tag = i, Left = 10 + i * 100, Top = 26, AutoSize = true });
        return box;
    }
    static void Set(GroupBox b, int i) { foreach (RadioButton r in b.Controls) r.Checked = (int)r.Tag == i; }
    static int Get(GroupBox b) { foreach (RadioButton r in b.Controls) if (r.Checked) return (int)r.Tag; return 0; }
}

static class Program {
    [STAThread] static void Main() {
        try {
            MainForm.EnableDpiAwareness();
            Lang.Load();
            Application.SetUnhandledExceptionMode(UnhandledExceptionMode.CatchException);
            Application.ThreadException += (s, e) => App.Fail(e.Exception);
            AppDomain.CurrentDomain.UnhandledException += (s, e) => App.Fail(e.ExceptionObject as Exception);
            Application.EnableVisualStyles();
            Application.Run(new MainForm());
        } catch (Exception ex) { App.Fail(ex); }
    }
}
