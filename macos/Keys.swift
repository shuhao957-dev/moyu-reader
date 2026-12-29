import Carbon
import AppKit

let defaults = ["global_show":"command+alt+m","global_quit":"command+alt+q","search":"command+f","toc":"command+t","settings":"command+,","sense":"command+h","panel":"command+b","mode":"m"]
final class Keys {
    var refs = [EventHotKeyRef]()
    var active = Set<String>()
    var pressed = Set<UInt32>()
    var action: ((UInt32)->Void)?
    var handler:EventHandlerRef?
    static let codes: [String:UInt32] = [
        "a":0,"s":1,"d":2,"f":3,"h":4,"g":5,"z":6,"x":7,"c":8,"v":9,"b":11,"q":12,"w":13,"e":14,"r":15,"y":16,"t":17,
        "1":18,"2":19,"3":20,"4":21,"6":22,"5":23,"=":24,"9":25,"7":26,"-":27,"8":28,"0":29,"]":30,"o":31,"u":32,"[":33,"i":34,"p":35,"l":37,"j":38,"'":39,"k":40,";":41,"\\":42,",":43,"/":44,"n":45,"m":46,".":47,"tab":48,"space":49,"`":50,
        "f1":122,"f2":120,"f3":99,"f4":118,"f5":96,"f6":97,"f7":98,"f8":100,"f9":101,"f10":109,"f11":103,"f12":111,
        "home":115,"end":119,"pageup":116,"pagedown":121,"delete":117,"arrowleft":123,"arrowright":124,"arrowdown":125,"arrowup":126]
    init() {
        let events = [kEventHotKeyPressed,kEventHotKeyReleased].map {EventTypeSpec(eventClass:UInt32(kEventClassKeyboard),eventKind:UInt32($0))}
        InstallEventHandler(GetApplicationEventTarget(),{_,event,ptr in
            guard let event, let ptr else {return -1}
            let keys = Unmanaged<Keys>.fromOpaque(ptr).takeUnretainedValue()
            var id = EventHotKeyID()
            guard GetEventParameter(event,UInt32(kEventParamDirectObject),UInt32(typeEventHotKeyID),nil,MemoryLayout<EventHotKeyID>.size,nil,&id) == 0 else {return -1}
            if GetEventKind(event) == UInt32(kEventHotKeyReleased) {keys.pressed.remove(id.id)}
            else if keys.pressed.insert(id.id).inserted {keys.action?(id.id)}
            return noErr
        },events.count,events,Unmanaged.passUnretained(self).toOpaque(),&handler)
    }
    func clear() {
        for ref in refs {UnregisterEventHotKey(ref)}
        refs.removeAll()
        pressed.removeAll()
        active.removeAll()
    }
    func register(_ keys:[String:String]) -> String? {
        clear()
        for (i,name) in ["global_show","global_quit"].enumerated() {
            let combo = keys[name] ?? defaults[name]!
            let parts = combo.components(separatedBy:"+")
            guard let key = parts.last, let code = Self.codes[key], handler != nil else {return combo}
            var mods:UInt32 = 0
            if parts.contains("command") {mods |= UInt32(cmdKey)}
            if parts.contains("alt") {mods |= UInt32(optionKey)}
            if parts.contains("shift") {mods |= UInt32(shiftKey)}
            var ref:EventHotKeyRef?
            let id = EventHotKeyID(signature:0x4D6F7975,id:UInt32(i+1))
            guard mods != 0, RegisterEventHotKey(code,mods,id,GetApplicationEventTarget(),UInt32(kEventHotKeyExclusive),&ref) == 0, let ref else {return combo}
            refs.append(ref)
            active.insert(combo)
        }
        return nil
    }
    static func combo(_ event:NSEvent) -> String? {
        let flags = event.modifierFlags
        guard !flags.contains(.control), let key = codes.first(where:{$0.value == event.keyCode})?.key else {return nil}
        var value = ""
        if flags.contains(.command) {value += "command+"}
        if flags.contains(.option) {value += "alt+"}
        if flags.contains(.shift) {value += "shift+"}
        return value+key
    }
}
