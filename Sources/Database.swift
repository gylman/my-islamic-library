import Foundation
import SQLite3

/// The UI holds a value snapshot. SQLite stores scalar values as Codable payloads,
/// with relationships and ordered collections in indexed, constrained tables.
final class Database {
    private var db: OpaquePointer?
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()
    private var revision = 0
    let folder: URL

    init(folder: URL) throws {
        self.folder = folder
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        let path = folder.appendingPathComponent("Library.sqlite").path
        guard sqlite3_open(path, &db) == SQLITE_OK else { throw failure() }
        sqlite3_busy_timeout(db, 3000)
        try run("PRAGMA foreign_keys = ON")
        try run("PRAGMA synchronous = FULL")
        let version = try scalar("PRAGMA user_version")
        guard version <= 2 else {
            throw LibraryError(tr("This library requires a newer app.","تحتاج المكتبة إلى إصدار أحدث."))
        }
        if version == 0 {
            try transaction {
                for command in Self.schema.split(separator: ";") { try run(String(command)) }
                try write(.initial(), previous: Catalog())
                try run("PRAGMA user_version = 1")
            }
        }
        // Keep each upgrade atomic and independently retryable.
        if version < 2 {
            try transaction {
                for table in ["classification","authorship","tags","sessions","attachments","ordering"] {
                    try run("CREATE INDEX IF NOT EXISTS \(table)_position ON \(table)(position)")
                }
                try run("PRAGMA user_version = 2")
            }
        }
        revision = try scalar("SELECT revision FROM metadata")
    }
    deinit { sqlite3_close(db) }

    private static let schema = """
    CREATE TABLE metadata(revision INTEGER NOT NULL);
    INSERT INTO metadata VALUES(0);
    CREATE TABLE authors(id TEXT PRIMARY KEY, data TEXT NOT NULL);
    CREATE TABLE publishers(id TEXT PRIMARY KEY, data TEXT NOT NULL);
    CREATE TABLE categories(id TEXT PRIMARY KEY, data TEXT NOT NULL, parent TEXT REFERENCES categories);
    CREATE TABLE works(id TEXT PRIMARY KEY, data TEXT NOT NULL);
    CREATE TABLE editions(id TEXT PRIMARY KEY, data TEXT NOT NULL, work TEXT NOT NULL REFERENCES works, publisher TEXT REFERENCES publishers);
    CREATE TABLE books(id TEXT PRIMARY KEY, data TEXT NOT NULL, edition TEXT NOT NULL REFERENCES editions);
    CREATE TABLE authorship(owner TEXT REFERENCES works ON DELETE CASCADE, item TEXT REFERENCES authors, position INTEGER, PRIMARY KEY(owner,item));
    CREATE TABLE classification(owner TEXT REFERENCES books ON DELETE CASCADE, item TEXT REFERENCES categories, position INTEGER, PRIMARY KEY(owner,item));
    CREATE TABLE tags(owner TEXT REFERENCES books ON DELETE CASCADE, item TEXT, position INTEGER, PRIMARY KEY(owner,item));
    CREATE TABLE sessions(owner TEXT REFERENCES books ON DELETE CASCADE, item TEXT, position INTEGER, PRIMARY KEY(owner,position));
    CREATE TABLE attachments(owner TEXT REFERENCES books ON DELETE CASCADE, item TEXT, position INTEGER, PRIMARY KEY(owner,position));
    CREATE TABLE notes(owner TEXT PRIMARY KEY REFERENCES books ON DELETE CASCADE, data TEXT);
    CREATE TABLE acquisition(owner TEXT PRIMARY KEY REFERENCES books ON DELETE CASCADE, data TEXT);
    CREATE TABLE ordering(owner TEXT, item TEXT REFERENCES books ON DELETE CASCADE, position INTEGER, PRIMARY KEY(owner,item));
    CREATE INDEX edition_work ON editions(work);
    CREATE INDEX edition_publisher ON editions(publisher);
    CREATE INDEX copy_edition ON books(edition);
    CREATE INDEX category_books ON classification(item);
    CREATE INDEX author_works ON authorship(item);
    """
    private func failure() -> Error { LibraryError(String(cString: sqlite3_errmsg(db))) }
    private func run(_ sql: String, _ parameters: [String?] = [], row: ([String]) throws -> Void = { _ in }) throws {
        var s: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &s, nil) == SQLITE_OK else { throw failure() }
        defer { sqlite3_finalize(s) }
        for (i, value) in parameters.enumerated() {
            let index = Int32(i + 1)
            let result = value.map { sqlite3_bind_text(s, index, $0, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self)) }
                ?? sqlite3_bind_null(s,index)
            guard result == SQLITE_OK else { throw failure() }
        }
        while true {
            switch sqlite3_step(s) {
            case SQLITE_DONE: return
            case SQLITE_ROW:
                try row((0..<sqlite3_column_count(s)).map { i in
                    sqlite3_column_text(s,i).map { String(cString: $0) } ?? ""
                })
            default: throw failure()
            }
        }
    }
    private func scalar(_ sql: String) throws -> Int {
        var result: Int?
        try run(sql) { result = Int($0[0]) }
        guard let value = result else { throw LibraryError("Invalid database metadata") }
        return value
    }
    private func transaction(_ body: () throws -> Void) throws {
        try run("BEGIN IMMEDIATE")
        do {
            try run("PRAGMA defer_foreign_keys = ON")
            try body()
            try run("COMMIT")
        } catch {
            try? run("ROLLBACK")
            throw error
        }
    }
    private func data<T: Encodable>(_ value: T) throws -> String {
        String(decoding: try encoder.encode(value), as: UTF8.self)
    }
    private func decode<T: Decodable>(_ text: String) throws -> T { try decoder.decode(T.self, from: Data(text.utf8)) }

    func load() throws -> Catalog {
        var c = Catalog()
        try transaction {
            revision = try scalar("SELECT revision FROM metadata")
            try run("SELECT * FROM authors") { c.authors[$0[0]] = try decode($0[1]) }
            try run("SELECT * FROM publishers") { c.publishers[$0[0]] = try decode($0[1]) }
            try run("SELECT * FROM categories") {
                var r: Category = try decode($0[1]); r.parentID = $0[2].isEmpty ? nil : $0[2]; c.categories[r.id] = r
            }
            try run("SELECT * FROM works") { c.works[$0[0]] = try decode($0[1]) }
            try run("SELECT * FROM editions") {
                var r: Edition = try decode($0[1]); r.workID = $0[2]; r.publisherID = $0[3].isEmpty ? nil : $0[3]
                c.editions[r.id] = r
            }
            try run("SELECT * FROM books") {
                var b: Book = try decode($0[1]); b.editionID = $0[2]; c.books[b.id] = b
            }
            try run("SELECT * FROM notes") { c.books[$0[0]]?.notes = try decode($0[1]) }
            try run("SELECT * FROM acquisition") { c.books[$0[0]]?.acquisition = try decode($0[1]) }
            try run("SELECT * FROM authorship ORDER BY position") { c.works[$0[0]]?.authorIDs.append($0[1]) }
            try run("SELECT * FROM classification ORDER BY position") { c.books[$0[0]]?.categoryIDs.append($0[1]) }
            try run("SELECT * FROM tags ORDER BY position") { c.books[$0[0]]?.tags.append($0[1]) }
            try run("SELECT * FROM sessions ORDER BY position") { c.books[$0[0]]?.sessions.append(try decode($0[1])) }
            try run("SELECT * FROM attachments ORDER BY position") { c.books[$0[0]]?.attachments.append(try decode($0[1])) }
            try run("SELECT * FROM ordering ORDER BY position") { c.orders[$0[0],default: []].append($0[1]) }
            try c.validate()
        }
        return c
    }
    func save(_ c: Catalog, previous: Catalog) throws {
        try c.validate()
        try transaction {
            guard try scalar("SELECT revision FROM metadata") == revision else {
                throw LibraryError(tr("Library changed in another window. Reopen the app before editing.","تغيرت المكتبة في نافذة أخرى. أعد فتح التطبيق."))
            }
            try write(c, previous: previous)
            try run("UPDATE metadata SET revision = revision + 1")
        }
        revision += 1
    }
    private func write(_ c: Catalog, previous old: Catalog) throws {
        func sync<T: Record>(_ table: String, _ records: [ID:T], _ previous: [ID:T],
                             save: (T) throws -> Void) throws {
            for id in previous.keys where records[id] == nil { try run("DELETE FROM \(table) WHERE id=?", [id]) }
            for value in records.values where previous[value.id] != value { try save(value) }
        }
        func links(_ table: String, _ owner: ID, _ ids: [String]) throws {
            try run("DELETE FROM \(table) WHERE owner=?", [owner])
            for (index, id) in ids.enumerated() {
                try run("INSERT INTO \(table) VALUES(?,?,?)", [owner,id,String(index)])
            }
        }
        try sync("authors", c.authors, old.authors) { try run("INSERT OR REPLACE INTO authors VALUES(?,?)", [$0.id,try data($0)]) }
        try sync("publishers", c.publishers, old.publishers) { try run("INSERT OR REPLACE INTO publishers VALUES(?,?)", [$0.id,try data($0)]) }
        try sync("categories", c.categories, old.categories) { value in
            var r = value; r.parentID = nil
            try run("INSERT OR REPLACE INTO categories VALUES(?,?,?)", [r.id,try data(r),value.parentID])
        }
        try sync("works",c.works,old.works) { value in
            var w = value; w.authorIDs = []
            try run("INSERT INTO works VALUES(?,?) ON CONFLICT(id) DO UPDATE SET data=excluded.data", [w.id,try data(w)])
            try links("authorship",w.id,value.authorIDs)
        }
        try sync("editions",c.editions,old.editions) { value in
            var e = value; e.workID = ""; e.publisherID = nil
            try run("INSERT OR REPLACE INTO editions VALUES(?,?,?,?)", [e.id,try data(e),value.workID,value.publisherID])
        }
        try sync("books",c.books,old.books) { value in
            var b = value
            b.editionID = ""; b.tags = []; b.attachments = []; b.sessions = []; b.categoryIDs = []
            b.notes = Notes(); b.acquisition = Acquisition()
            try run("INSERT INTO books VALUES(?,?,?) ON CONFLICT(id) DO UPDATE SET data=excluded.data, edition=excluded.edition",
                    [b.id,try data(b),value.editionID])
            try run("INSERT OR REPLACE INTO notes VALUES(?,?)", [b.id,try data(value.notes)])
            try run("INSERT OR REPLACE INTO acquisition VALUES(?,?)", [b.id,try data(value.acquisition)])
            try links("classification",b.id,value.categoryIDs)
            try links("tags",b.id,value.tags)
            try links("sessions",b.id,value.sessions.map(data))
            try links("attachments",b.id,value.attachments.map(data))
        }
        for k in Set(old.orders.keys).union(c.orders.keys) where old.orders[k] != c.orders[k] {
            try links("ordering",k,c.orders[k] ?? [])
        }
    }
}
