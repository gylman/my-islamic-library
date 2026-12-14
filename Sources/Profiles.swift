import SwiftUI

extension Catalog {
    var sortedAuthors: [Author] { authors.values.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending } }
    var sortedPublishers: [Publisher] { publishers.values.sorted { $0.display.localizedStandardCompare($1.display) == .orderedAscending } }
    var sortedCategories: [Category] { categories.values.sorted { categoryPath($0.id).localizedStandardCompare(categoryPath($1.id)) == .orderedAscending } }
    func related(_ profile: Profile) -> [Book] {
        switch profile {
        case .category(let c):
            let ids = descendants(c.id)
            return books.values.filter { !ids.isDisjoint(with:$0.categoryIDs) }
        case .author(let a): return books.values.filter { work($0).authorIDs.contains(a.id) }
        case .publisher(let p): return books.values.filter { edition($0).publisherID == p.id }
        }
    }
    mutating func apply(_ profile: Profile) throws {
        let missing = LibraryError(tr("Enter a name in at least one language.","أدخل الاسم بلغة واحدة على الأقل."))
        let duplicate = LibraryError(tr("This name already exists. Select the existing profile or distinguish the names.","الاسم موجود. اختر السجل الحالي أو ميّز الاسمين."))
        func same(_ x: String,_ y: String) -> Bool { !x.clean.isEmpty && x.normalized == y.normalized }
        switch profile {
        case .author(let a):
            guard !a.name.clean.isEmpty else { throw missing }
            guard !authors.values.contains(where: { $0.id != a.id && (same(a.latin,$0.latin) || same(a.arabic,$0.arabic)) }) else { throw duplicate }
            authors[a.id] = a
        case .publisher(let p):
            guard !p.display.clean.isEmpty else { throw missing }
            guard !publishers.values.contains(where: { $0.id != p.id && (same(p.name,$0.name) || same(p.arabic,$0.arabic)) }) else { throw duplicate }
            publishers[p.id] = p
        case .category(let c):
            guard !c.display.clean.isEmpty else { throw missing }
            guard !categories.values.contains(where: { $0.id != c.id && $0.parentID == c.parentID && (same(c.name,$0.name) || same(c.arabic,$0.arabic)) }) else { throw duplicate }
            categories[c.id] = c
        }
    }
}
struct Directory: View {
    @ObservedObject var library: Library
    @State private var search = ""
    @State private var removing: Profile?
    var body: some View {
        let c = library.data, page = library.page
        let profiles: [Profile] = page == .categories ? c.sortedCategories.map(Profile.category)
            : page == .authors ? c.sortedAuthors.map(Profile.author) : c.sortedPublishers.map(Profile.publisher)
        let fresh: Profile = page == .categories ? .category(Category(name:"")) : page == .authors ? .author(Author()) : .publisher(Publisher())
        VStack(spacing:14) {
            HStack {
                TextField(tr("Find by name","بحث بالاسم"),text:$search).textFieldStyle(.roundedBorder).frame(maxWidth:270)
                Spacer()
                Button { library.panel = .profile(fresh) } label: {
                    Label(tr("New ","إضافة ") + fresh.title,systemImage:"plus")
                }.buttonStyle(.borderedProminent)
            }
            if profiles.isEmpty { Empty(icon:page.icon,title:tr("No entries yet","لا توجد سجلات"),detail:page.label); Spacer() }
            else {
                ScrollView {
                    LazyVStack(spacing:9) {
                        ForEach(profiles) { item in
                            let names = labels(item,c)
                            if search.isEmpty || names.joined(separator:" ").normalized.contains(search.normalized) {
                                let count = c.related(item).count
                                HStack(spacing:15) {
                                    Image(systemName:page.icon).font(.title2).foregroundStyle(Color.emerald).frame(width:32)
                                    Button { library.panel = .profile(item) } label: {
                                        VStack(alignment:.leading,spacing:4) {
                                            Text(names[0]).font(.headline)
                                            if !names[1].isEmpty { Text(names[1]).foregroundStyle(.secondary) }
                                        }.frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
                                    }.buttonStyle(.plain)
                                    Button("\(count) " + tr("books","كتب")) { library.show(item) }.buttonStyle(.link)
                                    Button { library.panel = .profile(item) } label: { Image(systemName:"pencil") }.help(tr("Edit","تعديل"))
                                    Button { removing = item } label: { Image(systemName:"trash") }
                                        .disabled(page != .categories && count > 0)
                                        .help(tr("Remove unused profile or category","حذف السجل غير المستخدم أو التصنيف"))
                                }.card(13)
                            }
                        }
                    }.padding(1)
                }
            }
        }.padding(22).alert(tr("Delete this entry?","حذف السجل؟"),isPresented:Binding(get:{removing != nil},set:{ if !$0 { removing = nil } }),presenting:removing) { record in
            Button(tr("Delete","حذف"),role:.destructive) {
                library.change { c in
                    switch record {
                    case .category: c.deleteCategory(record.id)
                    case .author: c.authors[record.id] = nil
                    case .publisher: c.publishers[record.id] = nil
                    }
                }
            }
            Button(tr("Cancel","إلغاء"),role:.cancel) {}
        } message: { _ in Text(tr("Books are kept. Subcategories move up one level.","ستبقى الكتب وستنتقل التصنيفات الفرعية للمستوى الأعلى.")) }
    }
    func labels(_ profile: Profile,_ c: Catalog) -> [String] {
        switch profile {
        case .category(let item): return [c.categoryPath(item.id),tr(item.arabic,item.name)]
        case .author(let a): return [a.name,[a.arabic,a.death,a.aliases].filter { !$0.isEmpty }.joined(separator:"  ·  ")]
        case .publisher(let p): return [p.display,[p.arabic,p.city,p.country].filter { !$0.isEmpty }.joined(separator:"  ·  ")]
        }
    }
}

struct ProfileEditor: View {
    let original: Profile
    let catalog: Catalog
    var commit: (Profile) throws -> Void
    @Environment(\.dismiss) var dismiss
    @State private var a = Author()
    @State private var p = Publisher()
    @State private var c = Category(name:"")
    @State private var message = ""
    var body: some View {
        VStack(spacing:0) {
            Text(original.title).font(.title2.bold()).padding()
            Form {
                switch original {
                case .author:
                    Section {
                        TextField(tr("Full transliterated name","الاسم بالحروف اللاتينية"),text:$a.latin)
                        TextField(tr("Full Arabic name","الاسم العربي كاملًا"),text:$a.arabic)
                        TextField(tr("Other names & kunyas","أسماء أخرى وكنى"),text:$a.aliases)
                        TextField(tr("Nisbah","النسبة"),text:$a.nisbah)
                        TextField(tr("Place of origin","المنشأ"),text:$a.origin)
                    }
                    Section {
                        TextField(tr("Birth (AH)","الميلاد (هـ)"),text:$a.birthAH)
                        TextField(tr("Birth (CE)","الميلاد (م)"),text:$a.birthCE)
                        TextField(Sort.deathAH.label,text:$a.deathAH)
                        TextField(Sort.deathCE.label,text:$a.deathCE)
                        Text(tr("Enter either calendar independently. Approximate dates such as c. 450 are accepted.","أدخل أي تقويم بشكل مستقل. يمكن إدخال تاريخ تقريبي مثل نحو ٤٥٠.")).foregroundStyle(.secondary)
                    }
                    TextField(tr("Biography","السيرة"),text:$a.biography,axis:.vertical)
                    TextField(tr("Notes","ملاحظات"),text:$a.notes,axis:.vertical)
                case .publisher:
                    TextField(tr("Publisher name","اسم الناشر"),text:$p.name)
                    TextField(tr("Arabic name","الاسم العربي"),text:$p.arabic)
                    TextField(tr("City","المدينة"),text:$p.city)
                    TextField(tr("Country","الدولة"),text:$p.country)
                    TextField(tr("Website","الموقع الإلكتروني"),text:$p.website)
                    TextField(tr("Notes","ملاحظات"),text:$p.notes,axis:.vertical)
                case .category:
                    TextField(tr("Name","الاسم"),text:$c.name)
                    TextField(tr("Arabic name","الاسم العربي"),text:$c.arabic)
                    Picker(tr("Parent category","التصنيف الأعلى"),selection:$c.parentID) {
                        Text(tr("None","بلا")).tag(nil as ID?)
                        ForEach(catalog.sortedCategories.filter { !catalog.descendants(c.id).contains($0.id) }) {
                            Text(catalog.categoryPath($0.id)).tag(Optional($0.id))
                        }
                    }
                }
                let books = catalog.related(original)
                if !books.isEmpty {
                    Section(tr("Associated books","الكتب المرتبطة")) {
                        ForEach(books) { b in Text(catalog.work(b).name + "  " + b.inventory) }
                    }
                }
            }.formStyle(.grouped)
            HStack {
                Button(tr("Cancel","إلغاء")) { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button(tr("Save","حفظ")) {
                    do {
                        switch original {
                        case .author: try commit(.author(a))
                        case .publisher: try commit(.publisher(p))
                        case .category: try commit(.category(c))
                        }
                        dismiss()
                    } catch { message = error.localizedDescription }
                }.keyboardShortcut(.defaultAction)
            }.padding()
        }.frame(width:535,height:560).errors($message).onAppear {
            switch original {
            case .author(let value): a = value
            case .publisher(let value): p = value
            case .category(let value): c = value
            }
        }
    }
}
