import Observation
import SwiftData
import SwiftUI

/// The app's database: one, shared, so the Apple Watch bridge can save sets and water too.
///
/// When the saved data can't be opened (it's damaged, or the phone is out of space) the app used to close at every launch,
/// and deleting it, data and all, was the only way out. Now it opens on a screen that says so. Until then it has an empty
/// database in memory, with nobody in it, which the Watch bridge and the background refresh leave alone.
@Observable
final class AppDatabase {
    static let shared: AppDatabase = {
        #if DEBUG
        if let file = FakeDatabase.damaged() { return AppDatabase(file: file) }
        #endif
        return AppDatabase()
    }()

    private(set) var container: ModelContainer
    /// Why the saved data couldn't be opened; nil when it's fine.
    private(set) var problem: String?

    /// Where the saved data is; tests use their own.
    @ObservationIgnored private let file: URL?

    init(file: URL? = nil) {
        self.file = file
        do {
            container = try Self.open(file)
        } catch {
            container = Self.empty()
            problem = Self.describe(error)
        }
    }

    /// Opens it again: after a restart the data can't be read until the iPhone is unlocked for the first time, and space
    /// may have been freed since.
    func retry() {
        guard problem != nil else { return }
        do {
            container = try Self.open(file)
            problem = nil
        } catch {
            problem = Self.describe(error)
        }
    }

    /// Moves the data that can't be opened aside (it's kept, in a folder next to the new one) and starts with an empty app.
    /// Puts it back when a new one can't be opened either: then the data isn't what's wrong.
    func startFresh() {
        guard problem != nil else { return }
        let store = file ?? ModelConfiguration().url
        let folder = store.deletingLastPathComponent(), fm = FileManager.default
        let aside = folder.appendingPathComponent("Unopened data \(Int(Date.now.timeIntervalSince1970))", isDirectory: true)
        let name = store.lastPathComponent
        // The database, its two helper files, and the folder with meal photos.
        let parts = [name, name + "-wal", name + "-shm", ".\(store.deletingPathExtension().lastPathComponent)_SUPPORT"]
            .filter { fm.fileExists(atPath: folder.appendingPathComponent($0).path) }
        func move(from: URL, to: URL) -> Bool {
            var fine = true
            for part in parts where fm.fileExists(atPath: from.appendingPathComponent(part).path) {
                let there = to.appendingPathComponent(part)
                // Only when putting things back: what the new, empty app just made.
                try? fm.removeItem(at: there)
                if (try? fm.moveItem(at: from.appendingPathComponent(part), to: there)) == nil { fine = false }
            }
            return fine
        }
        do {
            try fm.createDirectory(at: aside, withIntermediateDirectories: true)
            guard move(from: folder, to: aside) else { throw CocoaError(.fileWriteUnknown) }
            container = try Self.open(file)
            problem = nil
            // The backup already in the folder is fuller than the app now is, and must not be replaced by it.
            AutoBackup.unverify()
        } catch {
            _ = move(from: aside, to: folder)
            problem = Self.describe(error)
        }
    }

    private static func open(_ file: URL?) throws -> ModelContainer {
        if let file {
            return try ModelContainer(for: Person.self, Session.self, WeightEntry.self, BodyWeight.self, SetEntry.self,
                                      FoodEntry.self, WaterEntry.self, configurations: ModelConfiguration(url: file))
        }
        // The app's own, where it has always been. On a new iPhone its folder isn't there yet: Core Data would fail first,
        // write pages of errors to iOS's log, and make the folder itself.
        try? FileManager.default.createDirectory(at: ModelConfiguration().url.deletingLastPathComponent(), withIntermediateDirectories: true)
        return try ModelContainer(for: Person.self, Session.self, WeightEntry.self, BodyWeight.self,
                                  SetEntry.self, FoodEntry.self, WaterEntry.self)
    }

    private static func empty() -> ModelContainer {
        do {
            return try ModelContainer(for: Person.self, Session.self, WeightEntry.self, BodyWeight.self, SetEntry.self,
                                      FoodEntry.self, WaterEntry.self,
                                      configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        } catch {
            fatalError("Couldn't open even an empty Gym Log database: \(error)")
        }
    }

    private static func describe(_ error: Error) -> String {
        let e = error as NSError
        return "\(e.localizedDescription) (\(e.domain) \(e.code))"
    }
}

/// Shown in place of the app while its data can't be opened.
struct DatabaseProblemView: View {
    let problem: String
    @Environment(\.scenePhase) private var scenePhase
    @State private var confirming = false
    @State private var tries = 0

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                Image(systemName: "externaldrive.badge.exclamationmark")
                    .font(.system(size: 52, weight: .semibold))
                    .foregroundStyle(.orange)
                    .padding(.top, 60)
                    .accessibilityHidden(true)
                Text("Gym Log can't open your data").font(.title2.bold())
                Text("Nothing was deleted: it's still on this iPhone. Restart the iPhone, or free up some storage if it's full, then try again.")
                    .foregroundStyle(.secondary)
                Button("Try again") {
                    tries += 1
                    AppDatabase.shared.retry()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                Button("Start fresh", role: .destructive) { confirming = true }
                    .padding(.top, 4)
                Text(problem)
                    .font(.caption).foregroundStyle(.tertiary)
                    .textSelection(.enabled)
                    .padding(.top, 20)
            }
            .multilineTextAlignment(.center)
            .padding(.horizontal, 28)
            .frame(maxWidth: .infinity)
        }
        .sensoryFeedback(.error, trigger: tries)
        // The app may have been started in the background before the iPhone was unlocked.
        .onChange(of: scenePhase, initial: true) { _, phase in if phase == .active { AppDatabase.shared.retry() } }
        .confirmationDialog("Start with an empty app?", isPresented: $confirming, titleVisibility: .visible) {
            Button("Start fresh", role: .destructive) { AppDatabase.shared.startFresh() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The data that can't be opened is kept on this iPhone, but the app starts empty. If you have a backup, restore it next: your profile picture → Settings → Backup & restore.")
        }
    }
}
