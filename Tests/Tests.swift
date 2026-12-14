import AppKit
import PDFKit
import SwiftUI
import SQLite3

@main
struct Tests {
    static var count = 0
    static func check(_ condition: @autoclosure () throws -> Bool,_ label: String) throws {
        guard try condition() else { throw LibraryError("FAIL: \(label)") }
        count += 1
        print("✓ \(label)")
    }
    static func rejects(_ label: String,_ block: () throws -> Void) throws {
        do { try block() } catch { try check(true,label); return }
        throw LibraryError("FAIL: \(label)")
    }
    @MainActor static func main() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(newID())
        defer { try? FileManager.default.removeItem(at:root) }
        let lib = try Library(root:root)
        let db = lib.database, media = lib.media
        var c = lib.data
        try check(c.books.isEmpty && c.categories.count == 20,"Start empty with editable disciplines")
        let first = c.sortedCategories[0], second = c.sortedCategories[1]
        let child = Category(name:"Branch",parentID:first.id)
        try c.apply(.category(child))
        let author = Author(latin:"Writer",arabic:"إبراهيم",deathAH:"c. ٤٥٠",deathCE:"1058")
        let other = Author(latin:"Coauthor",deathCE:"975")
        let unknown = Author(latin:"Undated")
        let publisher = Publisher(name:"Press",city:"Cairo")
        var draft = Draft(c,book:nil,category:second.id)
        try rejects("Reject missing title") { _ = try draft.result() }
        draft.work.title = "Book, \"Volume 1\""
        draft.work.arabic = "كِتَابُ الْإِيمَانِ"
        draft.work.language = "Arabic"
        try draft.add(.author(author))
        try draft.add(.author(other))
        try draft.add(.publisher(publisher))
        try draft.add(.category(child))
        try draft.add(.author(unknown))
        draft.work.authorIDs.removeLast()
        draft.edition.yearAH = "١٤٤٠"
        draft.edition.yearCE = "2019"
        draft.edition.pages = "400"
        draft.book.inventory = "Inv-42"
        draft.book.acquisition = Acquisition(year:"2025",source:"Gift",location:"Study",shelf:"Top")
        draft.book.notes.quotations = "a unique passage"
        draft.tags = "History, history، علم"
        let s = Session(status:.completed,start:Date(timeIntervalSince1970:100),finish:Date(timeIntervalSince1970:200))
        draft.book.sessions = [s,Session(page:"١٠٠",total:"400",observations:"Observation")]
        let image = try Data(contentsOf:URL(fileURLWithPath:"Resources/AppIcon.icns"))
        let icns = NSBitmapImageRep(data:image)!
        let png = icns.representation(using:.png,properties:[:])!
        let pending = PendingMedia()
        let front = try pending.stage(png,name:"Front.png",kind:.front,storage:media)
        try check(!FileManager.default.fileExists(atPath:media.url(front.file).path),"Unsaved media stays out of the library")
        try pending.commit([front],storage:media)
        let back = try pending.stage(png,name:"Back.png",kind:.back,storage:media)
        try check(front.file == back.file && Media.thumbnail(media.url(front.file),pixels:64) != nil,"Deduplicate and preview images")
        draft.book.attachments = [front]
        draft.book.coverID = front.id
        c = try draft.result()
        let id = draft.book.id
        try lib.save(c)
        try check(try db.load() == c,"Create book and round-trip all metadata")
        try check(c.books[id]?.tags == ["History","علم"],"Normalize tag duplicates")
        try check(c.related(.author(other)).count == 1 && c.writers(draft.book) == [author,other],"Ordered multi-author links")
        try check(c.publisher(draft.book) == publisher,"Publisher association")
        try rejects("Block duplicate Arabic name") { try c.apply(.author(Author(arabic:"ابراهيم"))) }
        try check(c.related(.category(first)).count == 1 && c.related(.category(second)).count == 1,"Category and subcategory membership")
        try check(draft.book.readCount == 1 && draft.book.sessions.last?.progress == 0.25 && draft.book.completed == s.finish,"Reading history and progress")
        var copy = Draft(c,book:nil)
        copy.chooseWork(draft.work.id)
        copy.chooseEdition(draft.edition.id)
        copy.book.inventory = "Second"
        copy.book.categoryIDs = [second.id,child.id]
        copy.book.attachments = [back]
        c = try copy.result()
        try check(c.books.count == 2 && c.editions.count == 1,"Multiple physical copies")
        let another = Draft(c,from:c.books[id]!,newEdition:false)
        try check(another.edition == draft.edition && another.book.sessions.isEmpty && another.book.inventory.isEmpty && another.book.attachments.isEmpty,"Separate acquisition and reading data for another copy")
        let revised = Draft(c,from:c.books[id]!,newEdition:true)
        try check(revised.work.id == draft.work.id && revised.edition.id != draft.edition.id,"New edition reuses only the work and classification")
        var edition = Draft(c,book:nil)
        edition.chooseWork(draft.work.id)
        edition.edition.number = "3"
        c = try edition.result()
        try check(c.works.count == 1 && c.editions.count == 2,"Separate editions of one work")
        var edit = Draft(c,book:c.books[id])
        edit.work.subtitle = "Edited"
        edit.book.favorite = true
        c = try edit.result()
        try check(c.work(copy.book).subtitle == "Edited" && !copy.book.favorite && c.books[id]!.favorite,"Shared work, copy-local edits")
        for a in [unknown,other] {
            var extra = Draft(c,book:nil)
            extra.work.title = a.name
            extra.work.authorIDs = [a.id]
            c = try extra.result()
        }
        let dates = c.authors
        let sorted = c.ordered(Array(c.books.values),by:.deathAH)
        try check(c.work(sorted[0]).title == other.name && c.work(sorted.last!).title == unknown.name,"Mixed AH/CE chronology, unknown last")
        try check(c.work(c.ordered(sorted,by:.deathCE,descending:true).last!).title == unknown.name,"Undated last descending")
        try check("نحو ٤٥٠".year == 450 && chronology(ah:"٤٥٠",ce:"")! < chronology(ah:"500",ce:"")!,"Hijri and approximate dates")
        c.move(copy.book.id,relativeTo:id,after:false,scope:child.id)
        c.move(copy.book.id,relativeTo:id,after:true,scope:second.id)
        try check(c.orders[child.id] == [copy.book.id,id] && c.orders[second.id] == [id,copy.book.id],"Independent category orders")
        try check(c.authors == dates && sorted == c.ordered(Array(c.books.values),by:.deathAH),"Manual order preserves chronology and dates")
        try lib.save(c)
        try check(try Database(folder:root).load() == c,"Persistence across reopen")
        var connection: OpaquePointer?
        let sqlitePath = root.appendingPathComponent("Library.sqlite").path
        try check(sqlite3_open(sqlitePath,&connection) == SQLITE_OK,"Open migration fixture")
        let downgrade = sqlite3_exec(connection,"DROP INDEX ordering_position; PRAGMA user_version=1",nil,nil,nil)
        sqlite3_close(connection)
        try check(downgrade == SQLITE_OK && Database(folder:root).load() == c,"Migrate v1 library without changing data")
        lib.filters = Filters(category:first.id,author:author.id,publisher:publisher.id,century:"5",publication:"2019",acquisition:"2025",language:"Arabic",location:"top",photos:1,status:.reading)
        lib.query = "الايمان ابراهيم INV-42 450 press unique history observation"
        try check(lib.results.map(\.id) == [id],"Arabic normalization, global search and combined filters")
        for layout in Layout.allCases {
            lib.layout = layout
            try check(lib.results.map(\.id) == [id],"Preserve filters in \(layout.rawValue)")
        }
        for field in Sort.allCases {
            for direction in [true,false] {
                let ordered = c.ordered(sorted,by:field,descending:direction)
                guard Set(ordered.map(\.id)) == Set(c.books.keys) else { throw LibraryError("Lost records during sort") }
            }
        }
        try check(c.ordered(sorted,by:.publication).first.map(c.edition)?.yearAH == "١٤٤٠","Publication sorting and original year text")
        lib.filters.photos = 2
        try check(lib.results.isEmpty,"Photo exclusion")
        lib.navigate(.books)
        let csv = String(decoding:Documents.csv(c.rows(.library,selected:[])),as:UTF8.self)
        try check(csv.contains("\"Book, \"\"Volume 1\"\"\"") && csv.contains("Inv-42"),"CSV quoting and metadata")
        try check(c.rows(.reading,selected:[]).count == 3 && c.rows(.selected,selected:[id]).count == 2,"Reading and selected exports")
        let printRows = c.printRows(.library,selected:[])
        try check(!printRows.flatMap { $0 }.contains("a unique passage"),"Exclude research notes from printed book lists")
        let pdf = try Documents.pdf(printRows,title:"Catalog")
        try check((PDFDocument(data:pdf)?.pageCount ?? 0) > 0,"PDF catalog")
        let longPDF = try Documents.pdf([["Title","Author"]] + Array(repeating:["عنوان عربي","Author"],count:200),title:"Catalog")
        try check((PDFDocument(data:longPDF)?.pageCount ?? 0) > 2,"Paginated mixed-language catalog")
        let document = try pending.stage(pdf,name:"catalog.pdf",kind:.other,storage:media)
        try pending.commit([document],storage:media)
        try check(!document.photo,"PDF attachment")
        c.books[id]?.attachments.append(document)
        let url = Backup.uniqueURL(in:root)
        try Backup.write(c,media:media,to:url)
        try rejects("Never silently overwrite backup") { try Backup.write(c,media:media,to:url) }
        let destination = root.appendingPathComponent("Restored")
        let restoredDB = try Database(folder:destination), restoredMedia = try Media(root:destination)
        let restored = try Backup.read(url,media:restoredMedia)
        try restoredDB.save(restored,previous:restoredDB.load())
        try check(try restoredDB.load() == c && Data(contentsOf:restoredMedia.url(front.file)) == png,"Restore to fresh database including media")
        let broken = Backup(version:1,catalog:c,files:[front.file:png,document.file:png])
        try JSONEncoder().encode(broken).write(to:url)
        try rejects("Reject tampered attachment") { _ = try Backup.read(url,media:restoredMedia) }
        try check(try restoredDB.load() == c,"Failed restore preserves records")
        let subset = c.subset([id])
        try subset.validate()
        try check(subset.books.count == 1 && subset.categories.count == 3 && subset.authors.count == 2,"Selected backup includes only related records and category ancestors")
        var cycle = c
        cycle.categories[first.id]?.parentID = child.id
        try rejects("Reject category cycles") { try cycle.validate() }
        let stale = try Database(folder:root)
        let old = try stale.load()
        c.deleteCategory(child.id)
        c.removeBook(copy.book)
        try lib.save(c)
        try check(try db.load() == c && c.books[id]?.categoryIDs == [second.id] && c.editions[draft.edition.id] != nil,"Deletion preserves siblings and shared records")
        try rejects("Detect stale writer") { try stale.save(old,previous:old) }
        c.authors[author.id]?.latin = "Revised"
        try lib.save(c)
        lib.query = "Revised"
        try check(lib.results.count == 2,"Reindex shared author edits")
        lib.query = ""
        if CommandLine.arguments.contains("--render") { try render(lib) }
        if CommandLine.arguments.contains("--scale") { try scale(root:root) }
        print("\(count) checks passed")
    }

    @MainActor static func scale(root: URL) throws {
        let folder = root.appendingPathComponent("scale")
        let library = try Library(root:folder)
        var c = library.data
        let author = Author(latin:"Test",deathAH:"٤٦٠")
        c.authors[author.id] = author
        for i in 1...3000 {
            let work = Work(title:"Title \(i)",arabic:"الكتاب",authorIDs:[author.id])
            let edition = Edition(workID:work.id)
            let copy = Book(editionID:edition.id,inventory:"COPY-\(i)")
            c.works[work.id] = work
            c.editions[edition.id] = edition
            c.books[copy.id] = copy
        }
        let started = Date()
        try library.save(c)
        let saved = Date()
        let reopened = try Library(root:folder)
        let loaded = Date()
        try check(reopened.results.count == 3000,"Sort 3,000 copies after reopen")
        reopened.query = "الكتاب copy-2999"
        try check(reopened.results.count == 1,"Search 3,000 copies")
        print("Bulk save \(saved.timeIntervalSince(started))s, open \(loaded.timeIntervalSince(saved))s, sort + search \(Date().timeIntervalSince(loaded))s")
    }

    @MainActor static func render(_ library: Library) throws {
        _ = NSApplication.shared
        func snapshot<V: View>(_ content: V, name: String, lang: String, size: CGSize) throws {
            let view = content.environment(\.layoutDirection,lang == "ar" ? .rightToLeft : .leftToRight)
                .environment(\.locale,Locale(identifier:lang)).tint(Color.emerald)
            let host = NSHostingView(rootView:view)
            let window = NSWindow(contentRect:CGRect(origin:.zero,size:size),styleMask:[.titled,.resizable],backing:.buffered,defer:false)
            window.appearance = NSAppearance(named:lang == "en" ? .aqua : .darkAqua)
            window.contentView = host
            window.setContentSize(size)
            window.displayIfNeeded()
            RunLoop.current.run(until:Date().addingTimeInterval(0.25))
            host.layoutSubtreeIfNeeded()
            guard let rep = host.bitmapImageRepForCachingDisplay(in:host.bounds) else { throw LibraryError("Could not capture layout") }
            host.cacheDisplay(in:host.bounds,to:rep)
            try rep.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:".build/\(name)-\(lang).png"))
        }
        for lang in ["en","ar"] {
            UserDefaults.standard.set(lang,forKey:"language")
            library.navigate(.dashboard)
            try snapshot(RootView(library:library),name:"dashboard",lang:lang,size:CGSize(width:1160,height:790))
            library.navigate(.books)
            try snapshot(RootView(library:library),name:"catalog",lang:lang,size:CGSize(width:1040,height:720))
            try snapshot(BookEditor(library:library,draft:Draft(library.data,book:nil),tab:0),name:"new",lang:lang,size:CGSize(width:740,height:620))
        }
        UserDefaults.standard.removeObject(forKey:"language")
    }
}
