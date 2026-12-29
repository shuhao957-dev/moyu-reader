import Foundation
import CoreFoundation

typealias Dict = [String:Any]
struct Book {
    var text = ""
    var chapters = [Dict]()
    enum Failure: Error { case invalid }
    static func decode(_ data: Data) -> String {
        if data.starts(with:[255,254]) || data.starts(with:[254,255]) {
            return String(data:data,encoding:.utf16) ?? ""
        }
        if data.contains(0), data.count % 2 == 0 {
            let little = data.prefix(2000).enumerated().filter{$0.element == 0 && $0.offset % 2 == 1}.count
            let big = data.prefix(2000).enumerated().filter{$0.element == 0 && $0.offset % 2 == 0}.count
            if abs(little-big)>2, let value = String(data:data,encoding:little>big ? .utf16LittleEndian : .utf16BigEndian) { return value }
        }
        if let value = String(data:data,encoding:.utf8) { return value }
        let encodings = [0x0632,0x0a03,0x0a01,0x0920,0x0422]
        var best = "", score = -1.0
        for value in encodings {
            let encoding = String.Encoding(rawValue:CFStringConvertEncodingToNSStringEncoding(UInt32(value)))
            guard let candidate = String(data:data,encoding:encoding) else { continue }
            let chars = candidate.unicodeScalars.prefix(20000)
            let common = chars.filter { (0x4e00...0x9fff).contains($0.value) || (0x3040...0x30ff).contains($0.value) || (0xac00...0xd7af).contains($0.value) || $0.isASCII || (0x3000...0x303f).contains($0.value) }
            let ratio = Double(common.count)/Double(max(1,chars.count))
            if ratio > score { best = candidate; score = ratio }
        }
        return best.isEmpty ? String(decoding:data,as:UTF8.self) : best
    }
    static func load(_ url: URL) throws -> Book {
        var book = Book()
        if url.pathExtension.lowercased() == "epub" {
            try book.epub(url)
        } else {
            book.text = decode(try Data(contentsOf:url))
                .replacingOccurrences(of:"\r\n",with:"\n")
                .replacingOccurrences(of:"\r",with:"\n")
                .replacingOccurrences(of:"\0",with:"")
        }
        guard !book.text.isEmpty else { throw Failure.invalid }
        if book.chapters.isEmpty { book.scan() }
        return book
    }
    mutating func scan() {
        let patterns = try? JSONDecoder().decode([String].self,from:Data(contentsOf:Bundle.main.url(forResource:"chapters",withExtension:"json")!))
        let regex = (patterns ?? []).compactMap {try? NSRegularExpression(pattern:$0,options:.caseInsensitive)}
        var strict = [Dict](), loose = [Dict](), fallback = [Dict](), offset = 0, lineNo = 0
        for line in text.components(separatedBy:"\n") {
            lineNo += 1
            let title = line.trimmingCharacters(in:.whitespaces)
            let item: Dict = ["title":title,"offset":offset]
            if title.utf16.count <= 40 {
                let range = NSRange(location:0,length:title.utf16.count)
                if regex.first?.firstMatch(in:title,range:range) != nil { strict.append(item) }
                else if regex.last?.firstMatch(in:title,range:range) != nil { loose.append(item) }
            }
            if lineNo % 500 == 1 {
                fallback.append(["title":"第\(fallback.count+1)段 · \(title.prefix(16))","offset":offset])
            }
            offset += line.utf16.count + 1
        }
        let selected = !strict.isEmpty ? strict : (loose.count >= 3 && lineNo >= loose.count*8 ? loose : fallback)
        chapters = Array(selected.prefix(3000))
    }
    static func unzip(_ url:URL) throws -> [String:Data] {
        guard let zip = archive_read_new() else {throw Failure.invalid}
        defer {archive_read_free(zip)}
        guard archive_read_support_format_zip(zip) == 0, archive_read_open_filename(zip,url.path,65536) == 0 else {throw Failure.invalid}
        var files = [String:Data](), entry:OpaquePointer?, buffer = [UInt8](repeating:0,count:65536), total = 0
        while archive_read_next_header(zip,&entry) == 0 {
            guard let name = archive_entry_pathname_utf8(entry) else {continue}
            let path = String(cString:name)
            guard ["xml","opf","htm","html","xhtml","ncx"].contains((path as NSString).pathExtension.lowercased()) else {continue}
            var data = Data()
            while true {
                let n = archive_read_data(zip,&buffer,buffer.count)
                if n == 0 {break}
                total += n
                guard n > 0, total < 256*1024*1024 else {throw Failure.invalid}
                data.append(contentsOf:buffer.prefix(n))
            }
            files[path] = data
        }
        return files
    }
    mutating func epub(_ url:URL) throws {
        let files = try Self.unzip(url)
        func xml(_ path:String) throws -> XMLDocument {
            guard let data = files[path] else {throw Failure.invalid}
            return try XMLDocument(data:data,options:[.nodeLoadExternalEntitiesNever])
        }
        func attr(_ node:XMLNode,_ key:String) -> String {
            (node as? XMLElement)?.attribute(forName:key)?.stringValue ?? ""
        }
        func resolve(_ base:String,_ href:String) -> String {
            let name = href.components(separatedBy:"#")[0]
            let path = (base as NSString).deletingLastPathComponent as NSString
            return (path.appendingPathComponent(name.removingPercentEncoding ?? name) as NSString).standardizingPath
        }
        let container = try xml("META-INF/container.xml")
        guard let root = try container.nodes(forXPath:"//*[local-name()='rootfile']").first else {throw Failure.invalid}
        let opf = attr(root,"full-path"), package = try xml(opf)
        var paths = [String:String](), toc = ""
        for item in try package.nodes(forXPath:"//*[local-name()='manifest']/*[local-name()='item']") {
            let path = resolve(opf,attr(item,"href"))
            paths[attr(item,"id")] = path
            if attr(item,"properties").contains("nav") || (toc.isEmpty && path.hasSuffix(".ncx")) {toc = path}
        }
        var titles = [String:String]()
        if let nav = try? xml(toc) {
            for link in (try? nav.nodes(forXPath:"//*[local-name()='nav']//*[local-name()='a'] | //*[local-name()='navPoint']")) ?? [] {
                let point = link.localName == "navPoint"
                let target = point ? ((try? link.nodes(forXPath:"./*[local-name()='content']").first).map{attr($0,"src")} ?? "") : attr(link,"href")
                let title = point ? (try? link.nodes(forXPath:"./*[local-name()='navLabel']").first?.stringValue) : link.stringValue
                let path = resolve(toc,target)
                if titles[path] == nil {titles[path] = title?.trimmingCharacters(in:.whitespacesAndNewlines)}
            }
        }
        var offset = 0
        for ref in try package.nodes(forXPath:"//*[local-name()='spine']/*[local-name()='itemref']") {
            guard let path = paths[attr(ref,"idref")], let data = files[path] else {continue}
            let source = Self.decode(data)
            let cleaned = source.replacingOccurrences(of:"(?is)<(head|style|script)\\b.*?</\\1\\s*>",with:"",options:.regularExpression)
                .replacingOccurrences(of:"(?i)<br\\s*/?>|</(?:p|div|h[1-6]|li|section|blockquote|tr)>",with:"\n",options:.regularExpression)
                .replacingOccurrences(of:"<[^>]*>",with:"",options:.regularExpression)
                .replacingOccurrences(of:"&nbsp;",with:" ").replacingOccurrences(of:"&lt;",with:"<").replacingOccurrences(of:"&gt;",with:">")
                .replacingOccurrences(of:"&quot;",with:"\"").replacingOccurrences(of:"&apos;",with:"'").replacingOccurrences(of:"&amp;",with:"&")
                .trimmingCharacters(in:.whitespacesAndNewlines)
            guard !cleaned.isEmpty else {continue}
            let title = titles[path] ?? String(cleaned.prefix(30).prefix(while:{$0 != "\n"}))
            chapters.append(["title":title,"offset":offset])
            text += cleaned + "\n\n"
            offset += cleaned.utf16.count + 2
        }
    }
}
