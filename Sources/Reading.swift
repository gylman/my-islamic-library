import SwiftUI
import PhotosUI

struct ReadingEditor: View {
    @Binding var sessions: [Session]
    let pages: String
    @State private var chosen: ID?
    @State private var removing = false
    var body: some View {
        let current = sessions.last
        Form {
            Section {
                LabeledContent(tr("Times read","مرات القراءة"),value:String(sessions.filter { $0.status == .completed }.count))
                LabeledContent(Sort.status.label,value:(current?.status ?? .unread).label)
                Button {
                    let record = Session(start:Calendar.current.startOfDay(for:Date()),total:pages)
                    sessions.append(record)
                    chosen = record.id
                } label: { Label(tr("New reading session","جلسة قراءة جديدة"),systemImage:"plus") }
            }
            if let id = chosen ?? current?.id, let i = sessions.firstIndex(where: { $0.id == id }) {
                Section(Export.reading.label) {
                    Picker(tr("Session","الجلسة"),selection:Binding(get:{id},set:{chosen = $0})) {
                        ForEach(Array(sessions.enumerated().reversed()),id:\.element.id) { index, s in
                            let date = s.start?.formatted(date:.abbreviated,time:.omitted) ?? ""
                            Text("#\(index+1)   " + s.status.label + "   " + date).tag(s.id)
                        }
                    }
                    SessionForm(session:$sessions[i]).id(id)
                    Button(tr("Delete session","حذف الجلسة"),role:.destructive) { removing = true }
                        .alert(tr("Delete this session?","حذف هذه الجلسة؟"),isPresented:$removing) {
                            Button(tr("Delete","حذف"),role:.destructive) {
                                sessions.removeAll { $0.id == id }
                                chosen = nil
                            }
                            Button(tr("Cancel","إلغاء"),role:.cancel) {}
                        }
                }
            }
        }
    }
}

struct SessionForm: View {
    @Binding var session: Session
    var body: some View {
        Group {
            Picker(Sort.status.label,selection:$session.status) {
                ForEach(Status.allCases) { Text($0.label).tag($0) }
            }.onChange(of:session.status) { status in
                if status == .completed && session.finish == nil { session.finish = Calendar.current.startOfDay(for:Date()) }
            }
            OptionalDate(tr("Started","البدء"),$session.start)
            OptionalDate(tr("Last read","آخر قراءة"),$session.last)
            OptionalDate(tr("Finished","الانتهاء"),$session.finish)
            TextField(tr("Current page","الصفحة الحالية"),text:$session.page)
            TextField(tr("Total pages","مجموع الصفحات"),text:$session.total)
            TextField(tr("Progress % (optional override)","النسبة المئوية (اختيارية)"),text:$session.percent)
            if let value = session.progress {
                ProgressView(value:value) { Text(value.formatted(.percent)) }
            }
            TextField(tr("Reading notes","ملاحظات القراءة"),text:$session.notes,axis:.vertical)
            TextField(tr("Observations","فوائد"),text:$session.observations,axis:.vertical)
        }
    }
}

struct AttachmentEditor: View {
    @Binding var book: Book
    @Binding var busy: Bool
    let media: Media
    let pending: PendingMedia
    @State private var selection: [PhotosPickerItem] = []
    @State private var message = ""
    @State private var kind: Kind = .front
    var body: some View {
        Form {
            Section {
                Picker(tr("Import as","استيراد بصفة"),selection:$kind) {
                    ForEach(Kind.allCases) { Text($0.label).tag($0) }
                }
                HStack {
                    Button { choose() } label: { Label(tr("Choose files","اختيار ملفات"),systemImage:"paperclip") }
                    PhotosPicker(selection:$selection,matching:.images,preferredItemEncoding:.current) {
                        Label(tr("Photos","الصور"),systemImage:"photo.on.rectangle")
                    }.onChange(of:selection) { items in
                        guard !items.isEmpty else { return }
                        busy = true
                        Task {
                            defer { busy = false; selection = [] }
                            do {
                                for item in items {
                                    guard let bytes = try await item.loadTransferable(type:Data.self) else { throw LibraryError(tr("Unable to load photo.","تعذر تحميل الصورة.")) }
                                    try await attach(data:bytes,name:tr("Photo","صورة"))
                                }
                            } catch { message = error.localizedDescription }
                        }
                    }
                    Spacer()
                    if busy { ProgressView().controlSize(.small) }
                    Text("JPEG · PNG · HEIC · PDF").foregroundStyle(.secondary)
                }
            }
            ForEach($book.attachments) { $item in
                HStack(spacing:18) {
                    let url = pending.url(item.file,storage:media)
                    Button { NSWorkspace.shared.open(url) } label: {
                        Thumbnail(url:url).frame(width:80,height:100)
                    }.buttonStyle(.plain).help(tr("Open full size","فتح بالحجم الكامل"))
                    VStack(alignment:.leading,spacing:9) {
                        Text(item.name).lineLimit(1)
                        Picker("",selection:$item.kind) {
                            ForEach(Kind.allCases) { Text($0.label).tag($0) }
                        }.labelsHidden().frame(width:210)
                        if item.photo {
                            Button(book.coverID == item.id ? tr("Primary cover","الغلاف الرئيسي") : tr("Set as cover","اختيار كغلاف")) {
                                book.coverID = item.id
                            }.disabled(book.coverID == item.id)
                        }
                    }
                    Spacer()
                    Button { NSWorkspace.shared.open(url) } label: { Image(systemName:"arrow.up.forward.square") }
                    Button {
                        let key = item.id
                        book.attachments.removeAll { $0.id == key }
                        if book.coverID == key { book.coverID = book.attachments.first(where:\.photo)?.id }
                    } label: { Image(systemName:"minus.circle") }
                }
            }
        }.errors($message)
    }
    @MainActor func attach(data: Data,name: String) async throws {
        let storage = media, role = kind, staging = pending
        let item = try await Task.detached { try staging.stage(data,name:name,kind:role,storage:storage) }.value
        if !book.attachments.contains(where: { $0.file == item.file }) {
            book.attachments.append(item)
            if book.coverID == nil && item.photo { book.coverID = item.id }
        }
    }
    @MainActor func choose() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = Media.types
        guard panel.runModal() == .OK else { return }
        busy = true
        Task {
            defer { busy = false }
            do {
                for url in panel.urls {
                    let data = try await Task.detached { try Data(contentsOf:url,options:.mappedIfSafe) }.value
                    try await attach(data:data,name:url.lastPathComponent)
                }
            } catch { message = error.localizedDescription }
        }
    }
}
