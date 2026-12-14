import SwiftUI

struct Dashboard: View {
    @ObservedObject var library: Library
    @State private var recent = 0
    var body: some View {
        let c = library.data, books = Array(c.books.values)
        ScrollView {
            VStack(alignment:.leading,spacing:20) {
                HStack {
                    VStack(alignment:.leading,spacing:6) {
                        Text(tr("مكتبتي الإسلامية","My Islamic Library")).font(.system(size:21,design:.serif))
                            .foregroundStyle(Color(red:0.94,green:0.82,blue:0.55))
                        Text(tr("My Islamic Library","مكتبتي الإسلامية")).font(.system(size:33,weight:.medium,design:.serif))
                            .foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.75)
                        Button { library.panel = .book(nil,0) } label: {
                            Label(tr("Add book","إضافة كتاب"),systemImage:"plus").font(.headline)
                                .padding(.horizontal,15).padding(.vertical,8).background(.white,in:RoundedRectangle(cornerRadius:7)).foregroundStyle(Color.ink)
                        }.buttonStyle(.plain).padding(.top,10)
                    }.padding(.leading,28)
                    Spacer()
                    Ornament().frame(width:295).flipsForRightToLeftLayoutDirection(true)
                }.frame(height:172).background(LinearGradient(colors:[.ink,Color(red:0.08,green:0.34,blue:0.29)],startPoint:.topLeading,endPoint:.bottomTrailing))
                    .clipShape(RoundedRectangle(cornerRadius:16))
                HStack(spacing:14) {
                    metric(.books,books.count)
                    metric(.authors,c.authors.count)
                    metric(.categories,c.categories.count)
                    metric(.publishers,c.publishers.count)
                }
                VStack(alignment:.leading,spacing:16) {
                    HStack {
                        Text(tr("Reading overview","نظرة على القراءة")).font(.title3.bold())
                        Spacer()
                        Button { library.navigate(.statistics) } label: {
                            Label(Page.statistics.label,systemImage:"chart.bar")
                        }.buttonStyle(.link)
                    }
                    GeometryReader { geo in
                        HStack(spacing:0) {
                            ForEach(Status.allCases) { s in
                                let count = books.filter { $0.status == s }.count
                                if count > 0 {
                                    s.color.frame(width:geo.size.width * CGFloat(count)/CGFloat(max(1,books.count))).help(s.label + " · \(count)")
                                }
                            }
                        }
                    }.frame(height:9).background(.quaternary).clipShape(Capsule())
                    HStack(spacing:22) {
                        ForEach([Page.reading,.completed,.unread]) { p in
                            let status: Status = p == .completed ? .completed : p == .reading ? .reading : .unread
                            Button { library.navigate(p) } label: {
                                HStack {
                                    Circle().fill(status.color).frame(width:9,height:9)
                                    Text(p.label).foregroundStyle(.secondary)
                                    Text("\(books.filter(p.includes).count)").bold()
                                }
                            }.buttonStyle(.plain)
                        }
                    }
                }.card()
                VStack(alignment:.leading,spacing:14) {
                    HStack {
                        Text(tr("Recent activity","أحدث النشاطات")).font(.title3.bold())
                        Spacer()
                        Picker("",selection:$recent) {
                            Text(tr("Added","الإضافة")).tag(0)
                            Text(Sort.acquisition.label).tag(1)
                            Text(Status.completed.label).tag(2)
                        }.pickerStyle(.segmented).labelsHidden().frame(width:300)
                    }
                    let list = recent == 2 ? books.filter { $0.completed != nil }.sorted { $0.completed! > $1.completed! }
                        : c.ordered(recent == 1 ? books.filter(Page.recent.includes) : books,by:recent == 1 ? .acquisition : .added,descending:true)
                    if list.isEmpty {
                        Empty(icon:"books.vertical",title:books.isEmpty ? tr("Your first shelf awaits","رفك الأول بانتظارك") : tr("No activity yet","لا توجد نشاطات"),
                              detail:books.isEmpty ? tr("Add a book to begin your personal catalog.","أضف كتابًا لبدء فهرسك الشخصي.") : tr("Dated records will appear here.","ستظهر السجلات المؤرخة هنا."))
                    }
                    ForEach(list.prefix(6)) { b in
                        Button { library.panel = .book(b,0) } label: {
                            HStack(spacing:14) {
                                Cover(book:b,catalog:c,media:library.media,height:44)
                                VStack(alignment:.leading,spacing:4) {
                                    Text(c.work(b).name).font(.headline).lineLimit(1)
                                    Text(c.writers(b).map(\.name).joined(separator:", ")).foregroundStyle(.secondary).lineLimit(1)
                                }
                                Spacer()
                                let date = recent == 2 ? b.completed : recent == 1 ? b.acquisition.date : b.added
                                Text(date?.formatted(date:.abbreviated,time:.omitted) ?? b.acquisition.displayYear).foregroundStyle(.secondary)
                                Image(systemName:"chevron.forward").foregroundStyle(.tertiary)
                            }.contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }
                }.card()
            }.padding(26).frame(maxWidth:1250).frame(maxWidth:.infinity)
        }
    }
    func metric(_ page: Page,_ count: Int) -> some View {
        Button { library.navigate(page) } label: {
            HStack(spacing:13) {
                Image(systemName:page.icon).font(.title2).foregroundStyle(Color.emerald)
                    .frame(width:38,height:38).background(Color.emerald.opacity(0.09),in:Circle())
                VStack(alignment:.leading,spacing:3) {
                    Text("\(count)").font(.system(size:24,weight:.medium,design:.serif))
                    Text(page.label).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                }
            }.frame(maxWidth:.infinity,alignment:.leading).card(15).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}

struct Statistics: View {
    let c: Catalog
    var body: some View {
        let books = Array(c.books.values)
        ScrollView {
            VStack(alignment:.leading,spacing:20) {
                Text("\(books.count) " + Page.books.label + "   ·   \(Set(books.flatMap { c.work($0).authorIDs }).count) " + Page.authors.label)
                    .font(.system(size:25,design:.serif))
                LazyVGrid(columns:[GridItem(.adaptive(minimum:310),spacing:16,alignment:.top)],alignment:.leading,spacing:16) {
                    bars(Sort.status.label,books.map { $0.status.label })
                    bars(Page.categories.label,books.flatMap { $0.categoryIDs.map(c.categoryPath) })
                    bars(Page.authors.label,books.flatMap { c.writers($0).map(\.name) })
                    bars(Page.publishers.label,books.compactMap { c.publisher($0)?.display })
                    bars(tr("Publication century","قرن النشر"),books.compactMap {
                        let e = c.edition($0)
                        if let y = e.yearAH.year { return dates(String((y-1)/100+1),"") }
                        return e.yearCE.year.map { dates("",String(($0-1)/100+1)) }
                    },time:true)
                    bars(tr("Acquisition year","سنة الاقتناء"),books.map { $0.acquisition.displayYear }.filter { !$0.isEmpty },time:true)
                    bars(tr("Reading sessions by month","جلسات القراءة حسب الشهر"),books.flatMap(\.sessions).compactMap {
                        ($0.finish ?? $0.last ?? $0.start)?.formatted(.dateTime.year().month(.twoDigits))
                    },time:true)
                }
            }.padding(26)
        }
    }
    func bars(_ title: String,_ items: [String],time: Bool = false) -> some View {
        let groups = Dictionary(grouping:items,by: { $0 }).mapValues(\.count)
        let sorted = groups.keys.sorted {
            if time || groups[$0] == groups[$1] { return $0.localizedStandardCompare($1) == .orderedAscending }
            return groups[$0]! > groups[$1]!
        }
        return VStack(alignment:.leading,spacing:13) {
            Text(title).font(.title3.bold())
            if sorted.isEmpty { Text(tr("No records","لا توجد سجلات")).foregroundStyle(.secondary) }
            ForEach(sorted,id:\.self) { label in
                let count = groups[label]!
                HStack { Text(label); Spacer(); Text("\(count)").monospacedDigit() }
                ProgressView(value:Double(count),total:Double(groups.values.max() ?? 1)).tint(.emerald)
            }
        }.frame(maxWidth:.infinity,alignment:.leading).card()
    }
}
