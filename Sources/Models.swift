import Foundation

typealias ID = String
func newID() -> ID { UUID().uuidString }
func tr(_ english: String, _ arabic: String) -> String {
    UserDefaults.standard.string(forKey: "language") == "ar" ? arabic : english
}

extension String {
    var clean: String { trimmingCharacters(in: .whitespacesAndNewlines) }
    var normalized: String {
        let folded = folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive],
                             locale: Locale(identifier: "en_US_POSIX"))
        var out = ""
        for c in folded.unicodeScalars {
            switch c {
            case "أ","إ","آ","ٱ": out.append("ا")
            case "ى","ی","ئ": out.append("ي")
            case "ؤ": out.append("و")
            case "ة": out.append("ه")
            case "ک": out.append("ك")
            case "ـ", "\u{064B}"..."\u{065F}", "\u{0670}", "\u{06D6}"..."\u{06ED}": continue
            default:
                if let digit = Character(c).wholeNumberValue { out += String(digit) }
                else { out.unicodeScalars.append(c) }
            }
        }
        return out.clean
    }
    // Preserve the complete entered string, including uncertainty, in storage and on screen.
    var year: Int? {
        guard let word = normalized.split(whereSeparator: { !$0.isNumber }).first,
              let n = Int(word), (1...9999).contains(n) else { return nil }
        return n
    }
    func or(_ fallback: String) -> String { clean.isEmpty ? fallback : self }
}

struct LibraryError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

protocol Record: Identifiable, Codable, Equatable where ID == String {}

struct Work: Record {
    var id = newID()
    var title = "", subtitle = "", arabic = "", alternatives = "", language = ""
    var authorIDs: [ID] = []
    var name: String { title.or(arabic) }
}
struct Author: Record {
    var id = newID()
    var latin = "", arabic = "", aliases = "", nisbah = "", origin = ""
    var birthAH = "", birthCE = "", deathAH = "", deathCE = ""
    var biography = "", notes = ""
    var name: String { latin.or(arabic) }
    var death: String { dates(deathAH, deathCE) }
}
func dates(_ ah: String, _ ce: String) -> String {
    [ah.clean.isEmpty ? "" : ah + tr(" AH", " هـ"), ce.clean.isEmpty ? "" : ce + tr(" CE"," م")]
        .filter { !$0.isEmpty }.joined(separator: " · ")
}
struct Publisher: Record {
    var id = newID()
    var name = "", arabic = "", city = "", country = "", website = "", notes = ""
    var display: String { name.or(arabic) }
}
struct Category: Record {
    var id = newID()
    var name: String
    var arabic = ""
    var parentID: ID?
    var display: String { tr(name.or(arabic), arabic.or(name)) }
    static let defaults = [
        ("Aqidah","العقيدة"), ("Tawhid","التوحيد"), ("Fiqh","الفقه"), ("Usul al-Fiqh","أصول الفقه"),
        ("Hadith","الحديث"), ("Hadith Sciences","مصطلح الحديث"), ("Tafsir","التفسير"),
        ("Quranic Sciences","علوم القرآن"), ("Sirah","السيرة النبوية"), ("Islamic History","التاريخ الإسلامي"),
        ("Biographies and Generations","التراجم والطبقات"), ("Arabic Language","اللغة العربية"),
        ("Grammar and Morphology","النحو والصرف"), ("Rhetoric","البلاغة"), ("Principles of Religion","أصول الدين"),
        ("Islamic Sects and Doctrines","الفرق والمقالات"), ("Refutations and Polemics","الردود والمناظرات"),
        ("Literature","الأدب"), ("Fatwas","الفتاوى"), ("Spiritual Development","التزكية والرقائق")
    ]
}
struct Edition: Record {
    var id = newID()
    var workID: ID
    var publisherID: ID?
    var city: String?, country: String?
    var yearAH = "", yearCE = "", number = "", volumes = "", pages = "", isbn = ""
    var editor = "", translator = "", printer = "", details = ""
    var publication: String { dates(yearAH, yearCE) }
}
struct Acquisition: Codable, Equatable {
    var date: Date?
    var year = "", price = "", currency = "", source = "", country = ""
    var location = "", shelf = "", bookcase = "", notes = ""
    var displayYear: String {
        year.or(date.map { String(Calendar(identifier: .gregorian).component(.year, from: $0)) } ?? "")
    }
}
struct Notes: Codable, Equatable {
    var general = "", bibliography = "", author = "", edition = "", quotations = ""
    var references = "", evaluation = "", history = ""
    var all: [String] { [general,bibliography,author,edition,quotations,references,evaluation,history] }
}
enum Status: String, Codable, CaseIterable, Identifiable {
    case unread, reading, completed, paused, abandoned, reference
    var id: Self { self }
    var label: String {
        switch self {
        case .unread: return tr("Unread","لم يُقرأ")
        case .reading: return tr("Currently reading","قيد القراءة")
        case .completed: return tr("Completed","مكتمل")
        case .paused: return tr("Paused","متوقف مؤقتًا")
        case .abandoned: return tr("Abandoned","متروك")
        case .reference: return tr("Reference","مرجع")
        }
    }
}
struct Session: Record {
    var id = newID()
    var status: Status = .reading
    var start: Date?
    var last: Date?
    var finish: Date?
    var page = "", total = "", percent = "", notes = "", observations = ""
    var progress: Double? {
        if status == .completed { return 1 }
        if let n = Double(percent.normalized) { return min(1,max(0,n / 100)) }
        guard let p = Double(page.normalized), let t = Double(total.normalized), t > 0 else { return nil }
        return min(1,max(0,p / t))
    }
}
enum Kind: String, Codable, CaseIterable, Identifiable {
    case front, back, title, copyright, biography, annotation, other
    var id: Self { self }
    var label: String {
        switch self {
        case .front: return tr("Front cover","الغلاف الأمامي")
        case .back: return tr("Back cover","الغلاف الخلفي")
        case .title: return tr("Title page","صفحة العنوان")
        case .copyright: return tr("Publication page","صفحة النشر")
        case .biography: return tr("Biography","الترجمة")
        case .annotation: return tr("Annotation","تعليق")
        case .other: return tr("Other","أخرى")
        }
    }
}
struct Attachment: Record {
    var id = newID()
    var name: String
    var file: String
    var kind: Kind
    var photo: Bool { !file.hasSuffix(".pdf") }
}
// One Book is one physical copy. The first category is primary.
struct Book: Record {
    var id = newID()
    var editionID: ID
    var added = Date()
    var favorite = false
    var inventory = ""
    var categoryIDs: [ID] = []
    var tags: [String] = []
    var acquisition = Acquisition()
    var notes = Notes()
    var sessions: [Session] = []
    var attachments: [Attachment] = []
    var coverID: ID?
    var cover: Attachment? { attachments.first { $0.id == coverID } }
    var status: Status { sessions.last?.status ?? .unread }
    var readCount: Int { sessions.filter { $0.status == .completed }.count }
    var completed: Date? { sessions.filter { $0.status == .completed }.compactMap(\.finish).max() }
}

struct Catalog: Codable, Equatable {
    var works: [ID:Work] = [:]
    var authors: [ID:Author] = [:]
    var publishers: [ID:Publisher] = [:]
    var categories: [ID:Category] = [:]
    var editions: [ID:Edition] = [:]
    var books: [ID:Book] = [:]
    var orders: [ID:[ID]] = [:]
    static let global = "all"
    static func initial() -> Catalog {
        var c = Catalog()
        for (name, arabic) in Category.defaults {
            let category = Category(name: name, arabic: arabic)
            c.categories[category.id] = category
        }
        return c
    }
    func edition(_ b: Book) -> Edition { editions[b.editionID]! }
    func work(_ b: Book) -> Work { works[edition(b).workID]! }
    func writers(_ b: Book) -> [Author] { work(b).authorIDs.compactMap { authors[$0] } }
    func publisher(_ b: Book) -> Publisher? { edition(b).publisherID.flatMap { publishers[$0] } }
    func copyLabel(_ b: Book) -> String {
        let e = edition(b)
        return [b.inventory.or("#" + b.id.prefix(6)),publisher(b)?.display ?? "",e.publication]
            .filter { !$0.isEmpty }.joined(separator:" · ")
    }
    func categoryPath(_ id: ID) -> String {
        var result = [String](), current: ID? = id
        while let key = current, let value = categories[key], result.count <= categories.count {
            result.insert(value.display, at: 0)
            current = value.parentID
        }
        return result.joined(separator: " › ")
    }
    func descendants(_ id: ID) -> Set<ID> {
        var found: Set<ID> = [id]
        while true {
            let count = found.count
            for c in categories.values where found.contains(c.parentID ?? "") { found.insert(c.id) }
            if count == found.count { return found }
        }
    }
    mutating func deleteCategory(_ id: ID) {
        let parent = categories.removeValue(forKey: id)?.parentID
        for c in categories.values where c.parentID == id { categories[c.id]?.parentID = parent }
        for b in books.values where b.categoryIDs.contains(id) { books[b.id]?.categoryIDs.removeAll { $0 == id } }
        orders[id] = nil
    }
    mutating func removeBook(_ b: Book) {
        books[b.id] = nil
        if !books.values.contains(where: { $0.editionID == b.editionID }),
           let e = editions.removeValue(forKey: b.editionID),
           !editions.values.contains(where: { $0.workID == e.workID }) { works[e.workID] = nil }
        for key in orders.keys {
            orders[key]?.removeAll { $0 == b.id }
            if orders[key]?.isEmpty == true { orders[key] = nil }
        }
    }
    var files: Set<String> { Set(books.values.flatMap { $0.attachments.map(\.file) }) }

    func validate() throws {
        let broken = LibraryError(tr("Invalid record or broken library relationship.","سجل غير صالح أو ارتباط مفقود."))
        func check<T: Record>(_ records: [ID:T]) throws {
            for (id, r) in records where r.id != id || UUID(uuidString: id) == nil { throw broken }
        }
        try check(works); try check(editions); try check(books)
        try check(authors); try check(publishers); try check(categories)
        for c in categories.values {
            guard !c.display.clean.isEmpty else { throw broken }
            var parent = c.parentID, seen: Set<ID> = [c.id]
            while let p = parent {
                guard seen.insert(p).inserted, let ancestor = categories[p] else { throw broken }
                parent = ancestor.parentID
            }
        }
        for w in works.values {
            guard !w.name.clean.isEmpty, Set(w.authorIDs).count == w.authorIDs.count,
                  w.authorIDs.allSatisfy({ authors[$0] != nil }) else { throw broken }
        }
        for e in editions.values {
            guard works[e.workID] != nil, e.publisherID.map({ publishers[$0] != nil }) ?? true else { throw broken }
        }
        var children = Set<ID>()
        for b in books.values {
            guard editions[b.editionID] != nil, Set(b.categoryIDs).count == b.categoryIDs.count,
                  Set(b.tags).count == b.tags.count, b.categoryIDs.allSatisfy({ categories[$0] != nil }),
                  b.coverID == nil || b.cover?.photo == true else { throw broken }
            for id in b.sessions.map(\.id) + b.attachments.map(\.id)
                where !children.insert(id).inserted || UUID(uuidString: id) == nil { throw broken }
            for a in b.attachments where a.file.range(of: #"^[a-f0-9]{64}\.(jpg|png|heic|pdf)$"#, options: .regularExpression) == nil { throw broken }
        }
        for (key, ids) in orders {
            guard key == Self.global || categories[key] != nil, Set(ids).count == ids.count,
                  ids.allSatisfy({ books[$0] != nil }) else { throw broken }
        }
    }
}
