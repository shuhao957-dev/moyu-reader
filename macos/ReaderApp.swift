import AppKit
import WebKit
import UniformTypeIdentifiers

private let toolbarHeight: CGFloat = 54
private let readerChromeHeight = toolbarHeight + 16

private typealias JSON = [String: Any]

private final class ReaderWindow: NSWindow {
    var canDragFromPage = false
    var onOpenBook: (() -> Bool)?
    var onPage: ((Bool) -> Void)?
    var onResizeFinished: (() -> Void)?
    var reading = true
    private var cornerDrag: (frame: NSRect, pointer: NSPoint)?
    private var pagedGesture = false
    private var gestureDelta: CGFloat = 0
    private var dragStart: (origin: NSPoint, pointer: NSPoint)?
    private var movedWindow = false
    private var handledRightClick = false

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .shift, .control, .option])
        if modifiers == .command, event.charactersIgnoringModifiers?.lowercased() == "o",
           onOpenBook?() == true { return true }
        return super.performKeyEquivalent(with: event)
    }

    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .scrollWheel where reading && event.locationInWindow.y < frame.height - toolbarHeight:
            let delta = event.scrollingDeltaY
            if !event.momentumPhase.isEmpty { return }
            if event.phase.isEmpty {
                if delta != 0 { onPage?(delta < 0) }
            } else {
                if event.phase.contains(.began) { pagedGesture = false; gestureDelta = 0 }
                gestureDelta += delta
                if !pagedGesture && abs(gestureDelta) >= 3 {
                    pagedGesture = true
                    onPage?(gestureDelta < 0)
                }
            }
            return
        case .rightMouseDown:
            handledRightClick = onOpenBook?() == true
            if handledRightClick { return }
        case .rightMouseUp:
            if handledRightClick {
                handledRightClick = false
                return
            }
        case .leftMouseDown:
            if reading, event.locationInWindow.x >= frame.width - 15, event.locationInWindow.y <= 15 {
                cornerDrag = (frame, convertPoint(toScreen: event.locationInWindow))
                return
            }
            dragStart = (frame.origin, convertPoint(toScreen: event.locationInWindow))
            movedWindow = false
            canDragFromPage = false
        case .leftMouseDragged:
            if let drag = cornerDrag {
                let pointer = convertPoint(toScreen: event.locationInWindow)
                let width = min(1200, max(150, drag.frame.width + pointer.x - drag.pointer.x))
                let height = min(600 + readerChromeHeight, max(minSize.height, drag.frame.height - pointer.y + drag.pointer.y))
                setFrame(NSRect(x: drag.frame.minX, y: drag.frame.maxY - height, width: width, height: height), display: true)
                return
            }
            if canDragFromPage, let start = dragStart {
                let pointer = convertPoint(toScreen: event.locationInWindow)
                let dx = pointer.x - start.pointer.x
                let dy = pointer.y - start.pointer.y
                if movedWindow || hypot(dx, dy) >= 4 {
                    movedWindow = true
                    setFrameOrigin(NSPoint(x: start.origin.x + dx, y: start.origin.y + dy))
                    return
                }
            }
        case .leftMouseUp:
            if cornerDrag != nil {
                cornerDrag = nil
                onResizeFinished?()
                return
            }
            dragStart = nil
            canDragFromPage = false
            if movedWindow {
                movedWindow = false
                return
            }
        default: break
        }
        super.sendEvent(event)
    }
}

@main
private final class ReaderApp: NSObject, NSApplicationDelegate, NSWindowDelegate, WKScriptMessageHandlerWithReply,
                               WKUIDelegate, WKNavigationDelegate {
    private static let bridge = """
    const api = {};
    for (const method of ['get_config', 'open_file', 'open_settings', 'close_settings',
                          'apply_settings', 'sense_toggle', 'save_progress', 'close', 'enable_drag']) {
        api[method] = (...args) => window.webkit.messageHandlers.reader.postMessage({method, args});
    }
    window.pywebview = { api };
    document.addEventListener('DOMContentLoaded', () => {
        document.getElementById('speed-control').append(document.getElementById('mode-indicator'));
        toggleMode();
        document.querySelector('label[for="settings-height"]').textContent = '阅读区域高度（px）';
        window.dispatchEvent(new Event('pywebviewready'));
        document.getElementById('container').addEventListener('mousedown', event => {
            if (event.button === 0 && !settingsOpen && !event.target.closest('button, input, label[for], select, textarea, a[href]')) {
                api.enable_drag();
            }
        });
    });
    """

    private let configURL: URL
    private let progressURL: URL
    private var config: JSON
    private var progress: JSON
    private var window: ReaderWindow!
    private var web: WKWebView!
    private var readerFrame: NSRect?
    private var timer: Timer?
    private var senseEnabled = false
    private var senseHidden = false
    private var mouseLeftAt: TimeInterval?
    private var scrollResumeAt: TimeInterval?
    private var pendingURL: URL?
    private var picker: NSOpenPanel?
    private var loadGeneration = 0
    private var openingBook = false
    private var ready = false
    private var closing = false

    override init() {
        let home = FileManager.default.homeDirectoryForCurrentUser
        configURL = home.appendingPathComponent(".moyu_reader_config.json")
        progressURL = home.appendingPathComponent(".moyu_reader_progress.json")
        config = Self.readJSON(configURL)
        progress = Self.readJSON(progressURL)
        let saved = config["window"] as? JSON ?? [:]
        config["window"] = [
            "x": saved["x"] as? Int ?? 100,
            "y": saved["y"] as? Int ?? 100,
            "width": (saved["width"] as? Int ?? 400).clamped(to: 150...1200),
            "height": (saved["height"] as? Int ?? 60).clamped(to: 20...600)
        ]
        config["speed"] = (config["speed"] as? Int ?? 50).clamped(to: 10...200)
        config["font_size"] = (config["font_size"] as? Int ?? 14).clamped(to: 10...48)
        config["text_opacity"] = (config["text_opacity"] as? Int ?? 100).clamped(to: 20...100)
        let color = config["text_color"] as? String ?? ""
        config["text_color"] = Self.validColor(color) ? color : "#333333"
        senseEnabled = config["mouse_sense"] as? Bool ?? false
        config["mouse_sense"] = senseEnabled
        super.init()
    }

    static func main() {
        if CommandLine.arguments.count == 3 && CommandLine.arguments[1] == "--read-book" {
            do {
                let text = try Books.read(URL(fileURLWithPath: CommandLine.arguments[2]))
                print(text)
            } catch {
                FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
                exit(1)
            }
            return
        }
        let app = NSApplication.shared
        let delegate = ReaderApp()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        buildMenu()
        let browserConfig = WKWebViewConfiguration()
        browserConfig.websiteDataStore = .nonPersistent()
        let controller = browserConfig.userContentController
        controller.addScriptMessageHandler(self, contentWorld: .page, name: "reader")
        controller.addUserScript(WKUserScript(source: Self.bridge, injectionTime: .atDocumentStart,
                                              forMainFrameOnly: true))
        web = WKWebView(frame: .zero, configuration: browserConfig)
        web.setValue(false, forKey: "drawsBackground")
        web.underPageBackgroundColor = .clear
        web.uiDelegate = self
        web.navigationDelegate = self
        web.allowsMagnification = false

        let area = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1024, height: 768)
        let cfg = config["window"] as? [String: Int] ?? [:]
        let width = CGFloat(cfg["width"] ?? 400)
        let minimum = ceil(CGFloat(config["font_size"] as? Int ?? 14) * 1.6) + 4
        let height = max(minimum, CGFloat(cfg["height"] ?? 60)) + readerChromeHeight
        let frame = NSRect(x: area.minX + CGFloat(cfg["x"] ?? 100),
                           y: area.maxY - CGFloat(cfg["y"] ?? 100) - height,
                           width: width, height: height)
        window = ReaderWindow(contentRect: Self.fitted(frame, in: area), styleMask: [.borderless, .resizable],
                              backing: .buffered, defer: false)
        window.title = "摸鱼阅读器"
        window.level = .floating
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.acceptsMouseMovedEvents = true
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.minSize = NSSize(width: 150, height: minimum + readerChromeHeight)
        window.contentView = web
        window.onPage = { [weak self] down in
            self?.runJS("if (content && !settingsOpen) { if (isAutoMode) toggleMode(); " + (down ? "pageDown()" : "pageUp()") + " }")
        }
        window.onResizeFinished = { [weak self] in self?.saveWindowSize() }
        window.onOpenBook = { [weak self] in
            guard let self, self.ready, self.readerFrame == nil, !self.openingBook else { return false }
            self.chooseBook()
            return true
        }

        guard let url = Bundle.main.url(forResource: "reader", withExtension: "html"),
              let html = try? String(contentsOf: url, encoding: .utf8) else {
            let alert = NSAlert()
            alert.messageText = "应用资源损坏，无法载入阅读界面。"
            alert.runModal()
            NSApp.terminate(nil)
            return
        }
        web.loadHTMLString(html, baseURL: nil)
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(web)
        NSApp.activate(ignoringOtherApps: true)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        ready = true
        let last = config["last_book"] as? String
        let oldPaths = progress.keys.filter { $0.hasPrefix("/") }
        let restored = last ?? (oldPaths.count == 1 ? oldPaths[0] : nil)
        if let url = pendingURL {
            pendingURL = nil
            loadBook(url)
        } else if let path = restored, FileManager.default.isReadableFile(atPath: path) {
            loadBook(URL(fileURLWithPath: path), restoring: true)
        } else {
            chooseBook()
        }
        timer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            self?.pollMouse()
        }
    }

    private func buildMenu() {
        let bar = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(menuItem("设置…", #selector(showSettings), ","))
        appMenu.addItem(.separator())
        appMenu.addItem(menuItem("退出摸鱼阅读器", #selector(quit), "q"))
        appItem.submenu = appMenu
        bar.addItem(appItem)

        let file = NSMenuItem()
        file.submenu = NSMenu(title: "文件")
        file.submenu?.addItem(menuItem("打开电子书…", #selector(chooseBook), "o"))
        let sense = menuItem("切换鼠标感应", #selector(toggleSense), "h")
        sense.keyEquivalentModifierMask = [.command, .shift]
        file.submenu?.addItem(sense)
        bar.addItem(file)
        NSApp.mainMenu = bar
    }

    private func menuItem(_ title: String, _ action: Selector, _ key: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        return item
    }

    @objc private func chooseBook() { runJS("if (!settingsOpen) openFile()") }

    @objc private func showSettings() {
        revealReader(resumeScroll: true)
        window.makeKeyAndOrderFront(nil)
        runJS("openSettings()")
    }

    @objc private func toggleSense() {
        setSense(!senseEnabled)
        let state = senseEnabled ? "开" : "关"
        runJS("""
            document.getElementById('mode-indicator').textContent = '鼠标感应：\(state)';
            document.getElementById('mode-indicator').classList.add('show');
            setTimeout(() => document.getElementById('mode-indicator').classList.remove('show'), 1500);
            """)
    }

    @objc private func quit() { NSApp.terminate(nil) }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard ready, !closing else { return .terminateNow }
        closing = true
        timer?.invalidate()
        web.callAsyncJavaScript("await saveProgress()", arguments: [:], in: nil, in: .page) { _ in
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        let alert = NSAlert()
        alert.messageText = message
        alert.addButton(withTitle: "好")
        alert.beginSheetModal(for: window) { _ in completionHandler() }
    }

    func userContentController(_ userContentController: WKUserContentController,
                               didReceive message: WKScriptMessage,
                               replyHandler: @escaping (Any?, String?) -> Void) {
        guard message.frameInfo.isMainFrame, let body = message.body as? JSON,
              let method = body["method"] as? String, let args = body["args"] as? [Any] else {
            replyHandler(nil, "无效的阅读器请求")
            return
        }
        switch method {
        case "get_config": replyHandler(config, nil)
        case "open_file": openBook(replyHandler)
        case "open_settings":
            showSettingsPanel()
            replyHandler(config, nil)
        case "close_settings":
            if let frame = readerFrame { window.setFrame(frame, display: true) }
            readerFrame = nil
            window.reading = true
            replyHandler(NSNull(), nil)
        case "apply_settings": replyHandler(applySettings(args), nil)
        case "sense_toggle":
            setSense(!senseEnabled)
            replyHandler(senseEnabled, nil)
        case "save_progress":
            if args.count == 2, let path = args[0] as? String {
                if let mark = args[1] as? [String: Int], let character = mark["character"], character >= 0 {
                    progress[path] = ["character": character]
                } else if let offset = args[1] as? Double, offset.isFinite {
                    progress[path] = offset
                }
                try? Self.writeJSON(progress, to: progressURL)
            }
            replyHandler(NSNull(), nil)
        case "close":
            replyHandler(NSNull(), nil)
            quit()
        case "enable_drag":
            window.canDragFromPage = readerFrame == nil && !openingBook
            replyHandler(NSNull(), nil)
        default: replyHandler(nil, "未知的阅读器请求")
        }
    }

    func windowWillResize(_ sender: NSWindow, to proposed: NSSize) -> NSSize {
        guard readerFrame == nil else { return proposed }
        return NSSize(width: min(1200, max(150, proposed.width)),
                      height: min(600 + readerChromeHeight, max(window.minSize.height, proposed.height)))
    }

    func windowDidEndLiveResize(_ notification: Notification) { saveWindowSize() }

    private func saveWindowSize() {
        guard readerFrame == nil, var size = config["window"] as? JSON else { return }
        size["width"] = Int(window.frame.width.rounded())
        size["height"] = Int((window.frame.height - readerChromeHeight).rounded())
        config["window"] = size
        try? Self.writeJSON(config, to: configURL)
    }

    private func showSettingsPanel() {
        guard readerFrame == nil else { return }
        window.reading = false
        readerFrame = window.frame
        revealReader(resumeScroll: false)
        let area = window.screen?.visibleFrame ?? window.frame
        let frame = NSRect(x: window.frame.minX, y: window.frame.maxY - 660, width: 420, height: 660)
        window.setFrame(Self.fitted(frame, in: area), display: true)
    }

    private func applySettings(_ args: [Any]) -> JSON {
        guard args.count == 7, let width = args[0] as? Int, let requestedHeight = args[1] as? Int,
              let speed = args[2] as? Int, let sense = args[3] as? Bool,
              let font = args[4] as? Int, let color = args[5] as? String,
              let opacity = args[6] as? Int, (150...1200).contains(width),
              (20...600).contains(requestedHeight), (10...200).contains(speed),
              (10...48).contains(font), (20...100).contains(opacity), Self.validColor(color) else {
            return ["success": false, "message": "请检查窗口尺寸、速度、字号、颜色和不透明度。"]
        }

        let main = NSScreen.main?.visibleFrame ?? window.frame
        let minimum = ceil(CGFloat(font) * 1.6) + 4
        let height = max(requestedHeight, Int(minimum))
        let previous = readerFrame ?? window.frame
        let area = NSScreen.screens.first { $0.visibleFrame.contains(
            NSPoint(x: previous.midX, y: previous.midY)
        ) }?.visibleFrame ?? main
        let resized = Self.fitted(NSRect(x: previous.minX, y: previous.maxY - CGFloat(height) - readerChromeHeight,
                                        width: CGFloat(width), height: CGFloat(height) + readerChromeHeight), in: area)
        var next = config
        next["window"] = ["width": width, "height": height, "x": Int(resized.minX - main.minX),
                          "y": Int(main.maxY - resized.maxY)]
        next["speed"] = speed
        next["mouse_sense"] = sense
        next["font_size"] = font
        next["text_color"] = color
        next["text_opacity"] = opacity
        do {
            try Self.writeJSON(next, to: configURL)
        } catch {
            return ["success": false, "message": "保存失败：\(error.localizedDescription)"]
        }
        config = next
        window.minSize = NSSize(width: 150, height: minimum + readerChromeHeight)
        readerFrame = resized
        setSense(sense)
        runJS("applyFontStyle(\(font), '\(color)', \(opacity))")
        return ["success": true, "config": config]
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        guard let url = urls.first else { return }
        guard ready else { pendingURL = url; return }
        picker?.cancel(nil)
        loadBook(url)
    }

    private func openBook(_ reply: @escaping (Any?, String?) -> Void) {
        reply(["cancelled": true], nil) // Selected books are delivered by loadBook.
        guard picker == nil, readerFrame == nil else { return }
        let panel = NSOpenPanel()
        picker = panel
        revealReader(resumeScroll: true)
        panel.allowedContentTypes = [UTType(filenameExtension: "txt") ?? .plainText, .epub]
        panel.message = "选择 TXT 或 EPUB 电子书"
        panel.beginSheetModal(for: window) { response in
            self.picker = nil
            if response == .OK, let url = panel.url { self.loadBook(url) }
        }
    }

    private func loadBook(_ url: URL, restoring: Bool = false) {
        loadGeneration += 1
        let generation = loadGeneration
        openingBook = true
        revealReader(resumeScroll: true)
        window.makeKeyAndOrderFront(nil)
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try Books.read(url) }
            DispatchQueue.main.async {
                guard generation == self.loadGeneration else { return }
                switch result {
                case .success(let content):
                    let position = self.progress[url.path] ?? self.progress[url.lastPathComponent] ?? 0
                    let book: JSON = ["content": content, "filename": url.lastPathComponent,
                                      "filepath": url.path, "position": position]
                    self.web.callAsyncJavaScript("""
                        if (settingsOpen) await closeSettings();
                        await saveProgress();
                        displayBook(book);
                        """, arguments: ["book": book], in: nil, in: .page) { result in
                        guard generation == self.loadGeneration else { return }
                        self.openingBook = false
                        switch result {
                        case .success:
                            self.config["last_book"] = url.path
                            try? Self.writeJSON(self.config, to: self.configURL)
                        case .failure(let error):
                            self.showBookError(error)
                        }
                    }
                case .failure(let error):
                    self.openingBook = false
                    if restoring { self.chooseBook() } else { self.showBookError(error) }
                }
            }
        }
    }

    private func showBookError(_ error: Error) {
        let alert = NSAlert()
        alert.messageText = "打开电子书失败"
        alert.informativeText = error.localizedDescription
        alert.beginSheetModal(for: window, completionHandler: nil)
    }

    private func pollMouse() {
        guard senseEnabled, readerFrame == nil, !openingBook, window.attachedSheet == nil else { return }
        let now = ProcessInfo.processInfo.systemUptime
        if window.frame.contains(NSEvent.mouseLocation) {
            mouseLeftAt = nil
            if senseHidden {
                revealReader(resumeScroll: false)
                scrollResumeAt = now + 1
            } else if let resumeAt = scrollResumeAt, now >= resumeAt {
                scrollResumeAt = nil
                runJS("moyuSenseResume()")
            }
        } else {
            mouseLeftAt = mouseLeftAt ?? now
            if !senseHidden, let left = mouseLeftAt, now - left >= 0.5 {
                senseHidden = true
                scrollResumeAt = nil
                runJS("moyuSenseHide()")
                window.ignoresMouseEvents = true
            }
        }
    }

    private func setSense(_ enabled: Bool) {
        senseEnabled = enabled
        revealReader(resumeScroll: readerFrame == nil)
    }

    private func revealReader(resumeScroll: Bool) {
        window.ignoresMouseEvents = false
        senseHidden = false
        mouseLeftAt = nil
        scrollResumeAt = nil
        runJS(resumeScroll ? "moyuSenseShow(); moyuSenseResume()" : "moyuSenseShow()")
    }

    private func runJS(_ source: String) { web.evaluateJavaScript(source, completionHandler: nil) }

    private static func fitted(_ frame: NSRect, in area: NSRect) -> NSRect {
        let width = min(frame.width, area.width)
        let height = min(frame.height, area.height)
        return NSRect(x: max(area.minX, min(frame.minX, area.maxX - width)),
                      y: max(area.minY, min(frame.minY, area.maxY - height)), width: width, height: height)
    }

    private static func validColor(_ value: String) -> Bool {
        value.count == 7 && value.range(of: "^#[0-9a-fA-F]{6}$", options: .regularExpression) != nil
    }

    private static func readJSON(_ url: URL) -> JSON {
        guard let data = try? Data(contentsOf: url),
              let dictionary = (try? JSONSerialization.jsonObject(with: data)) as? JSON else { return [:] }
        return dictionary
    }

    private static func writeJSON(_ value: JSON, to url: URL) throws {
        try JSONSerialization.data(withJSONObject: value, options: [.prettyPrinted, .sortedKeys])
            .write(to: url, options: .atomic)
    }
}

private extension Int {
    func clamped(to bounds: ClosedRange<Int>) -> Int {
        Swift.max(bounds.lowerBound, Swift.min(bounds.upperBound, self))
    }
}
