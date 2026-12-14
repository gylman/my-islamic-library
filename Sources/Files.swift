import AppKit
import CryptoKit
import PDFKit
import ImageIO
import UniformTypeIdentifiers

struct Media {
    let folder: URL
    static let types: [UTType] = [.jpeg,.png,.heic,.pdf]
    init(root: URL) throws {
        folder = root.appendingPathComponent("Attachments",isDirectory: true)
        try FileManager.default.createDirectory(at: folder,withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
    }
    func url(_ file: String) -> URL { folder.appendingPathComponent(file) }
    static func key(_ data: Data) throws -> String {
        let ext: String
        if let source = CGImageSourceCreateWithData(data as CFData,nil),
           let type = CGImageSourceGetType(source) as String?, CGImageSourceGetCount(source) > 0,
           let imageType = UTType(type), let supported = types.dropLast().first(where: { imageType.conforms(to: $0) }) {
            ext = supported == .jpeg ? "jpg" : supported == .png ? "png" : "heic"
        } else if data.starts(with: Data("%PDF".utf8)), PDFDocument(data: data) != nil {
            ext = "pdf"
        } else { throw LibraryError(tr("Choose a JPEG, PNG, HEIC or PDF file.","اختر صورة JPEG أو PNG أو HEIC أو مستند PDF.")) }
        return SHA256.hash(data: data).map { String(format:"%02x",$0) }.joined() + "." + ext
    }
    func install(_ data: Data, file: String) throws {
        let dest = url(file)
        if FileManager.default.fileExists(atPath: dest.path) {
            if try Data(contentsOf: dest,options: .mappedIfSafe) == data { return }
        }
        try data.write(to: dest,options: .atomic)
    }
    static func thumbnail(_ url: URL, pixels: Int) -> CGImage? {
        if url.pathExtension == "pdf" {
            return PDFDocument(url: url)?.page(at: 0)?.thumbnail(of: CGSize(width: pixels,height: pixels),
                                                                  for: .mediaBox).cgImage(forProposedRect: nil,context: nil,hints: nil)
        }
        let options: [CFString:Any] = [kCGImageSourceThumbnailMaxPixelSize:pixels,
                                        kCGImageSourceCreateThumbnailFromImageAlways:true,
                                        kCGImageSourceCreateThumbnailWithTransform:true]
        guard let source = CGImageSourceCreateWithURL(url as CFURL,nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source,0,options as CFDictionary)
    }
}

/// Files chosen in the editor remain temporary until the user saves the copy.
/// Moving a file before committing the row keeps SQLite from referencing an
/// incomplete import. A retry can reuse a file moved by an earlier save.
final class PendingMedia: ObservableObject {
    private let root = FileManager.default.temporaryDirectory.appendingPathComponent(newID(),isDirectory:true)
    deinit { try? FileManager.default.removeItem(at:root) }
    func url(_ file: String, storage: Media) -> URL {
        let temp = root.appendingPathComponent(file)
        return FileManager.default.fileExists(atPath:temp.path) ? temp : storage.url(file)
    }
    func stage(_ data: Data, name: String, kind: Kind, storage: Media) throws -> Attachment {
        let key = try Media.key(data)
        let permanent = storage.url(key)
        if !FileManager.default.fileExists(atPath:permanent.path) {
            try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true,
                                                    attributes:[.posixPermissions:0o700])
            try data.write(to:root.appendingPathComponent(key),options:.atomic)
        }
        return Attachment(name:name,file:key,kind:kind)
    }
    func commit(_ attachments: [Attachment], storage: Media) throws {
        let manager = FileManager.default
        for item in attachments {
            let temp = root.appendingPathComponent(item.file)
            guard manager.fileExists(atPath:temp.path) else { continue }
            guard try Media.key(Data(contentsOf:temp,options:.mappedIfSafe)) == item.file else {
                throw LibraryError(tr("The imported file has changed. Please add it again.","تغير الملف المستورد. يرجى إضافته مجددًا."))
            }
            let dest = storage.url(item.file)
            if !manager.fileExists(atPath:dest.path) { try manager.moveItem(at:temp,to:dest) }
        }
    }
}

struct Backup: Codable {
    let version: Int
    let catalog: Catalog
    let files: [String:Data]

    static func uniqueURL(in folder: URL, prefix: String = "Library") -> URL {
        let date = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":",with: "-")
        return folder.appendingPathComponent("\(prefix)-\(date)-\(newID().prefix(8)).json")
    }
    static func write(_ c: Catalog, media: Media, to url: URL, replace: Bool = false) throws {
        try c.validate()
        // A save panel grants access to a file, not its siblings. Assemble the
        // JSON privately, streaming one attachment at a time before publishing it.
        let manager = FileManager.default
        let temp = manager.temporaryDirectory.appendingPathComponent(newID())
        defer { try? manager.removeItem(at:temp) }
        try Data().write(to:temp,options:.withoutOverwriting)
        let handle = try FileHandle(forWritingTo:temp)
        do {
            let encoder = JSONEncoder()
            try handle.write(contentsOf:Data(#"{"version":1,"catalog":"#.utf8))
            try handle.write(contentsOf:encoder.encode(c))
            try handle.write(contentsOf:Data(#","files":{"#.utf8))
            for (i,file) in c.files.sorted().enumerated() {
                try autoreleasepool {
                    let bytes = try Data(contentsOf:media.url(file),options:.mappedIfSafe)
                    guard try Media.key(bytes) == file else { throw LibraryError(tr("Damaged attachment","ملف تالف") + " \(file)") }
                    if i > 0 { try handle.write(contentsOf:Data(",".utf8)) }
                    try handle.write(contentsOf:encoder.encode(file))
                    try handle.write(contentsOf:Data(":".utf8))
                    try handle.write(contentsOf:encoder.encode(bytes))
                }
            }
            try handle.write(contentsOf:Data("}}".utf8))
            try handle.synchronize()
            try handle.close()
        } catch {
            try? handle.close()
            throw error
        }
        if replace {
            try Data(contentsOf:temp,options:.mappedIfSafe).write(to:url,options:.atomic)
        } else {
            try manager.moveItem(at:temp,to:url)
        }
    }
    static func read(_ url: URL, media: Media) throws -> Catalog {
        let payload = try JSONDecoder().decode(Self.self,from: Data(contentsOf: url,options: .mappedIfSafe))
        guard payload.version == 1, Set(payload.files.keys) == payload.catalog.files else {
            throw LibraryError(tr("Incomplete or incompatible backup.","نسخة احتياطية ناقصة أو غير متوافقة."))
        }
        try payload.catalog.validate()
        for (file,data) in payload.files {
            guard try Media.key(data) == file else { throw LibraryError(tr("Damaged attachment.","ملف تالف.")) }
        }
        for (file,data) in payload.files { try media.install(data,file: file) }
        return payload.catalog
    }
}

enum Export: CaseIterable, Identifiable {
    case library, selected, categories, authors, publishers, reading, bibliography
    var id: Self { self }
    var label: String {
        switch self {
        case .library: return tr("Entire library","المكتبة كاملة")
        case .selected: return tr("Selected books","الكتب المحددة")
        case .categories: return Layout.categories.label
        case .authors: return tr("Authors","المؤلفون")
        case .publishers: return Layout.publishers.label
        case .reading: return tr("Reading history","سجل القراءة")
        case .bibliography: return tr("Bibliography","المراجع")
        }
    }
}

extension Catalog {
    /// Catalogs are intended for sharing. Leave personal comments, prices,
    /// acquisition details and research notes out of book lists.
    func printRows(_ scope: Export, selected: Set<ID>) -> [[String]] {
        guard scope == .library || scope == .selected || scope == .bibliography else {
            return rows(scope,selected:selected)
        }
        let input = books.values.filter { scope != .selected || selected.contains($0.id) }
        var result = [["Title","Other title","Authors","Publication","Edition","Classifications","Copy"]]
        for b in ordered(input,by:.title) {
            let w = work(b), e = edition(b)
            let names = writers(b).map { a in a.death.isEmpty ? a.name : a.name + " (" + a.death + ")" }
            let press = [publisher(b)?.display ?? "",e.city ?? "",e.country ?? "",e.publication]
            var details = [String]()
            if !e.number.isEmpty { details.append(tr("Edition ","الطبعة ") + e.number) }
            if !e.volumes.isEmpty { details.append(e.volumes + tr(" vols."," مجلدات")) }
            if !e.pages.isEmpty { details.append(e.pages + tr(" pp."," صفحة")) }
            if !e.isbn.isEmpty { details.append("ISBN " + e.isbn) }
            if !e.editor.isEmpty { details.append(tr("Edited by ","تحقيق ") + e.editor) }
            if !e.translator.isEmpty { details.append(tr("Translated by ","ترجمة ") + e.translator) }
            let title = [w.name,w.subtitle].filter { !$0.isEmpty }.joined(separator:" — ")
            let other = w.title.clean.isEmpty ? "" : w.arabic
            let copy = scope == .bibliography || b.inventory.isEmpty ? "" : "#" + b.inventory
            result.append([title,other,names.joined(separator:", "),press.filter { !$0.isEmpty }.joined(separator:", "),
                           details.joined(separator:" · "),b.categoryIDs.map(categoryPath).joined(separator:", "),copy])
        }
        return result
    }
    func subset(_ ids: Set<ID>) -> Catalog {
        var result = Catalog()
        for id in ids {
            guard let b = books[id] else { continue }
            result.books[id] = b
            let w = work(b)
            result.editions[b.editionID] = edition(b)
            result.works[w.id] = w
            for writer in w.authorIDs { result.authors[writer] = authors[writer] }
            if let p = publisher(b) { result.publishers[p.id] = p }
            for key in b.categoryIDs {
                var current = categories[key]
                while let category = current, result.categories[category.id] == nil {
                    result.categories[category.id] = category
                    current = category.parentID.flatMap { categories[$0] }
                }
            }
        }
        for (key,order) in orders where key == Self.global || result.categories[key] != nil {
            let kept = order.filter(ids.contains)
            if !kept.isEmpty { result.orders[key] = kept }
        }
        return result
    }
    func rows(_ scope: Export, selected: Set<ID>) -> [[String]] {
        let input = books.values.filter { scope != .selected || selected.contains($0.id) }
        let sorted = ordered(input,by: .title)
        switch scope {
        case .authors:
            return [["ID","Author","Arabic","Aliases","Nisbah","Origin","Birth AH","Birth CE","Death AH","Death CE","Biography","Notes"]] +
                authors.values.sorted { $0.name < $1.name }.map {
                    [$0.id,$0.latin,$0.arabic,$0.aliases,$0.nisbah,$0.origin,$0.birthAH,$0.birthCE,$0.deathAH,$0.deathCE,$0.biography,$0.notes]
                }
        case .publishers:
            return [["ID","Publisher","Arabic","City","Country","Website","Notes"]] +
                publishers.values.sorted { $0.display < $1.display }.map { [$0.id,$0.name,$0.arabic,$0.city,$0.country,$0.website,$0.notes] }
        case .categories:
            return [["ID","Category","Arabic","Parent","Path"]] + categories.values.sorted { $0.display < $1.display }.map {
                [$0.id,$0.name,$0.arabic,$0.parentID ?? "",categoryPath($0.id)]
            }
        case .reading:
            var rows = [["Copy ID","Title","Status","Start","Last","Finish","Page","Total","Percent","Notes","Observations"]]
            for b in sorted {
                for s in b.sessions {
                    let dates = [s.start,s.last,s.finish].map { $0?.ISO8601Format() ?? "" }
                    rows.append([b.id,work(b).name,s.status.rawValue] + dates + [s.page,s.total,s.percent,s.notes,s.observations])
                }
            }
            return rows
        default:
            let header = ["Title","Arabic","Subtitle","Other titles","Authors","Death dates","Language","Publisher","Publication city","Publication country","Year AH","Year CE","Edition","Volumes","Pages","ISBN","Editor","Translator","Printer","Details","Categories","Tags"]
            let copy = ["Copy ID","Inventory","Status","Times read","Acquired","Year","Price","Currency","Source","Country","Location","Shelf","Bookcase","Acquisition notes","Comments","Bibliography","Author notes","Edition notes","Quotations","References","Evaluation","Historical notes"]
            var result = [scope == .bibliography ? header : header + copy]
            for b in sorted {
                let w = work(b), e = edition(b), a = b.acquisition
                var row = [w.title,w.arabic,w.subtitle,w.alternatives,writers(b).map(\.name).joined(separator:", "),
                           writers(b).map(\.death).joined(separator:", "),w.language,publisher(b)?.display ?? ""]
                row += [e.city ?? "",e.country ?? "",e.yearAH,e.yearCE,e.number,e.volumes,e.pages,e.isbn,e.editor,e.translator,e.printer,e.details]
                row += [b.categoryIDs.map(categoryPath).joined(separator:", "),b.tags.joined(separator:", ")]
                if scope != .bibliography {
                    row += [b.id,b.inventory,b.status.rawValue,String(b.readCount),a.date?.ISO8601Format() ?? "",a.displayYear]
                    row += [a.price,a.currency,a.source,a.country,a.location,a.shelf,a.bookcase,a.notes] + b.notes.all
                }
                result.append(row)
            }
            return result
        }
    }
}

enum Documents {
    static func csv(_ rows: [[String]]) -> Data {
        let body = rows.map { row in
            row.map { value -> String in
                let safe = value.clean.first.map { "=+-@".contains($0) } == true ? "'" + value : value
                return "\"" + safe.replacingOccurrences(of:"\"",with:"\"\"") + "\""
            }.joined(separator:",")
        }.joined(separator:"\r\n")
        return Data(("\u{feff}" + body + "\r\n").utf8)
    }
    static func pdf(_ rows: [[String]], title: String) throws -> Data {
        let body = NSMutableAttributedString()
        func add(_ s: String, _ size: CGFloat, bold: Bool = false) {
            let font = bold ? NSFont.boldSystemFont(ofSize: size) : NSFont.systemFont(ofSize: size)
            let style = NSMutableParagraphStyle()
            style.lineSpacing = 3
            body.append(NSAttributedString(string: s + "\n", attributes: [.font:font,.paragraphStyle:style,
                .foregroundColor: bold ? NSColor(srgbRed:0.07,green:0.31,blue:0.27,alpha:1) : .black]))
        }
        add(tr("My Islamic Library","مكتبتي الإسلامية"),24,bold: true)
        add(title + "  ·  \(rows.count - 1)\n",13)
        for (i,row) in rows.dropFirst().enumerated() {
            let values = row.filter { !$0.clean.isEmpty && UUID(uuidString:$0) == nil }
            add("\(i+1)   " + (values.first ?? "—"),14,bold:true)
            add(values.dropFirst().joined(separator:"  ·  ") + "\n",11)
        }
        let result = NSMutableData()
        var paper = CGRect(x:0,y:0,width:595,height:842)
        let error = LibraryError(tr("Cannot create PDF.","تعذر إنشاء المستند."))
        guard let consumer = CGDataConsumer(data: result), let ctx = CGContext(consumer:consumer,mediaBox:&paper,nil) else { throw error }
        let typesetter = CTFramesetterCreateWithAttributedString(body)
        let path = CGPath(rect:paper.insetBy(dx:44,dy:48),transform:nil)
        var offset = 0, page = 1
        while offset < body.length {
            let frame = CTFramesetterCreateFrame(typesetter,CFRange(location:offset,length:0),path,nil)
            let n = CTFrameGetVisibleStringRange(frame).length
            guard n > 0 else { throw error }
            ctx.beginPDFPage(nil)
            ctx.setStrokeColor(CGColor(red:0.69,green:0.53,blue:0.26,alpha:1))
            ctx.setLineWidth(0.7)
            ctx.move(to:CGPoint(x:44,y:40))
            ctx.addLine(to:CGPoint(x:paper.width-44,y:40))
            ctx.strokePath()
            ctx.textPosition = CGPoint(x:44,y:22)
            let footer = NSAttributedString(string:title + "     /     \(page)",attributes:[.font:NSFont.systemFont(ofSize:9)])
            CTLineDraw(CTLineCreateWithAttributedString(footer),ctx)
            CTFrameDraw(frame,ctx)
            ctx.endPDFPage()
            offset += n
            page += 1
        }
        ctx.closePDF()
        return result as Data
    }
}
