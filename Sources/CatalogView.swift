import SwiftUI

struct BookGroup: Identifiable {
    var id: String
    var name: String
    var books: [Book]
}
extension Catalog {
    func groups(_ input: [Book],layout: Layout,sort: Sort,descending: Bool) -> [BookGroup] {
        var members = [String:[Book]](), titles = [String:String]()
        for b in input {
            var keys: [(String,String)] = []
            switch layout {
            case .authors: keys = writers(b).map { ($0.id,[$0.name,$0.death].filter { !$0.isEmpty }.joined(separator:" · ")) }
            case .categories: keys = b.categoryIDs.map { ($0,categoryPath($0)) }
            case .publishers: if let p = publisher(b) { keys = [(p.id,p.display)] }
            case .reading: keys = [(b.status.rawValue,b.status.label)]
            default: break
            }
            if keys.isEmpty { keys = [("",tr("Unassigned","غير مصنف"))] }
            for (id,title) in keys {
                members[id,default:[]].append(b)
                titles[id] = title
            }
        }
        let ids = members.keys.sorted { a,b in
            if layout == .authors {
                func key(_ id: ID) -> Double? {
                    guard let author = authors[id] else { return nil }
                    return chronology(ah:author.deathAH,ce:author.deathCE,preferCE:sort == .deathCE)
                }
                let x = key(a), y = key(b)
                if let x, let y, x != y { return descending ? x > y : x < y }
                if (x == nil) != (y == nil) { return x != nil }
            }
            return titles[a]!.localizedStandardCompare(titles[b]!) == .orderedAscending
        }
        return ids.map { BookGroup(id:$0,name:titles[$0]!,books:members[$0]!) }
    }
}
struct CatalogView: View {
    @ObservedObject var library: Library
    @AppStorage("columns") private var columns = "author,deathAH,publication,publisher,status"
    private var options: [Sort] { Sort.allCases.filter { $0 != .title && $0 != .manual } }
    private var visible: [Sort] { options.filter { columns.split(separator:",").contains(Substring($0.rawValue)) } }
    var body: some View {
        let books = library.results, c = library.data
        VStack(spacing:12) {
            controls
            HStack {
                Text("\(books.count) " + tr("books","كتب")).font(.headline)
                if let a = c.authors[library.filters.author] { Text(a.name).lineLimit(1) }
                if let p = c.publishers[library.filters.publisher] { Text(p.display).lineLimit(1) }
                if library.filters != Filters() || !library.query.isEmpty {
                    Button(tr("Clear filters","مسح المرشحات")) { library.filters = Filters(); library.query = "" }.buttonStyle(.link)
                }
                if library.sort == .manual {
                    Text(tr("Drop on the upper or lower half to move before or after","أسقط في النصف العلوي أو السفلي للنقل قبل الكتاب أو بعده")).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
                Spacer()
                if library.selecting {
                    Button(tr("Select all","تحديد الكل")) { library.selected = Set(books.map(\.id)) }
                    Button(tr("Export","تصدير") + " (\(library.selected.count))") { library.panel = .export }.disabled(library.selected.isEmpty)
                }
                Button(library.selecting ? tr("Done","تم") : tr("Select","تحديد")) {
                    library.selecting.toggle()
                    library.selected = []
                }
                if library.layout == .table { columnPicker }
            }
            Divider()
            if books.isEmpty {
                Spacer()
                Empty(icon:"books.vertical",title:tr("No books here","لا توجد كتب"),detail:tr("Add a book or change your search and filters.","أضف كتابًا أو غيّر البحث والمرشحات."))
                Spacer()
            } else {
                ScrollView(library.layout == .table ? [.horizontal,.vertical] : .vertical) {
                    switch library.layout {
                    case .grid:
                        LazyVGrid(columns:[GridItem(.adaptive(minimum:158,maximum:235),spacing:15)],spacing:16) {
                            rows(books)
                        }.padding(3)
                    case .list,.table:
                        LazyVStack(alignment:.leading,spacing:5,pinnedViews:[.sectionHeaders]) {
                            Section {
                                rows(books)
                            } header: {
                                if library.layout == .table {
                                    HStack(spacing:10) {
                                        Text(Sort.title.label).frame(width:240,alignment:.leading)
                                        ForEach(visible) { Text($0.label).frame(width:150,alignment:.leading) }
                                    }.font(.headline).padding(10).background(Color.parchment)
                                }
                            }
                        }
                    default:
                        LazyVStack(alignment:.leading,spacing:5) {
                            ForEach(c.groups(books,layout:library.layout,sort:library.sort,descending:library.descending)) { group in
                                Text(group.name + "   ·   \(group.books.count)").font(.title3.bold()).padding(.vertical,8)
                                ForEach(group.books) { b in cell(b,previous:nil,next:nil) }
                            }
                        }
                    }
                }
            }
        }.padding(20)
    }
    var controls: some View {
        HStack {
            Picker(Sort.category.label,selection:$library.filters.category) {
                Text(tr("All categories","كل التصنيفات")).tag("")
                ForEach(library.data.sortedCategories) { c in Text(library.data.categoryPath(c.id)).tag(c.id) }
            }.frame(minWidth:110,maxWidth:220)
            Button { library.panel = .filters } label: {
                Label(tr("Filters","المرشحات"),systemImage:library.filters == Filters() ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
            }
            Spacer()
            Picker(tr("Sort","ترتيب"),selection:$library.sort) {
                ForEach(Sort.allCases) { Text($0.label).tag($0) }
            }.frame(width:170).onChange(of:library.sort) { value in
                if value == .manual { library.descending = false; library.layout = .list }
            }
            Button { library.descending.toggle() } label: { Image(systemName:library.descending ? "arrow.down" : "arrow.up") }
                .disabled(library.sort == .manual).help(tr("Reverse sort direction","عكس الترتيب"))
            Menu {
                Picker(tr("View","عرض"),selection:$library.layout) {
                    ForEach(Layout.allCases) { item in Label(item.label,systemImage:item.icon).tag(item) }
                }
            } label: { Label(library.layout.label,systemImage:library.layout.icon) }.fixedSize()
                .onChange(of:library.layout) { value in
                    if library.sort == .manual && ![Layout.grid,.list,.table].contains(value) { library.sort = .deathAH }
                }
        }.labelsHidden()
    }
    var columnPicker: some View {
        Menu(tr("Columns","الأعمدة")) {
            ForEach(options) { field in
                Toggle(field.label,isOn:Binding(get:{visible.contains(field)},set:{ show in
                    var fields = visible.filter { $0 != field }
                    if show { fields.append(field) }
                    columns = fields.map(\.rawValue).joined(separator:",")
                }))
            }
        }.fixedSize()
    }
    func rows(_ books: [Book]) -> some View {
        ForEach(Array(books.enumerated()),id:\.element.id) { index,b in
            cell(b,previous:index > 0 ? books[index-1].id : nil,next:index+1 < books.count ? books[index+1].id : nil)
        }
    }
    @ViewBuilder func cell(_ b: Book,previous: ID?,next: ID?) -> some View {
        let content = Button {
            if library.selecting {
                if !library.selected.insert(b.id).inserted { library.selected.remove(b.id) }
            } else { library.panel = .book(b,0) }
        } label: {
            BookCell(b:b,c:library.data,media:library.media,layout:library.layout,columns:visible,
                     selected:library.selecting ? library.selected.contains(b.id) : nil)
        }.buttonStyle(.plain).contextMenu {
            Button(tr("Edit book","تعديل الكتاب")) { library.panel = .book(b,0) }
            Button(tr("Add another copy","إضافة نسخة أخرى")) { library.panel = .duplicate(b,newEdition:false) }
            Button(tr("Add a new edition","إضافة طبعة جديدة")) { library.panel = .duplicate(b,newEdition:true) }
            Divider()
            Button(Export.reading.label) { library.panel = .book(b,3) }
            Button(tr("Notes","الملاحظات")) { library.panel = .book(b,4) }
            Button(b.favorite ? tr("Remove from favorites","إزالة من المفضلة") : tr("Add to favorites","إضافة للمفضلة")) {
                library.change { $0.books[b.id]?.favorite.toggle() }
            }
            if library.sort == .manual {
                if let previous { Button(tr("Move up","نقل للأعلى")) { library.move(b.id,to:previous,after:false) } }
                if let next { Button(tr("Move down","نقل للأسفل")) { library.move(b.id,to:next,after:true) } }
            }
        }
        if library.sort == .manual {
            content.draggable(b.id).modifier(BookDrop(library:library,book:b))
        } else { content }
    }
}

private struct BookDrop: ViewModifier {
    @ObservedObject var library: Library
    let book: Book
    @State private var height: CGFloat = 0
    @State private var targeted = false
    func body(content: Content) -> some View {
        content.background(GeometryReader { proxy in
            Color.clear.onAppear { height = proxy.size.height }
                .onChange(of:proxy.size.height) { height = $0 }
        }).overlay(RoundedRectangle(cornerRadius:13).strokeBorder(Color.emerald,lineWidth:targeted ? 2 : 0).allowsHitTesting(false))
            .dropDestination(for:String.self) { values,point in
                guard let id = values.first, library.data.books[id] != nil, id != book.id else { return false }
                library.move(id,to:book.id,after:point.y > height/2)
                return true
            } isTargeted: { targeted = $0 }
    }
}

struct BookCell: View {
    let b: Book
    let c: Catalog
    let media: Media
    let layout: Layout
    let columns: [Sort]
    let selected: Bool?
    var body: some View {
        Group {
            switch layout {
            case .grid:
                VStack(spacing:9) {
                    Cover(book:b,catalog:c,media:media,height:152).padding(.vertical,7)
                    Text(c.work(b).name).font(.headline).lineLimit(1)
                    Text(value(.author).or("—")).foregroundStyle(.secondary).lineLimit(1)
                    Text(c.copyLabel(b)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    status
                }.frame(maxWidth:.infinity).card(12).overlay(alignment:.topTrailing) { mark.padding(9) }
            case .table:
                HStack(spacing:10) {
                    HStack {
                        mark
                        VStack(alignment:.leading) {
                            Text(c.work(b).name).bold()
                            Text(c.copyLabel(b)).font(.caption).foregroundStyle(.secondary)
                        }
                    }.frame(width:240,alignment:.leading)
                    ForEach(columns) { field in Text(value(field)).frame(width:150,alignment:.leading) }
                }.lineLimit(1).card(10)
            default:
                HStack(spacing:13) {
                    mark
                    Cover(book:b,catalog:c,media:media,height:46)
                    VStack(alignment:.leading,spacing:4) {
                        Text(c.work(b).name).font(.headline).lineLimit(1)
                        Text([value(.author),value(.deathAH),c.copyLabel(b)].filter { !$0.isEmpty }.joined(separator:" · ")).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer()
                    status
                }.card(10)
            }
        }.contentShape(Rectangle())
    }
    @ViewBuilder var mark: some View {
        if let selected { Image(systemName:selected ? "checkmark.circle.fill" : "circle").foregroundStyle(Color.emerald) }
        else if b.favorite { Image(systemName:"star.fill").foregroundStyle(Color.brass) }
    }
    var status: some View {
        HStack(spacing:5) {
            Circle().fill(b.status.color).frame(width:7,height:7)
            Text(b.status.label)
            if let p = b.sessions.last?.progress, b.status == .reading { Text(p.formatted(.percent)) }
        }.font(.caption).foregroundStyle(.secondary)
    }
    func value(_ field: Sort) -> String {
        let authors = c.writers(b)
        switch field {
        case .author: return authors.map(\.name).joined(separator:", ")
        case .deathAH: return authors.map { dates($0.deathAH,$0.deathAH.isEmpty ? $0.deathCE : "") }.joined(separator:", ")
        case .deathCE: return authors.map { dates($0.deathCE.isEmpty ? $0.deathAH : "",$0.deathCE) }.joined(separator:", ")
        case .publication: return c.edition(b).publication
        case .publisher: return c.publisher(b)?.display ?? ""
        case .category: return b.categoryIDs.map(c.categoryPath).joined(separator:", ")
        case .acquisition: return b.acquisition.date?.formatted(date:.abbreviated,time:.omitted) ?? b.acquisition.displayYear
        case .status: return b.status.label
        case .added: return b.added.formatted(date:.abbreviated,time:.omitted)
        default: return c.work(b).name
        }
    }
}

struct FilterEditor: View {
    @ObservedObject var library: Library
    @State var f: Filters
    @Environment(\.dismiss) var dismiss
    var body: some View {
        let all = tr("All","الكل"), c = library.data
        VStack {
            Form {
                Section {
                    Picker(Sort.category.label,selection:$f.category) {
                        Text(all).tag("")
                        ForEach(c.sortedCategories) { Text(c.categoryPath($0.id)).tag($0.id) }
                    }
                    Picker(Sort.author.label,selection:$f.author) {
                        Text(all).tag("")
                        ForEach(c.sortedAuthors) { Text($0.name).tag($0.id) }
                    }
                    HStack {
                        TextField(tr("Death century","قرن الوفاة"),text:$f.century)
                        Picker("",selection:$f.gregorian) {
                            Text(tr("AH","هـ")).tag(false)
                            Text(tr("CE","م")).tag(true)
                        }.pickerStyle(.segmented).frame(width:110)
                    }
                    Picker(Sort.publisher.label,selection:$f.publisher) {
                        Text(all).tag("")
                        ForEach(c.sortedPublishers) { Text($0.display).tag($0.id) }
                    }
                    TextField(Sort.publication.label,text:$f.publication)
                    TextField(tr("Acquisition year","سنة الاقتناء"),text:$f.acquisition)
                }
                Section {
                    Picker(Sort.status.label,selection:$f.status) {
                        Text(all).tag(nil as Status?)
                        ForEach(Status.allCases) { Text($0.label).tag(Optional($0)) }
                    }
                    TextField(tr("Language","اللغة"),text:$f.language)
                    TextField(tr("Location, bookcase or shelf","الموقع أو الخزانة أو الرف"),text:$f.location)
                    Picker(tr("Photographs","الصور"),selection:$f.photos) {
                        Text(all).tag(0)
                        Text(tr("With photos","بصور")).tag(1)
                        Text(tr("Without photos","بلا صور")).tag(2)
                    }
                }
            }.formStyle(.grouped)
            HStack {
                Button(tr("Reset","إعادة ضبط")) { f = Filters() }
                Spacer()
                Button(tr("Cancel","إلغاء")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(tr("Apply filters","تطبيق المرشحات")) { library.filters = f; dismiss() }.keyboardShortcut(.defaultAction)
            }.padding()
        }.frame(width:510,height:560)
    }
}
