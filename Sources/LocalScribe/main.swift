import AppKit
import AVFoundation
import Carbon
import ServiceManagement

let fm = FileManager.default
let home = fm.homeDirectoryForCurrentUser
let prefs = UserDefaults.standard
// The app bundles the small Python helpers, never the model weights.
let helpers = Bundle.main.bundleURL.appendingPathComponent("Contents/Resources/Helpers")
let engines = home.appendingPathComponent(".local/share/localscribe")
let hasTranslation = fm
    .fileExists(atPath: engines.appendingPathComponent("jaistranslate/runtime/llama-server").path) && fm
    .fileExists(atPath: engines.appendingPathComponent("jaistranslate/Jais-3-7B-Q4_K_M.gguf").path)
let cache = home.appendingPathComponent(
    "Library/Caches/io.github.islamh-mahfouz.localscribe",
    isDirectory: true
)
let words = """
كوتزيلا = Codezilla
كودزيلا = Codezilla
كود زيلا = Codezilla
بايثون = Python
بايثن = Python
إن إت إن = n8n
إن إيت إن = n8n
ان ات ان = n8n
أوتوميشن = Automation
اوتوميشن = Automation
الجيميل = Gmail
جيميل = Gmail
درافت = Draft
هرميز = Hermes
هيرميز = Hermes
الترانسكريبشن = Transcription
الاكيريسي = Accuracy
الأكيرسي = Accuracy
"""
func corrected(_ input: String, using spec: String) -> String {
    var result = input
    let pairs = spec.components(separatedBy: .newlines)
        .map { $0.components(separatedBy: "=").map { $0.trimmingCharacters(in: .whitespaces) } }
        .filter { $0.count == 2 && !$0[0].isEmpty && !$0[1].isEmpty }.sorted { $0[0].count > $1[0].count }
    for p in pairs {
        let pattern = #"(?<![\p{L}\p{M}\p{N}_])(و?)"# + NSRegularExpression.escapedPattern(for: p[
            0
        ]) + #"(?![\p{L}\p{M}\p{N}_])"#
        guard let r = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive)
        else { continue }
        result = r.stringByReplacingMatches(
            in: result,
            range: NSRange(result.startIndex..., in: result),
            withTemplate: "$1" + NSRegularExpression.escapedTemplate(for: p[1])
        )
    }
    return result
}

enum DictationMode: UInt32 { case original = 1, english = 2 }
func runLocal(_ program: String, _ args: [String], input: String? = nil) -> String? {
    let task = Process(), pipe = Pipe(), incoming = Pipe()
    task.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
    task.arguments = [helpers.appendingPathComponent(program + ".py").path] + args
    task.environment = [
        "HOME": home.path,
        "PATH": "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin",
        "LC_ALL": "en_US.UTF-8",
        "PYTHONUTF8": "1",
        "PYTHONNOUSERSITE": "1",
        "TMPDIR": NSTemporaryDirectory(),
    ]
    task.standardOutput = pipe; task.standardError = FileHandle.nullDevice
    if input != nil { task.standardInput = incoming } else { task.standardInput = FileHandle.nullDevice }
    do { try task.run() } catch { return nil }
    let timeout = DispatchWorkItem { if task.isRunning { task.terminate() } }
    DispatchQueue.global().asyncAfter(deadline: .now() + 100, execute: timeout)
    if let input {
        do {
            try incoming.fileHandleForWriting.write(contentsOf: Data(input.utf8)); try incoming
                .fileHandleForWriting.close()
        } catch { if task.isRunning { task.terminate() }; timeout.cancel(); return nil }
    }
    let data = pipe.fileHandleForReading.readDataToEndOfFile(); task.waitUntilExit(); timeout.cancel()
    guard task.terminationStatus == 0, let text = String(data: data, encoding: .utf8) else { return nil }
    let clean = text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    return clean.isEmpty ? nil : clean
}

func recognize(_ url: URL, mode: DictationMode = .original) -> String? {
    runLocal("tinyasr", ["-l", mode == .english ? "ar" : "auto", url.path])
}

func translateArabic(_ raw: String) -> String? {
    var rest = raw[...], results = [String]()
    while !rest.isEmpty {
        let piece = rest.prefix(2200)
        var end = piece.endIndex
        if piece.count < rest.count {
            if let cut = piece.lastIndex(where: { ".؟!؛".contains($0) }), piece.distance(
                from: piece.startIndex,
                to: cut
            ) > 900 { end = piece.index(after: cut) }
            else if let space = piece
                .lastIndex(where: { $0.isWhitespace }) { end = piece.index(after: space) }
        }
        let t = String(rest[..<end]).trimmingCharacters(in: .whitespacesAndNewlines); rest = rest[end...]
        if t.isEmpty { continue }
        guard let translated = runLocal("jaistranslate", ["--effort", "low"], input: t), translated.range(
            of: "[A-Za-z]",
            options: .regularExpression
        ) != nil else { return nil }
        results.append(translated)
    }
    return results.isEmpty ? nil : results.joined(separator: " ")
}

func makeIcon(_ path: String) {
    let space = CGColorSpaceCreateDeviceRGB()
    for px in [16, 32, 128, 256, 512] { for scale in [1, 2] {
        let n = px * scale
        let g = CGContext(
            data: nil,
            width: n,
            height: n,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        g.scaleBy(x: CGFloat(n) / 1024, y: CGFloat(n) / 1024)
        g.addPath(CGPath(
            roundedRect: CGRect(x: 52, y: 52, width: 920, height: 920),
            cornerWidth: 215,
            cornerHeight: 215,
            transform: nil
        )); g.clip()
        let grad = CGGradient(
            colorsSpace: space,
            colors: [CGColor(red: 0.52, green: 0.33, blue: 0.98, alpha: 1), CGColor(
                red: 0.21,
                green: 0.06,
                blue: 0.67,
                alpha: 1
            )] as CFArray,
            locations: [0, 1]
        )!
        g.drawLinearGradient(
            grad,
            start: CGPoint(x: 120, y: 950),
            end: CGPoint(x: 860, y: 60),
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
        ); g.setLineCap(.round); g.setLineWidth(69)
        for (i, h) in [84, 244, 440, 184, 354, 132]
            .enumerated()
        { let x = CGFloat(245 + i * 107); g.setStrokeColor(i == 4 ? CGColor(
            red: 0.50,
            green: 1,
            blue: 0.85,
            alpha: 1
        ) : CGColor(gray: 1, alpha: 1)); g.move(to: CGPoint(x: x, y: 512 - CGFloat(h) / 2)); g
            .addLine(to: CGPoint(
                x: x,
                y: 512 + CGFloat(h) / 2
            )); g.strokePath()
        }
        let dst = URL(fileURLWithPath: path)
            .appendingPathComponent("icon_\(px)x\(px)" + (scale == 2 ? "@2x" : "") + ".png")
        try! NSBitmapImageRep(cgImage: g.makeImage()!).representation(using: .png, properties: [:])!
            .write(to: dst)
    }}
}

final class Meter: NSView {
    var bars = [CGFloat](repeating: 0, count: 17)
    func feed(_ peak: Float) { bars.removeFirst(); bars.append(CGFloat(max(
        0,
        min(1, (peak + 53) / 48)
    ))); needsDisplay = true }
    override func draw(_: NSRect) {
        for (i, v) in bars.enumerated() {
            let h: CGFloat = 3 + v * 22
            NSColor(calibratedRed: 0.67, green: 0.55, blue: 1, alpha: 0.52 + v * 0.48).setFill()
            NSBezierPath(
                roundedRect: NSRect(x: CGFloat(i * 5), y: (bounds.height - h) / 2, width: 3, height: h),
                xRadius: 1.5,
                yRadius: 1.5
            ).fill()
        }
    }
}

final class HUD {
    let panel = NSPanel(
        contentRect: NSRect(x: 0, y: 0, width: 316, height: 55),
        styleMask: [.borderless, .nonactivatingPanel],
        backing: .buffered,
        defer: false
    )
    let label = NSTextField(labelWithString: ""), meter = Meter(frame: NSRect(
        x: 210,
        y: 11,
        width: 88,
        height: 33
    ))
    var dismiss: DispatchWorkItem?
    init() {
        panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = true; panel
            .ignoresMouseEvents = true; panel.hidesOnDeactivate = false; panel.level = .floating; panel
            .collectionBehavior = [
                .canJoinAllSpaces,
                .fullScreenAuxiliary,
                .ignoresCycle,
            ]
        let v = panel.contentView!; v.wantsLayer = true; v.layer?.cornerRadius = 19; v.layer?
            .backgroundColor = NSColor(
                calibratedRed: 0.095,
                green: 0.08,
                blue: 0.15,
                alpha: 0.97
            ).cgColor; v.layer?.borderWidth = 1; v.layer?.borderColor = NSColor.white.withAlphaComponent(
                0.15
            )
            .cgColor
        label.font = .monospacedDigitSystemFont(ofSize: 14, weight: .semibold); label
            .textColor = .white; label.alignment = .center; v.addSubview(label); v.addSubview(meter)
    }

    func show(_ s: String, record: Bool = false, seconds: Double = 0) {
        dismiss?.cancel(); meter.isHidden = !record; label.stringValue = s; label.frame = NSRect(
            x: 8,
            y: 17,
            width: record ? 194 : 300,
            height: 21
        )
        if let frame = (NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen
            .main)?.visibleFrame
        { panel.setFrameOrigin(NSPoint(
            x: frame.midX - 158,
            y: frame.minY + 64
        )) }
        panel.orderFrontRegardless()
        if seconds >
            0
        { let work = DispatchWorkItem { [weak self] in
            self?.panel.orderOut(nil)
        }; dismiss = work; DispatchQueue.main.asyncAfter(
            deadline: .now() + seconds,
            execute: work
        ) }
    }
}

func axGet(_ element: AXUIElement, _ attr: String) -> CFTypeRef? {
    var val: CFTypeRef?; guard AXUIElementCopyAttributeValue(element, attr as CFString, &val) == .success
    else { return nil }; return val
}

func focused(_ pid: pid_t) -> AXUIElement? {
    guard AXIsProcessTrusted(), !IsSecureEventInputEnabled() else { return nil }
    let target = AXUIElementCreateApplication(pid); AXUIElementSetMessagingTimeout(target, 0.35)
    if NSRunningApplication(processIdentifier: pid)?
        .bundleIdentifier == "com.nousresearch.hermes-bundled"
    { AXUIElementSetAttributeValue(
        target,
        "AXManualAccessibility" as CFString,
        kCFBooleanTrue
    ) }
    guard let item = axGet(target, kAXFocusedUIElementAttribute),
          CFGetTypeID(item) == AXUIElementGetTypeID() else { return nil }
    let el = item as! AXUIElement
    guard (axGet(el, kAXSubroleAttribute) as? String) != "AXSecureTextField" else { return nil }
    return el
}

func localCopy(_ text: String) {
    let pb = NSPasteboard.general; pb.prepareForNewContents(with: .currentHostOnly); pb.setString(
        text,
        forType: .string
    ); pb.setData(Data(), forType: NSPasteboard.PasteboardType("org.nspasteboard.TransientType"))
}

func windowFor(_ pid: pid_t) -> AXUIElement? {
    guard AXIsProcessTrusted(), let w = axGet(AXUIElementCreateApplication(pid), kAXFocusedWindowAttribute),
          CFGetTypeID(w) == AXUIElementGetTypeID() else { return nil }; return (w as! AXUIElement)
}

func paste(_ text: String, pid: pid_t, target: AXUIElement?, window: AXUIElement?) -> String {
    guard !IsSecureEventInputEnabled() else { return "secure" }
    guard AXIsProcessTrusted() else { return "permission" }
    guard let front = NSWorkspace.shared.frontmostApplication,
          front.processIdentifier == pid else { return "changed" }
    let hermes = front.bundleIdentifier == "com.nousresearch.hermes-bundled"
    let current = focused(pid), now = windowFor(pid)
    let sameWindow = window != nil && now != nil && CFEqual(window!, now!)
    if window != nil, now != nil, !sameWindow { return "changed" }
    if let current,
       (axGet(current, kAXSubroleAttribute) as? String) == "AXSecureTextField" { return "secure" }
    let sameField = current != nil && target != nil && CFEqual(current!, target!)
    let role = current.flatMap { axGet($0, kAXRoleAttribute) as? String } ?? ""
    let typed = ["AXTextField", "AXTextArea", "AXComboBox", "AXSearchField"].contains(role) || current
        .flatMap { axGet(
            $0,
            kAXSelectedTextRangeAttribute
        ) } != nil
    guard sameField, let el = current, typed else { return "changed" }
    if !hermes {
        var writable = DarwinBoolean(false)
        if AXUIElementIsAttributeSettable(el, kAXSelectedTextAttribute as CFString, &writable) == .success,
           writable.boolValue, AXUIElementSetAttributeValue(
               el,
               kAXSelectedTextAttribute as CFString,
               text as CFString
           ) == .success { return "inserted" }
    }
    // Never press Return. Post only the paste shortcut to the original app.
    guard let src = CGEventSource(stateID: .privateState), let down = CGEvent(
              keyboardEventSource: src,
              virtualKey: CGKeyCode(kVK_ANSI_V),
              keyDown: true
          ), let up = CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: false),
          NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
          !IsSecureEventInputEnabled() else { return "changed" }
    localCopy(text); down.flags = .maskCommand; up.flags = .maskCommand; down.postToPid(pid); up
        .postToPid(pid); return "pasteRequested"
}

let app = NSApplication.shared
var owner: Controller!
func keyEvent(_: EventHandlerCallRef?, _ event: EventRef?, _: UnsafeMutableRawPointer?) -> OSStatus {
    guard let e = event else { return OSStatus(eventNotHandledErr) }
    var hot = EventHotKeyID(); guard GetEventParameter(
                                         e,
                                         EventParamName(kEventParamDirectObject),
                                         EventParamType(typeEventHotKeyID),
                                         nil,
                                         MemoryLayout<EventHotKeyID>.size,
                                         nil,
                                         &hot
                                     ) == noErr, hot.signature == 0x4C53_4352,
                                     let mode = DictationMode(rawValue: hot.id)
    else { return OSStatus(eventNotHandledErr) }
    DispatchQueue.main.async { owner.toggle(mode) }; return noErr
}

final class Controller: NSObject, NSApplicationDelegate, NSMenuDelegate, AVAudioRecorderDelegate {
    var item: NSStatusItem!; let menu = NSMenu(); let hud = HUD()
    var shortcut: EventHotKeyRef?, handler: EventHandlerRef?, recorder: AVAudioRecorder?, timer: Timer?,
        activeURL: URL?, field: AXUIElement?
    var initialWindow: AXUIElement?
    var translateKey: EventHotKeyRef?
    var mode: DictationMode = .original
    var pid: pid_t = 0, working = false, permissionBusy = false, last = "", taskID = UUID(),
        startTime = Date()
    var dict: String { prefs.string(forKey: "dictionary") ?? words }
    var auto: Bool { !prefs.bool(forKey: "disableCorrections") }
    var service: SMAppService { SMAppService.mainApp }
    func applicationDidFinishLaunching(_: Notification) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength); menu
            .delegate = self; item.menu = menu; icon()
        try? fm.createDirectory(
            at: cache,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        if let files = try? fm
            .contentsOfDirectory(at: cache, includingPropertiesForKeys: nil)
        {
            for f in files
                where f.lastPathComponent.hasPrefix("dictation-") && f
                .pathExtension == "wav" { try? fm.removeItem(at: f) }
        }
        var spec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyReleased)
        )
        let result = InstallEventHandler(GetApplicationEventTarget(), keyEvent, 1, &spec, nil, &handler)
        let status = RegisterEventHotKey(
            UInt32(kVK_Space),
            UInt32(optionKey),
            EventHotKeyID(signature: 0x4C53_4352, id: 1),
            GetApplicationEventTarget(),
            0,
            &shortcut
        )
        let translateStatus = hasTranslation ? RegisterEventHotKey(
            UInt32(kVK_Space),
            UInt32(optionKey | shiftKey),
            EventHotKeyID(signature: 0x4C53_4352, id: DictationMode.english.rawValue),
            GetApplicationEventTarget(),
            0,
            &translateKey
        ) : noErr
        prefs.set(Int(translateStatus), forKey: "TranslationShortcutStatus")
        prefs.removeObject(forKey: "LastDictationMode"); prefs.removeObject(forKey: "LastInsertionStatus")
        prefs.set(Int(result), forKey: "EventHandlerStatus"); prefs.set(
            Int(status),
            forKey: "ShortcutStatus"
        )
        // Launch at login is strictly opt-in.
        updateStatus(); prefs.synchronize()
        let check = Timer(timeInterval: 3.0, repeats: true) { [weak self] _ in
            self?.updateStatus()
        }; RunLoop.main.add(
            check,
            forMode: .common
        )
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(cancel),
            name: NSWorkspace.willSleepNotification,
            object: nil
        )
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(cancel),
            name: NSWorkspace.sessionDidResignActiveNotification,
            object: nil
        )
        DistributedNotificationCenter.default().addObserver(
            self,
            selector: #selector(cancel),
            name: Notification.Name("com.apple.screenIsLocked"),
            object: nil
        )
        if !prefs.bool(forKey: "introShownV13") { prefs.set(
            true,
            forKey: "introShownV13"
        ); if !AXIsProcessTrusted() || AVCaptureDevice
            .authorizationStatus(for: .audio) != .authorized { DispatchQueue.main.async { self.setup() }}
        } else if status != noErr || translateStatus != noErr || result != noErr { hud.show(
            "Shortcut busy · use the menu bar",
            seconds: 5
        ) }
    }

    func applicationShouldHandleReopen(
        _: NSApplication,
        hasVisibleWindows: Bool
    ) -> Bool { if !hasVisibleWindows, recorder == nil,
                   !working { setup() }; return false
    }

    func icon() { let on = recorder != nil; item.button?.image = NSImage(
        systemSymbolName: on ? "record.circle.fill" : (working ? "ellipsis.circle" : "waveform.circle"),
        accessibilityDescription: "LocalScribe"
    ); item.button?.contentTintColor = on ? .systemRed : nil; item.button?
        .toolTip = "LocalScribe · ⌥ Space to dictate · ⌥⇧ Space for English"
    }

    func menuNeedsUpdate(_ m: NSMenu) {
        m.removeAllItems()
        func add(_ text: String, _ selector: Selector?, _ enabled: Bool = true) { let i = NSMenuItem(
            title: text,
            action: selector,
            keyEquivalent: ""
        ); i.target = self; i.isEnabled = enabled; m.addItem(i) }
        m.autoenablesItems = false
        add("LocalScribe   ·   On this Mac", nil, false); m.addItem(.separator())
        if working { add(mode == .english ? "Translating with Jais…" : "Transcribing…", nil, false) }
        else if recorder != nil { add(
            mode == .english ? "Stop & translate   ⌥⇧ Space" : "Stop dictation   ⌥ Space",
            #selector(clicked)
        ) } else { add("Dictate as spoken   ⌥ Space", #selector(clicked)); add(
            hasTranslation ? "Arabic → English   ⌥⇧ Space" : "Arabic → English   ·   Jais not installed",
            #selector(clickedTranslate),
            hasTranslation
        ) }
        if recorder != nil || working { add("Cancel and discard", #selector(cancel)) }
        add("Copy last dictation", #selector(copyLast),!last.isEmpty); add(
            "Forget last dictation",
            #selector(forget),
                !last.isEmpty
        ); m.addItem(.separator())
        add("Arabic & English   ·   Auto", nil, false); add(
            "Vocabulary corrections",
            #selector(toggleWords)
        ); m.items.last?.state = auto ? .on : .off
        add("Edit vocabulary…", #selector(vocabulary),!working && recorder == nil); m
            .addItem(.separator()); add(
                AXIsProcessTrusted() ? "Auto-insert enabled · Setup…" : "Enable auto-insert…",
                #selector(setup),
                recorder == nil && !working
            )
        add(
            service.status == .requiresApproval ? "Approve login item…" : "Launch at login",
            #selector(login)
        ); m.items.last?.state = loginEnabled ? .on : .off
        add("Quit LocalScribe", #selector(quit))
    }

    @objc func clickedTranslate() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) { self.toggle(.english) }
    }

    @objc func clicked() { DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) { self.toggle() }}
    @objc func toggleWords() { prefs.set(self.auto, forKey: "disableCorrections") }
    @objc func copyLast() {
        if !last.isEmpty { localCopy(last); hud.show("Copied · ⌘V to paste", seconds: 2) }
    }

    @objc func forget() { last = "" }
    @objc func quit() { app.terminate(nil) }
    var loginEnabled: Bool { service.status == .enabled }
    func updateStatus() {
        let values = [
            "LoginStatus": service.status.rawValue,
            "RunningPID": Int(ProcessInfo.processInfo.processIdentifier),
            "MicrophoneStatus": AVCaptureDevice.authorizationStatus(for: .audio).rawValue,
            "AccessibilityReady": AXIsProcessTrusted() ? 1 : 0,
            "StartsAtLogin": loginEnabled ? 1 : 0,
        ]
        for (k, v) in values
            where prefs.object(forKey: k) == nil || prefs.integer(forKey: k) != v
        { prefs.set(
            v,
            forKey: k
        ) }
    }

    @objc func login() {
        do {
            switch service.status {
            case .enabled: try service.unregister()
            case .requiresApproval: SMAppService.openSystemSettingsLoginItems()
            default: try service.register()
            }
        } catch { hud.show("Check Login Items in Settings", seconds: 4) }
        updateStatus()
    }

    @objc func setup() {
        guard !permissionBusy else { return }; permissionBusy = true; defer { permissionBusy = false }
        let mic = AVCaptureDevice.authorizationStatus(for: .audio),
            ax = AXIsProcessTrusted(); let ok = mic == .authorized && ax
        let alert = NSAlert(); alert.messageText = "LocalScribe · Dictation & translation"; alert
            .informativeText = "⌥ Space   •   Original dictation\n⌥⇧ Space   •   Arabic → English with Jais\n\nClick a text field. Press your shortcut once to record and again to stop. Everything runs on this Mac. Nothing is sent automatically.\n\nMicrophone: \(mic == .authorized ? "Ready" : "Permission needed")\nAccessibility: \(ax ? "Ready" : "Needed to insert text")\n\nAllow LocalScribe in Privacy & Security → Accessibility. If macOS lists an older copy, remove it and add this app from your Applications folder. Paste uses the local clipboard."
        alert
            .addButton(
                withTitle: ok ? "Done" :
                    (mic == .authorized ? "Enable Accessibility" : "Enable Microphone")
            ); if !ok
        {
            alert.addButton(withTitle: "Later")
        }; app.activate(ignoringOtherApps: true); alert.window
            .level = .floating
        guard alert.runModal() == .alertFirstButtonReturn, !ok else { return }
        if mic ==
            .notDetermined { AVCaptureDevice.requestAccess(for: .audio) { granted in
                DispatchQueue.main
                    .async { if granted, !AXIsProcessTrusted() { self.access() } else { self.hud.show(
                        granted ? "Ready · ⌥ Space" : "Enable Microphone in Settings",
                        seconds: 4
                    ) } }
            }} else if mic != .authorized { openPrivacy("Microphone") } else { access() }
    }

    func access() {
        let k = kAXTrustedCheckOptionPrompt
            .takeUnretainedValue() as String; _ =
            AXIsProcessTrustedWithOptions([k: true] as CFDictionary); openPrivacy("Accessibility")
    }

    func openPrivacy(_ name: String) {
        if let url =
            URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_" + name)
        {
            NSWorkspace.shared.open(url)
        }
    }

    @objc func vocabulary() {
        let alert = NSAlert(); alert.messageText = "Your vocabulary"; alert.informativeText = "One correction per line: spoken form = preferred spelling. Applied on this Mac only."
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 395, height: 277)); scroll
            .hasVerticalScroller = true; scroll.borderType = .bezelBorder
        let v = NSTextView(frame: scroll.contentView.bounds); v.isRichText = false; v
            .isAutomaticQuoteSubstitutionEnabled = false; v.isVerticallyResizable = true; v
            .autoresizingMask = [.width]; v.textContainer?.widthTracksTextView = true; v
            .font = .systemFont(ofSize: 15); v.textContainerInset = NSSize(
                width: 8,
                height: 8
            ); v.string = dict; scroll.documentView = v; alert.accessoryView = scroll; alert
            .addButton(withTitle: "Save"); alert.addButton(withTitle: "Cancel"); alert
            .addButton(withTitle: "Restore defaults"); app.activate(ignoringOtherApps: true)
        switch alert.runModal() { case .alertFirstButtonReturn: prefs.set(
                v.string,
                forKey: "dictionary"
            );case .alertThirdButtonReturn: prefs.removeObject(forKey: "dictionary");default: break }
    }

    func toggle(_ requested: DictationMode = .original) {
        if working || permissionBusy { return }; if recorder != nil { stop(); return }
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else { setup(); return }
        mode = requested
        if mode == .english,
           !hasTranslation { hud.show("Install Jais with make translation", seconds: 4); return }
        guard !IsSecureEventInputEnabled()
        else { hud.show("Dictation paused · secure input", seconds: 3); return }
        guard let front = NSWorkspace.shared.frontmostApplication
        else { return }; pid = front
            .processIdentifier; field = focused(pid); initialWindow = windowFor(pid)
        let f = cache.appendingPathComponent("dictation-\(UUID().uuidString).wav"); activeURL = f
        do { let r = try AVAudioRecorder(
            url: f,
            settings: [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVSampleRateKey: 16000.0,
                AVNumberOfChannelsKey: 1,
                AVLinearPCMBitDepthKey: 16,
                AVLinearPCMIsFloatKey: false,
                AVLinearPCMIsBigEndianKey: false,
            ]
        ); r.delegate = self; r.isMeteringEnabled = true
        guard r.prepareToRecord(), r.record() else { throw CocoaError(.fileWriteUnknown) }
        recorder = r; startTime = Date(); icon(); hud.show(
            mode == .english ? "●   AR → EN   00:00" : "●   Listening   00:00",
            record: true
        )
        let t = Timer(timeInterval: 0.07, repeats: true) { [weak self] _ in
            self?.tick()
        }; timer = t; RunLoop.main.add(
            t,
            forMode: .common
        )
        } catch { cancel(); hud.show("Check microphone & input device", seconds: 4) }
    }

    func tick() {
        guard let r = recorder
        else { return }; if !r.isRecording { cancel(); return }; r.updateMeters(); hud.meter
            .feed(r.peakPower(forChannel: 0)); let s = Int(max(
                0,
                Date().timeIntervalSince(startTime)
            )); hud.label.stringValue = String(
                format: mode == .english ? "●   AR → EN   %02d:%02d" : "●   Listening   %02d:%02d",
                s / 60,
                s % 60
            ); if s >= 300 { stop() }
    }

    func stop() {
        guard let r = recorder,
              let f = activeURL
        else { return }; timer?.invalidate(); timer = nil; r
            .stop(); recorder = nil; working = true; icon()
        let selected = mode, id = UUID(); taskID = id
        hud.show(selected == .english ? "Transcribing Arabic…" : "Transcribing on this Mac…")
        DispatchQueue.global(qos: .userInitiated).async {
            let raw = recognize(f, mode: selected); try? fm.removeItem(at: f)
            var translation: String?
            if selected == .english, let raw {
                let valid = DispatchQueue.main.sync { () -> Bool in
                    guard self.taskID == id
                    else { return false }; self.hud.show("Translating to English · Jais…"); return true
                }
                guard valid else { return }; translation = translateArabic(raw)
            }
            let english = translation
            DispatchQueue.main.async { [weak self] in
                guard let self,
                      self.taskID == id
                else { return }; self.working = false; self.activeURL = nil; self.icon()
                defer { self.field = nil; self.initialWindow = nil }
                guard let raw else { self.hud.show("No transcript · try again", seconds: 3); return }
                let text: String
                if selected == .english {
                    guard let output = english else { self.last = raw; self.hud.show(
                        "No English · Copy last for Arabic",
                        seconds: 5
                    ); return }
                    text = output
                } else { text = self.auto ? corrected(raw, using: self.dict) : raw }
                self.last = text
                let result = paste(text, pid: self.pid, target: self.field, window: self.initialWindow)
                prefs.set(selected == .english ? "JaisEnglish" : "Original", forKey: "LastDictationMode")
                prefs.set(result, forKey: "LastInsertionStatus")
                switch result {
                case "permission": self.hud.show("Enable access or use Copy last", seconds: 5)
                case "changed": self.hud.show("Focus changed · use Copy last", seconds: 4)
                case "secure": self.hud.show("Protected field · not pasted", seconds: 3)
                default: self.hud.show(selected == .english ? "English  ✓" : "Dictated  ✓", seconds: 0.9)
                }
            }
        }
    }

    @objc func cancel() {
        taskID = UUID(); timer?.invalidate(); timer = nil; recorder?
            .stop(); recorder = nil; working = false; field = nil; if let f = activeURL
        {
            try? fm.removeItem(at: f)
        }; activeURL = nil; hud.panel.orderOut(nil); icon()
    }

    func applicationWillTerminate(_: Notification) {
        cancel(); if let h = shortcut { UnregisterEventHotKey(h) }; if let h = translateKey {
            UnregisterEventHotKey(h)
        }
    }
}

let args = CommandLine.arguments
if args.count > 2, args[1] == "--icon" { makeIcon(args[2]); exit(0) }
if args.count > 2, args[1] == "--test" {
    let dir = URL(fileURLWithPath: args[2]); let input =
        "بايثون وإن إت إن، كوتزيلا الجيميل درافت هرميز الترانسكريبشن الأكيرسي"; let output = corrected(
            input,
            using: words
        ); print(output); guard output == "Python وn8n، Codezilla Gmail Draft Hermes Transcription Accuracy"
    else { exit(2) }
    for (name, key) in [("ar", "السلام"), ("en", "English"), ("silence", "")] {
        let t = Date(); let s = recognize(dir.appendingPathComponent(name + ".wav")) ?? ""; print(
            name,
            Date().timeIntervalSince(t),
            s
        ); guard key.isEmpty ? s.isEmpty : s.contains(key) else { exit(3) }
    }
    let hud = HUD(); hud.meter.feed(-10); print("HUD", hud.panel.frame.size); exit(0)
}

if args.count > 2, args[1] == "--test-translate" {
    let dir = URL(fileURLWithPath: args[2]); let stamp = Date()
    guard let raw = recognize(dir.appendingPathComponent("ar.wav"), mode: .english),
          let en = translateArabic(raw), raw.contains("السلام"), !en.contains("<think>"), en.range(
              of: "[A-Za-z]",
              options: .regularExpression
          ) != nil else { exit(4) }
    print("Arabic speech to English seconds", Date().timeIntervalSince(stamp)); print(en)
    guard let t = translateArabic("خلّيها الساعة ستة إلا ربع بدل خمسة ونص."), t.contains("5:45"),
          t.contains("5:30") else { exit(6) }
    print(t); guard recognize(dir.appendingPathComponent("silence.wav"), mode: .english) == nil
    else { exit(7) }; print("Silence: no insertion"); exit(0)
}

if args.contains("--status") { print(
    "Login status",
    SMAppService.mainApp.status.rawValue,
    "Microphone",
    AVCaptureDevice.authorizationStatus(for: .audio).rawValue,
    "Accessibility",
    AXIsProcessTrusted()
); exit(0) }
app.setActivationPolicy(.accessory); owner = Controller(); app.delegate = owner; app.run()
