import SwiftUI
import PDFKit

enum Page: String, Identifiable, CaseIterable {
    case dashboard, books, categories, authors, publishers, reading, completed, unread, recent, favorites, statistics, settings
    var id: Self { self }
    var label: String {
        switch self {
        case .dashboard: return tr("Dashboard","لوحة التحكم")
        case .books: return tr("All books","كل الكتب")
        case .categories: return Layout.categories.label
        case .authors: return Export.authors.label
        case .publishers: return Layout.publishers.label
        case .reading: return Status.reading.label
        case .completed: return Status.completed.label
        case .unread: return Status.unread.label
        case .recent: return tr("Recently acquired","المقتنيات الحديثة")
        case .favorites: return tr("Favorites","المفضلة")
        case .statistics: return tr("Statistics","الإحصائيات")
        case .settings: return tr("Settings","الإعدادات")
        }
    }
    var icon: String {
        switch self {
        case .dashboard: return "square.grid.2x2"
        case .books: return "books.vertical"
        case .categories: return "folder"
        case .authors: return "person.2"
        case .publishers: return "building.2"
        case .reading: return "book"
        case .completed: return "checkmark.circle"
        case .unread: return "bookmark"
        case .recent: return "clock"
        case .favorites: return "star"
        case .statistics: return "chart.bar"
        case .settings: return "gearshape"
        }
    }
    var directory: Bool { [.categories,.authors,.publishers].contains(self) }
    var catalog: Bool { [.books,.reading,.completed,.unread,.recent,.favorites].contains(self) }
    func includes(_ b: Book) -> Bool {
        switch self {
        case .reading: return b.status == .reading
        case .completed: return b.status == .completed
        case .unread: return b.status == .unread
        case .recent: return b.acquisition.date != nil || b.acquisition.year.year != nil
        case .favorites: return b.favorite
        default: return true
        }
    }
}

enum Profile: Identifiable {
    case author(Author), publisher(Publisher), category(Category)
    var id: ID {
        switch self {
        case .author(let a): return a.id
        case .publisher(let p): return p.id
        case .category(let c): return c.id
        }
    }
    var title: String {
        switch self {
        case .author: return Sort.author.label
        case .publisher: return Sort.publisher.label
        case .category: return Sort.category.label
        }
    }
}
enum Panel: Identifiable {
    case book(Book?,Int), duplicate(Book,newEdition: Bool), profile(Profile), export, filters
    var id: String {
        switch self {
        case .book(let b,_): return b?.id ?? "new"
        case .duplicate(let b,_): return "duplicate-" + b.id
        case .profile(let p): return p.id
        case .export: return "export"
        case .filters: return "filters"
        }
    }
}

@MainActor final class Library: ObservableObject {
    @Published private(set) var data: Catalog
    private var index: SearchIndex
    let database: Database
    let media: Media
    var backups: URL { database.folder.appendingPathComponent("Backups",isDirectory:true) }
    @Published var page: Page = .dashboard
    @Published var panel: Panel?
    @Published var query = ""
    @Published var filters = Filters()
    @Published var sort: Sort = .deathAH
    @Published var descending = false
    @Published var layout: Layout = .grid
    @Published var selected = Set<ID>()
    @Published var selecting = false
    @Published var busy = false
    @Published var message = ""
    @Published var latestBackup = UserDefaults.standard.object(forKey: "lastBackup") as? Date
    @Published var searchFocus = false
    private var backingUp = false
    private var pendingBackup: Task<Void,Never>?
    var scope: ID { filters.category.or(Catalog.global) }

    init(root: URL) throws {
        database = try Database(folder:root)
        media = try Media(root: root)
        let snapshot = try database.load()
        data = snapshot
        index = SearchIndex(snapshot)
    }
    func save(_ next: Catalog) throws {
        try database.save(next,previous:data)
        index.update(next,previous:data)
        data = next
        selected = selected.intersection(next.books.keys)
        if next.categories[filters.category] == nil { filters.category = "" }
        if next.authors[filters.author] == nil { filters.author = "" }
        if next.publishers[filters.publisher] == nil { filters.publisher = "" }
        scheduleBackup()
    }
    func change(_ mutate: (inout Catalog) -> Void) {
        var next = data
        mutate(&next)
        do { try save(next) } catch { message = error.localizedDescription }
    }
    func navigate(_ p: Page) {
        page = p
        filters = Filters()
        query = ""
        selecting = false
        selected = []
        if p == .recent { sort = .acquisition; descending = true }
        else { sort = .deathAH; descending = false }
    }
    func show(_ profile: Profile) {
        navigate(.books)
        switch profile {
        case .author: filters.author = profile.id
        case .publisher: filters.publisher = profile.id
        case .category: filters.category = profile.id
        }
    }
    var results: [Book] {
        let words = query.normalized.split(whereSeparator: \.isWhitespace).map(String.init)
        let ids = filters.category.isEmpty ? Set<ID>() : data.descendants(filters.category)
        let books = data.books.values.filter { b in
            page.includes(b) && index.matches(b,words:words) && filters.matches(b,in:data,categories:ids)
        }
        return data.ordered(books,by:sort,descending:descending,scope:scope)
    }
    func move(_ id: ID, to target: ID, after: Bool) {
        guard sort == .manual else { return }
        change { $0.move(id,relativeTo:target,after:after,scope:scope) }
    }
    func scheduleBackup() {
        pendingBackup?.cancel()
        let hours = UserDefaults.standard.integer(forKey:"backupHours")
        guard hours > 0, !backingUp else { return }
        let interval = Double(hours) * 3600
        let delay = max(2,interval - Date().timeIntervalSince(latestBackup ?? .distantPast))
        pendingBackup = Task { [weak self] in
            do { try await Task.sleep(nanoseconds:UInt64(min(delay,86400*365) * 1e9)) } catch { return }
            self?.automaticBackup()
        }
    }
    func automaticBackup() {
        guard !backingUp else { return }
        backingUp = true
        let snapshot = data, storage = media, destination = backups
        Task {
            do {
                try await Task.detached(priority:.utility) {
                    try FileManager.default.createDirectory(at:destination,withIntermediateDirectories:true)
                    try Backup.write(snapshot,media:storage,to:Backup.uniqueURL(in:destination))
                }.value
                latestBackup = Date()
                UserDefaults.standard.set(latestBackup,forKey:"lastBackup")
                backingUp = false
                scheduleBackup()
            } catch { backingUp = false; message = error.localizedDescription }
        }
    }
    func restore() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let source = panel.url else { return }
        let alert = NSAlert()
        alert.messageText = tr("Replace the entire library?","استبدال المكتبة كاملة؟")
        alert.informativeText = tr("A safety backup of your current library will be saved first.","ستُحفظ نسخة احتياطية من المكتبة الحالية أولًا.")
        alert.addButton(withTitle:tr("Cancel","إلغاء"))
        alert.addButton(withTitle:tr("Restore","استعادة"))
        guard alert.runModal() == .alertSecondButtonReturn else { return }
        busy = true
        let storage = media, snapshot = data, destination = backups
        Task {
            defer { busy = false }
            do {
                let next = try await Task.detached {
                    try FileManager.default.createDirectory(at:destination,withIntermediateDirectories:true)
                    try Backup.write(snapshot,media:storage,to:Backup.uniqueURL(in:destination,prefix:"Before-restore"))
                    return try Backup.read(source,media:storage)
                }.value
                try save(next)
                navigate(.dashboard)
            } catch { message = error.localizedDescription }
        }
    }
    func printList(_ scope: Export = .library) throws {
        let rows = data.printRows(scope,selected:selected)
        let pdf = try Documents.pdf(rows,title:scope.label)
        guard let doc = PDFDocument(data:pdf),
              let op = doc.printOperation(for:.shared,scalingMode:.pageScaleToFit,autoRotate:true) else {
            throw LibraryError(tr("Unable to print.","تعذرت الطباعة."))
        }
        op.run()
    }
}
