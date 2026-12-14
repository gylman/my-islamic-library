import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @ObservedObject var library: Library
    @AppStorage("language") var language = "en"
    @AppStorage("theme") var theme = "system"
    @AppStorage("backupHours") var hours = 0
    var body: some View {
        Form {
            Section(tr("Appearance","المظهر")) {
                Picker(tr("Interface language","لغة الواجهة"),selection:$language) {
                    Text("English").tag("en")
                    Text("العربية").tag("ar")
                }
                Picker(tr("Appearance","المظهر"),selection:$theme) {
                    Text(tr("System","النظام")).tag("system")
                    Text(tr("Light","فاتح")).tag("light")
                    Text(tr("Dark","داكن")).tag("dark")
                }.pickerStyle(.segmented)
            }
            Section(tr("Local library","المكتبة المحلية")) {
                LabeledContent(tr("Storage","التخزين")) {
                    Button(tr("Show in Finder","عرض في فايندر")) { NSWorkspace.shared.open(library.database.folder) }
                }
                HStack {
                    Button(tr("Export or back up…","تصدير أو نسخ احتياطي…")) { library.panel = .export }
                    Button(tr("Restore from JSON…","استعادة من JSON…")) { library.restore() }
                }
                Text(tr("A full JSON backup includes the catalog, reading history, notes, photographs and PDFs.","تتضمن نسخة JSON الكاملة الفهرس وسجل القراءة والملاحظات والصور والمستندات.")).foregroundStyle(.secondary)
            }
            Section(tr("Automatic local backups","النسخ الاحتياطية المحلية التلقائية")) {
                Picker(tr("While the app is open","أثناء فتح التطبيق"),selection:$hours) {
                    Text(tr("Off","إيقاف")).tag(0)
                    Text(tr("Daily","يوميًا")).tag(24)
                    Text(tr("Weekly","أسبوعيًا")).tag(168)
                }.onChange(of:hours) { _ in library.scheduleBackup() }
                if let date = library.latestBackup {
                    LabeledContent(tr("Last scheduled backup","آخر نسخة مجدولة"),value:date.formatted())
                }
                Button(tr("Show backups in Finder","عرض النسخ الاحتياطية في فايندر")) {
                    do {
                        try FileManager.default.createDirectory(at:library.backups,withIntermediateDirectories:true)
                        NSWorkspace.shared.open(library.backups)
                    } catch { library.message = error.localizedDescription }
                }
                Text(tr("Each backup creates a separate file. Review old backups periodically to manage disk space.","يُنشأ ملف مستقل لكل نسخة. راجع النسخ القديمة دوريًا لتوفير المساحة.")).foregroundStyle(.secondary)
            }
        }.formStyle(.grouped)
    }
}
struct ExportView: View {
    let library: Library
    @State var scope: Export
    @State private var format = "json"
    @State private var busy = false
    @State private var errorText = ""
    @Environment(\.dismiss) var dismiss
    var complete: Bool { scope == .library || scope == .selected }
    var body: some View {
        VStack(alignment:.leading,spacing:18) {
            Text(tr("Export library","تصدير المكتبة")).font(.title2.bold())
            Picker(tr("Contents","المحتوى"),selection:$scope) {
                ForEach(Export.allCases.filter { $0 != .selected || !library.selected.isEmpty }) { item in
                    Text(item.label).tag(item)
                }
            }.onChange(of:scope) { _ in if !complete && format == "json" { format = "csv" } }
            Picker(tr("Format","التنسيق"),selection:$format) {
                if complete { Text(tr("JSON backup","نسخة JSON")).tag("json") }
                Text("CSV").tag("csv")
                Text("PDF").tag("pdf")
            }.pickerStyle(.segmented)
            if format == "json" {
                Text(tr("Includes files. Restoring a backup replaces the entire library.","تتضمن الملفات. تؤدي الاستعادة إلى استبدال المكتبة كاملة.")).foregroundStyle(.secondary)
            } else if format == "pdf" && complete {
                Text(tr("Book lists omit personal notes and purchase details.","تُستبعد الملاحظات الشخصية وبيانات الشراء من قوائم الكتب.")).foregroundStyle(.secondary)
            }
            HStack {
                Button(tr("Print…","طباعة…")) {
                    do { try library.printList(scope) } catch { errorText = error.localizedDescription }
                }
                Spacer()
                if busy { ProgressView().controlSize(.small) }
                Button(tr("Cancel","إلغاء")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(tr("Save…","حفظ…")) { save() }.keyboardShortcut(.defaultAction)
            }
        }.padding(24).frame(width:500).disabled(busy).errors($errorText).interactiveDismissDisabled(busy)
    }
    @MainActor func save() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [format == "json" ? .json : format == "csv" ? .commaSeparatedText : .pdf]
        panel.nameFieldStringValue = format == "json" ? Backup.uniqueURL(in:library.backups).lastPathComponent : scope.label + "." + format
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let overwrite = FileManager.default.fileExists(atPath:url.path)
        let c = library.data, media = library.media, ids = library.selected, kind = scope, type = format
        busy = true
        Task {
            defer { busy = false }
            do {
                try await Task.detached {
                    if type == "json" {
                        try Backup.write(kind == .selected ? c.subset(ids) : c,media:media,to:url,replace:overwrite)
                    } else {
                        let rows = type == "pdf" ? c.printRows(kind,selected:ids) : c.rows(kind,selected:ids)
                        let contents = type == "csv" ? Documents.csv(rows) : try Documents.pdf(rows,title:kind.label)
                        try contents.write(to:url,options:.atomic)
                    }
                }.value
                dismiss()
            } catch { errorText = error.localizedDescription }
        }
    }
}
