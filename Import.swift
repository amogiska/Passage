import Foundation
import CryptoKit

enum ImportError: Error { case invalid, protectedPDF }
func html(_ data: Data, web:Bool = true) throws -> String {
    try data.withUnsafeBytes { raw in
        guard let p = article(raw.baseAddress, Int32(raw.count),web ? 1 : 0) else { throw ImportError.invalid }
        defer { free(p) }
        return String(cString:p)
    }
}

func readBook(_ url: URL, fingerprint:((String)->Void)? = nil, progress:(Int,Int)->Bool = { _,_ in true }) throws -> String {
    let bad = ImportError.invalid
    guard url.isFileURL, (try url.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? 0) < 128<<20 else { throw bad }
    let data = try Data(contentsOf:url)
    // Text extraction can vary between PDFKit/Vision runs. Identify a
    // file by its original bytes, including when moved or renamed.
    if let fingerprint { fingerprint("file-v1:"+Data(SHA256.hash(data:data)).base64EncodedString()) }
    switch url.pathExtension.lowercased() {
    case "pdf": return try pdfText(data,progress:progress)
    case "webarchive":
        guard let archive = try PropertyListSerialization.propertyList(from:data,format:nil) as? [String:Any],
              let resource = archive["WebMainResource"] as? [String:Any],
              let page = resource["WebResourceData"] as? Data,
              let mime = resource["WebResourceMIMEType"] as? String,
              ["text/html","application/xhtml+xml"].contains(mime) else { throw bad }
        return try html(page)
    case "html","htm","xhtml": return try html(data)
    case "epub": break
    default: return try String(contentsOf:url,encoding:.utf8)
    }
    // Read selected members in memory. Never extract archive paths to disk.
    var files = [String:Data]()
    try data.withUnsafeBytes { bytes in
        guard let a = archive_read_new() else { throw bad }
        defer { archive_read_free(a) }
        archive_read_support_format_zip(a)
        guard archive_read_open_memory(a,bytes.baseAddress,bytes.count)==0 else { throw bad }
        var entry: OpaquePointer?
        var budget = 64<<20
        var buffer = [UInt8](repeating:0,count:65536)
        while true {
            let status = archive_read_next_header(a,&entry)
            if status == 1 { break }
            guard status == 0, let name = archive_entry_pathname(entry) else { throw bad }
            let path = String(cString:name)
            guard ["xml","opf","html","htm","xhtml"].contains((path as NSString).pathExtension.lowercased()) else { continue }
            var member = Data()
            while true {
                let n = archive_read_data(a,&buffer,65536)
                if n == 0 { break }
                budget -= n
                guard n > 0, budget >= 0 else { throw bad }
                member.append(contentsOf:buffer.prefix(n))
            }
            files[path] = member
        }
    }
    func xml(_ key:String) throws -> XMLDocument {
        guard let d = files[key], d.count < 4<<20,
              let s = String(data:d,encoding:.utf8), !s.contains("<!ENTITY") else { throw bad }
        return try XMLDocument(xmlString:s,options:.nodeLoadExternalEntitiesNever)
    }
    guard let path = try xml("META-INF/container.xml").nodes(forXPath:"//*[local-name()='rootfile']/@full-path").first?.stringValue else { throw bad }
    let package = try xml(path)
    var items = [String:String]()
    for case let item as XMLElement in try package.nodes(forXPath:"//*[local-name()='manifest']/*[local-name()='item']") {
        if let id = item.attribute(forName:"id")?.stringValue,
           let href = item.attribute(forName:"href")?.stringValue,
           let key = URL(string:href,relativeTo:URL(fileURLWithPath:"/"+path))?.absoluteURL.standardized.path {
            items[id] = String(key.dropFirst())
        }
    }
    var result = "", seen = Set<String>()
    for ref in try package.nodes(forXPath:"//*[local-name()='spine']/*[local-name()='itemref' and not(@linear='no')]/@idref") {
        guard let key = items[ref.stringValue ?? ""], seen.insert(key).inserted, let d = files[key] else { continue }
        guard !d.contains(0) else { throw bad }
        result += try html(d,web:false) + "\n"
    }
    guard !result.isEmpty else { throw bad }
    return result
}

import PDFKit
import Vision

func pdfText(_ data:Data, progress:(Int,Int)->Bool) throws -> String {
    guard let doc = PDFDocument(data:data), !doc.isLocked, doc.allowsCopying else { throw ImportError.protectedPDF }
    var text = ""
    for index in 0..<doc.pageCount {
        guard progress(index+1,doc.pageCount) else { throw CancellationError() }
        var indents:Set<Int>?
        let pageText:String = try autoreleasepool {
            guard let page = doc.page(at:index) else { throw ImportError.invalid }
            if let content = page.string, content.rangeOfCharacter(from:.letters) != nil {
                // In justified novels the repeated inset identifies a new
                // paragraph even when the previous row ends in punctuation.
                let rows = content.split(whereSeparator: \.isNewline)
                if rows.count >= 6, content.contains("“") || content.contains("\""),
                   let selection = page.selection(for:NSRange(location:0,length:page.numberOfCharacters)) {
                    let visual = selection.selectionsByLine()
                    let starts = visual.map { Int($0.bounds(for:page).minX.rounded()) }
                    let counts = Dictionary(grouping:starts,by:{$0}).mapValues(\.count)
                    if starts.count == rows.count, let base = counts.max(by:{$0.value<$1.value})?.key,
                       starts.filter({abs($0-base)<=2}).count >= rows.count/2,
                       let inset = counts.filter({ (8...42).contains($0.key-base) && $0.value >= 2 }).max(by:{$0.value<$1.value})?.key,
                       zip(visual,rows).allSatisfy({ $0.0.string?.trimmingCharacters(in:.whitespacesAndNewlines) == $0.1.trimmingCharacters(in:.whitespacesAndNewlines) }) {
                        indents = Set(starts.indices.filter { abs(starts[$0]-inset)<=2 })
                    }
                }
                return content
            }
            let rect = page.bounds(for:.cropBox)
            guard rect.width > 0, rect.height > 0 else { return "" }
            let scale = 2000 / max(rect.width,rect.height)
            let size = CGSize(width:rect.width*scale,height:rect.height*scale)
            guard let image = page.thumbnail(of:size,for:.cropBox).cgImage(forProposedRect:nil,context:nil,hints:nil) else { return "" }
            let request = VNRecognizeTextRequest()
            request.recognitionLanguages = ["en-US"]
            request.recognitionLevel = .accurate
            try VNImageRequestHandler(cgImage:image).perform([request])
            return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator:"\n")
        }
        // Undo hard line breaks within PDF sentences, including across pages.
        for (row,line) in pageText.split(whereSeparator:\.isNewline).enumerated() {
            let value = line.trimmingCharacters(in:.whitespacesAndNewlines)
            if value.isEmpty || Int(value) != nil { continue }
            if let indents, indents.contains(row), !text.isEmpty { text += "\n" }
            else if text.last == "-" && value.first?.isLowercase == true { text.removeLast() }
            else if let last = text.last {
                let boundary = indents == nil || row == 0 || value.hasPrefix("“") && last == "”"
                text += boundary && ".!?….”:".contains(last) ? "\n" : " "
            }
            text += value
        }
        guard text.utf8.count <= 8<<20 else { throw ImportError.invalid }
    }
    return text.replacingOccurrences(of:"\u{2060}",with:"").replacingOccurrences(of:#"—“(?=\s|$)"#,with:"—”",options:.regularExpression)
}
