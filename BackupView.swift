import SwiftUI
import SwiftData
import UniformTypeIdentifiers

/// One document type for both exports, so the screen needs only one file exporter.
struct ExportDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json, .commaSeparatedText] }
    var data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

/// The backup file pickers. They're attached to the whole Settings screen, not to the Backup section: inside a
/// list, a picker can end up on a row that's gone by the time a file is picked, and then nothing happens.
@Observable
final class BackupPickers {
    var exporting = false
    var exportDoc = ExportDocument(data: Data())
    var exportType: UTType = .json
    var exportName = "GymLog-Backup"
    @ObservationIgnored var onExport: ((Result<URL, Error>) -> Void)?
}

extension View {
    /// Attach outside any List or Form section.
    func backupPickers(_ pickers: BackupPickers) -> some View { modifier(BackupPickersModifier(pickers: pickers)) }
}

private struct BackupPickersModifier: ViewModifier {
    @Bindable var pickers: BackupPickers

    func body(content: Content) -> some View {
        content
            .fileExporter(isPresented: $pickers.exporting, document: pickers.exportDoc, contentType: pickers.exportType,
                          defaultFilename: pickers.exportName) { result in
                pickers.onExport?(result)
            }
    }
}

/// "Backup & restore" section in Settings.
///
/// SwiftUI only reliably presents ONE .fileImporter and ONE .fileExporter per screen, so both pickers
/// share a single importer and both exports share a single exporter, held by BackupPickers.
struct BackupSection: View {
    private enum ImportMode { case folder, restore }
    private enum ExportKind { case backup, spreadsheet }

    @Environment(\.modelContext) private var context
    @Query private var sessions: [Session]
    @Query private var entries: [WeightEntry]
    @Query private var bodies: [BodyWeight]

    @State private var importMode: ImportMode = .folder
    /// The screen's file pickers (see BackupPickers).
    let pickers: BackupPickers
    @State private var pending: BackupFile?
    @State private var message: String?
    @State private var refresh = 0   // bumps the status text after a backup
    @State private var searching = false
    @State private var restoredCount = 0

    private var hasHistory: Bool { !sessions.isEmpty || !entries.isEmpty || !bodies.isEmpty }

    private static var stamp: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")   // the usual years, whatever calendar the phone uses
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: .now)
    }

    var body: some View {
        Section {
            // Shown in the list, not as a pop-up: a pop-up right after the file picker closes gets dropped by iOS.
            if let p = pending {
                VStack(alignment: .leading, spacing: 10) {
                    Label("Backup found", systemImage: "externaldrive.fill.badge.checkmark")
                        .font(.headline).foregroundStyle(.green)
                    Text("From \(p.exportedAt.formatted(date: .abbreviated, time: .shortened)): \(p.summary). Anything already in the app is kept; nothing gets duplicated.")
                        .font(.subheadline).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    // Same size, text only (the screen's label style would add an empty icon space to a Label).
                    HStack(spacing: 10) {
                        Button { withAnimation { pending = nil } } label: { Text("Cancel") }
                            .buttonStyle(SecondaryButtonStyle(height: 44))
                        Button { restore(p) } label: { Text("Restore") }
                            .buttonStyle(PrimaryButtonStyle(tint: .green, height: 44))
                    }
                }
                .padding(.vertical, 4)
            }

            if let note = message {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "info.circle.fill").foregroundStyle(.blue)
                    Text(note).font(.subheadline).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Button { withAnimation { message = nil } } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Dismiss")
                }
            }

            if !hasHistory {
                Button {
                    openImporter(.restore)
                } label: {
                    Label("Reinstalled? Restore your backup", systemImage: "arrow.counterclockwise.icloud")
                        .bold()
                }
            }

            if searching {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Looking for your backup… (downloading from iCloud if needed)")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            }

            autoBackupRows

            Button {
                export(.backup)
            } label: {
                Label("Export backup file", systemImage: "square.and.arrow.up")
            }

            Button {
                export(.spreadsheet)
            } label: {
                Label("Export spreadsheet (CSV)", systemImage: "tablecells")
            }

            if hasHistory {
                Button {
                    openImporter(.restore)
                } label: {
                    Label("Restore from backup or spreadsheet", systemImage: "arrow.counterclockwise")
                }
            }
        } header: {
            Text("Backup & restore")
        } footer: {
            Text("Auto-backup keeps one backup file in iCloud Drive up to date every time you log something, so it stays safe even if the app gets deleted. After reinstalling, choose Back up to my existing backup file and pick it: everything comes back and it keeps backing up there. You can also open a backup from the Files app with Share → Gym Log. Backups include your friends key, so restoring on a new phone keeps your friends; keep backup files private.")
        }
        .sensoryFeedback(.success, trigger: restoredCount)
        .animation(.default, value: pending == nil)
        .animation(.default, value: message)
    }

    private func restore(_ file: BackupFile) {
        do {
            message = try Backup.bringBack(file, into: context)
            restoredCount += 1
            refresh += 1
        } catch {
            message = "Restore failed: \(error.localizedDescription)"
        }
        withAnimation { pending = nil }
    }

    @ViewBuilder
    private var autoBackupRows: some View {
        let _ = refresh
        if let name = AutoBackup.folderName {
            VStack(alignment: .leading, spacing: 4) {
                Label("Auto-backup to \"\(name)\"", systemImage: "checkmark.icloud.fill")
                    .foregroundStyle(.green)
                if let err = AutoBackup.lastError {
                    Text(err).font(.caption).foregroundStyle(.red)
                } else if let last = AutoBackup.lastBackup {
                    Text("Last backup \(last.formatted(.relative(presentation: .named)))")
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    Text("Backs up the next time you log something.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Button {
                AutoBackup.run(context: context)
                refresh += 1
                message = AutoBackup.lastError ?? "Backed up."
            } label: {
                Label("Back up now", systemImage: "icloud.and.arrow.up")
            }
            Button {
                useExistingFile()
            } label: {
                Label("Use a different backup file", systemImage: "doc.badge.arrow.up")
            }
            Button(role: .destructive) {
                AutoBackup.clearFolder()
                refresh += 1
            } label: {
                Label("Turn off auto-backup", systemImage: "icloud.slash")
            }
        } else {
            Button {
                useExistingFile()
            } label: {
                Label("Back up to my existing backup file", systemImage: "doc.badge.arrow.up")
                    .bold()
            }
            Button {
                createFile()
            } label: {
                Label("Create a new backup file", systemImage: "icloud.and.arrow.up")
            }
            Button {
                openImporter(.folder)
            } label: {
                Label("Use a folder instead", systemImage: "folder")
            }
        }
    }

    /// Auto-backup into a GymLog-Backup.json picked in Files. What's in it is offered for restore first, and it's
    /// never replaced by a phone with less in it.
    private func useExistingFile() {
        message = nil
        pending = nil
        DocumentPicker.shared.pickBackupFileInPlace { url in
            guard let url else { return }
            do {
                try AutoBackup.setFile(url)
            } catch {
                message = "Couldn't use that file: \(error.localizedDescription)"
                return
            }
            refresh += 1
            searching = true
            Task {
                defer { searching = false }
                do {
                    let data = try await Backup.loadPicked(url)
                    pending = try Backup.read(data)
                    message = "Auto-backup now saves to \(url.lastPathComponent). Restore it below if this phone is missing anything, or tap Cancel."
                } catch {
                    message = "Auto-backup will save to \(url.lastPathComponent), but it couldn't be read: \(error.localizedDescription) It won't be replaced until it can be."
                }
            }
        }
    }

    /// A brand-new backup file saved where you choose in Files; auto-backup keeps it up to date.
    private func createFile() {
        message = nil
        pending = nil
        do {
            let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(Backup.fileName)
            try? FileManager.default.removeItem(at: tmp)
            try Backup.data(context: context).write(to: tmp)
            DocumentPicker.shared.save(tmp) { dest in
                guard let dest else { return }
                do {
                    try AutoBackup.setFile(dest)
                    AutoBackup.markVerified()   // it's this phone's own data
                    AutoBackup.run(context: context)
                    refresh += 1
                    message = AutoBackup.lastError ?? "Auto-backup is on. It keeps \(dest.lastPathComponent) in \"\(dest.deletingLastPathComponent().lastPathComponent)\" up to date."
                } catch {
                    message = "Saved the file, but couldn't set up auto-backup: \(error.localizedDescription)"
                }
            }
        } catch {
            message = "Couldn't make the backup file: \(error.localizedDescription)"
        }
    }

    // MARK: Actions

    private func openImporter(_ mode: ImportMode) {
        message = nil
        pending = nil
        importMode = mode
        switch mode {
        case .restore:
            DocumentPicker.shared.pickBackupFile { url in
                guard let url else { return }
                message = "Reading \(url.lastPathComponent)…"
                handleRestoreFile(.success(url))
            }
        case .folder:
            DocumentPicker.shared.pickFolder { url in
                guard let url else { return }
                handleFolder(.success(url))
            }
        }
    }

    private func export(_ kind: ExportKind) {
        do {
            switch kind {
            case .backup: pickers.exportDoc = ExportDocument(data: try Backup.data(context: context))
            case .spreadsheet: pickers.exportDoc = ExportDocument(data: Data(try Backup.csv(context: context).utf8))
            }
            pickers.exportType = kind == .backup ? .json : .commaSeparatedText
            pickers.exportName = kind == .backup ? "GymLog-Backup-\(Self.stamp)" : "GymLog-\(Self.stamp)"
            pickers.onExport = { result in
                switch result {
                case .success:
                    message = kind == .backup ? "Backup file saved." : "Spreadsheet saved."
                case .failure(let error):
                    if (error as? CocoaError)?.code == .userCancelled { return }
                    message = "Couldn't save the file: \(error.localizedDescription)"
                }
            }
            pickers.exporting = true
        } catch {
            message = "Couldn't make the file: \(error.localizedDescription)"
        }
    }

    private func handleFolder(_ result: Result<URL, Error>) {
        switch result {
        case .failure(let error):
            message = "Couldn't use that folder: \(error.localizedDescription)"
        case .success(let url):
            let folder = url.lastPathComponent
            searching = true
            message = nil
            Task {
                // Read straight from the folder just picked, before anything is saved there. A backup already in
                // it is offered for restore first (it merges, nothing is duplicated) and is never replaced.
                let found = await AutoBackup.readBackup(inFolder: url)
                searching = false
                do {
                    try AutoBackup.setFolder(url)
                } catch {
                    message = "Couldn't use that folder: \(error.localizedDescription)"
                    return
                }
                refresh += 1
                switch found {
                case .found(let data, let name):
                    if let file = try? Backup.read(data) {
                        pending = file
                        message = "Found \(name) in \"\(folder)\". Restore it below; auto-backup saves there afterwards."
                    } else {
                        message = "\(name) in \"\(folder)\" isn't a backup Gym Log can read, so it won't be replaced. Pick another folder or rename it."
                    }
                case .missing(let seen):
                    AutoBackup.run(context: context)
                    refresh += 1
                    message = AutoBackup.lastError
                        ?? "Auto-backup is on. There was no Gym Log backup in \"\(folder)\"\(seen.isEmpty ? "" : " (it has \(seen.count) other file\(seen.count == 1 ? "" : "s"))"), so it saves there from now on."
                case .failed(let why):
                    message = why + " Auto-backup won't save over it until it can be read."
                }
            }
        }
    }

    private func handleRestoreFile(_ result: Result<URL, Error>) {
        switch result {
        case .failure(let error):
            message = "Couldn't open that file: \(error.localizedDescription)"
        case .success(let url):
            searching = true
            Task {
                defer { searching = false }
                do {
                    // Waits for iCloud to download the file if the phone only has a placeholder.
                    let data = try await Backup.loadPicked(url)
                    if url.pathExtension.lowercased() == "json" || data.first == UInt8(ascii: "{") {
                        pending = try Backup.read(data)
                    } else {
                        pending = try Backup.readCSV(String(decoding: data, as: UTF8.self), context: context)
                    }
                    message = nil
                } catch {
                    message = error.localizedDescription
                }
            }
        }
    }
}

// MARK: - Opening a backup from the Files app

struct IncomingBackup: Identifiable {
    let id = UUID()
    let url: URL
}

extension Backup {
    /// Restores a backup someone picked, with what goes along with it. Returns what came back.
    @MainActor
    static func bringBack(_ file: BackupFile, into context: ModelContext) throws -> String {
        let message = try restore(file, into: context)
        try? context.save()
        // Now that this phone has everything, auto-backup (if it's set up here) can save again.
        AutoBackup.run(context: context)
        Task { await Reminders.allowRestored() }
        return message
    }

    /// iOS copies a file opened from another app into Documents/Inbox and leaves it there for good. This one has been
    /// read; anything a day old was too, by a version that didn't clear up.
    static func clearInbox(after url: URL, in documents: URL? = nil) {
        let fm = FileManager.default
        guard let folder = (documents ?? fm.urls(for: .documentDirectory, in: .userDomainMask).first)?
            .appendingPathComponent("Inbox", isDirectory: true).resolvingSymlinksInPath() else { return }
        let read = url.resolvingSymlinksInPath()
        guard read.deletingLastPathComponent().path == folder.path else { return }
        try? fm.removeItem(at: read)
        for file in (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.creationDateKey])) ?? [] {
            let made = (try? file.resourceValues(forKeys: [.creationDateKey]))?.creationDate ?? .now
            if made < .now.addingTimeInterval(-24 * 3600) { try? fm.removeItem(at: file) }
        }
    }
}

/// Shown when a backup is opened in Gym Log from the Files app (Share → Gym Log): what's in it, and Restore.
struct BackupImportSheet: View {
    /// Shows it over whatever is open. SwiftUI has one sheet at a time for the whole app, so with Settings open (where it
    /// says to open a backup this way) nothing happened until that was closed. False when nothing is open.
    @MainActor
    static func showOverSheet(_ url: URL, onRestored: @escaping () -> Void) -> Bool {
        guard let top = DocumentPicker.topController(), top.presentingViewController != nil else { return false }
        weak var sheet: UIViewController?
        let view = BackupImportSheet(url: url, onRestored: onRestored) { sheet?.dismiss(animated: true) }
            .modelContainer(AppDatabase.shared.container)
            .tint(Theme.named(UserDefaults.standard.string(forKey: ThemeSettings.key) ?? "").accent)
        let host = UIHostingController(rootView: view)
        host.sheetPresentationController?.detents = [.custom { $0.maximumDetentValue * Self.height }, .large()]
        sheet = host
        top.present(host, animated: true)
        return true
    }

    /// Of the screen: at half, the button covers the end of what's in the backup.
    private static let height = 0.68

    let url: URL
    var onRestored: () -> Void = {}
    /// Closes it, when it isn't SwiftUI that opened it.
    var close: (() -> Void)?
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var file: BackupFile?
    @State private var error: String?
    @State private var done: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    Image(systemName: done != nil ? "checkmark.icloud.fill" : "arrow.counterclockwise.icloud.fill")
                        .font(.system(size: 30, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 68, height: 68)
                        .background((done != nil ? Color.green : Color.blue).gradient,
                                    in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                        .contentTransition(.symbolEffect(.replace))
                    if let done {
                        Text("Everything's back").font(.title2.bold())
                        Text(done).font(.body).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    } else if let file {
                        Text("Restore this backup?").font(.title2.bold())
                        VStack(alignment: .leading, spacing: 6) {
                            Text("From \(file.exportedAt.formatted(date: .abbreviated, time: .shortened))")
                                .font(.headline)
                            Text(file.summary.prefix(1).uppercased() + file.summary.dropFirst())
                                .font(.subheadline).foregroundStyle(.secondary)
                            Text("Anything already in the app is kept; nothing gets duplicated.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .card()
                    } else if let error {
                        Text("Couldn't read that file").font(.title2.bold())
                        Text(error).font(.body).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    } else {
                        ProgressView("Reading \(url.lastPathComponent)…")
                    }
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity)
            }
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 10) {
                    if done != nil || error != nil {
                        Button { leave() } label: { Text(done == nil ? "Close" : close == nil ? "Open Gym Log" : "Done") }
                            .buttonStyle(PrimaryButtonStyle())
                    } else if let file {
                        Button { restore(file) } label: { Text("Restore") }
                            .buttonStyle(PrimaryButtonStyle(tint: .green))
                        Button("Cancel") { leave() }
                            .font(.subheadline.weight(.semibold))
                            .frame(height: 36)
                    }
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 8)
            }
            .background(Design.canvas.ignoresSafeArea())
            .navigationTitle("Gym Log backup")
            .navigationBarTitleDisplayMode(.inline)
            .task { await load() }
            .sensoryFeedback(.success, trigger: done != nil)
        }
        .presentationDetents([.fraction(Self.height), .large])
    }

    private func leave() {
        if let close { close() } else { dismiss() }
    }

    private func load() async {
        // Once: the file is gone after that.
        guard file == nil, error == nil, done == nil else { return }
        do {
            let data = try await Backup.loadPicked(url)
            Backup.clearInbox(after: url)
            if url.pathExtension.lowercased() == "json" || data.first == UInt8(ascii: "{") {
                file = try Backup.read(data)
            } else {
                file = try Backup.readCSV(String(decoding: data, as: UTF8.self), context: context)
            }
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func restore(_ f: BackupFile) {
        do {
            let message = try Backup.bringBack(f, into: context)
            withAnimation { done = message }
            onRestored()
        } catch {
            self.error = "Restore failed: \(error.localizedDescription)"
        }
    }
}

// MARK: - The iOS document picker, presented directly

/// Opens the iOS document picker from whatever screen is showing. Used for restoring instead of SwiftUI's
/// file importer, which on some screens never handed back the picked file. Files come back as a downloaded copy
/// (like Share → Gym Log), so there's no iCloud placeholder or file-permission step to go wrong.
@MainActor
final class DocumentPicker: NSObject, UIDocumentPickerDelegate {
    static let shared = DocumentPicker()
    private var completion: ((URL?) -> Void)?

    /// A backup file or spreadsheet, copied into the app.
    static let backupFileTypes: [UTType] = [.json, .commaSeparatedText, .plainText, .data]

    func pickBackupFile(_ done: @escaping (URL?) -> Void) {
        present(UIDocumentPickerViewController(forOpeningContentTypes: Self.backupFileTypes, asCopy: true), done)
    }

    /// The backup file itself, not a copy, so auto-backup can keep writing to it.
    func pickBackupFileInPlace(_ done: @escaping (URL?) -> Void) {
        present(UIDocumentPickerViewController(forOpeningContentTypes: [.json], asCopy: false), done)
    }

    /// Saves a new file where you choose in Files (tap Move/Save); hands back where it ended up.
    func save(_ file: URL, _ done: @escaping (URL?) -> Void) {
        present(UIDocumentPickerViewController(forExporting: [file], asCopy: false), done)
    }

    /// A folder (for auto-backup); go into it and tap Open.
    func pickFolder(_ done: @escaping (URL?) -> Void) {
        present(UIDocumentPickerViewController(forOpeningContentTypes: [.folder], asCopy: false), done)
    }

    private func present(_ picker: UIDocumentPickerViewController, _ done: @escaping (URL?) -> Void) {
        guard let top = Self.topController() else { done(nil); return }
        completion = done
        picker.delegate = self
        picker.allowsMultipleSelection = false
        top.present(picker, animated: true)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        finish(urls.first)
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        finish(nil)
    }

    private func finish(_ url: URL?) {
        let done = completion
        completion = nil
        // Let the picker finish closing before the screen changes.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { done?(url) }
    }

    /// The screen on top: the app's root, or the sheet showing over it.
    static func topController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let windows = scenes.flatMap(\.windows)
        let window = windows.first { $0.isKeyWindow } ?? windows.first { !$0.isHidden }
        var top = window?.rootViewController
        while let next = top?.presentedViewController, !next.isBeingDismissed { top = next }
        return top
    }
}
