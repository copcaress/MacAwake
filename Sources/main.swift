import AppKit
import Foundation
import ServiceManagement

// build.sh embeds the reviewed shell script. No external, user-writable
// script is executed with elevated privileges.
let watchdog = WATCHDOG_PLACEHOLDER

func tr(_ english: String, _ russian: String) -> String {
    let language = UserDefaults.standard.stringArray(forKey: "AppleLanguages")?.first
        ?? Locale.preferredLanguages.first ?? "en"
    return language.hasPrefix("ru") ? russian : english
}

func output(_ path: String, _ arguments: [String]) -> (Int32, String) {
    let process = Process()
    let pipe = Pipe()
    process.executableURL = URL(fileURLWithPath: path)
    process.arguments = arguments
    process.standardOutput = pipe
    process.standardError = pipe
    do { try process.run() } catch { return (-1, error.localizedDescription) }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    return (process.terminationStatus, String(decoding: data, as: UTF8.self))
}

func quote(_ text: String) -> String {
    "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
}

func sleepDisabled() -> Bool? {
    let (rc, text) = output("/usr/sbin/ioreg", ["-r", "-n", "IOPMrootDomain", "-d", "1"])
    guard rc == 0 else { return nil }
    if text.contains("\"SleepDisabled\" = Yes") { return true }
    if text.contains("\"SleepDisabled\" = No") { return false }
    let (code, settings) = output("/usr/bin/pmset", ["-g"])
    guard code == 0, settings.contains("System-wide power settings") else { return nil }
    return settings.range(of: #"(?m)^\s*SleepDisabled\s+1\s*$"#, options: .regularExpression) != nil
}

func authorize(_ command: String) -> (Int32, String) {
    output("/usr/bin/osascript", ["-e", "on run argv", "-e", "with timeout of 18000 seconds",
        "-e", "do shell script (item 1 of argv) with administrator privileges",
        "-e", "end timeout", "-e", "end run", "--", command])
}

@MainActor final class AwakeApp: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let loginService = SMAppService.mainApp
    private var item: NSStatusItem!
    private var timer: Timer?
    private var token: URL?
    private var deadline: Date?
    private var pending = false
    private var stopping = false
    private var started = false
    private var enabled: Bool?
    private let batteryLimit = 30

    func applicationDidFinishLaunching(_ notification: Notification) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.menu = NSMenu()
        item.menu?.delegate = self
        item.menu?.autoenablesItems = false
        update()
        if let menu = item.menu { menuWillOpen(menu) }
        timer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.update() }
        }
        RunLoop.main.add(timer!, forMode: .common)
    }

    private func update() {
        enabled = sleepDisabled()
        if token != nil && enabled == true {
            started = true
            pending = false
        }
        if token != nil && ((started && enabled == false)
            || (deadline.map { $0 <= Date() } ?? false)
            || ProcessInfo.processInfo.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue) {
            requestStop()
        }
        if stopping && enabled == false {
            stopping = false
            started = false
            deadline = nil
        }
        let active = enabled == true
        let image = NSImage(systemSymbolName: active ? "bolt.circle.fill" : "moon.zzz",
                            accessibilityDescription: active ? tr("Sleep disabled", "Сон отключён") : tr("Normal sleep", "Обычный сон"))
        image?.isTemplate = true
        item.button?.image = image
        item.button?.toolTip = "MacAwake · " + (active ? tr("Awake", "Без сна") : tr("Normal sleep", "Обычный сон"))
    }

    private func menuItem(_ title: String, _ action: Selector?, enabled: Bool = true, tag: Int = 0) -> NSMenuItem {
        let entry = NSMenuItem(title: title, action: action, keyEquivalent: "")
        entry.target = self
        entry.isEnabled = enabled
        entry.tag = tag
        return entry
    }

    func menuWillOpen(_ menu: NSMenu) {
        update()
        menu.removeAllItems()
        let status: String
        if pending { status = tr("Waiting for authorization…", "Ожидает подтверждения…") }
        else if stopping { status = tr("Restoring sleep…", "Восстанавливается сон…") }
        else if enabled == nil { status = tr("Sleep state unavailable", "Не удалось прочитать состояние сна") }
        else if enabled == true, token != nil, let end = deadline {
            let minutes = max(0, Int(ceil(end.timeIntervalSinceNow / 60)))
            status = tr("Awake · \(minutes) min remaining", "Без сна · осталось \(minutes) мин")
        } else if enabled == true {
            status = tr("Sleep disabled outside MacAwake", "Сон отключён вне MacAwake")
        } else {
            status = tr("Normal sleep", "Обычный сон включён")
        }
        menu.addItem(menuItem(status, nil, enabled: false))
        menu.addItem(.separator())
        if enabled == true || pending || token != nil || stopping {
            menu.addItem(menuItem(tr("Restore normal sleep", "Вернуть обычный сон"), #selector(stopClicked), enabled: !pending && !stopping))
        } else {
            for (hours, title) in [(1, tr("Stay awake for 1 hour", "Не спать 1 час")),
                                   (2, tr("Stay awake for 2 hours", "Не спать 2 часа")),
                                   (4, tr("Stay awake for 4 hours", "Не спать 4 часа"))] {
                menu.addItem(menuItem(title, #selector(startClicked(_:)), enabled: enabled == false, tag: hours))
            }
        }
        menu.addItem(.separator())
        menu.addItem(menuItem(tr("Safety: battery ≤ 30%, heat, timer", "Защита: батарея ≤ 30%, перегрев, таймер"), nil, enabled: false))
        menu.addItem(.separator())
        let login = menuItem(tr("Launch at Login", "Запускать при входе в систему"), #selector(toggleLogin))
        login.state = loginService.status == .enabled ? .on : (loginService.status == .requiresApproval ? .mixed : .off)
        menu.addItem(login)
        menu.addItem(.separator())
        menu.addItem(menuItem(tr("Quit MacAwake", "Выйти из MacAwake"), #selector(quitClicked)))
    }

    private func alert(_ title: String, _ message: String) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }

    @objc private func startClicked(_ sender: NSMenuItem) {
        guard [1, 2, 4].contains(sender.tag), !pending, enabled == false, token == nil else { return }
        let battery = output("/usr/bin/pmset", ["-g", "batt"]).1
        if !battery.contains("AC Power") {
            let percentage = battery.range(of: #"\d+(?=%)"#, options: .regularExpression).flatMap { Int(battery[$0]) }
            guard let percentage, percentage > batteryLimit else {
                alert(tr("Charge your Mac", "Нужна зарядка"),
                      tr("MacAwake requires more than 30% battery when unplugged.", "MacAwake не отключит сон при заряде 30% или ниже."))
                return
            }
        }
        guard ProcessInfo.processInfo.thermalState.rawValue < ProcessInfo.ThermalState.serious.rawValue else {
            alert(tr("Mac is too warm", "Mac нагрелся"), tr("Let it cool down before starting.", "Дайте ноутбуку остыть перед включением режима."))
            return
        }
        let file = URL(fileURLWithPath: "/private/tmp", isDirectory: true)
            .appendingPathComponent("MacAwake-\(UUID().uuidString).lease")
        guard FileManager.default.createFile(atPath: file.path, contents: Data(), attributes: [.posixPermissions: 0o600]) else {
            alert(tr("Could not start", "Не удалось запустить"), tr("The session marker could not be created.", "Не создан временный маркер сеанса."))
            return
        }
        token = file
        deadline = Date().addingTimeInterval(Double(sender.tag) * 3600)
        started = false
        pending = true
        let expiry = Int(deadline!.timeIntervalSince1970)
        let pid = ProcessInfo.processInfo.processIdentifier
        // The authorized shell remains alive for the entire lease.
        let command = "/bin/sh -c " + quote(watchdog) + " -- " + quote(file.path) + " \(pid) \(expiry) \(batteryLimit)"
        update()
        DispatchQueue.global(qos: .userInitiated).async {
            let (rc, message) = authorize(command)
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                if let current = self.token, current != file { return }
                let wasStarted = self.started
                let wasCurrent = self.token == file
                self.pending = false
                self.requestStop()
                self.update()
                if rc != 0 && !message.contains("-128") && wasCurrent {
                    self.alert(tr("Could not start session", "Не удалось включить режим"), message.trimmingCharacters(in: .whitespacesAndNewlines))
                } else if rc == 0 && wasCurrent && !wasStarted {
                    self.alert(tr("Sleep stayed enabled", "Сон не отключился"), tr("The session ended before the system confirmed the sleep override.", "Сеанс завершился до подтверждения системного флага."))
                }
            }
        }
    }

    private func requestStop() {
        if let file = token {
            try? FileManager.default.removeItem(at: file)
            token = nil
            stopping = enabled == true
        }
        deadline = nil
    }

    @objc private func stopClicked() {
        if token != nil { requestStop(); update(); return }
        guard enabled == true, !pending else { return }
        pending = true
        update()
        DispatchQueue.global(qos: .userInitiated).async {
            let (rc, message) = authorize("/usr/bin/pmset -a disablesleep 0")
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.pending = false
                self.update()
                if rc != 0 && !message.contains("-128") {
                    self.alert(tr("Could not restore sleep", "Не удалось вернуть сон"), message)
                }
            }
        }
    }

    @objc private func toggleLogin() {
        do {
            switch loginService.status {
            case .enabled: try loginService.unregister()
            case .requiresApproval: SMAppService.openSystemSettingsLoginItems()
            default: try loginService.register()
            }
        } catch { alert(tr("Could not change Login Item", "Не удалось изменить автозапуск"), error.localizedDescription) }
    }

    @objc private func quitClicked() { NSApp.terminate(nil) }
    func applicationWillTerminate(_ notification: Notification) {
        requestStop()
        timer?.invalidate()
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let delegate = AwakeApp()
    app.delegate = delegate
    app.run()
}
