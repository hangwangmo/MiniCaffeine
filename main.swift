import Cocoa
import IOKit.pwr_mgt
import ServiceManagement

// MARK: - 설정 키

enum Pref {
    static let preventDisplaySleep = "preventDisplaySleep"   // 디스플레이 잠자기도 방지
    static let activateOnLaunch = "activateOnLaunch"         // 앱 실행 시 자동으로 켜기
    static let resumeOnUnlock = "resumeOnUnlock"             // 잠금 해제 시 다시 켜기
    static let durationMinutes = "durationMinutes"           // 0 = 무제한
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let defaults = UserDefaults.standard
    private var statusItem: NSStatusItem!
    private let menu = NSMenu()

    private var assertionID: IOPMAssertionID = 0
    private var isActive = false
    private var deadline: Date?
    private var expiryTimer: Timer?
    private var refreshTimer: Timer?
    private var stoppedByLock = false

    private let durations: [(title: String, minutes: Int)] = [
        ("무제한", 0), ("15분", 15), ("30분", 30), ("1시간", 60), ("2시간", 120), ("5시간", 300),
    ]

    // MARK: 시작

    func applicationDidFinishLaunching(_ notification: Notification) {
        defaults.register(defaults: [
            Pref.preventDisplaySleep: true,
            Pref.activateOnLaunch: true,
            Pref.resumeOnUnlock: false,
            Pref.durationMinutes: 0,
        ])

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        menu.delegate = self
        // 좌클릭 = 토글, 우클릭(또는 ⌃클릭) = 메뉴
        if let button = statusItem.button {
            button.target = self
            button.action = #selector(statusItemClicked)
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }

        let dnc = DistributedNotificationCenter.default()
        dnc.addObserver(self, selector: #selector(screenLocked),
                        name: NSNotification.Name("com.apple.screenIsLocked"), object: nil)
        dnc.addObserver(self, selector: #selector(screenUnlocked),
                        name: NSNotification.Name("com.apple.screenIsUnlocked"), object: nil)

        if defaults.bool(forKey: Pref.activateOnLaunch) { activate() }
        updateIcon()
    }

    func applicationWillTerminate(_ notification: Notification) {
        deactivate()
    }

    // MARK: 카페인 켜기 / 끄기

    private func activate() {
        releaseAssertion()
        let type = defaults.bool(forKey: Pref.preventDisplaySleep)
            ? kIOPMAssertionTypePreventUserIdleDisplaySleep
            : kIOPMAssertionTypePreventUserIdleSystemSleep
        var id: IOPMAssertionID = 0
        let result = IOPMAssertionCreateWithName(type as CFString,
                                                 IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                                 "MiniCaffeine active" as CFString, &id)
        guard result == kIOReturnSuccess else {
            isActive = false
            updateIcon()
            return
        }
        assertionID = id
        isActive = true
        stoppedByLock = false

        expiryTimer?.invalidate()
        expiryTimer = nil
        let minutes = defaults.integer(forKey: Pref.durationMinutes)
        if minutes > 0 {
            let end = Date().addingTimeInterval(TimeInterval(minutes * 60))
            deadline = end
            let t = Timer(fire: end, interval: 0, repeats: false) { [weak self] _ in self?.deactivate() }
            RunLoop.main.add(t, forMode: .common)
            expiryTimer = t
        } else {
            deadline = nil
        }
        updateIcon()
    }

    private func deactivate() {
        releaseAssertion()
        expiryTimer?.invalidate()
        expiryTimer = nil
        deadline = nil
        isActive = false
        updateIcon()
    }

    private func releaseAssertion() {
        if assertionID != 0 {
            IOPMAssertionRelease(assertionID)
            assertionID = 0
        }
    }

    // MARK: 화면 잠금 감지 (⌃⌘Q)

    @objc private func screenLocked() {
        guard isActive else { return }
        // 사용자가 직접 잠근 경우(직전에 키/마우스 입력이 있음)에만 멈춘다.
        // 유휴 상태에서 시스템이 자동으로 잠근 경우는 무시.
        let idle = CGEventSource.secondsSinceLastEventType(
            .combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
        guard idle < 10 else { return }
        deactivate()
        stoppedByLock = true
    }

    @objc private func screenUnlocked() {
        if stoppedByLock && defaults.bool(forKey: Pref.resumeOnUnlock) { activate() }
        stoppedByLock = false
    }

    // MARK: 상태 표시줄

    private func updateIcon() {
        guard let button = statusItem?.button else { return }
        let name = isActive ? "cup.and.saucer.fill" : "cup.and.saucer"
        let image = NSImage(systemSymbolName: name,
                            accessibilityDescription: isActive ? "카페인 켜짐" : "카페인 꺼짐")
        image?.isTemplate = true
        button.image = image
        button.appearsDisabled = !isActive
        button.toolTip = statusText() + "\n클릭: 켜기/끄기 · 우클릭: 메뉴"
    }

    private func statusText() -> String {
        guard isActive else { return "카페인 꺼짐 — 잠자기 허용" }
        let mode = defaults.bool(forKey: Pref.preventDisplaySleep) ? "디스플레이·시스템" : "시스템"
        guard let deadline else { return "카페인 켜짐 — \(mode) 잠자기 방지 (무제한)" }
        let remain = max(0, Int(deadline.timeIntervalSinceNow.rounded(.up)))
        let h = remain / 3600, m = (remain % 3600) / 60, s = remain % 60
        let text = h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
        return "카페인 켜짐 — \(mode) 잠자기 방지 (남은 시간 \(text))"
    }

    // MARK: 메뉴

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        let status = NSMenuItem(title: statusText(), action: nil, keyEquivalent: "")
        status.isEnabled = false
        status.tag = 1
        menu.addItem(status)
        menu.addItem(.separator())

        menu.addItem(item(isActive ? "카페인 끄기" : "카페인 켜기", #selector(toggle), key: "t"))

        menu.addItem(.separator())

        let durationHeader = NSMenuItem(title: "지속 시간", action: nil, keyEquivalent: "")
        durationHeader.isEnabled = false
        menu.addItem(durationHeader)
        let current = defaults.integer(forKey: Pref.durationMinutes)
        for d in durations {
            let i = item(d.title, #selector(selectDuration(_:)))
            i.tag = d.minutes + 1000 // 상태 줄(tag 1)과 겹치지 않게
            i.state = d.minutes == current ? .on : .off
            menu.addItem(i)
        }
        menu.addItem(.separator())

        let header = NSMenuItem(title: "설정", action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        menu.addItem(check("디스플레이 잠자기도 방지", Pref.preventDisplaySleep, #selector(toggleDisplay)))
        menu.addItem(check("앱 실행 시 자동으로 켜기", Pref.activateOnLaunch, #selector(toggleActivateOnLaunch)))
        menu.addItem(check("잠금 해제 시 다시 켜기", Pref.resumeOnUnlock, #selector(toggleResumeOnUnlock)))
        let login = item("로그인 시 실행", #selector(toggleLoginItem))
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)
        menu.addItem(.separator())

        let note = NSMenuItem(title: "⌃⌘Q로 화면을 잠그면 자동으로 꺼집니다", action: nil, keyEquivalent: "")
        note.isEnabled = false
        menu.addItem(note)
        menu.addItem(item("MiniCaffeine 종료", #selector(quit), key: "q"))
    }

    func menuWillOpen(_ menu: NSMenu) {
        // 메뉴가 열려 있는 동안 남은 시간 갱신
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.menu.item(withTag: 1)?.title = self.statusText()
        }
        RunLoop.main.add(t, forMode: .common)
        refreshTimer = t
    }

    func menuDidClose(_ menu: NSMenu) {
        refreshTimer?.invalidate()
        refreshTimer = nil
    }

    private func item(_ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
        i.target = self
        return i
    }

    private func check(_ title: String, _ key: String, _ action: Selector) -> NSMenuItem {
        let i = item(title, action)
        i.state = defaults.bool(forKey: key) ? .on : .off
        return i
    }

    // MARK: 메뉴 동작

    @objc private func statusItemClicked() {
        let event = NSApp.currentEvent
        let wantsMenu = event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true
        if wantsMenu {
            statusItem.menu = menu
            statusItem.button?.performClick(nil)
            statusItem.menu = nil
        } else {
            toggle()
        }
    }

    @objc private func toggle() {
        if isActive { deactivate() } else { activate() }
    }

    @objc private func selectDuration(_ sender: NSMenuItem) {
        defaults.set(sender.tag - 1000, forKey: Pref.durationMinutes)
        activate() // 시간을 고르면 그 시간으로 (다시) 켠다
    }

    @objc private func toggleDisplay() {
        flip(Pref.preventDisplaySleep)
        if isActive {
            // 남은 시간은 유지한 채 assertion 종류만 교체
            let savedDeadline = deadline
            let savedTimer = expiryTimer
            expiryTimer = nil
            let minutes = defaults.integer(forKey: Pref.durationMinutes)
            defaults.set(0, forKey: Pref.durationMinutes)
            activate()
            defaults.set(minutes, forKey: Pref.durationMinutes)
            deadline = savedDeadline
            expiryTimer = savedTimer
            updateIcon()
        }
    }

    @objc private func toggleActivateOnLaunch() { flip(Pref.activateOnLaunch) }
    @objc private func toggleResumeOnUnlock() { flip(Pref.resumeOnUnlock) }

    @objc private func toggleLoginItem() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            let alert = NSAlert()
            alert.messageText = "로그인 항목을 변경할 수 없습니다"
            alert.informativeText = error.localizedDescription
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
        }
    }

    @objc private func quit() { NSApp.terminate(nil) }

    private func flip(_ key: String) {
        defaults.set(!defaults.bool(forKey: key), forKey: key)
    }
}

// 터미널에서 로그인 항목을 켜고 끌 수 있는 옵션
if CommandLine.arguments.contains("--enable-login-item") || CommandLine.arguments.contains("--disable-login-item") {
    do {
        if CommandLine.arguments.contains("--enable-login-item") {
            try SMAppService.mainApp.register()
        } else {
            try SMAppService.mainApp.unregister()
        }
    } catch {
        print("실패: \(error.localizedDescription)")
        exit(1)
    }
    print(SMAppService.mainApp.status == .enabled ? "로그인 시 실행: 켜짐" : "로그인 시 실행: 꺼짐")
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
