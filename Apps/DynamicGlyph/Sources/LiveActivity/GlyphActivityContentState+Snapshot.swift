import Foundation
import GlyphRecognition

extension GlyphActivityContentState {
    /// The one place a tile becomes a payload slot, so the row and the guidance
    /// window cannot end up describing the same slot differently.
    static func slot(_ style: TileStyle, table: GlyphTable?) -> Slot {
        switch style {
        case .confirmed(let id):
            return Slot(provenance: .observed, name: id.name, shape: table?.path(for: id)?.encoded)
        case .observing(let id):
            return Slot(provenance: .observing, name: id.name, shape: table?.path(for: id)?.encoded)
        case .inferred(let id):
            return Slot(provenance: .uncertain, name: id.name, shape: table?.path(for: id)?.encoded)
        case .predicted(let id):
            return Slot(provenance: .predicted, name: id.name, shape: table?.path(for: id)?.encoded)
        case .alternatives(let count):
            return Slot(provenance: .predicted,
                        name: String(localized: "\(count) options",
                                     comment: "Island slot caption: this many Glyphs could still fill the slot."),
                        shape: nil)
        case .uncertain: return Slot(provenance: .uncertain, name: nil, shape: nil)
        case .missing: return Slot(provenance: .missing, name: nil, shape: nil)
        case .pending: return Slot(provenance: .pending, name: nil, shape: nil)
        }
    }

    /// Built from the same snapshot and the same tile mapping every other
    /// surface uses, so the Island cannot show a different reading of the model.
    ///
    /// Once the hack is over (`GlyphDisplaySnapshot.hackOver`) its Glyphs
    /// are left out, so no layout, the compact and minimal Island's ring
    /// included, can draw them again; the gear status stays.
    init(_ snapshot: GlyphDisplaySnapshot, table: GlyphTable?,
         atUptime now: Double = ProcessInfo.processInfo.systemUptime) {
        let over = snapshot.hackOver
        let slots: [Slot] = over ? [] : snapshot.tileStyles.enumerated().map { index, style in
            var slot = Self.slot(style, table: table)
            slot.inputCheck = snapshot.inputCheckDisplay(for: index, atUptime: now)
            return slot
        }
        let guidance = over || snapshot.isStale(atUptime: now, threshold: 1.5) ? nil : snapshot.upcomingGuidance()
        var provisional = false
        if case .provisionalOnly = snapshot.acceptance { provisional = true }
        self.init(slots: slots, phase: snapshot.state.rawValue,
                  statusLine: snapshot.statusLine(atUptime: now),
                  predictionState: snapshot.outlook.state.rawValue,
                  candidateCount: snapshot.outlook.candidateCount,
                  expectedSlotCount: over ? nil : snapshot.expectedSlotCount,
                  upcoming: guidance?.styles.map { Self.slot($0, table: table) } ?? [],
                  inputSlotNumber: guidance.map { $0.firstSlotIndex + 1 },
                  indicatorsObstructed: over ? false : snapshot.indicatorsObstructed,
                  statusTone: (snapshot.visibleGear(atUptime: now)?.tone ?? snapshot.displayStatus(atUptime: now).tone).rawValue,
                  hackID: snapshot.hackID, revision: snapshot.revision,
                  isProvisional: provisional)
        gear = snapshot.visibleGear(atUptime: now)
        hackOver = over ? true : nil
    }
}
