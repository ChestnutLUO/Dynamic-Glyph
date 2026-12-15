import Foundation
import Combine
import CoreData
import GlyphRecognition
import UIKit

/// Hack results for the app's pages: this run's, in memory, merged with the
/// saved ones. A hack is saved once it closes, and only while keeping is on;
/// one still in progress is shown but not saved.
@MainActor
final class HackResults: ObservableObject {
    /// Newest first. Includes saved results even while reading is off.
    @Published private(set) var records: [HackResultRecord] = []
    /// Drop groups no Glyph hack claimed, newest first, saved like results.
    @Published private(set) var drops: [GearDropRecord] = []
    /// Already localized; nil while saving works.
    @Published private(set) var problem: String?
    /// What iCloud last reported; nil while sync is off.
    @Published private(set) var syncState: ICloudSyncState?

    /// Read at each Start: a running session keeps the choice it began with.
    @Published var readsResults: Bool {
        didSet { preferences.readsHackResults = readsResults }
    }
    @Published var keepsResults: Bool {
        didSet { preferences.keepsHackResults = keepsResults }
    }
    /// Whether kept results older than 90 days, and those beyond 1,000 of
    /// each kind, are deleted. Changed through `setLimits`.
    @Published private(set) var limitsAge: Bool
    @Published private(set) var limitsCount: Bool
    /// The tester switch. Capture also needs session logs and result reading.
    @Published var readsGear: Bool {
        didSet { preferences.readsGearDrops = readsGear }
    }
    @Published var savesGearPictures: Bool {
        didSet { preferences.savesGearPictures = savesGearPictures }
    }
    /// Applies at once: the store reopens with or without iCloud.
    @Published var syncsWithICloud: Bool {
        didSet {
            guard syncsWithICloud != oldValue else { return }
            preferences.syncsHackResults = syncsWithICloud
            reopenStore()
        }
    }

    /// New results will leave this iPhone: read, saved, and synced to the
    /// player's iCloud. What the Start page tells the player. Without Glyph
    /// assistance the item panels are read whatever the result switch says.
    func uploadsResults(assistsGlyphs: Bool) -> Bool {
        (readsResults || !assistsGlyphs) && keepsResults && syncsWithICloud
    }

    /// Changes whenever `records` or `drops` are set again: a save, delete,
    /// clear, new gear, a sync from another iPhone or a reopened store. Pages
    /// that derive from both redo their work only when it moves.
    private(set) var revision = 0

    var latest: HackResultRecord? { records.first }
    /// What the store holds, without this run's unsaved hacks: the facts the
    /// tips and the review prompt count.
    var savedRecords: [HackResultRecord] { saved }
    var retention: HackResultStore.Retention { .init(limitsAge: limitsAge, limitsCount: limitsCount) }
    /// What Statistics needs to know whether the oldest day kept is whole.
    var keeping: StatisticsHistory.Keeping {
        .init(retention: retention, trimmed: preferences.resultsTrimmedThrough)
    }

    private let preferences: AppPreferences
    private var store: HackResultStore? {
        didSet { configureStore() }
    }
    /// Opens the store again, syncing or not; nil where it can't be reopened.
    private let reopen: (@MainActor (Bool) -> (store: HackResultStore?, error: Error?))?
    private var remoteChanges: AnyCancellable?
    private var timeChanges: AnyCancellable?
    private var syncEvents: AnyCancellable?
    private var syncMonitor = ICloudSyncMonitor()
    private let now: () -> Date
    /// Capture session numbers restart at launch; this keeps saved keys unique.
    private let launchID = UUID()
    private var log = HackResultLog()
    private var dates: [String: Date] = [:]
    /// The UTC offset when each hack was first seen, which goes with its
    /// date: a later summary can come from after a time change.
    private var offsets: [String: Int] = [:]
    private var saved: [HackResultRecord] = [] {
        didSet { savedRevision += 1 }
    }
    /// Counts changes to what the store holds, which is all the widget shows.
    private var savedRevision = 0
    private var publishedRevision: Int?
    private var publishedDay: Date?
    /// Nil where nothing feeds a widget, as in tests.
    private let widget: SummaryWidgetPublisher?
    /// A closed hack is immutable. Keep its identity beyond Clear and the
    /// bounded memory log so retirement or late callbacks cannot restore it
    /// or apply a later persistence choice to it.
    private var closedKeys: Set<String> = []
    /// This run's hacks that reached the store. Once saved, the store decides
    /// whether one is shown: pruned, or deleted on another iPhone, it is gone.
    private var persistedKeys: Set<String> = []
    /// This run's gear, by result key. Kept apart from the result: a closed
    /// result is immutable, and gear arrives seconds to minutes after it.
    private var gear: [String: HackGearAttachment] = [:]
    /// Gear for these hacks is ignored: it arrived once already, or its
    /// result was cleared. Late OCR cannot bring either back.
    private var closedGearKeys: Set<String> = []
    /// Hacks whose gear came before its portal level, which is still read.
    /// In memory only: after a relaunch a level that never came is missing,
    /// as when its read fails.
    private var awaitedLevels: Set<String> = []
    /// Hacks whose level update has come, so a late `awaited` is ignored.
    private var settledLevels: Set<String> = []
    /// A level that came before its gear, written onto the gear when it comes.
    private var earlyLevels: [String: PortalLevelEstimate] = [:]
    private var savedDrops: [GearDropRecord] = [] {
        didSet { savedRevision += 1 }
    }
    /// This run's drops that weren't saved, newest first, bounded like the log.
    private var unsavedDrops: [GearDropRecord] = []
    /// A drop arrives once; one cleared or already received is ignored.
    private var closedDropKeys: Set<String> = []

    /// `store` is nil when saving is impossible; `storageError` says why.
    init(preferences: AppPreferences = AppPreferences(), store: HackResultStore?, storageError: Error? = nil,
         reopen: (@MainActor (Bool) -> (store: HackResultStore?, error: Error?))? = nil,
         widget: SummaryWidgetPublisher? = nil, now: @escaping () -> Date = Date.init) {
        self.preferences = preferences
        self.store = store
        self.widget = widget
        self.reopen = reopen
        self.now = now
        readsResults = preferences.readsHackResults
        keepsResults = preferences.keepsHackResults
        limitsAge = preferences.limitsResultAge
        limitsCount = preferences.limitsResultCount
        readsGear = preferences.readsGearDrops
        savesGearPictures = preferences.savesGearPictures
        syncsWithICloud = preferences.syncsHackResults
        if let storageError { problem = Self.unavailable(storageError) }
        configureStore()
        do {
            try store?.prune(now: now())
            saved = try store?.records() ?? []
            savedDrops = try store?.drops() ?? []
        } catch {
            report(error)
        }
        rebuild()
        // Results synced from the player's other iPhones arrive here.
        remoteChanges = NotificationCenter.default.publisher(for: .NSPersistentStoreRemoteChange)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] note in MainActor.assumeIsolated { self?.storeChanged(note) } }
        // A new time zone, or the clock set, moves every day's midnight: the
        // widget's days are cut again and every Summary widget reloaded.
        timeChanges = NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange)
            .merge(with: NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification))
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.timeChanged() } }
        if syncsWithICloud { syncState = syncMonitor.state }
        // This app has one iCloud store, so every event is this store's.
        syncEvents = NotificationCenter.default.publisher(for: NSPersistentCloudKitContainer.eventChangedNotification)
            .compactMap { $0.userInfo?[NSPersistentCloudKitContainer.eventNotificationUserInfoKey]
                as? NSPersistentCloudKitContainer.Event }
            .receive(on: DispatchQueue.main)
            .sink { [weak self] event in
                MainActor.assumeIsolated {
                    self?.receiveSyncEvent(id: event.identifier, type: event.type, endDate: event.endDate,
                                           succeeded: event.succeeded, error: event.error)
                }
            }
    }

    /// One store sync event starting or ending. Events from a store closed by
    /// turning sync off are ignored, and so is how a closed store's steps end.
    func receiveSyncEvent(id: UUID, type: NSPersistentCloudKitContainer.EventType, endDate: Date?,
                          succeeded: Bool, error: Error?) {
        guard syncsWithICloud else { return }
        syncMonitor.receive(id: id, type: type, endDate: endDate, succeeded: succeeded, error: error)
        syncState = syncMonitor.state
    }

    /// Pull to refresh: rereads the saved results once any running sync step
    /// ends, or `timeout` passes. CloudKit has no call that asks for a sync,
    /// and the store stays open: closing it cancels the steps in flight and
    /// sets its mirroring up again. The store imports by itself when it opens
    /// and when iCloud pushes another iPhone's changes.
    func refresh(timeout: Duration = .seconds(20)) async {
        let clock = ContinuousClock(), deadline = clock.now.advanced(by: timeout)
        while syncsWithICloud, syncMonitor.isSyncing, clock.now < deadline, !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(200))
        }
        reload()
    }

    func receive(_ summary: HackResultSummary) {
        let key = storageKey(summary)
        guard !closedKeys.contains(key) else { return }
        if summary.isClosed { closedKeys.insert(key) }
        var summary = summary
        if dates[key] == nil { offsets[key] = summary.origin?.utcOffsetMinutes }
        // Language and build come from the latest summary, which may have
        // seen the game's language confirmed.
        summary.origin?.utcOffsetMinutes = offsets[key]
        let date = dates[key] ?? now()
        dates[key] = date
        log.record(summary)
        if summary.isClosed, keepsResults, let store {
            do {
                let removedOthers = try store.save(summary, key: key, date: date, now: now())
                persistedKeys.insert(key)
                // Gear that arrived first is saved with the result that owns it.
                if let attachment = gear[key] { try store.saveGear(attachment, key: key, date: date) }
                if removedOthers { try readSaved(from: store) } else { try refreshSaved(hack: key, from: store) }
            } catch {
                report(error)
            }
        }
        rebuild()
    }

    /// Gear for one hack. It follows the choice its result made: saved when
    /// the result was saved, kept until the app closes otherwise.
    func receiveGear(_ attachment: HackGearAttachment) {
        let key = "\(launchID.uuidString)/\(attachment.runKey)"
        guard closedGearKeys.insert(key).inserted else { return }
        var attachment = attachment
        if attachment.portalLevel == nil, let level = earlyLevels.removeValue(forKey: key) {
            attachment.portalLevel = level
        }
        gear[key] = attachment
        if let store, saved.contains(where: { $0.id == key }) {
            do {
                try store.saveGear(attachment, key: key, date: dates[key] ?? now())
                try refreshSaved(hack: key, from: store)
            } catch {
                report(error)
            }
        }
        rebuild()
    }

    /// A hack's portal level that follows its gear. The level is written
    /// onto the gear this run received, saved or not, in place: the same
    /// record, its items, flags and date as they were. Nothing is written for
    /// gear that was cleared or deleted, nor over a level the gear already
    /// has; capture having stopped doesn't matter.
    func receiveGearLevel(_ update: HackGearLevelUpdate) {
        let key = "\(launchID.uuidString)/\(update.runKey)"
        // Gear here, or still to come: not cleared or deleted.
        let gearExpected = gear[key] != nil || !closedGearKeys.contains(key)
        switch update.state {
        case .awaited:
            guard gearExpected, !settledLevels.contains(key) else { return }
            awaitedLevels.insert(key)
        case .read(let level):
            settledLevels.insert(key)
            awaitedLevels.remove(key)
            if let level, gearExpected {
                if gear[key] == nil { earlyLevels[key] = level } else { writeLevel(level, key: key) }
            }
        }
        rebuild()
    }

    private func writeLevel(_ level: PortalLevelEstimate, key: String) {
        guard var attachment = gear[key], attachment.portalLevel == nil,
              saved.first(where: { $0.id == key })?.gear?.portalLevel == nil else { return }
        attachment.portalLevel = level
        gear[key] = attachment
        // `saveGear` writes only for a saved result, so it can't bring back a
        // hack deleted meanwhile, here or on another iPhone.
        guard let store, saved.contains(where: { $0.id == key }) else { return }
        do {
            try store.saveGear(attachment, key: key, date: dates[key] ?? now())
            try refreshSaved(hack: key, from: store)
        } catch {
            report(error)
        }
    }

    /// A drop group no Glyph hack claimed. Saved at once while keeping is on:
    /// a group is closed when it arrives.
    func receiveDrop(_ drop: GearDrop) {
        let key = "\(launchID.uuidString)/\(drop.runKey)"
        guard closedDropKeys.insert(key).inserted else { return }
        let record = GearDropRecord(id: key, date: now(), drop: drop)
        if keepsResults, let store {
            do {
                if try store.saveDrop(drop, key: key, date: record.date, now: now()) {
                    try readSaved(from: store)
                } else {
                    try refreshSaved(drop: key, from: store)
                }
                rebuild()
                return
            } catch {
                report(error)
            }
        }
        unsavedDrops.insert(record, at: 0)
        if unsavedDrops.count > HackResultLog().limit { unsavedDrops.removeLast(unsavedDrops.count - HackResultLog().limit) }
        rebuild()
    }

    /// Removes saved results and drops and this run's finished ones. A hack
    /// still in progress stays, so it can still be completed.
    func clear() {
        do {
            try store?.clear()
            saved = []
            savedDrops = []
        } catch {
            report(error)
        }
        unsavedDrops = []
        let open = log.entries.filter { !$0.isClosed }
        log = HackResultLog()
        for summary in open.reversed() { log.record(summary) }
        // Gear for a cleared hack must not reappear when its reading arrives.
        let openKeys = Set(open.map(storageKey))
        closedGearKeys.formUnion(closedKeys)
        gear = gear.filter { openKeys.contains($0.key) }
        awaitedLevels.formIntersection(openKeys)
        earlyLevels = earlyLevels.filter { openKeys.contains($0.key) }
        rebuild()
    }

    /// Deletes the chosen hacks, with their gear, and drops, by record id. A
    /// hack still in progress is kept whatever is asked, as Clear keeps it.
    /// The page changes only once the store has deleted every saved one; on
    /// failure nothing changes and the error says why. A deleted hack or
    /// drop delivered again, or gear read late for it, stays deleted.
    func delete(hacks: Set<String>, drops: Set<String>) throws {
        let open = Set(log.entries.filter { !$0.isClosed }.map(storageKey))
        let hackKeys = hacks.subtracting(open)
        guard !hackKeys.isEmpty || !drops.isEmpty else { return }
        if let store {
            try store.delete(resultKeys: hackKeys, dropKeys: drops)
        } else if saved.contains(where: { hackKeys.contains($0.id) })
                    || savedDrops.contains(where: { drops.contains($0.id) }) {
            // Shown from a store that has since failed to reopen.
            throw DeletionError.storeUnavailable
        }
        saved.removeAll { hackKeys.contains($0.id) }
        savedDrops.removeAll { drops.contains($0.id) }
        unsavedDrops.removeAll { drops.contains($0.id) }
        closedKeys.formUnion(hackKeys)
        closedGearKeys.formUnion(hackKeys)
        closedDropKeys.formUnion(drops)
        gear = gear.filter { !hackKeys.contains($0.key) }
        awaitedLevels.subtract(hackKeys)
        earlyLevels = earlyLevels.filter { !hackKeys.contains($0.key) }
        // rebuild() shows this run's unsaved hacks from the log.
        let kept = log.entries.filter { !hackKeys.contains(storageKey($0)) }
        log = HackResultLog()
        for summary in kept.reversed() { log.record(summary) }
        rebuild()
    }

    enum DeletionError: LocalizedError {
        case storeUnavailable
        var errorDescription: String? {
            String(localized: "Saved results can't be reached on this iPhone right now.",
                   comment: "Statistics page: deleting selected history failed because the results store couldn't be opened.")
        }
    }

    /// Turns the 90-day or the 1,000 limit on or off, at once. Turning one on
    /// deletes now what it no longer allows, also from iCloud and the
    /// player's other iPhones while sync is on: ask first (`wouldRemove`).
    /// The store is read again only when that deleted something.
    func setLimits(age: Bool, count: Bool) {
        guard age != limitsAge || count != limitsCount else { return }
        let tightens = (age && !limitsAge) || (count && !limitsCount)
        limitsAge = age
        limitsCount = count
        preferences.limitsResultAge = age
        preferences.limitsResultCount = count
        store?.retention = retention
        // Relaxing a limit removes nothing, so what was read stays right and
        // a long history isn't read again on the main thread.
        guard tightens, let store else { return }
        do {
            if try store.prune(now: now()) { reload() }
        } catch {
            report(error)
            reload()
        }
    }

    /// Whether `retention` would delete a saved hack or drop now.
    func wouldRemove(under retention: HackResultStore.Retention) -> Bool {
        let date = now()
        func removes(_ dates: [Date]) -> Bool {
            retention.maximumCount.map { dates.count > $0 } == true
                || dates.contains { retention.isTooOld($0, now: date) }
        }
        return removes(saved.map(\.date)) || removes(savedDrops.map(\.date))
    }

    /// The store prunes by the player's limits, and its trims are kept for
    /// Statistics.
    private func configureStore() {
        store?.retention = retention
        store?.onTrim = { [preferences] trim in
            preferences.resultsTrimmedThrough = preferences.resultsTrimmedThrough.merged(with: trim)
        }
    }

    /// Only the saved records change: this run's results, and every choice
    /// made about them, stay as they are.
    private func reopenStore() {
        syncMonitor.storeClosed()
        syncState = syncsWithICloud ? syncMonitor.state : nil
        guard let reopen else { return }
        // Release the old container before opening the same file again.
        store = nil
        let opened = reopen(syncsWithICloud)
        store = opened.store
        problem = opened.error.map(Self.unavailable)
        reload()
    }

    /// Both collections: saving either prunes both, by age and by count.
    private func readSaved(from store: HackResultStore) throws {
        saved = try store.records()
        savedDrops = try store.drops()
    }

    /// After a write that removed nothing else: the store's copy of one hack
    /// or drop takes its place, newest first, so a long history kept isn't
    /// read again in full after every hack.
    private func refreshSaved(hack key: String, from store: HackResultStore) throws {
        saved = Self.replacing(key, with: try store.record(key: key), in: saved, date: \.date)
    }

    private func refreshSaved(drop key: String, from store: HackResultStore) throws {
        savedDrops = Self.replacing(key, with: try store.drop(key: key), in: savedDrops, date: \.date)
    }

    private static func replacing<Record: Identifiable>(_ key: Record.ID, with record: Record?, in records: [Record],
                                                        date: KeyPath<Record, Date>) -> [Record] {
        var records = records
        records.removeAll { $0.id == key }
        if let record {
            let index = records.firstIndex { $0[keyPath: date] < record[keyPath: date] } ?? records.endIndex
            records.insert(record, at: index)
        }
        return records
    }

    /// Every Core Data store in the app posts remote changes, TipKit's
    /// datastore too; only this store's bring new results. Checked against
    /// the store open now, so it follows `reopenStore()`.
    private func storeChanged(_ notification: Notification) {
        guard let store, store.isOwnRemoteChange(notification) else { return }
        reload()
    }

    private func reload() {
        guard let store else { return }
        do {
            try readSaved(from: store)
        } catch {
            report(error)
        }
        rebuild()
    }

    private static func unavailable(_ error: Error) -> String {
        String(localized: "Results can't be saved on this iPhone right now (\(error.localizedDescription)). They're kept until the app closes.",
               comment: "Hack results page. The placeholder is the system's error message.")
    }

    private func storageKey(_ summary: HackResultSummary) -> String {
        "\(launchID.uuidString)/\(summary.runKey)"
    }

    private func report(_ error: Error) {
        problem = String(localized: "Saving results failed: \(error.localizedDescription)",
                         comment: "Hack results page. The placeholder is the system's error message.")
    }

    private func rebuild() {
        let savedKeys = Set(saved.map(\.id))
        let unsaved = log.entries.compactMap { summary -> HackResultRecord? in
            let key = storageKey(summary)
            guard !savedKeys.contains(key), !persistedKeys.contains(key) else { return nil }
            return HackResultRecord(id: key, date: dates[key] ?? now(), summary: summary, gear: gear[key],
                                    portalLevelAwaited: awaitedLevels.contains(key))
        }
        let stored = saved.map { record -> HackResultRecord in
            var record = record
            record.gear = record.gear ?? gear[record.id]
            record.portalLevelAwaited = awaitedLevels.contains(record.id)
            return record
        }
        records = (unsaved + stored).sorted { $0.date > $1.date }
        let savedDropKeys = Set(savedDrops.map(\.id))
        drops = (unsavedDrops.filter { !savedDropKeys.contains($0.id) } + savedDrops).sorted { $0.date > $1.date }
        revision += 1
        publishWidget()
    }

    /// The time zone or clock changed: the summary is written and the
    /// widgets reloaded again even if its bytes are the same.
    func timeChanged() {
        NSTimeZone.resetSystemTimeZone()
        publishedDay = nil
        publishedRevision = nil
        publishWidget(force: true)
    }

    /// Hands the widget what the store now holds: after a save, delete,
    /// clear or prune, a sync from another iPhone, a reopened store, and at
    /// launch. This run's unsaved hacks stay out, since the widget outlives
    /// the run. With no store nothing is written: nothing saved can have
    /// changed, and the last summary is still what was saved.
    private func publishWidget(force: Bool = false) {
        guard let widget, store != nil else { return }
        let now = now(), day = Calendar.current.startOfDay(for: now)
        guard savedRevision != publishedRevision || day != publishedDay else { return }
        publishedRevision = savedRevision
        publishedDay = day
        widget.publish(StatisticsWidgetSummary(records: saved, drops: savedDrops, now: now), force: force)
    }
}
