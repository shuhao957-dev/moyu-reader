import Foundation
import CoreFoundation
import libxml2

enum BookError: LocalizedError {
    case invalidFormat, invalidEPUB, oversizedEntry

    var errorDescription: String? {
        switch self {
        case .invalidFormat: return "请选择 TXT 或 EPUB 文件。"
        case .invalidEPUB: return "无法读取 EPUB 的目录或正文。此文件可能已损坏或受 DRM 保护。"
        case .oversizedEntry: return "EPUB 中的单个文件超过 32 MB，无法读取。"
        }
    }
}

enum Books {
    static func read(_ url: URL) throws -> String {
        let text: String
        switch url.pathExtension.lowercased() {
        case "txt": text = decodeTXT(try Data(contentsOf: url))
        case "epub": text = try readEPUB(url)
        default: throw BookError.invalidFormat
        }
        return text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
    }

    private static func decodeTXT(_ data: Data) -> String {
        let evenBytes = data.prefix(data.count - data.count % 2)
        if data.starts(with: [0xff, 0xfe]) || data.starts(with: [0xfe, 0xff]) {
            if let text = String(data: evenBytes, encoding: .utf16) { return text }
            let littleEndian = data.starts(with: [0xff, 0xfe])
            let body = evenBytes.dropFirst(2)
            let units = stride(from: body.startIndex, to: body.endIndex, by: 2).map { i in
                littleEndian ? UInt16(body[i]) | UInt16(body[i + 1]) << 8
                             : UInt16(body[i]) << 8 | UInt16(body[i + 1])
            }
            return String(decoding: units, as: UTF16.self)
        }
        let utf8 = data.starts(with: [0xef, 0xbb, 0xbf]) ? data.dropFirst(3) : data
        if let text = String(data: utf8, encoding: .utf8), !text.contains("\0") { return text }

        let gb18030 = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(
            CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)
        ))
        let candidates: [(Data, String.Encoding)] = [
            (data, gb18030), (evenBytes, .utf16LittleEndian), (evenBytes, .utf16BigEndian)
        ]
        var best = (score: 0.6, text: String(decoding: utf8, as: UTF8.self))
        for (bytes, encoding) in candidates {
            guard let text = String(data: bytes, encoding: encoding), !text.isEmpty else { continue }
            let scalars = text.unicodeScalars
            let good = scalars.lazy.filter {
                switch $0.value {
                case 0x4e00...0x9fff, 0x3000...0x303f, 0xff00...0xffef, 0x20...0x7e, 9, 10, 13:
                    return true
                default: return false
                }
            }.count
            let score = Double(good) / Double(scalars.count)
            if score > best.score { best = (score, text) }
        }
        return best.text
    }

    private static func readEPUB(_ url: URL) throws -> String {
        let container = try parsePackage(try extract("META-INF/container.xml", from: url))
        guard let rootFile = container.rootFile else { throw BookError.invalidEPUB }
        let package = try parsePackage(try extract(rootFile, from: url))
        let base = URL(fileURLWithPath: "/" + rootFile)
        var chapters: [String] = []
        for id in package.spine {
            guard let href = package.manifest[id],
                  let chapter = URL(string: href, relativeTo: base)?.absoluteURL,
                  chapter.isFileURL, chapter.host == nil || chapter.host == "" else { continue }
            let data = try extract(String(chapter.standardizedFileURL.path.dropFirst()), from: url)
            chapters.append(chapterText(data))
        }
        guard !chapters.isEmpty else { throw BookError.invalidEPUB }
        return chapters.joined(separator: "\n")
    }

    private static func parsePackage(_ bytes: Data) throws -> PackageIndex {
        let delegate = PackageIndex()
        let parser = XMLParser(data: bytes)
        parser.shouldProcessNamespaces = true
        parser.shouldResolveExternalEntities = false
        parser.delegate = delegate
        guard parser.parse() else { throw BookError.invalidEPUB }
        return delegate
    }

    private static func extract(_ name: String, from url: URL) throws -> Data {
        // Info-ZIP treats member names as patterns. Escape pattern characters and
        // read directly from the archive so ebook paths never become local files.
        let member = name.map { "\\*?[]".contains($0) ? "\\" + String($0) : String($0) }.joined()
        let pipe = Pipe()
        let unzip = Process()
        unzip.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        unzip.arguments = ["-p", url.path, member]
        unzip.standardOutput = pipe
        unzip.standardError = FileHandle.nullDevice
        try unzip.run()

        let output = pipe.fileHandleForReading
        defer { try? output.close() }
        var data = Data()
        while let chunk = try output.read(upToCount: 65_536), !chunk.isEmpty {
            if data.count + chunk.count > 32 * 1024 * 1024 {
                unzip.terminate()
                unzip.waitUntilExit()
                throw BookError.oversizedEntry
            }
            data.append(chunk)
        }
        unzip.waitUntilExit()
        guard unzip.terminationStatus == 0 else { throw BookError.invalidEPUB }
        return data
    }

    private static func chapterText(_ data: Data) -> String {
        let options = HTML_PARSE_RECOVER.rawValue | HTML_PARSE_NOERROR.rawValue
            | HTML_PARSE_NOWARNING.rawValue | HTML_PARSE_NONET.rawValue
        let document = data.withUnsafeBytes { bytes in
            htmlReadMemory(bytes.baseAddress?.assumingMemoryBound(to: CChar.self),
                           Int32(bytes.count), nil, "UTF-8", Int32(options))
        }
        guard let document else { return "" }
        defer { xmlFreeDoc(document) }

        let breaks: Set<String> = ["p", "div", "section", "article", "li", "br", "tr",
                                   "h1", "h2", "h3", "h4", "h5", "h6", "blockquote"]
        let ignored: Set<String> = ["head", "script", "style"]
        var text = ""
        func appendText(_ firstNode: xmlNodePtr?) {
            var node = firstNode
            while let current = node {
                node = current.pointee.next
                if current.pointee.type == XML_TEXT_NODE || current.pointee.type == XML_CDATA_SECTION_NODE {
                    if let value = current.pointee.content { text += String(cString: value) }
                } else if current.pointee.type == XML_ELEMENT_NODE, let tag = current.pointee.name {
                    let name = String(cString: tag)
                    guard !ignored.contains(name) else { continue }
                    appendText(current.pointee.children)
                    if breaks.contains(name) { text += "\n" }
                }
            }
        }
        appendText(xmlDocGetRootElement(document))
        return text
    }
}

private final class PackageIndex: NSObject, XMLParserDelegate {
    var rootFile: String?
    var manifest: [String: String] = [:]
    var spine: [String] = []

    func parser(_ parser: XMLParser, didStartElement element: String,
                namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) {
        switch element {
        case "rootfile":
            if rootFile == nil { rootFile = attributes["full-path"] }
        case "item":
            if let id = attributes["id"], let href = attributes["href"] { manifest[id] = href }
        case "itemref":
            if let id = attributes["idref"] { spine.append(id) }
        default: break
        }
    }
}
