// Виртуоз — клавиатурный тренажёр. Версия для macOS: AppKit, один файл, без зависимостей.
// Перенос src/Virtuoso.cs: правила зачёта, форматы файлов и экран те же, поэтому правки правил,
// форматов и экрана вносите в обе версии. Сборка: build-mac.sh в корне репозитория.
import AppKit
import Carbon.HIToolbox // коды клавиш и переключение раскладки

// MARK: - Файлы и сообщения

enum App {
    // Папка, в которой лежит Virtuoso.app (а не текущая папка процесса)
    static var dir: URL = {
        let bundle = Bundle.main.bundleURL
        return bundle.pathExtension == "app" ? bundle.deletingLastPathComponent() : bundle
    }()

    // Здесь создаются profiles.txt, settings.txt и crash.log: рядом с программой. Если туда нельзя
    // писать (диск только для чтения, запуск из карантина по подменному пути) или неуместно
    // (программа лежит прямо в «Программах»), то в ~/Library/Application Support/Virtuoso
    static var dataDir: URL = {
        let translocated = Bundle.main.bundlePath.contains("/AppTranslocation/")
        let applications = ["/Applications", NSHomeDirectory() + "/Applications"]
        if !translocated && !applications.contains(App.dir.path) {
            let probe = App.dir.appendingPathComponent(".virtuoso-write-test")
            if (try? Data().write(to: probe)) != nil {
                try? FileManager.default.removeItem(at: probe)
                return App.dir
            }
        }
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Virtuoso", isDirectory: true)
        try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        return support
    }()

    // Уроки: папка lessons рядом с программой, а если файла там нет, копия внутри Virtuoso.app
    static func lessonFile(_ name: String) -> URL {
        let outside = dir.appendingPathComponent("lessons/" + name)
        if (try? Data(contentsOf: outside)) != nil { return outside }
        if let inside = Bundle.main.resourceURL?.appendingPathComponent("lessons/" + name),
           FileManager.default.fileExists(atPath: inside.path) { return inside }
        return outside
    }

    static func log(_ text: String) {
        let url = dataDir.appendingPathComponent("crash.log")
        let old = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        try? (old + "\(Date())\n\(text)\n\n").write(to: url, atomically: true, encoding: .utf8)
    }
}

func showMessage(_ title: String, _ details: String = "") {
    let alert = NSAlert()
    alert.messageText = title
    alert.informativeText = details
    alert.runModal()
}

// Как в .NET: недопустимые байты заменяются знаком «�», а не делают весь файл нечитаемым,
// иначе profiles.txt в другой кодировке считался бы пустым и затирался
func readText(_ url: URL) throws -> String { String(decoding: try Data(contentsOf: url), as: UTF8.self) }

// Обрезает пробелы по краям и знак BOM
func clean<S: StringProtocol>(_ s: S) -> String {
    s.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\u{FEFF}")))
}

// Исключения Cocoa: пишем crash.log рядом с профилями и показываем текст
final class VirtuosoApplication: NSApplication {
    private var reporting = false

    override func reportException(_ exception: NSException) {
        super.reportException(exception)
        if reporting || !Thread.isMainThread { return }
        reporting = true
        defer { reporting = false }
        let reason = exception.reason ?? exception.name.rawValue
        App.log(reason + "\n" + exception.callStackSymbols.joined(separator: "\n"))
        showMessage(Lang.t("Ошибка в программе", "Program error"),
                    reason + "\n\n" + Lang.t("Текст сохранён в ", "The details have been saved to ") +
                    App.dataDir.appendingPathComponent("crash.log").path)
    }
}

// Язык интерфейса: общий для всех учеников, хранится в settings.txt
enum Lang {
    static var en = false
    static var file: URL { App.dataDir.appendingPathComponent("settings.txt") }
    static func t(_ ru: String, _ english: String) -> String { en ? english : ru }

    static func load() {
        if let text = try? readText(file) { en = text.contains("lang=en"); return }
        // Самый первый запуск (профилей ещё нет) — язык системы; если профили уже есть — русский
        let russian = (Locale.preferredLanguages.first ?? "").hasPrefix("ru")
        set(!FileManager.default.fileExists(atPath: Profile.file.path) && !russian)
    }

    static func set(_ english: Bool) {
        en = english
        try? "lang=\(english ? "en" : "ru")\n".write(to: file, atomically: true, encoding: .utf8)
    }
}

// MARK: - Уроки, профили, правила

struct Lesson {
    var title = "", titleEn = "", relief = 0
    var info: [String] = [], infoEn: [String] = [], lines: [[Character]] = []

    var total: Int { lines.reduce(0) { $0 + $1.count } }
    // Заголовок и пояснения на языке интерфейса; если английских строк в файле нет, показываются основные
    var heading: String { Lang.en && !titleEn.isEmpty ? titleEn : title }
    var help: String { (Lang.en && !infoEn.isEmpty ? infoEn : info).joined(separator: "\n") }

    // Формат: заголовок, пояснения, [TITLE_EN:], [INFO_EN:], [RELIEF: P], TEXT:, строки, ENDEX.
    static func load(_ url: URL) throws -> [Lesson] {
        var result: [Lesson] = []
        var lesson: Lesson? = nil
        var text = false
        for raw in try readText(url).split(whereSeparator: { $0.isNewline }) {
            let s = clean(raw)
            if s.isEmpty { continue }
            if lesson == nil { lesson = Lesson(title: s); text = false }
            else if s == "ENDEX." { if !lesson!.lines.isEmpty { result.append(lesson!) }; lesson = nil }
            else if s == "TEXT:" { text = true }
            else if text { lesson!.lines.append(Array(s)) }
            else if s.hasPrefix("TITLE_EN:") { lesson!.titleEn = clean(s.dropFirst(9)) }
            else if s.hasPrefix("INFO_EN:") { lesson!.infoEn.append(clean(s.dropFirst(8))) }
            else if s.hasPrefix("RELIEF:") { if let r = Int(clean(s.dropFirst(7))) { lesson!.relief = r } }
            else { lesson!.info.append(s) }
        }
        if let last = lesson, !last.lines.isEmpty { result.append(last) } // файл без завершающего ENDEX.
        return result
    }
}

final class Profile {
    var name: String
    var level = 1, course = 0
    var wait = true, sound = true
    var next = [0, 0, 0]
    init(name: String) { self.name = name }

    static var file: URL { App.dataDir.appendingPathComponent("profiles.txt") }

    static func loadAll() -> [Profile] {
        guard let text = try? readText(file) else { return [] }
        var result: [Profile] = []
        for line in text.split(whereSeparator: { $0.isNewline }) {
            let a = line.split(separator: "|", omittingEmptySubsequences: false).map { String($0) }
            if a.count < 8 || clean(a[0]).isEmpty { continue }
            let numbers = [1, 2, 5, 6, 7].compactMap { Int(clean(a[$0])) }
            if numbers.count < 5 { continue }
            let p = Profile(name: a[0].replacingOccurrences(of: "\u{FEFF}", with: ""))
            p.level = min(max(numbers[0], 0), 2)
            p.course = min(max(numbers[1], 0), 2)
            p.wait = a[3] == "1"
            p.sound = a[4] == "1"
            p.next = numbers[2...].map { max(0, $0) }
            result.append(p)
        }
        return result
    }

    static func saveAll(_ all: [Profile], current: Profile?) {
        // Первой строкой записывается профиль, с которым работали последним
        let ordered = all.filter { $0 === current } + all.filter { $0 !== current }
        let text = ordered.map { p in
            "\(p.name)|\(p.level)|\(p.course)|\(p.wait ? 1 : 0)|\(p.sound ? 1 : 0)|\(p.next[0])|\(p.next[1])|\(p.next[2])\n"
        }.joined()
        do { try text.write(to: file, atomically: true, encoding: .utf8) }
        catch {
            showMessage(Lang.t("Не удалось сохранить профили в ", "Could not save the profiles to ") + file.path,
                        error.localizedDescription)
        }
    }
}

// Правила восстановлены из VIRT.EXE (docs/SCORING.md). Уровни: 0 — слабое, 1 — среднее, 2 — высшее.
enum Rules {
    typealias Limits = (lo: Int, hi: Int)
    static let lineE = [0.04, 0.02, 0.0], lessonE = [0.02, 0.01, 0.005]
    static let spd = [100, 150, 200], arrT = [20, 15, 10]
    static let jerk = [40, 30, 20]

    static func limits(_ a: Double, _ b: Double) -> Limits {
        let lo = max(0, Int(a + 1e-9)), hi = Int(b + 1e-9)
        return (lo, hi <= lo ? lo + 1 : hi)
    }
    static func lineErr(_ v: Int) -> Limits { limits(lineE[v] * 50, lineE[v] > 0 ? lineE[v] * 100 : 0.25) }
    static func lessonErr(_ v: Int, _ n: Int) -> Limits { limits(lessonE[v] * Double(n), lessonE[v] * 1.5 * Double(n)) }
    static func arr(_ v: Int, _ relief: Int) -> Limits {
        limits(Double(arrT[v] * (100 + relief)) / 100.0, Double(arrT[v]) * 1.5 * Double(100 + relief) / 100.0)
    }
    static func speed(_ v: Int, _ relief: Int) -> Limits {
        (spd[v] * 8 / 10 * (100 - relief) / 100, spd[v] * (100 - relief) / 100)
    }
    // В жёлтой зоне порог выбирается случайно
    static func threshold(_ r: Limits) -> Int { r.lo + Int.random(in: 0...max(0, r.hi - r.lo)) }
    static func lowOk(_ x: Double, _ r: Limits) -> Bool { x <= Double(threshold(r)) }
    static func speedOk(_ x: Int, _ r: Limits) -> Bool { x > threshold(r) }
}

struct Stat { var keys = 0, errs = 0, arr = 0.0 }

// Секундомер: время идёт только между start() и stop()
struct Stopwatch {
    private var total: UInt64 = 0
    private var started: UInt64? = nil
    private var now: UInt64 { DispatchTime.now().uptimeNanoseconds }
    mutating func start() { if started == nil { started = now } }
    mutating func stop() { if let s = started { total += now - s; started = nil } }
    mutating func reset() { total = 0; started = nil }
    var milliseconds: Double { Double(total + (started.map { now - $0 } ?? 0)) / 1_000_000 }
}

// MARK: - Звук и раскладка

// Сигнал ошибки — тот же короткий тон, что и в версии для Windows
enum ErrorSound {
    static let sound = NSSound(data: wav())
    static func play() { sound?.stop(); sound?.play() }

    // WAV в памяти: PCM 16 бит, моно, 22050 Гц; тон 440 Гц, 0,15 с, с плавными краями (без щелчков)
    static func wav() -> Data {
        let rate = 22050, n = rate * 15 / 100
        var data = Data()
        func ascii(_ s: String) { data.append(contentsOf: Array(s.utf8)) }
        func int32(_ v: Int) { withUnsafeBytes(of: UInt32(v).littleEndian) { data.append(contentsOf: $0) } }
        func int16(_ v: Int) { withUnsafeBytes(of: Int16(v).littleEndian) { data.append(contentsOf: $0) } }
        ascii("RIFF"); int32(36 + n * 2); ascii("WAVEfmt "); int32(16)
        int16(1); int16(1); int32(rate); int32(rate * 2); int16(2); int16(16)
        ascii("data"); int32(n * 2)
        for i in 0..<n {
            let envelope = min(1.0, min(Double(i) / 110.0, Double(n - 1 - i) / 660.0))
            int16(Int(sin(2 * Double.pi * 440 * Double(i) / Double(rate)) * envelope * 12000))
        }
        return data
    }
}

// Переключение раскладки: русская для русского курса, английская для английского
enum Keyboard {
    static func value(_ source: TISInputSource, _ key: CFString) -> AnyObject? {
        guard let pointer = TISGetInputSourceProperty(source, key) else { return nil }
        return Unmanaged<AnyObject>.fromOpaque(pointer).takeUnretainedValue()
    }
    static func id(_ s: TISInputSource) -> String { value(s, kTISPropertyInputSourceID) as? String ?? "" }
    static func language(_ s: TISInputSource) -> String {
        (value(s, kTISPropertyInputSourceLanguages) as? [String])?.first ?? ""
    }

    // Включённые в системе раскладки клавиатуры
    static func layouts() -> [TISInputSource] {
        let filter = [kTISPropertyInputSourceCategory as String: kTISCategoryKeyboardInputSource as String] as CFDictionary
        guard let list = TISCreateInputSourceList(filter, false)?.takeRetainedValue() else { return [] }
        return (list as NSArray as! [TISInputSource]).filter {
            value($0, kTISPropertyInputSourceIsSelectCapable) as? Bool ?? false
        }
    }

    // false, если не включено ни одной раскладки этого языка
    @discardableResult
    static func select(_ wanted: String) -> Bool {
        let fitting = layouts().filter { language($0) == wanted }
        // «Русская — ПК» совпадает с раскладкой Windows, под которую составлены уроки
        var best = fitting.first(where: { wanted == "ru" && id($0) == "com.apple.keylayout.RussianWin" })
        if best == nil {
            if let current = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(), language(current) == wanted {
                return true // подходящая уже выбрана (например, Dvorak для английского курса)
            }
            let usual = ["com.apple.keylayout.ABC", "com.apple.keylayout.US"]
            best = fitting.first(where: { usual.contains(id($0)) }) ?? fitting.first
        }
        guard let layout = best else { return false }
        TISSelectInputSource(layout)
        return true
    }
}

// MARK: - Рабочий экран

enum Palette {
    static func rgb(_ r: Int, _ g: Int, _ b: Int) -> NSColor {
        NSColor(srgbRed: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: 1)
    }
    static let green = rgb(34, 160, 90), yellow = rgb(230, 165, 0), red = rgb(215, 60, 55)
    static let ink = rgb(30, 36, 48), grey = rgb(125, 133, 148), track = rgb(218, 222, 230)
    static let accent = rgb(55, 105, 220), zone = rgb(250, 228, 160), cursor = rgb(200, 218, 255)
    static let background = rgb(242, 244, 248)
}

final class TrainerView: NSView {
    static let stripWidth: CGFloat = 130 // длина полосок строк урока: одинаковая для всех

    // Клавиши цифрового блока и их знаки в тексте урока. Обычный Enter тоже считается, как в Windows
    static let keypad: [Int: Character] = [
        kVK_ANSI_Keypad0: "0", kVK_ANSI_Keypad1: "1", kVK_ANSI_Keypad2: "2", kVK_ANSI_Keypad3: "3",
        kVK_ANSI_Keypad4: "4", kVK_ANSI_Keypad5: "5", kVK_ANSI_Keypad6: "6", kVK_ANSI_Keypad7: "7",
        kVK_ANSI_Keypad8: "8", kVK_ANSI_Keypad9: "9", kVK_ANSI_KeypadDecimal: ".", kVK_ANSI_KeypadPlus: "+",
        kVK_ANSI_KeypadMinus: "-", kVK_ANSI_KeypadMultiply: "*", kVK_ANSI_KeypadDivide: "/",
        kVK_ANSI_KeypadEnter: "⏎", kVK_Return: "⏎"]

    private static let number: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.usesGroupingSeparator = false
        f.maximumFractionDigits = 1
        f.roundingMode = .halfUp
        return f
    }()

    var all = Profile.loadAll()
    var profile: Profile?
    var course: [Lesson]?
    var lesson: Lesson?
    var num = 0, li = 0, pos = 0
    var line = Stat(), total = Stat(), shown = Stat()
    var sw = Stopwatch()
    var t1 = 0, t2 = 0, lessonTicks = 0
    var over = false
    var typed: [(char: Character, ok: Bool)] = []
    private var msgRu = "", msgEn = ""
    private var msgColor = Palette.grey

    override var isFlipped: Bool { true } // начало координат слева сверху, как в Windows
    override var isOpaque: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    var ticks: Int { Int(sw.milliseconds / 54.9254) } // такт таймера оригинала
    var message: String { Lang.t(msgRu, msgEn) }

    func cpm(_ s: Stat, _ ticks: Int) -> Int {
        ticks > 0 ? Int(Double(s.keys - s.errs) * 1092.0 / Double(ticks)) : 0
    }

    private func say(_ color: NSColor, _ ru: String, _ en: String) {
        msgColor = color; msgRu = ru; msgEn = en
        needsDisplay = true
    }

    func use(_ p: Profile) {
        profile = p
        let url = App.lessonFile(["ru.txt", "en.txt", "num.txt"][p.course])
        var lessons: [Lesson] = []
        var problem = ""
        if !FileManager.default.fileExists(atPath: url.path) {
            problem = Lang.t("Файл уроков не найден", "Lesson file not found")
        } else {
            do {
                lessons = try Lesson.load(url)
                if lessons.isEmpty { problem = Lang.t("в файле нет уроков", "the file contains no lessons") }
            } catch { problem = error.localizedDescription }
        }
        if !problem.isEmpty {
            showMessage(Lang.t("Не удалось загрузить уроки", "Could not load the lessons"),
                        Lang.t("Файл: ", "File: ") + url.path + "\n" + problem + "\n\n" +
                        Lang.t("Папка lessons с файлами ru.txt, en.txt, num.txt должна лежать рядом с Virtuoso.app.",
                               "The lessons folder with ru.txt, en.txt and num.txt must be next to Virtuoso.app."))
            course = nil; lesson = nil; needsDisplay = true
            return // окно остаётся открытым: можно выбрать другой курс через «Профиль…»
        }
        course = lessons
        load(p.next[p.course])
        setLayout()
        Profile.saveAll(all, current: p)
    }

    func setLayout() {
        guard let p = profile, p.course != 2 else { return }
        if !Keyboard.select(p.course == 0 ? "ru" : "en") && p.course == 0 && total.keys == 0 && lesson != nil {
            say(Palette.red, "Добавьте раскладку «Русская — ПК»: Системные настройки → Клавиатура → Источники ввода",
                "Add the “Russian – PC” layout: System Settings → Keyboard → Input Sources")
        }
    }

    func load(_ n: Int) {
        guard let course = course, let p = profile else { return }
        num = max(0, min(n, course.count - 1))
        lesson = course[num]
        p.next[p.course] = num
        li = 0; pos = 0; line = Stat(); total = Stat(); shown = Stat()
        sw.reset(); lessonTicks = 0; t1 = 0; t2 = 0; over = false; typed = []
        if p.course == 2 {
            say(Palette.grey, "Печатайте правой рукой на цифровом блоке", "Type with your right hand on the numeric keypad")
        } else {
            say(Palette.grey, "Начните печатать", "Start typing")
        }
    }

    override func keyDown(with event: NSEvent) {
        guard let p = profile, lesson != nil else { return }
        let code = Int(event.keyCode)
        if (code == kVK_Return || code == kVK_ANSI_KeypadEnter) && over { load(p.next[p.course]); return }
        if code == kVK_Escape { restartLine(); return }
        let flags = event.modifierFlags
        if flags.contains(.command) || flags.contains(.control) { return }
        if p.course != 2 {
            for c in event.characters ?? "" {
                // пропускаем служебные клавиши: Return, Tab, Delete, стрелки, F1…
                guard let u = c.unicodeScalars.first?.value else { continue }
                if u >= 0x20 && u != 0x7F && !(0xF700...0xF8FF).contains(u) { press(c) }
            }
            return
        }
        if flags.contains(.option) { return }
        if let c = TrainerView.keypad[code] {
            press(c)
        } else if let c = event.characters?.first, "0123456789".contains(c) {
            say(Palette.red, "Нужен цифровой блок: цифры верхнего ряда не принимаются",
                "Use the numeric keypad: the top-row digits do not count")
        }
    }

    // Esc: строка начинается заново. Статистика урока не сбрасывается: набранное остаётся в total
    // (как после неудачной попытки строки), время засчитывается до последнего нажатия.
    func restartLine() {
        if lesson == nil || over || line.keys == 0 { return }
        lessonTicks += t1; sw.reset(); t1 = 0; t2 = 0
        line = Stat(); shown = Stat(); typed = []; pos = 0
        say(Palette.grey, "Строка начата заново", "Line restarted")
    }

    func press(_ c: Character) {
        guard !over, let p = profile, let current = lesson else { return }
        let s = current.lines[li]
        let ok = c == s[pos]
        sw.start()
        let t = ticks
        line.keys += 1; total.keys += 1; msgRu = ""; msgEn = ""
        if !ok {
            line.errs += 1; total.errs += 1
            if p.sound { ErrorSound.play() }
        }
        if pos >= 2 { // аритмичность: соседние интервалы различаются более чем на 2 такта
            let d = abs((t - t1) - (t1 - t2)), v = cpm(line, t)
            if v > 0 && d > 2 && Double(d) * 1092 * 100.0 / Double(v) > Double(Rules.jerk[p.level]) {
                line.arr += 100.0 / Double(s.count)
                total.arr += 100.0 / Double(current.total)
            }
        }
        t2 = t1; t1 = t
        if ok || !p.wait { typed.append((char: s[pos], ok: ok)); pos += 1 }
        if pos == s.count { endLine() }
        needsDisplay = true
    }

    private func names(_ parts: String?...) -> String {
        parts.compactMap { $0 }.joined(separator: ", ")
    }

    private func endLine() {
        guard let p = profile, let current = lesson, let lessons = course else { return }
        var errorsOk = Rules.lowOk(Double(line.errs), Rules.lineErr(p.level))
        var rhythmOk = Rules.lowOk(line.arr, Rules.arr(p.level, current.relief))
        lessonTicks += ticks; sw.reset(); t1 = 0; t2 = 0
        shown = line; line = Stat(); typed = []; pos = 0
        if errorsOk && rhythmOk {
            li += 1
            say(Palette.green, "Строка принята", "Line passed")
        } else {
            say(Palette.red,
                "Повторите строку: " + names(errorsOk ? nil : "ошибки", rhythmOk ? nil : "аритмичность"),
                "Repeat the line: " + names(errorsOk ? nil : "errors", rhythmOk ? nil : "uneven rhythm"))
        }
        if li < current.lines.count { return }
        over = true
        let speedOk = Rules.speedOk(cpm(total, lessonTicks), Rules.speed(p.level, current.relief))
        errorsOk = Rules.lowOk(Double(total.errs), Rules.lessonErr(p.level, total.keys))
        rhythmOk = Rules.lowOk(total.arr, Rules.arr(p.level, current.relief))
        if speedOk && errorsOk && rhythmOk {
            if num == lessons.count - 1 {
                say(Palette.green, "Поздравляю! Вы завершили курс!", "Congratulations! You have completed the course!")
            } else {
                p.next[p.course] = num + 1
                say(Palette.green, "Урок выполнен. Enter — следующий урок", "Lesson passed. Press Enter for the next one")
            }
        } else {
            let ru = names(speedOk ? nil : "скорость", errorsOk ? nil : "ошибки", rhythmOk ? nil : "аритмичность")
            let en = names(speedOk ? nil : "speed", errorsOk ? nil : "errors", rhythmOk ? nil : "uneven rhythm")
            say(Palette.red, "Урок не засчитан: " + ru + ". Enter — заново",
                "Lesson not passed: " + en + ". Press Enter to retry")
        }
        Profile.saveAll(all, current: p)
    }

    // MARK: Рисование (те же координаты, что и в Windows: поле 1000 × 600, масштабируется с окном)

    private func text(_ s: String, _ font: NSFont, _ color: NSColor, _ rect: NSRect,
                      _ alignment: NSTextAlignment = .left) {
        let style = NSMutableParagraphStyle()
        style.alignment = alignment
        (s as NSString).draw(in: rect, withAttributes: [.font: font, .foregroundColor: color, .paragraphStyle: style])
    }

    private func fill(_ color: NSColor, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) {
        color.setFill()
        NSRect(x: x, y: y, width: width, height: height).fill()
    }

    override func draw(_ dirtyRect: NSRect) {
        fill(Palette.background, 0, 0, bounds.width, bounds.height)
        let small = NSFont.systemFont(ofSize: 15)
        guard let p = profile, let current = lesson, let lessons = course else {
            if profile == nil || course == nil {
                text(Lang.t("Выберите профиль: меню «Профиль» вверху экрана",
                            "Choose a profile: the “Profile” menu at the top of the screen"),
                     small, Palette.grey, NSRect(x: 20, y: 20, width: bounds.width - 40, height: 60))
            }
            return
        }
        let k = min(bounds.width / 1000, bounds.height / 600)
        guard k > 0.05, let context = NSGraphicsContext.current?.cgContext else { return }
        context.saveGState()
        defer { context.restoreGState() }
        context.translateBy(x: (bounds.width - 1000 * k) / 2, y: 0)
        context.scaleBy(x: k, y: k)

        // Menlo: в системном SF Mono русские буквы стоят вплотную («шщшщ» сливается)
        let mono = NSFont(name: "Menlo-Regular", size: 24) ?? NSFont.monospacedSystemFont(ofSize: 24, weight: .regular)
        text(current.heading, NSFont.boldSystemFont(ofSize: 21), Palette.ink,
             NSRect(x: 0, y: 14, width: 1000, height: 32), .center)
        text(current.help, small, Palette.grey, NSRect(x: 40, y: 52, width: 920, height: 72), .center)
        fill(NSColor.white, 40, 128, 920, 232)
        fill(Palette.track, 60, 231, 880, 2)

        // сверху набранное, снизу оставшееся
        // знакоместо чуть шире знака, чтобы соседние «ш» и «щ» не сливались
        let cw = (String(repeating: "0", count: 100) as NSString).size(withAttributes: [.font: mono]).width / 100 + 1
        let cx: CGFloat = 420
        func put(_ c: Character, _ x: CGFloat, _ y: CGFloat, _ color: NSColor) {
            let glyph = String(c) as NSString
            let attributes: [NSAttributedString.Key: Any] = [.font: mono, .foregroundColor: color]
            // знак из запасного шрифта (⏎) может быть шире знакоместа: сжимаем, чтобы не налезал на соседний
            let width = max(glyph.size(withAttributes: attributes).width, 1)
            let squeeze = min(1, cw / width)
            context.saveGState()
            context.translateBy(x: x + (cw - width * squeeze) / 2, y: y)
            context.scaleBy(x: squeeze, y: 1)
            glyph.draw(at: .zero, withAttributes: attributes)
            context.restoreGState()
        }
        for (i, item) in typed.enumerated() {
            let x = cx - CGFloat(typed.count - i) * cw
            if x >= 56 { put(item.char, x, 192, item.ok ? Palette.ink : Palette.red) }
        }
        if !over && li < current.lines.count {
            fill(Palette.cursor, cx - 1, 244, cw + 2, 34)
            let s = current.lines[li]
            var i = pos
            while i < s.count && cx + CGFloat(i - pos + 1) * cw < 950 {
                put(s[i], cx + CGFloat(i - pos) * cw, 248, Palette.ink)
                i += 1
            }
        }
        text(message, small, msgColor, NSRect(x: 40, y: 318, width: 920, height: 28), .center)

        // полоски строк урока
        let step = min(14, 190 / CGFloat(current.lines.count))
        for i in 0..<current.lines.count {
            fill(i < li ? Palette.green : i == li ? Palette.accent : Palette.track,
                 40, 385 + CGFloat(i) * step, TrainerView.stripWidth, step * 0.6)
        }

        let cur = line.keys > 0 ? line : shown
        let errors = Lang.t("ошибки", "errors"), rhythm = Lang.t("аритмичность", "uneven rhythm")
        text(Lang.t("СТРОКА", "LINE"), small, Palette.grey, NSRect(x: 200, y: 405, width: 90, height: 30))
        text(Lang.t("УРОК", "LESSON"), small, Palette.grey, NSRect(x: 200, y: 515, width: 90, height: 30))
        gauge(530, 380, errors, Double(cur.errs), Rules.lineErr(p.level), speed: false, has: cur.keys > 0)
        gauge(760, 380, rhythm, cur.arr, Rules.arr(p.level, current.relief), speed: false, has: cur.keys > 0)
        gauge(300, 490, Lang.t("скорость", "speed"), Double(cpm(total, lessonTicks + ticks)),
              Rules.speed(p.level, current.relief), speed: true, has: total.keys > 1)
        gauge(530, 490, errors, Double(total.errs), Rules.lessonErr(p.level, over ? total.keys : current.total),
              speed: false, has: total.keys > 0)
        gauge(760, 490, rhythm, total.arr, Rules.arr(p.level, current.relief), speed: false, has: total.keys > 0)
        let status = Lang.en
            ? ["beginner", "intermediate", "advanced"][p.level] + " level  ·  lesson \(num + 1) of \(lessons.count)"
            : ["слабое", "среднее", "высшее"][p.level] + " мастерство  ·  урок \(num + 1) из \(lessons.count)"
        text(p.name + "  ·  " + status, small, Palette.grey, NSRect(x: 0, y: 574, width: 1000, height: 24), .center)
    }

    // зелёный — норма, жёлтый — на грани (решает случай), красный — переделывать
    private func gauge(_ x: CGFloat, _ y: CGFloat, _ name: String, _ v: Double, _ r: Rules.Limits,
                       speed: Bool, has: Bool) {
        let lo = Double(r.lo), hi = Double(r.hi)
        var color = Palette.grey
        if has {
            let good = speed ? v > hi : v <= lo
            let bad = speed ? v <= lo : v > hi
            color = good ? Palette.green : bad ? Palette.red : Palette.yellow
        }
        let top = max(hi, 1) * (speed ? 1.25 : 1.6)
        let w: CGFloat = 190
        let small = NSFont.systemFont(ofSize: 15)
        text(name, small, Palette.grey, NSRect(x: x, y: y + 8, width: 140, height: 24))
        text(TrainerView.number.string(from: NSNumber(value: v)) ?? "", NSFont.boldSystemFont(ofSize: 21), color,
             NSRect(x: x, y: y, width: w, height: 32), .right)
        fill(Palette.track, x, y + 40, w, 10)
        fill(Palette.zone, x + w * CGFloat(lo / top), y + 40, w * CGFloat((hi - lo) / top), 10)
        fill(color, x, y + 42, w * CGFloat(min(v / top, 1)), 6)
        text(Lang.t("норма", "target") + (speed ? " > \(r.hi)" : " ≤ \(r.lo)"), small, Palette.grey,
             NSRect(x: x, y: y + 54, width: w, height: 24))
    }
}

// MARK: - Окно «Профиль…»

final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

final class ProfileDialog: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSWindowDelegate {
    private(set) var all: [Profile]
    private let current: Profile?
    private var result: Profile?
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 392, height: 450),
                          styleMask: [.titled, .closable], backing: .buffered, defer: false)
    private let name = NSTextField(frame: NSRect(x: 16, y: 30, width: 360, height: 24))
    private let list = NSTableView()
    private var levels: [NSButton] = [], courses: [NSButton] = []
    private let wait = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let info = NSTextField(wrappingLabelWithString: "")

    init(all: [Profile], current: Profile?) {
        self.all = all
        self.current = current
        super.init()
        window.title = Lang.t("Список учеников", "Students")
        window.isReleasedWhenClosed = false
        window.delegate = self
        let root = FlippedView(frame: NSRect(x: 0, y: 0, width: 392, height: 450))
        window.contentView = root

        let label = NSTextField(labelWithString: Lang.t("Имя", "Name"))
        label.frame = NSRect(x: 14, y: 8, width: 200, height: 18)
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("name"))
        column.width = 340
        column.isEditable = false
        list.addTableColumn(column)
        list.headerView = nil
        list.dataSource = self
        list.delegate = self
        let scroll = NSScrollView(frame: NSRect(x: 16, y: 62, width: 360, height: 104))
        scroll.documentView = list
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder

        levels = radios(root, Lang.t("Мастерство", "Skill level"), 172,
                        [Lang.t("Слабое", "Beginner"), Lang.t("Среднее", "Intermediate"), Lang.t("Высшее", "Advanced")])
        courses = radios(root, Lang.t("Курс", "Course"), 238,
                         [Lang.t("Русский", "Russian"), "English", Lang.t("Цифры", "Numpad")])
        wait.title = Lang.t("Ждать верной клавиши (иначе пропускать опечатки)",
                            "Wait for the correct key (otherwise typos are skipped)")
        wait.frame = NSRect(x: 16, y: 312, width: 364, height: 22)
        wait.state = .on
        info.frame = NSRect(x: 14, y: 346, width: 364, height: 36)

        let delete = NSButton(title: Lang.t("Удалить", "Delete"), target: self, action: #selector(deletePressed))
        let cancel = NSButton(title: Lang.t("Отмена", "Cancel"), target: self, action: #selector(cancelPressed))
        let ok = NSButton(title: "OK", target: self, action: #selector(okPressed))
        cancel.keyEquivalent = "\u{1b}"
        ok.keyEquivalent = "\r"
        delete.frame = NSRect(x: 10, y: 402, width: 104, height: 32)
        cancel.frame = NSRect(x: 172, y: 402, width: 104, height: 32)
        ok.frame = NSRect(x: 278, y: 402, width: 104, height: 32)
        for view in [label, name, scroll, wait, info, delete, cancel, ok] as [NSView] { root.addSubview(view) }

        set(levels, 1)
        set(courses, 0)
        if let c = current, let row = all.firstIndex(where: { $0 === c }) {
            list.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
            fillFields()
        }
    }

    // Группа переключателей: общее действие делает кнопки в одной рамке взаимоисключающими
    private func radios(_ root: NSView, _ title: String, _ top: CGFloat, _ titles: [String]) -> [NSButton] {
        let box = NSBox(frame: NSRect(x: 12, y: top, width: 368, height: 60))
        box.title = title
        let content = FlippedView()
        box.contentView = content
        var buttons: [NSButton] = []
        for (i, caption) in titles.enumerated() {
            let button = NSButton(radioButtonWithTitle: caption, target: self, action: #selector(picked))
            button.frame = NSRect(x: 8 + CGFloat(i) * 118, y: 8, width: 116, height: 20)
            content.addSubview(button)
            buttons.append(button)
        }
        root.addSubview(box)
        return buttons
    }
    @objc private func picked() {}
    private func set(_ group: [NSButton], _ index: Int) {
        for (i, button) in group.enumerated() { button.state = i == index ? .on : .off }
    }
    private func get(_ group: [NSButton]) -> Int {
        group.firstIndex(where: { $0.state == .on }) ?? 0
    }

    func numberOfRows(in tableView: NSTableView) -> Int { all.count }
    func tableView(_ tableView: NSTableView, objectValueFor tableColumn: NSTableColumn?, row: Int) -> Any? {
        all[row].name
    }
    func tableViewSelectionDidChange(_ notification: Notification) { fillFields() }

    private func fillFields() {
        let row = list.selectedRow
        guard row >= 0 && row < all.count else { return }
        let p = all[row]
        name.stringValue = p.name
        set(levels, p.level)
        set(courses, p.course)
        wait.state = p.wait ? .on : .off
        info.stringValue = Lang.t("Текущий урок: рус. \(p.next[0] + 1), англ. \(p.next[1] + 1), цифры \(p.next[2] + 1)",
                                  "Current lesson: Russian \(p.next[0] + 1), English \(p.next[1] + 1), numpad \(p.next[2] + 1)")
    }

    @objc private func okPressed() {
        let typedName = clean(name.stringValue.replacingOccurrences(of: "|", with: ""))
        if typedName.isEmpty { showMessage(Lang.t("Введите имя", "Please enter a name")); return }
        let p = all.first(where: { $0.name == typedName }) ?? Profile(name: typedName)
        if !all.contains(where: { $0 === p }) { all.append(p) }
        p.level = get(levels)
        p.course = get(courses)
        p.wait = wait.state == .on
        result = p
        NSApp.stopModal()
    }

    @objc private func cancelPressed() { NSApp.stopModal() }

    @objc private func deletePressed() {
        let row = list.selectedRow
        guard row >= 0 && row < all.count else { return }
        let alert = NSAlert()
        alert.messageText = Lang.t("Удалить «\(all[row].name)»?", "Delete “\(all[row].name)”?")
        alert.addButton(withTitle: Lang.t("Удалить", "Delete"))
        alert.addButton(withTitle: Lang.t("Отмена", "Cancel"))
        if alert.runModal() != .alertFirstButtonReturn { return }
        list.deselectAll(nil)
        all.remove(at: row)
        list.reloadData()
        name.stringValue = ""
        info.stringValue = ""
        Profile.saveAll(all, current: current)
    }

    func windowWillClose(_ notification: Notification) { NSApp.stopModal() }

    func run() -> Profile? {
        window.center()
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(name)
        NSApp.runModal(for: window)
        window.orderOut(nil)
        return result
    }
}

// MARK: - Приложение, окно и меню

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuItemValidation {
    var view: TrainerView!
    var window: NSWindow!

    func applicationDidFinishLaunching(_ notification: Notification) {
        Lang.load()
        view = TrainerView(frame: NSRect(x: 0, y: 0, width: 1000, height: 600))
        window = NSWindow(contentRect: view.frame, styleMask: [.titled, .closable, .miniaturizable, .resizable],
                          backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        window.contentMinSize = NSSize(width: 700, height: 450)
        window.delegate = self
        window.center()
        updateTitles()
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(view)
        NSApp.activate(ignoringOtherApps: true)
        perform(#selector(start), with: nil, afterDelay: 0)
    }

    @objc private func start() {
        if view.all.isEmpty { chooseProfile() } else { view.use(view.all[0]) }
    }

    private func chooseProfile() {
        view.sw.stop()
        let dialog = ProfileDialog(all: view.all, current: view.profile)
        let chosen = dialog.run()
        view.all = dialog.all
        window.makeKeyAndOrderFront(nil)
        if let p = chosen { view.use(p); return }
        if view.profile == nil || !view.all.contains(where: { $0 === view.profile }) {
            if let first = view.all.first { view.use(first) } else { NSApp.terminate(nil) }
        }
    }

    // пауза, пока окно неактивно; при возврате снова включается нужная раскладка
    func windowDidResignKey(_ notification: Notification) { view.sw.stop() }
    func windowDidBecomeKey(_ notification: Notification) { view.setLayout() }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }
    func applicationWillTerminate(_ notification: Notification) {
        if let p = view?.profile { Profile.saveAll(view.all, current: p) }
    }

    private func updateTitles() {
        window.title = Lang.t("Виртуоз", "Virtuoso")
        buildMenu()
    }

    private func submenu(_ bar: NSMenu, _ title: String) -> NSMenu {
        let holder = NSMenuItem()
        let menu = NSMenu(title: title)
        holder.submenu = menu
        bar.addItem(holder)
        return menu
    }

    @discardableResult
    private func item(_ menu: NSMenu, _ title: String, _ action: Selector?, _ key: String = "",
                      target: AnyObject? = nil) -> NSMenuItem {
        let result = menu.addItem(withTitle: title, action: action, keyEquivalent: key)
        result.target = target
        return result
    }

    private func buildMenu() {
        let bar = NSMenu()

        let app = submenu(bar, Lang.t("Виртуоз", "Virtuoso"))
        item(app, Lang.t("О программе «Виртуоз»", "About Virtuoso"),
             #selector(NSApplication.orderFrontStandardAboutPanel(_:)))
        app.addItem(.separator())
        item(app, Lang.t("Скрыть «Виртуоз»", "Hide Virtuoso"), #selector(NSApplication.hide(_:)), "h")
        item(app, Lang.t("Скрыть остальные", "Hide Others"), #selector(NSApplication.hideOtherApplications(_:)), "h")
            .keyEquivalentModifierMask = [.command, .option]
        item(app, Lang.t("Показать все", "Show All"), #selector(NSApplication.unhideAllApplications(_:)))
        app.addItem(.separator())
        item(app, Lang.t("Завершить «Виртуоз»", "Quit Virtuoso"), #selector(NSApplication.terminate(_:)), "q")

        let profile = submenu(bar, Lang.t("Профиль", "Profile"))
        item(profile, Lang.t("Профиль…", "Profile…"), #selector(menuProfile), "o", target: self)
        item(profile, Lang.t("Показать файл профилей в Finder", "Show the profiles file in Finder"),
             #selector(menuReveal), target: self)

        // без этого меню в поле имени не работают ⌘C, ⌘V и ⌘A
        let edit = submenu(bar, Lang.t("Правка", "Edit"))
        item(edit, Lang.t("Вырезать", "Cut"), #selector(NSText.cut(_:)), "x")
        item(edit, Lang.t("Скопировать", "Copy"), #selector(NSText.copy(_:)), "c")
        item(edit, Lang.t("Вставить", "Paste"), #selector(NSText.paste(_:)), "v")
        item(edit, Lang.t("Выбрать все", "Select All"), #selector(NSText.selectAll(_:)), "a")

        let lesson = submenu(bar, Lang.t("Урок", "Lesson"))
        item(lesson, Lang.t("Урок заново", "Restart lesson"), #selector(menuRestart), "r", target: self)
        item(lesson, Lang.t("Предыдущий урок", "Previous lesson"), #selector(menuPrevious), "[", target: self)
        item(lesson, Lang.t("Следующий урок", "Next lesson"), #selector(menuNext), "]", target: self)

        // звук и режим ошибок хранятся в профиле ученика, язык — общий
        let settings = submenu(bar, Lang.t("Настройки", "Settings"))
        item(settings, Lang.t("Звук ошибки", "Error sound"), #selector(menuSound), target: self)
        item(settings, Lang.t("Ждать верной клавиши", "Wait for the correct key"), #selector(menuWait), target: self)
        let language = item(settings, Lang.t("Язык интерфейса", "Interface language"), nil)
        let languages = NSMenu(title: language.title)
        language.submenu = languages
        // названия языков всегда пишутся на самих этих языках
        item(languages, "Русский", #selector(menuRussian), target: self)
        item(languages, "English", #selector(menuEnglish), target: self)

        let windows = submenu(bar, Lang.t("Окно", "Window"))
        item(windows, Lang.t("Свернуть", "Minimize"), #selector(NSWindow.performMiniaturize(_:)), "m")
        item(windows, Lang.t("Изменить масштаб", "Zoom"), #selector(NSWindow.performZoom(_:)))
        item(windows, Lang.t("Закрыть", "Close"), #selector(NSWindow.performClose(_:)), "w")

        NSApp.mainMenu = bar
        NSApp.windowsMenu = windows
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if NSApp.modalWindow != nil { return false }
        let action = menuItem.action
        if action == #selector(menuSound) {
            menuItem.state = view.profile?.sound == true ? .on : .off
            return view.profile != nil
        }
        if action == #selector(menuWait) {
            menuItem.state = view.profile?.wait == true ? .on : .off
            return view.profile != nil
        }
        if action == #selector(menuRussian) { menuItem.state = Lang.en ? .off : .on }
        if action == #selector(menuEnglish) { menuItem.state = Lang.en ? .on : .off }
        if action == #selector(menuRestart) || action == #selector(menuPrevious) || action == #selector(menuNext) {
            return view.lesson != nil
        }
        return true
    }

    @objc private func menuProfile() { chooseProfile() }
    @objc private func menuReveal() {
        if FileManager.default.fileExists(atPath: Profile.file.path) {
            NSWorkspace.shared.activateFileViewerSelecting([Profile.file])
        } else {
            NSWorkspace.shared.open(App.dataDir)
        }
    }
    @objc private func menuRestart() { view.load(view.num) }
    @objc private func menuPrevious() { view.load(view.num - 1) }
    @objc private func menuNext() { view.load(view.num + 1) }
    @objc private func menuSound() {
        guard let p = view.profile else { return }
        p.sound.toggle()
        Profile.saveAll(view.all, current: p)
        if p.sound { ErrorSound.play() } // при включении сразу слышно, работает ли звук
    }
    @objc private func menuWait() {
        guard let p = view.profile else { return }
        p.wait.toggle()
        Profile.saveAll(view.all, current: p)
    }
    @objc private func menuRussian() { setLanguage(false) }
    @objc private func menuEnglish() { setLanguage(true) }
    private func setLanguage(_ english: Bool) {
        Lang.set(english)
        updateTitles()
        view.needsDisplay = true
    }
}

// MARK: - main

NSSetUncaughtExceptionHandler { e in
    App.log((e.reason ?? e.name.rawValue) + "\n" + e.callStackSymbols.joined(separator: "\n"))
}
NSWindow.allowsAutomaticWindowTabbing = false
let application = VirtuosoApplication.shared
application.setActivationPolicy(.regular)
application.appearance = NSAppearance(named: .aqua) // экран нарисован светлым, как в Windows
let appDelegate = AppDelegate()
application.delegate = appDelegate
application.run()
