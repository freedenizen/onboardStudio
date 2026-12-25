import Foundation
import MediaKit
import ProjectModel
import RenderKit
import SwiftUI
import TelemetryKit

/// Where the Replay window's laps come from (#415): the front project's session, or one logbook
/// session — the `CoachingTarget` pattern.
enum ReplaySourceKind: Hashable {
    case frontProject
    case logbook(UUID)
}

/// A lap on offer in the Replay window's list: one of a session's complete laps.
struct ReplayLapChoice: Identifiable, Hashable, Sendable {
    /// "<group>#<lap number>".
    let id: String
    let groupID: String
    let number: Int
    let seconds: Double?

    var title: String { "Lap \(number)" + (seconds.map { " · \(TimeParsing.lapTimeString($0, decimals: 2))" } ?? "") }
}

/// A session whose laps are on offer: the home session first, then the project's other data
/// files or the logbook's other sessions at the circuit, read in when a lap of theirs is chosen.
struct ReplaySessionGroup: Identifiable, Sendable {
    let id: String
    var title: String
    var subtitle: String
    var session: TelemetrySession?
    var entry: LogbookEntry?
    var choices: [ReplayLapChoice]
    var isLoading = false
    var isHome: Bool
    /// The session's best lap as the Logbook decides it (#844): never a lap left out (#554), an
    /// out-lap or an in-lap.
    var bestLapNumber: Int?
}

/// One chosen lap, with the session it comes from, on its way to being built.
struct ReplayPick: Sendable {
    let groupID: String
    let title: String
    let subtitle: String
    let session: TelemetrySession?
    let number: Int
    let isHome: Bool
}

/// What the HUD reads for the watched car.
struct ReplayHUD: Equatable {
    let speed: String
    let lapTime: String
    let gap: String
}

/// The Replay window's state (#415): which session is home, which laps are chosen, the replay
/// built from them, and the clock that drives it. One instance, as the window is one.
@MainActor @Observable final class ReplayModel {
    static let shared = ReplayModel()

    private init() {
        definitionsObserver = NotificationCenter.default.addObserver(
            forName: .trackDefinitionsChanged, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.trackDefinitionsChanged() }
        }
    }

    private(set) var kind: ReplaySourceKind = .frontProject
    var groups: [ReplaySessionGroup] = []
    private(set) var chosen: [String] = []
    private(set) var problem: String?
    private(set) var isLoading = false
    var isBuilding = false
    var field: ReplayField?
    var scene: TrackScene?
    /// Why the laps chosen made no replay, when they did not.
    var buildProblem: String?

    var time: Double = 0
    var isPlaying = false
    var rate: Double = 1
    var camera: ReplayCamera = .chase {
        didSet { scene?.set(camera: camera, following: followed) }
    }
    var followed: UUID? {
        didSet { scene?.set(camera: camera, following: followed) }
    }

    /// Whether the scene moves from one camera to the next; the window turns it off for Reduce Motion.
    @ObservationIgnored var blendsCameraChanges = true {
        didSet { scene?.blendsCameraChanges = blendsCameraChanges }
    }

    /// The circuit's aerial photo on the road's terrain (#918), kept for as long as both are the same.
    var ground: ReplayGround?
    /// The window was closed and nothing has been chosen for it since, so no photo is kept in memory.
    @ObservationIgnored var isWindowClosed = false
    /// Whether the photo is drawn when there is one: the toolbar's switch, remembered.
    var showsPhoto = UserDefaults.standard.value(for: Preferences.replayShowsPhoto) {
        didSet {
            UserDefaults.standard.set(showsPhoto, for: Preferences.replayShowsPhoto)
            scene?.showsPhoto = showsPhoto
        }
    }

    /// The road drawn, kept for as long as what it was built from is the same.
    var track: (key: RoadKey, model: TrackModel)?
    var generation = 0
    /// What the home session's circuit and configuration are kept under in the track library, whose
    /// definition may have the road's edges (#918); empty at no known circuit.
    private(set) var definitionKey = ""
    /// Hears a track definition saved or removed, wherever it was (#918).
    @ObservationIgnored private var definitionsObserver: (any NSObjectProtocol)?

    var hasSource: Bool { !groups.isEmpty || isLoading || problem != nil }
    var duration: Double { field?.duration ?? 0 }
    var standings: [ReplayField.Standing] { field?.standings(at: time) ?? [] }

    /// The car the camera watches: the followed lap, else the leader.
    var watched: ReplayField.Standing? {
        let standings = standings
        if let followed { return standings.first { $0.lap.id == followed } }
        return standings.first
    }

    // MARK: - Sources

    /// The front project's session with laps, its other data files beside it.
    func showFrontProject(editor: EditorModel?) {
        kind = .frontProject
        reset()
        guard let editor, let input = editor.lapInput, let session = editor.sessions[input.id] else {
            problem = editor == nil ? nil : "The video has no data file with laps."
            return
        }
        var groups = [
            Self.group(
                id: input.id.rawValue.uuidString, title: input.label, subtitle: "", session: session,
                lapMarks: Self.lapMarks(of: input, in: editor.project), isHome: true)
        ]
        for other in editor.project.dataInputs where other.id != input.id {
            guard let otherSession = editor.sessions[other.id] else { continue }
            groups.append(
                Self.group(
                    id: other.id.rawValue.uuidString, title: other.label, subtitle: "", session: otherSession,
                    lapMarks: Self.lapMarks(of: other, in: editor.project), isHome: false))
        }
        let key = LogbookReferences.circuitKey(for: input, session: session, entries: LogbookModel.shared.entries)
        // The project's own configuration, which the logbook's key has only once the file is in it:
        // another layout's edges would be another road.
        definitionKey = editor.trackKey(for: input.id) ?? key
        let own = input.dataSettings?.logbookEntryID.flatMap { id in LogbookModel.shared.entries.first { $0.id == id } }
        groups += Self.logbookGroups(at: key, excluding: own?.file.contentHash)
        self.groups = groups
        chooseDefaults()
        getAerialPhoto(for: session)
    }

    /// A logbook session, read in on demand, the logbook's other sessions at its circuit beside it.
    func show(entry: LogbookEntry) {
        if case .logbook(let id) = kind, id == entry.id, !groups.isEmpty { return }
        kind = .logbook(entry.id)
        reset()
        isLoading = true
        let key = LogbookFilter.circuitKey(of: entry)
        definitionKey = key
        Task { @MainActor in
            let read = await LogbookModel.shared.sessionWithLaps(for: entry)
            // Another source may have been chosen meanwhile, and what came of this one is not said of that.
            guard case .logbook(let current) = kind, current == entry.id else { return }
            guard let session = read.session else {
                isLoading = false
                problem = read.problem?.words
                return
            }
            var groups = [
                Self.group(
                    id: entry.id.uuidString, title: entry.title, subtitle: Self.subtitle(of: entry), session: session,
                    entry: entry, isHome: true)
            ]
            groups += Self.logbookGroups(at: key, excluding: entry.file.contentHash)
            self.groups = groups
            isLoading = false
            chooseDefaults()
            if !isWindowClosed { getAerialPhoto(for: session) }
        }
    }

    /// Another mapping is in force for these Logbook sessions (#931): the ones on show are read again,
    /// the laps chosen staying chosen and drawn as they were until then. Or they may have their laps now, or
    /// their file (#981): one that could not be shown is asked for again, by a closed window when it opens.
    func mappingChanged(of ids: Set<UUID>) {
        if let entry = entryNotShown, ids.contains(entry.id) { return isWindowClosed ? () : show(entry: entry) }
        let shown = groups.filter { group in
            group.session != nil && group.entry.map { ids.contains($0.id) } ?? false
        }
        guard !shown.isEmpty else { return }
        Task { @MainActor in
            for group in shown {
                guard let entry = group.entry, let read = await LogbookModel.shared.session(for: entry),
                    let index = groups.firstIndex(where: { $0.id == group.id })
                else { continue }
                groups[index].session = read
            }
            track = nil
            rebuild()
        }
    }

    /// The Logbook session the window says it cannot show.
    var entryNotShown: LogbookEntry? {
        guard problem != nil, groups.isEmpty, case .logbook(let id) = kind else { return nil }
        return LogbookModel.shared.entry(id: id)
    }

    private func reset() {
        groups = []
        definitionKey = ""
        chosen = []
        problem = nil
        buildProblem = nil
        field = nil
        scene = nil
        ground = nil
        isWindowClosed = false
        time = 0
        isPlaying = false
        followed = nil
        generation += 1
    }

    /// The logbook's other sessions at the circuit, their laps from the entries until read in; the
    /// Analysis window offers the same (#556).
    static func logbookGroups(at circuitKey: String, excluding ownHash: String?) -> [ReplaySessionGroup] {
        LogbookReferences.sessions(at: circuitKey, in: LogbookModel.shared.entries, excluding: ownHash).map { entry in
            let choices = entry.laps.filter(\.isComplete).map { lap in
                ReplayLapChoice(
                    id: "\(entry.id.uuidString)#\(lap.number)", groupID: entry.id.uuidString, number: lap.number,
                    seconds: lap.seconds)
            }
            return ReplaySessionGroup(
                id: entry.id.uuidString, title: entry.title, subtitle: Self.subtitle(of: entry), session: nil,
                entry: entry,
                choices: choices, isHome: false, bestLapNumber: entry.bestLapNumber)
        }
    }

    /// A session's laps on offer. Its best lap is the Logbook's for a logbook session, else the one
    /// the Logbook would read from the session without the laps `lapMarks` leaves out.
    static func group(
        id: String, title: String, subtitle: String, session: TelemetrySession, entry: LogbookEntry? = nil,
        lapMarks: [LapMark] = [], isHome: Bool
    ) -> ReplaySessionGroup {
        let choices = completeLaps(of: session).map { lap in
            ReplayLapChoice(id: "\(id)#\(lap.number)", groupID: id, number: lap.number, seconds: lap.duration)
        }
        return ReplaySessionGroup(
            id: id, title: title, subtitle: subtitle, session: session, entry: entry, choices: choices, isHome: isHome,
            bestLapNumber: entry?.bestLapNumber ?? BestLapMarks.bestLapNumber(of: session, lapMarks: lapMarks))
    }

    /// The laps the driver left out of a project's data file (#554): in the Logbook, where it was
    /// entered and is still there, else in the project's coaching settings — as Coaching reads them.
    static func lapMarks(of input: Input, in project: Project) -> [LapMark] {
        if let entry = input.dataSettings?.logbookEntryID.flatMap({ LogbookModel.shared.entry(id: $0) }) {
            return entry.lapMarks
        }
        return project.coaching?.lapMarks(for: input.id) ?? []
    }

    /// Each session's best lap and the best of them all (#844), for the list to mark.
    var bestLaps: BestLapMarks { Self.bestLaps(in: groups) }

    static func bestLaps(in groups: [ReplaySessionGroup]) -> BestLapMarks {
        BestLapMarks(
            sessions: groups.map { group in
                let laps = group.choices.compactMap { choice in choice.seconds.map { (choice.number, $0) } }
                return BestLapMarks.Session(
                    id: group.id, bestLapNumber: group.bestLapNumber,
                    laps: Dictionary(laps, uniquingKeysWith: { first, _ in first }))
            })
    }

    /// "23 Aug 2026 at 10:42 · Miata".
    static func subtitle(of entry: LogbookEntry) -> String { LogbookReferences.heading(for: entry) }

    nonisolated static func completeLaps(of session: TelemetrySession) -> [Lap] {
        LapDeltas.demotingShortLaps(session.laps, distance: session[.distance]).filter {
            $0.isComplete && $0.end != nil
        }
    }

    /// The home session's three quickest laps, to begin with.
    private func chooseDefaults() {
        guard let home = groups.first(where: \.isHome) else { return }
        let quickest = home.choices.sorted { ($0.seconds ?? .infinity) < ($1.seconds ?? .infinity) }.prefix(3)
        chosen = quickest.map(\.id)
        rebuild()
    }

    // MARK: - Choosing laps

    func isChosen(_ choice: ReplayLapChoice) -> Bool { chosen.contains(choice.id) }

    func toggle(_ choice: ReplayLapChoice) {
        if let index = chosen.firstIndex(of: choice.id) {
            chosen.remove(at: index)
        } else {
            chosen.append(choice.id)
        }
        rebuild()
    }

    /// The colour a chosen lap is drawn in: its place in the order chosen.
    func color(of choice: ReplayLapChoice) -> RGBAColor? {
        chosen.firstIndex(of: choice.id).map { ReplayStyle().color(forLap: $0) }
    }

    // MARK: - The clock

    /// Advances the replay by `dt` seconds of wall time while playing, and moves the scene.
    func tick(dt: Double) {
        guard let scene else { return }
        if isPlaying {
            time += dt * rate
            if time >= duration {
                time = duration
                isPlaying = false
            }
        }
        scene.apply(time: time, dt: dt)
    }

    func togglePlaying() {
        if !isPlaying, time >= duration { time = 0 }
        isPlaying.toggle()
    }

    func seek(to seconds: Double) {
        time = min(max(seconds, 0), duration)
        scene?.apply(time: time, dt: 1)
    }

    func goToCorner(_ index: Int) {
        guard let seconds = scene?.time(toCorner: index) else { return }
        seek(to: seconds)
    }

    func step(by seconds: Double) { seek(to: time + seconds) }

    /// The free camera dragged: yaw and pitch by pixels.
    func orbit(byX dx: Float, y dy: Float) {
        guard let scene else { return }
        if camera != .free { camera = .free }
        scene.orbit.yaw -= dx * 0.01
        scene.orbit.pitch = min(max(scene.orbit.pitch + dy * 0.01, 0.05), .pi / 2 - 0.05)
    }

    func zoom(by delta: Float) {
        guard let scene else { return }
        if camera != .free { camera = .free }
        scene.orbit.distance = min(max(scene.orbit.distance * (1 + delta * 0.02), 5), 2_000)
    }

    // MARK: - What the HUD says

    /// Speed in the app's unit, the lap time and the gap for the watched car.
    func hud(speedUnit: SpeedDisplayUnit) -> ReplayHUD? {
        guard let watched else { return nil }
        let metresPerSecond = watched.lap.profile.value(of: .speed, atDistance: watched.distance) ?? 0
        let speed = speedUnit.text(metersPerSecond: metresPerSecond)
        let lapTime = TimeParsing.lapTimeString(min(time, watched.lap.lapTime), decimals: 2)
        let gap = watched.gapSeconds > 0 ? "+\(String(format: "%.2f", watched.gapSeconds))" : "leading"
        return ReplayHUD(speed: speed, lapTime: lapTime, gap: gap)
    }
}

/// A lap of another Logbook session for the Analysis view to begin with as its reference: `lap`
/// of it, else its quickest.
struct AnalysisOtherLap: Equatable {
    var entry: UUID
    var lap: Int?

    /// The choice it names among the sessions on offer; `nil` when that session is not one of them.
    static func choice(_ other: AnalysisOtherLap?, in groups: [ReplaySessionGroup]) -> ReplayLapChoice? {
        guard let other, let group = groups.first(where: { !$0.isHome && $0.id == other.entry.uuidString }) else {
            return nil
        }
        if let lap = other.lap, let asked = group.choices.first(where: { $0.number == lap }) { return asked }
        return group.choices.min { ($0.seconds ?? .infinity) < ($1.seconds ?? .infinity) }
    }
}
