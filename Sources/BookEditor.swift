import SwiftUI

struct Draft {
    var catalog: Catalog
    var book: Book
    var work: Work
    var edition: Edition
    var tags: String
    let original: Book?
    init(_ c: Catalog, book b: Book?, category: ID = "") {
        catalog = c
        original = b
        let w = b.map(c.work) ?? Work()
        let e = b.map(c.edition) ?? Edition(workID:w.id)
        work = w
        edition = e
        book = b ?? Book(editionID:e.id)
        if b == nil && !category.isEmpty { book.categoryIDs = [category] }
        tags = book.tags.joined(separator:", ")
    }
    init(_ c: Catalog, from source: Book, newEdition: Bool) {
        self.init(c,book:nil)
        chooseWork(c.edition(source).workID)
        if !newEdition { chooseEdition(source.editionID) }
        book.categoryIDs = source.categoryIDs
        tags = source.tags.joined(separator:", ")
    }
    mutating func chooseWork(_ id: ID) {
        work = catalog.works[id] ?? Work()
        edition = Edition(workID:work.id)
        book.editionID = edition.id
    }
    mutating func chooseEdition(_ id: ID) {
        edition = catalog.editions[id] ?? Edition(workID:work.id)
        book.editionID = edition.id
    }
    mutating func add(_ profile: Profile) throws {
        try catalog.apply(profile)
        switch profile {
        case .author:
            if !work.authorIDs.contains(profile.id) { work.authorIDs.append(profile.id) }
        case .publisher: edition.publisherID = profile.id
        case .category:
            if !book.categoryIDs.contains(profile.id) { book.categoryIDs.append(profile.id) }
        }
    }
    func result() throws -> Catalog {
        guard !work.name.clean.isEmpty else { throw LibraryError(tr("Enter the title or Arabic title.","أدخل العنوان أو العنوان العربي.")) }
        var c = catalog, b = book, e = edition
        for s in b.sessions {
            if let start = s.start, let finish = s.finish, finish < start {
                throw LibraryError(tr("Completion cannot precede the start of a reading.","لا يمكن أن يسبق الانتهاء تاريخ البدء."))
            }
            if !s.percent.clean.isEmpty && !(0...100).contains(Double(s.percent.normalized) ?? -1) {
                throw LibraryError(tr("Enter a percentage between 0 and 100.","أدخل نسبة بين ٠ و١٠٠."))
            }
            for n in [s.page,s.total] where !n.clean.isEmpty && (Int(n.normalized) ?? -1) < 0 {
                throw LibraryError(tr("Enter whole page numbers.","أدخل أرقام صفحات صحيحة."))
            }
        }
        e.workID = work.id
        b.editionID = e.id
        var seen = Set<String>()
        b.tags = tags.components(separatedBy:CharacterSet(charactersIn:",،")).map(\.clean).filter { !$0.isEmpty && seen.insert($0.normalized).inserted }
        c.works[work.id] = work
        c.editions[e.id] = e
        c.books[b.id] = b
        return c
    }
}

struct OptionalDate: View {
    let label: String
    @Binding var date: Date?
    init(_ label: String,_ date: Binding<Date?>) { self.label = label; _date = date }
    var body: some View {
        HStack {
            Toggle(label,isOn:Binding(get:{date != nil},set:{date = $0 ? Calendar.current.startOfDay(for:Date()) : nil})).toggleStyle(.checkbox)
            Spacer()
            if date != nil {
                DatePicker(label,selection:Binding(get:{date ?? Date()},set:{date = $0}),displayedComponents:.date).labelsHidden()
            }
        }
    }
}
struct BookEditor: View {
    let library: Library
    @State var draft: Draft
    @State var tab: Int
    @State private var profile: Profile?
    @State private var message = ""
    @State private var deleting = false
    @State private var importing = false
    @StateObject private var pending = PendingMedia()
    @Environment(\.dismiss) var dismiss
    var body: some View {
        VStack(spacing:0) {
            HStack {
                VStack(alignment:.leading,spacing:4) {
                    Text(draft.work.name.or(tr("New book","كتاب جديد"))).font(.system(size:22,weight:.medium,design:.serif)).lineLimit(1)
                    Text([draft.work.authorIDs.compactMap { draft.catalog.authors[$0]?.name }.joined(separator:", "),
                          draft.edition.publication,draft.book.status.label].filter { !$0.isEmpty }.joined(separator:"  ·  "))
                        .foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                Button { draft.book.favorite.toggle() } label: {
                    Image(systemName:draft.book.favorite ? "star.fill" : "star").font(.title2).foregroundStyle(Color.brass)
                }.buttonStyle(.plain).help(Page.favorites.label)
            }.padding(20)
            Picker("",selection:$tab) {
                Text(tr("Work","العمل")).tag(0)
                Text(tr("Edition","الطبعة")).tag(1)
                Text(tr("Copy","النسخة")).tag(2)
                Text(tr("Reading","القراءة")).tag(3)
                Text(tr("Notes","الملاحظات")).tag(4)
                Text(tr("Attachments","المرفقات") + " (\(draft.book.attachments.count))").tag(5)
            }.pickerStyle(.segmented).labelsHidden().padding(.horizontal,20).padding(.bottom,12)
            Divider()
            Group {
                switch tab {
                case 0: workForm
                case 1: editionForm
                case 2: copyForm
                case 3: ReadingEditor(sessions:$draft.book.sessions,pages:draft.edition.pages)
                case 4: notesForm
                default: AttachmentEditor(book:$draft.book,busy:$importing,media:library.media,pending:pending)
                }
            }.frame(maxWidth:.infinity,maxHeight:.infinity).formStyle(.grouped)
            Divider()
            HStack {
                if draft.original != nil {
                    Button(role:.destructive) { deleting = true } label: {
                        Label(tr("Delete copy","حذف النسخة"),systemImage:"trash")
                    }
                }
                Spacer()
                Button(tr("Cancel","إلغاء")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(tr("Save","حفظ")) {
                    do {
                        let updated = try draft.result()
                        try pending.commit(draft.book.attachments,storage:library.media)
                        try library.save(updated)
                        dismiss()
                    }
                    catch { message = error.localizedDescription }
                }.keyboardShortcut(.defaultAction)
            }.padding()
        }.frame(minWidth:690,idealWidth:760,maxWidth:1000,minHeight:500,idealHeight:660,maxHeight:900)
            .disabled(importing).interactiveDismissDisabled()
            .errors($message)
            .alert(tr("Delete this copy and its reading history?","حذف هذه النسخة وسجل قراءتها؟"),isPresented:$deleting) {
                Button(tr("Delete","حذف"),role:.destructive) {
                    do {
                        var c = library.data
                        c.removeBook(draft.book)
                        try library.save(c)
                        dismiss()
                    } catch { message = error.localizedDescription }
                }
                Button(tr("Cancel","إلغاء"),role:.cancel) {}
            } message: { Text(tr("Unused editions and works will also be removed.","ستُحذف أيضًا الطبعات والأعمال التي لا نسخ لها.")) }
            .sheet(item:$profile) { item in
                ProfileEditor(original:item,catalog:draft.catalog) { try draft.add($0) }
            }
    }
    var workForm: some View {
        Form {
            if draft.original == nil && !draft.catalog.works.isEmpty {
                Picker(tr("Original work","العمل الأصلي"),selection:Binding(get:{draft.catalog.works[draft.work.id]?.id ?? ""},set:{ draft.chooseWork($0) })) {
                    Text(tr("New work","عمل جديد")).tag("")
                    ForEach(draft.catalog.works.values.sorted { $0.name < $1.name }) { w in
                        Text(w.name + "  " + w.authorIDs.compactMap { draft.catalog.authors[$0]?.name }.joined(separator:", ")).tag(w.id)
                    }
                }
            }
            Section {
                if draft.catalog.works[draft.work.id] != nil {
                    Text(tr("Title and author changes apply to all editions of this work.","تسري تعديلات العنوان والمؤلف على جميع طبعات هذا العمل.")).foregroundStyle(.secondary)
                }
                TextField(Sort.title.label,text:$draft.work.title)
                TextField(tr("Original Arabic title","العنوان العربي الأصلي"),text:$draft.work.arabic)
                TextField(tr("Subtitle","العنوان الفرعي"),text:$draft.work.subtitle)
                TextField(tr("Alternative titles","عناوين بديلة"),text:$draft.work.alternatives)
                TextField(tr("Language","اللغة"),text:$draft.work.language)
            }
            Section(Page.authors.label) {
                ForEach(draft.work.authorIDs,id:\.self) { id in
                    if let a = draft.catalog.authors[id] {
                        HStack {
                            Button(a.name + "  " + a.death) { profile = .author(a) }.buttonStyle(.link)
                            Spacer()
                            Button { draft.work.authorIDs.removeAll { $0 == id } } label: { Image(systemName:"minus.circle") }
                        }
                    }
                }
                HStack {
                    Menu(tr("Add existing author","إضافة مؤلف موجود")) {
                        ForEach(draft.catalog.sortedAuthors.filter { !draft.work.authorIDs.contains($0.id) }) { a in
                            Button(a.name + "  " + a.death) { draft.work.authorIDs.append(a.id) }
                        }
                    }.disabled(draft.catalog.authors.count == draft.work.authorIDs.count)
                    Button(tr("New author","مؤلف جديد")) { profile = .author(Author()) }
                }
            }
            Section(Page.categories.label) {
                ForEach(draft.book.categoryIDs,id:\.self) { id in
                    HStack {
                        Text(draft.catalog.categoryPath(id))
                        Spacer()
                        if id == draft.book.categoryIDs.first { Text(tr("Primary","رئيسي")).foregroundStyle(Color.emerald) }
                        else {
                            Button(tr("Make primary","جعله رئيسيًا")) {
                                draft.book.categoryIDs.removeAll { $0 == id }
                                draft.book.categoryIDs.insert(id,at:0)
                            }
                        }
                        Button { draft.book.categoryIDs.removeAll { $0 == id } } label: { Image(systemName:"minus.circle") }
                    }
                }
                HStack {
                    Menu(tr("Assign category","تعيين تصنيف")) {
                        ForEach(draft.catalog.sortedCategories.filter { !draft.book.categoryIDs.contains($0.id) }) { c in
                            Button(draft.catalog.categoryPath(c.id)) { draft.book.categoryIDs.append(c.id) }
                        }
                    }.disabled(draft.book.categoryIDs.count == draft.catalog.categories.count)
                    Button(tr("New category","تصنيف جديد")) { profile = .category(Category(name:"")) }
                }
                TextField(tr("Tags, separated by commas","وسوم تفصلها فواصل"),text:$draft.tags)
            }
        }
    }
    var editionForm: some View {
        let editions = draft.catalog.editions.values.filter { $0.workID == draft.work.id }.sorted { $0.publication < $1.publication }
        return Form {
            if draft.original == nil && !editions.isEmpty {
                Picker(tr("Physical edition","الطبعة"),selection:Binding(get:{draft.catalog.editions[draft.edition.id]?.id ?? ""},set:{ draft.chooseEdition($0) })) {
                    Text(tr("New edition","طبعة جديدة")).tag("")
                    ForEach(editions) { e in
                        let publisher = e.publisherID.flatMap { draft.catalog.publishers[$0]?.display } ?? ""
                        Text([publisher,e.publication,e.number,e.isbn,String(e.id.prefix(5))].filter { !$0.isEmpty }.joined(separator:" · ")).tag(e.id)
                    }
                }
            }
            Section {
                if draft.catalog.editions[draft.edition.id] != nil {
                    Text(tr("Edition details are shared by all copies of this edition.","بيانات الطبعة مشتركة بين كل نسخها.")).foregroundStyle(.secondary)
                }
                HStack {
                    Picker(Sort.publisher.label,selection:$draft.edition.publisherID) {
                        Text(tr("Unknown","غير معروف")).tag(nil as ID?)
                        ForEach(draft.catalog.sortedPublishers) { p in Text(p.display).tag(Optional(p.id)) }
                    }
                    if let id = draft.edition.publisherID, let p = draft.catalog.publishers[id] {
                        Button { profile = .publisher(p) } label: { Image(systemName:"pencil") }
                    }
                    Button(tr("New publisher","ناشر جديد")) { profile = .publisher(Publisher()) }
                }
                TextField(tr("Publication year (AH)","سنة النشر (هـ)"),text:$draft.edition.yearAH)
                TextField(tr("Publication year (CE)","سنة النشر (م)"),text:$draft.edition.yearCE)
                TextField(tr("Publication city","مدينة النشر"),text:Binding(get:{draft.edition.city ?? ""},set:{draft.edition.city = $0}))
                TextField(tr("Publication country","بلد النشر"),text:Binding(get:{draft.edition.country ?? ""},set:{draft.edition.country = $0}))
                TextField(tr("Edition number","رقم الطبعة"),text:$draft.edition.number)
                TextField(tr("Volumes","المجلدات"),text:$draft.edition.volumes)
                TextField(tr("Pages","الصفحات"),text:$draft.edition.pages)
                TextField("ISBN",text:$draft.edition.isbn)
            }
            Section {
                TextField(tr("Editor or reviewer","المحقق"),text:$draft.edition.editor)
                TextField(tr("Translator","المترجم"),text:$draft.edition.translator)
                TextField(tr("Printing house","المطبعة"),text:$draft.edition.printer)
                TextField(tr("Publication details","بيانات النشر"),text:$draft.edition.details,axis:.vertical)
            }
        }
    }
    var copyForm: some View {
        Form {
            Section(tr("Physical copy","النسخة المادية")) {
                TextField(tr("Inventory number","رقم الجرد"),text:$draft.book.inventory)
                TextField(tr("Location","الموقع"),text:$draft.book.acquisition.location)
                TextField(tr("Bookcase","الخزانة"),text:$draft.book.acquisition.bookcase)
                TextField(tr("Shelf","الرف"),text:$draft.book.acquisition.shelf)
                LabeledContent(Sort.added.label,value:draft.book.added.formatted(date:.abbreviated,time:.omitted))
            }
            Section(tr("Acquisition","الاقتناء")) {
                OptionalDate(Sort.acquisition.label,$draft.book.acquisition.date)
                TextField(tr("Acquisition year","سنة الاقتناء"),text:$draft.book.acquisition.year)
                TextField(tr("Bookstore, gift or inheritance","المكتبة أو الهدية أو الإرث"),text:$draft.book.acquisition.source)
                TextField(tr("Country of purchase","بلد الشراء"),text:$draft.book.acquisition.country)
                TextField(tr("Price (optional)","السعر (اختياري)"),text:$draft.book.acquisition.price)
                TextField(tr("Currency","العملة"),text:$draft.book.acquisition.currency)
                TextField(tr("Acquisition notes","ملاحظات الاقتناء"),text:$draft.book.acquisition.notes,axis:.vertical)
            }
        }
    }
    var notesForm: some View {
        Form {
            note(tr("General comments","تعليقات عامة"),$draft.book.notes.general)
            note(tr("Bibliographical observations","ملاحظات ببليوغرافية"),$draft.book.notes.bibliography)
            note(tr("Author notes","حول المؤلف"),$draft.book.notes.author)
            note(tr("Edition notes","حول الطبعة"),$draft.book.notes.edition)
            note(tr("Important quotations","اقتباسات مهمة"),$draft.book.notes.quotations)
            note(tr("References","الإحالات"),$draft.book.notes.references)
            note(tr("Personal evaluation","التقييم الشخصي"),$draft.book.notes.evaluation)
            note(tr("Historical information","معلومات تاريخية"),$draft.book.notes.history)
        }
    }
    func note(_ label: String,_ value: Binding<String>) -> some View {
        Section(label) {
            TextEditor(text:value).font(.body).frame(minHeight:68)
            if value.wrappedValue.contains("*"), let formatted = try? AttributedString(markdown:value.wrappedValue,options:.init(interpretedSyntax:.inlineOnlyPreservingWhitespace)) {
                Text(formatted).textSelection(.enabled)
            }
        }
    }
}
