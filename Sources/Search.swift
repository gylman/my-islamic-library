import Foundation

enum Sort: String, CaseIterable, Identifiable {
    case deathAH, deathCE, author, title, publication, acquisition, publisher, category, status, added, manual
    var id: Self { self }
    var label: String {
        switch self {
        case .deathAH: return tr("Author’s death (AH)","وفاة المؤلف (هـ)")
        case .deathCE: return tr("Author’s death (CE)","وفاة المؤلف (م)")
        case .author: return tr("Author","المؤلف")
        case .title: return tr("Title","العنوان")
        case .publication: return tr("Publication year","سنة النشر")
        case .acquisition: return tr("Acquired","الاقتناء")
        case .publisher: return tr("Publisher","الناشر")
        case .category: return tr("Category","التصنيف")
        case .status: return tr("Reading status","حالة القراءة")
        case .added: return tr("Date added","تاريخ الإضافة")
        case .manual: return tr("Manual order","ترتيب يدوي")
        }
    }
}
enum Layout: String, CaseIterable, Identifiable {
    case grid, list, table, authors, categories, publishers, reading
    var id: Self { self }
    var label: String {
        switch self {
        case .grid: return tr("Covers","الأغلفة")
        case .list: return tr("List","قائمة")
        case .table: return tr("Table","جدول")
        case .authors: return tr("Author chronology","التسلسل التاريخي للمؤلفين")
        case .categories: return tr("Categories","التصنيفات")
        case .publishers: return tr("Publishers","الناشرون")
        case .reading: return tr("Reading status","حالة القراءة")
        }
    }
    var icon: String {
        switch self {
        case .grid: return "square.grid.2x2"
        case .list: return "list.bullet"
        case .table: return "tablecells"
        case .authors: return "clock"
        case .categories: return "folder"
        case .publishers: return "building.2"
        case .reading: return "book"
        }
    }
}
struct Filters: Equatable {
    var category = "", author = "", publisher = "", century = "", publication = "", acquisition = ""
    var language = "", location = "", photos = 0
    var status: Status?
    var gregorian = false
    func matches(_ b: Book, in c: Catalog, categories: Set<ID>) -> Bool {
        if !category.isEmpty && categories.isDisjoint(with: b.categoryIDs) { return false }
        if !author.isEmpty && !c.work(b).authorIDs.contains(author) { return false }
        if !publisher.isEmpty && c.edition(b).publisherID != publisher { return false }
        if let status, b.status != status { return false }
        if photos != 0 && b.attachments.contains(where: \.photo) != (photos == 1) { return false }
        if !century.clean.isEmpty {
            guard let n = century.year, c.writers(b).contains(where: { a in
                guard let y = (gregorian ? a.deathCE : a.deathAH).year else { return false }
                return (y - 1) / 100 + 1 == n
            }) else { return false }
        }
        let e = c.edition(b), a = b.acquisition
        if !publication.clean.isEmpty && ![e.yearAH,e.yearCE].contains(where: { $0.year != nil && $0.year == publication.year }) { return false }
        if !acquisition.clean.isEmpty && (a.displayYear.year == nil || a.displayYear.year != acquisition.year) { return false }
        if !language.clean.isEmpty && !c.work(b).language.normalized.contains(language.normalized) { return false }
        if !location.clean.isEmpty && ![a.location,a.shelf,a.bookcase].joined(separator: " ").normalized.contains(location.normalized) { return false }
        return true
    }
}

// Only a comparison coordinate for mixed calendars. No converted year is saved or displayed.
func chronology(ah: String, ce: String, preferCE: Bool = false) -> Double? {
    let hijri = ah.year.map { 621.57 + Double($0) * 354.367 / 365.2425 }
    let civil = ce.year.map { Double($0) }
    return preferCE ? civil ?? hijri : hijri ?? civil
}

struct SearchIndex {
    var terms: [ID:String] = [:]
    init(_ c: Catalog) { update(c) }

    mutating func update(_ c: Catalog, previous: Catalog? = nil) {
        // A profile edit can affect many titles. Copy-only changes need just one new entry.
        let unchangedProfiles = previous.map {
            $0.authors == c.authors && $0.publishers == c.publishers && $0.categories == c.categories
        } ?? false
        for id in terms.keys where c.books[id] == nil { terms[id] = nil }
        for b in c.books.values {
            let w = c.work(b), e = c.edition(b)
            if unchangedProfiles, previous?.books[b.id] == b, previous?.works[w.id] == w,
               previous?.editions[e.id] == e { continue }
            let p = c.publisher(b), a = b.acquisition
            var fields = [w.title,w.arabic,w.subtitle,w.alternatives,w.language,e.yearAH,e.yearCE,e.isbn,
                          e.editor,e.translator,e.details,e.printer,b.inventory,a.displayYear,a.notes,a.location,a.source]
            fields += b.tags + b.notes.all
            if let p { fields += [p.name,p.arabic,p.city,p.country,p.notes] }
            for author in c.writers(b) {
                fields += [author.latin,author.arabic,author.aliases,author.nisbah,author.deathAH,author.deathCE,author.notes]
            }
            for id in b.categoryIDs {
                var node = c.categories[id]
                while let category = node {
                    fields += [category.name,category.arabic]
                    node = category.parentID.flatMap { c.categories[$0] }
                }
            }
            for s in b.sessions { fields += [s.notes,s.observations] }
            terms[b.id] = fields.joined(separator: " ").normalized
        }
    }
    func matches(_ b: Book, words: [String]) -> Bool {
        words.allSatisfy { terms[b.id]?.contains($0) == true }
    }
}

extension Catalog {
    func acquisitionKey(_ b: Book) -> Double? {
        if let d = b.acquisition.date { return d.timeIntervalSinceReferenceDate }
        guard let year = b.acquisition.year.year else { return nil }
        return Calendar(identifier: .gregorian).date(from: DateComponents(year: year,month: 1,day: 1))?.timeIntervalSinceReferenceDate
    }
    func ordered(_ input: [Book], by sort: Sort, descending: Bool = false, scope: ID = global) -> [Book] {
        let positions = Dictionary(uniqueKeysWithValues: (orders[scope] ?? []).enumerated().map { ($1,Double($0)) })
        struct Key {
            var number: Double?
            var text = ""
            var title: String
            var book: Book
        }
        let keys = input.map { b -> Key in
            let w = work(b), e = edition(b)
            var k = Key(title: w.name,book: b)
            switch sort {
            case .manual: k.number = positions[b.id]
            case .deathAH,.deathCE:
                k.number = writers(b).compactMap { chronology(ah: $0.deathAH,ce: $0.deathCE,preferCE: sort == .deathCE) }.first
            case .author: k.text = writers(b).first?.name ?? ""
            case .title: k.text = w.name
            case .publication: k.number = chronology(ah: e.yearAH,ce: e.yearCE)
            case .acquisition: k.number = acquisitionKey(b)
            case .publisher: k.text = publisher(b)?.display ?? ""
            case .category: k.text = b.categoryIDs.first.map(categoryPath) ?? ""
            case .status: k.text = b.status.label
            case .added: k.number = b.added.timeIntervalSinceReferenceDate
            }
            return k
        }
        return keys.sorted { x,y in
            if let a = x.number, let b = y.number, a != b { return descending ? a > b : a < b }
            if (x.number == nil) != (y.number == nil) { return x.number != nil }
            if x.text.isEmpty != y.text.isEmpty { return !x.text.isEmpty }
            let comparison = x.text.localizedStandardCompare(y.text)
            if comparison != .orderedSame { return comparison == (descending ? .orderedDescending : .orderedAscending) }
            let tie = x.title.localizedStandardCompare(y.title)
            return tie == .orderedSame ? x.book.id < y.book.id : tie == .orderedAscending
        }.map(\.book)
    }
    mutating func move(_ id: ID, relativeTo target: ID, after: Bool, scope: ID) {
        let ids = descendants(scope)
        let members = books.values.filter { scope == Self.global || !ids.isDisjoint(with: $0.categoryIDs) }
        var order = ordered(members,by: .manual,scope: scope).map(\.id)
        guard id != target, order.contains(id), order.contains(target) else { return }
        order.removeAll { $0 == id }
        if let index = order.firstIndex(of: target) { order.insert(id, at: index + (after ? 1 : 0)) }
        orders[scope] = order
    }
}
