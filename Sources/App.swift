import SwiftUI

#if !TESTING
@main
struct LibraryApp: App {
    @StateObject private var library: Library
    @AppStorage("language") var language = "en"
    @AppStorage("theme") var theme = "system"
    init() {
        do {
            let base = try FileManager.default.url(for:.applicationSupportDirectory,in:.userDomainMask,appropriateFor:nil,create:true)
            let root = base.appendingPathComponent("My Islamic Library",isDirectory:true)
            let model = try Library(root:root)
            _library = StateObject(wrappedValue:model)
        } catch {
            let alert = NSAlert(error:error)
            alert.messageText = tr("Could not open your library","تعذر فتح المكتبة")
            alert.informativeText = error.localizedDescription
            alert.runModal()
            exit(1)
        }
    }
    var body: some Scene {
        Window(tr("My Islamic Library","مكتبتي الإسلامية"),id:"library") {
            RootView(library:library).id(language)
                .environment(\.locale,Locale(identifier:language))
                .environment(\.layoutDirection,language == "ar" ? .rightToLeft : .leftToRight)
                .preferredColorScheme(theme == "system" ? nil : theme == "light" ? .light : .dark)
                .tint(.emerald)
                .frame(minWidth:930,minHeight:600)
                .onAppear { library.scheduleBackup() }
        }.defaultSize(width:1160,height:790)
        .commands {
            SidebarCommands()
            CommandGroup(replacing:.newItem) {
                Button(tr("Add book","إضافة كتاب")) { library.panel = .book(nil,0) }
                    .keyboardShortcut("n").disabled(blocked)
                Button(tr("Find in library","بحث في المكتبة")) {
                    if !library.page.catalog { library.navigate(.books) }
                    library.searchFocus = true
                }.keyboardShortcut("f").disabled(blocked)
                Button(tr("Export…","تصدير…")) { library.panel = .export }
                    .keyboardShortcut("e",modifiers:[.command,.shift]).disabled(blocked)
                Button(tr("Print…","طباعة…")) {
                    do { try library.printList(library.selected.isEmpty ? .library : .selected) }
                    catch { library.message = error.localizedDescription }
                }.keyboardShortcut("p").disabled(blocked)
            }
            CommandGroup(replacing:.appSettings) {
                Button(Page.settings.label) { library.navigate(.settings) }.keyboardShortcut(",").disabled(blocked)
            }
        }
    }
    private var blocked: Bool { library.busy || library.panel != nil }
}

#endif
struct RootView: View {
    @ObservedObject var library: Library
    @FocusState var focused: Bool
    var body: some View {
        NavigationSplitView {
            List(selection:Binding<Page?>(get:{library.page},set:{ if let p = $0 { library.navigate(p) } })) {
                Section(tr("Library","المكتبة")) {
                    ForEach([Page.dashboard,.books,.categories,.authors,.publishers]) { row($0) }
                }
                Section(tr("Collections","المجموعات")) {
                    ForEach([Page.reading,.completed,.unread,.recent,.favorites]) { row($0) }
                }
                Section {
                    row(.statistics)
                    row(.settings)
                }
            }.listStyle(.sidebar).navigationSplitViewColumnWidth(min:190,ideal:215,max:285)
        } detail: {
            Group {
                switch library.page {
                case .dashboard: Dashboard(library:library)
                case .categories,.authors,.publishers: Directory(library:library).id(library.page)
                case .statistics: Statistics(c:library.data)
                case .settings: SettingsView(library:library)
                default: CatalogView(library:library)
                }
            }.frame(maxWidth:.infinity,maxHeight:.infinity).background(Color.parchment)
                .navigationTitle(library.page.label)
                .toolbar {
                    ToolbarItemGroup {
                        HStack(spacing:6) {
                            Image(systemName:"magnifyingglass").foregroundStyle(.secondary)
                            TextField(tr("Search library","بحث في المكتبة"),text:$library.query)
                                .textFieldStyle(.plain).focused($focused)
                                .onChange(of:library.query) { text in
                                    if !text.isEmpty && !library.page.catalog { library.page = .books }
                                }
                            if !library.query.isEmpty {
                                Button { library.query = "" } label: { Image(systemName:"xmark.circle.fill") }.buttonStyle(.plain)
                            }
                        }.frame(width:220).padding(.horizontal,8).padding(.vertical,6)
                            .background(.quaternary,in:RoundedRectangle(cornerRadius:7))
                        Button { library.panel = .export } label: { Label(tr("Export","تصدير"),systemImage:"square.and.arrow.up") }
                        Button { library.panel = .book(nil,0) } label: { Label(tr("Add book","إضافة كتاب"),systemImage:"plus") }
                    }
                }
        }.disabled(library.busy).overlay { if library.busy { ProgressView().card() } }
            .onChange(of:library.searchFocus) { flag in if flag { focused = true; library.searchFocus = false } }
            .errors($library.message)
            .sheet(item:$library.panel) { item in
                switch item {
                case .book(let b,let tab):
                    BookEditor(library:library,draft:Draft(library.data,book:b,category:library.filters.category),tab:tab)
                case .duplicate(let b,let newEdition):
                    BookEditor(library:library,draft:Draft(library.data,from:b,newEdition:newEdition),tab:newEdition ? 1 : 2)
                case .profile(let profile):
                    ProfileEditor(original:profile,catalog:library.data) { value in
                        var c = library.data
                        try c.apply(value)
                        try library.save(c)
                    }
                case .export: ExportView(library:library,scope:library.selected.isEmpty ? .library : .selected)
                case .filters: FilterEditor(library:library,f:library.filters)
                }
            }
    }
    func row(_ page: Page) -> some View {
        Label {
            Text(page.label)
        } icon: {
            Image(systemName:page.icon).foregroundStyle(library.page == page ? Color.primary : Color.emerald)
        }.padding(.vertical,4).tag(page)
            .badge(page.catalog ? library.data.books.values.filter(page.includes).count : 0)
    }
}
