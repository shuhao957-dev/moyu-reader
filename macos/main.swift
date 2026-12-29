import AppKit
import WebKit
import UniformTypeIdentifiers

final class ReaderWindow:NSPanel {
    override var canBecomeKey:Bool {true}
    override var canBecomeMain:Bool {true}
}
final class Reader:NSObject, NSApplicationDelegate, WKScriptMessageHandlerWithReply, WKUIDelegate {
    let keys = Keys()
    let panel = ReaderWindow(contentRect:NSRect(x:100,y:100,width:400,height:60),styleMask:[.borderless],backing:.buffered,defer:false)
    var web:WKWebView!
    var config:Dict = ["window":["width":400,"height":60,"x":100,"y":100],"speed":50,"font_size":14,"text_color":"#333333","text_opacity":100,"bg_color":"transparent","progress_bar":true,"auto_mode":true,"mouse_sense":false,"hide_delay":0.5,"page_step":1.0,"auto_close_minutes":0,"hotkeys":defaults]
    var hotkeys:[String:String] {config["hotkeys"] as? [String:String] ?? defaults}
    var progress = Dict()
    var chapters = [Dict]()
    var pending:URL?
    var ready = false, capturing = false, busy = false, quitting = false
    var sense = false, hidden = false, pinned = false, overlay = false
    var lastTouch = Date(), lastInside = Date()
    var anchor:(NSRect,NSPoint,String)?
    var timer:Timer?
    var monitor:Any?
    var directory = FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].appendingPathComponent("MoyuReader")
    func read(_ name:String) -> Dict {
        guard let data = try? Data(contentsOf:directory.appendingPathComponent(name)), let obj = try? JSONSerialization.jsonObject(with:data) as? Dict else {return [:]}
        return obj
    }
    func store(_ name:String,_ data:Dict) throws {
        try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
        try JSONSerialization.data(withJSONObject:data).write(to:directory.appendingPathComponent(name),options:.atomic)
    }
    func save() {try? store(".moyu_reader_config.json",config)}
    func number(_ value:Any?) -> Double { (value as? NSNumber)?.doubleValue ?? 0 }
    func js(_ script:String) { web.evaluateJavaScript(script,completionHandler:nil) }
    func applicationDidFinishLaunching(_ notification:Notification) {

        config.merge(read(".moyu_reader_config.json")) {_,new in new}
        if let map = config["hotkeys"] as? [String:String] {
            config["hotkeys"] = defaults.merging(map.mapValues{$0.lowercased().replacingOccurrences(of:"ctrl+",with:"command+").replacingOccurrences(of:"win+",with:"command+")}){_,new in new}
        }
        progress = read(".moyu_reader_progress.json")
        sense = config["mouse_sense"] as? Bool ?? false
        let prefs = WKWebViewConfiguration()
        prefs.websiteDataStore = .nonPersistent()
        prefs.userContentController.addScriptMessageHandler(self,contentWorld:.page,name:"reader")
        web = WKWebView(frame:panel.contentView!.bounds,configuration:prefs)
        web.uiDelegate = self
        web.underPageBackgroundColor = .clear
        web.setValue(false,forKey:"drawsBackground")
        panel.contentView = web
        panel.title = "摸鱼阅读器"
        panel.isOpaque = false
        panel.hasShadow = false
        panel.backgroundColor = .clear
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary]
        panel.isReleasedWhenClosed = false
        frame()
        keys.action = { [weak self] id in
            guard let self else {return}
            if id == 1 {self.toggleVisibility()} else {self.quit()}
        }
        let failed = keys.register(hotkeys)
        monitor = NSEvent.addLocalMonitorForEvents(matching:.keyDown) { [weak self] event in
            guard let self, event.window === self.panel, let combo = Keys.combo(event) else {return event}
            self.lastTouch = Date()
            if combo == "command+q" && !self.capturing && !self.hotkeys.values.contains(combo) {self.quit();return nil}
            if combo == "command+o" && !self.capturing && !self.overlay && !self.hotkeys.values.contains(combo) {self.js("openFile()");return nil}
            guard event.modifierFlags.contains(.command), self.capturing || self.hotkeys.values.contains(combo) else {return event}
            if !event.isARepeat {self.js("dispatchShortcut('\(combo.replacingOccurrences(of:"\\",with:"\\\\").replacingOccurrences(of:"'",with:"\\'"))')")}
            return nil
        }
        let url = Bundle.main.url(forResource:"reader",withExtension:"html")!
        web.loadFileURL(url,allowingReadAccessTo:url.deletingLastPathComponent())
        show()
        timer = Timer.scheduledTimer(withTimeInterval:0.1,repeats:true){[weak self] _ in self?.tick()}
        if let failed {alert("全局快捷键 \(failed) 已被占用，请在设置中更改。")}
    }
    func application(_ application:NSApplication,open urls:[URL]) {
        pending = urls.first
        if ready {show();js("openFile()")}
    }
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows:Bool) -> Bool {show();return true}
    func show() {
        pinned = true
        visibility(false)
        NSApp.activate(ignoringOtherApps:true)
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(web)
        lastTouch = Date()
        lastInside = Date()
    }
    func frame() {
        let w = config["window"] as? Dict ?? [:]
        var rect = NSRect(x:number(w["x"]),y:number(w["y"]),width:max(150,number(w["width"])),height:max(20,number(w["height"])))
        let area = (NSScreen.screens.first{$0.visibleFrame.intersects(rect)} ?? NSScreen.main)?.visibleFrame ?? rect
        if overlay {
            rect.size = NSSize(width:max(440,rect.width),height:max(510,rect.height))
        }
        rect.size.width = min(rect.width,area.width)
        rect.size.height = min(rect.height,area.height)
        rect.origin.x = min(max(area.minX,rect.minX),area.maxX-rect.width)
        rect.origin.y = min(max(area.minY,rect.minY),area.maxY-rect.height)
        panel.setFrame(rect,display:true)
    }
    func remember() {
        let r = panel.frame
        config["window"] = ["width":r.width,"height":r.height,"x":r.minX,"y":r.minY]
        save()
    }
    func visibility(_ hide:Bool) {
        guard hidden != hide else {return}
        hidden = hide
        panel.ignoresMouseEvents = hide
        panel.alphaValue = hide ? 0 : 1
        if hide {js("moyuSenseHide()");panel.resignKey()}
        else {js("moyuSenseShow();setTimeout(moyuSenseResume,1000)")}
    }
    func toggleVisibility() {
        if hidden {show();js("flashNote('已召唤')")}
        else {pinned = false;visibility(true)}
    }
    func tick() {
        let interval = number(config["auto_close_minutes"])
        if interval > 0 && Date().timeIntervalSince(lastTouch) > 60*interval {quit()}
        guard sense, !busy, !overlay, anchor == nil else {return}
        if panel.frame.contains(NSEvent.mouseLocation) {
            lastInside = Date()
            visibility(false)
        } else if !pinned && Date().timeIntervalSince(lastInside) > number(config["hide_delay"]) {visibility(true)}
    }
    func updateSense(_ enabled:Bool) {
        sense = enabled
        pinned = false
        visibility(false)
        lastInside = Date()
        js(enabled ? "armCursorHide()" : "disarmCursorHide()")
    }
    func quit() {
        guard !quitting else {return}
        quitting = true
        web.evaluateJavaScript("void saveProgress()"){_,_ in DispatchQueue.main.asyncAfter(deadline:.now()+0.2){NSApp.terminate(nil)}}
        DispatchQueue.main.asyncAfter(deadline:.now()+1.5){NSApp.terminate(nil)}
    }
    func applicationWillTerminate(_ notification:Notification) {keys.clear();timer?.invalidate()}
    func alert(_ message:String) {
        let alert = NSAlert()
        alert.messageText = message
        alert.addButton(withTitle:"确定")
        alert.beginSheetModal(for:panel)
    }
    func webView(_ webView:WKWebView,runJavaScriptAlertPanelWithMessage message:String,initiatedByFrame frame:WKFrameInfo,completionHandler:@escaping ()->Void) {

        completionHandler()
    }
    func webView(_ webView:WKWebView,contextMenuWillOpen contextMenu:NSMenu) {contextMenu.removeAllItems()}
    func open(_ reply:@escaping (Any?,String?)->Void) {
        busy = true
        let load:(URL?)->Void = {url in
            guard let url else {self.busy = false;reply(["success":false,"error":"未选择文件"],nil);return}
            DispatchQueue.global(qos:.userInitiated).async {
                let book = try? Book.load(url)
                DispatchQueue.main.async {
                    self.busy = false
                    guard let book else {reply(["success":false,"error":"无法读取此文件，请检查格式或文件内容。"],nil);return}
                    self.chapters = book.chapters
                    let position = self.progress[url.path] ?? self.progress[url.lastPathComponent] ?? 0
                    let result:Dict = ["success":true,"content":book.text,"compressed":false,"filepath":url.path,"filename":url.lastPathComponent,"auto_mode":self.config["auto_mode"] ?? true,"position":position]
                    reply(result,nil)
                }
            }
        }
        if let url = pending {pending = nil;load(url);return}
        let picker = NSOpenPanel()
        picker.allowedContentTypes = [.plainText,UTType(filenameExtension:"epub") ?? .epub]
        picker.allowsMultipleSelection = false
        picker.beginSheetModal(for:panel){result in load(result == .OK ? picker.url:nil)}
    }
    func settings(_ args:[Any]) -> Dict {
        guard args.count == 13, let map = args[12] as? [String:String], Set(map.keys) == Set(defaults.keys), Set(map.values).count == map.count else {return ["success":false,"message":"请为每项功能设置不同的快捷键。"]}
        var w = config["window"] as? Dict ?? [:]
        w["width"] = args[0];w["height"] = args[1]
        let labels = ["speed","mouse_sense","font_size","text_color","text_opacity","progress_bar","hide_delay","bg_color","page_step","auto_close_minutes","hotkeys"]
        var next = config
        next["window"] = w
        for (i,label) in labels.enumerated(){next[label] = args[i+2]}
        if let failed = keys.register(map) {
            _ = keys.register(hotkeys)
            return ["success":false,"message":"全局快捷键 \(failed) 不可用，请更换组合。"]
        }
        do {try store(".moyu_reader_config.json",next)}
        catch {_ = keys.register(hotkeys);return ["success":false,"message":"保存设置失败。"]}
        config = next
        updateSense(args[3] as? Bool ?? false)
        return ["success":true,"config":config]
    }
    func move(_ args:[Any]) {
        guard let (start,mouse,edge) = anchor, args.count == 2 else {return}
        let dx = number(args[0])-mouse.x, dy = mouse.y-number(args[1])
        var rect = start
        if edge.isEmpty {rect.origin.x += dx;rect.origin.y += dy}
        else {
            if edge.contains("e") {rect.size.width = min(1200,max(150,start.width+dx))}
            if edge.contains("w") {rect.size.width = min(1200,max(150,start.width-dx));rect.origin.x = start.maxX-rect.width}
            if edge.contains("n") {rect.size.height = min(600,max(20,start.height+dy))}
            if edge.contains("s") {rect.size.height = min(600,max(20,start.height-dy));rect.origin.y = start.maxY-rect.height}
        }
        panel.setFrame(rect,display:true)
    }
    func userContentController(_ controller:WKUserContentController,didReceive message:WKScriptMessage,replyHandler reply:@escaping (Any?,String?)->Void) {
        guard message.frameInfo.isMainFrame, let data = message.body as? Dict, let method = data["method"] as? String, let args = data["args"] as? [Any] else {reply(nil,"无效请求");return}
        var value:Any = true
        switch method {

        case "ready":
            ready = true
            pinned = false
            updateSense(sense)
            if pending != nil {js("openFile()")}

        case "get_config": value = config
        case "open_file": open(reply);return
        case "save_progress":
            if args.count == 2, let path = args[0] as? String {
                progress[path] = args[1]
                do {try store(".moyu_reader_progress.json",progress)} catch {reply(nil,"保存进度失败");return}
            }
        case "open_settings","open_toc":
            overlay = true
            frame()
            var settings = config
            settings["progress_count"] = progress.count
            if method == "open_toc" { value = ["chapters":chapters] } else {value = settings}
        case "close_settings","close_toc":
            overlay = false
            frame()
            lastInside = Date()
        case "apply_settings": value = settings(args)
        case "set_auto_mode": config["auto_mode"] = args.first;save()
        case "touch_activity":lastTouch = Date()
        case "sense_toggle":updateSense(!sense);value = sense
        case "hotkey_capture_begin":capturing = true;keys.clear()
        case "hotkey_capture_end":capturing = false;_ = keys.register(hotkeys)
        case "drag_begin","resize_begin":
            if args.count >= 2 {
                anchor = (panel.frame,NSPoint(x:number(args[args.count-2]),y:number(args.last)),args.first as? String ?? "")
            }
        case "drag_move","resize_move":move(args)
        case "drag_end","resize_end":anchor = nil;remember();lastInside = Date()
        case "close":DispatchQueue.main.async {NSApp.terminate(nil)}
        default:reply(nil,"未知请求");return
        }
        reply(value,nil)
    }
}
let app = NSApplication.shared
let reader = Reader()
app.delegate = reader
app.setActivationPolicy(.accessory)
app.run()
