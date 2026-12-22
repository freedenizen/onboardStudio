import Foundation
import MediaKit
import ProjectModel
import RenderKit
import TelemetryKit

// Building the replay from the laps chosen (#415): sessions read in as needed, the road and the
// field off the main actor, the scene on it.
extension ReplayModel {
    // MARK: - Building the replay

    /// What a road is built from: the session whose laps measure it, and its circuit's real edges.
    nonisolated struct RoadKey: Equatable {
        var home: String
        var edges: TrackEdges?
    }

    /// The edges the circuit keyed `key` has in the library; `nil` at no known circuit.
    nonisolated static func edges(at key: String, in library: TrackLibrary) -> TrackEdges? {
        key.isEmpty ? nil : library.definition(id: key)?.edges
    }

    /// A track definition was saved or removed (#918): the road is built again if its edges are not
    /// the ones it was built with. A plan or a turn's name changes nothing here.
    func trackDefinitionsChanged() {
        guard !groups.isEmpty else { return }
        let (key, library, myGeneration) = (definitionKey, TrackLibrary.app, generation)
        Task { @MainActor in
            let edges = await Task.detached { Self.edges(at: key, in: library) }.value
            // A build begun since then reads the definition as it is now.
            guard generation == myGeneration, isBuilding || track?.key.edges != edges else { return }
            rebuild()
        }
    }

    /// Reads in any session a chosen lap needs, then builds the road and the field off the main
    /// actor and the scene on it. A later call supersedes an earlier one.
    func rebuild() {
        generation += 1
        let myGeneration = generation
        isBuilding = true
        buildProblem = nil
        Task { @MainActor in
            guard await readSessions(for: myGeneration) else { return }
            let picks = chosen.compactMap { id -> (group: ReplaySessionGroup, choice: ReplayLapChoice)? in
                guard let group = groups.first(where: { id.hasPrefix($0.id + "#") }),
                    let choice = group.choices.first(where: { $0.id == id })
                else { return nil }
                return (group, choice)
            }
            guard let homeGroup = groups.first(where: \.isHome), let homeSession = homeGroup.session else {
                finishBuild(nil, problem: nil, generation: myGeneration)
                return
            }
            let (key, library, cached) = (definitionKey, TrackLibrary.app, track)
            let (circuit, photos, cachedGround) = (isWindowClosed ? "" : photoCircuit, AerialPhotoStore.app, ground)
            let bestLapNumber = homeGroup.bestLapNumber
            let sessions = picks.map {
                ReplayPick(
                    groupID: $0.group.id, title: $0.group.title, subtitle: $0.group.subtitle, session: $0.group.session,
                    number: $0.choice.number, isHome: $0.group.isHome)
            }
            let homeID = homeGroup.id
            let (roadKey, built, ground) = await Task.detached(priority: .userInitiated) {
                let roadKey = RoadKey(home: homeID, edges: Self.edges(at: key, in: library))
                let built = Self.build(
                    home: homeSession, bestLapNumber: bestLapNumber, picks: sessions, edges: roadKey.edges,
                    cachedTrack: cached?.key == roadKey ? cached?.model : nil)
                let ground = built.flatMap {
                    ReplayGround.make(
                        circuit: circuit, road: roadKey, track: $0.track, in: photos, cached: cachedGround)
                }
                return (roadKey, built, ground)
            }.value
            guard generation == myGeneration else { return }
            guard let built else {
                finishBuild(
                    nil, problem: picks.isEmpty ? nil : "These laps have no position, so there is no road to draw.",
                    generation: myGeneration)
                return
            }
            track = (roadKey, built.track)
            // The window may have been closed while this was made.
            self.ground = isWindowClosed ? nil : ground
            finishBuild(ReplayField(track: built.track, laps: built.laps), problem: nil, generation: myGeneration)
        }
    }

    /// Reads in the session of every lap chosen: a logbook lap's file is read the first time it is
    /// chosen. False when a later build has begun meanwhile.
    private func readSessions(for myGeneration: Int) async -> Bool {
        for index in groups.indices
        where groups[index].session == nil && chosen.contains(where: { $0.hasPrefix(groups[index].id + "#") }) {
            guard let entry = groups[index].entry else { continue }
            groups[index].isLoading = true
            let loaded = await LogbookModel.shared.session(for: entry)
            guard generation == myGeneration else { return false }
            groups[index].isLoading = false
            groups[index].session = loaded
            if let loaded {
                groups[index].choices = Self.completeLaps(of: loaded).map { lap in
                    ReplayLapChoice(
                        id: "\(entry.id.uuidString)#\(lap.number)", groupID: entry.id.uuidString,
                        number: lap.number, seconds: lap.duration)
                }
            }
        }
        return true
    }

    private func finishBuild(_ field: ReplayField?, problem: String?, generation: Int) {
        guard self.generation == generation else { return }
        isBuilding = false
        buildProblem = problem
        self.field = field
        let keepFollowing = followed.flatMap { id in field?.laps.first { $0.id == id }?.id }
        followed = keepFollowing
        scene = field.map { TrackScene(field: $0, ground: ground?.ground, previous: scene) }
        scene?.showsPhoto = showsPhoto
        // The camera in use has not changed, so the new scene opens on it and does not travel there.
        scene?.blendsCameraChanges = false
        scene?.set(camera: camera, following: followed)
        scene?.blendsCameraChanges = blendsCameraChanges
        time = min(time, field?.duration ?? 0)
        scene?.apply(time: time, dt: 1)
    }

    /// The channels a lap's profile needs to be shown.
    nonisolated private static let shownRoles = LapProfile.defaultRoles + [.altitude]

    /// The road from the home session's laps and its circuit's `edges`, the laps chosen on it.
    nonisolated static func build(
        home: TelemetrySession, bestLapNumber: Int?, picks: [ReplayPick], edges: TrackEdges?, cachedTrack: TrackModel?
    ) -> (track: TrackModel, laps: [ReplayLap])? {
        var profiles: [(profile: LapProfile, pick: ReplayPick)] = []
        for pick in picks {
            guard let session = pick.session, let lap = session.laps.first(where: { $0.number == pick.number }),
                let profile = profile(of: lap, in: session, roles: shownRoles)
            else { continue }
            profiles.append((profile, pick))
        }
        let track: TrackModel
        if let cachedTrack {
            track = cachedTrack
        } else {
            let homeLaps = profiles.filter(\.pick.isHome).map { ($0.pick.number, $0.profile) }
            guard
                let made = road(
                    of: home, bestLapNumber: bestLapNumber,
                    profiled: Dictionary(homeLaps, uniquingKeysWith: { first, _ in first }), edges: edges)
            else { return nil }
            track = made
        }
        let laps = profiles.compactMap { item -> ReplayLap? in
            let seconds = item.profile.elapsed.last ?? 0
            let label = item.pick.isHome ? "Lap \(item.pick.number)" : "\(item.pick.title) lap \(item.pick.number)"
            return ReplayLap(
                profile: item.profile, on: track, id: Self.lapID(item.pick.groupID, item.pick.number),
                label: "\(label) · \(TimeParsing.lapTimeString(seconds, decimals: 2))",
                subtitle: item.pick.isHome ? "" : item.pick.subtitle)
        }
        return (track, laps)
    }

    /// The road along the home session's best lap, measured from every complete lap of the session
    /// (#917): the laps on offer in the list, shown or not, so that which were ticked first does not
    /// decide where the road is. Other sessions do not measure it, as each one's GPS has an offset of
    /// its own. `profiled` are laps already read, by number, so none is read twice. Where the circuit
    /// has real `edges` the road ends at them (#918).
    nonisolated static func road(
        of home: TelemetrySession, bestLapNumber: Int?, profiled: [Int: LapProfile], edges: TrackEdges?
    ) -> TrackModel? {
        let laps = completeLaps(of: home)
        guard
            let best = laps.first(where: { $0.number == bestLapNumber })
                ?? laps.min(by: { ($0.duration ?? .infinity) < ($1.duration ?? .infinity) }),
            let reference = profiled[best.number] ?? profile(of: best, in: home, roles: shownRoles)
        else { return nil }
        // A lap that is only measured needs its position and nothing else.
        let others = laps.filter { $0.number != best.number }.compactMap {
            profiled[$0.number] ?? profile(of: $0, in: home, roles: [])
        }
        return TrackModel.make(reference: reference, laps: [reference] + others, edges: edges)
    }

    nonisolated static func profile(of lap: Lap, in session: TelemetrySession, roles: [ChannelRole]) -> LapProfile? {
        guard let end = lap.end else { return nil }
        return LapProfile(
            window: .init(start: lap.start, end: end), in: session, label: "Lap \(lap.number)", stepMeters: 2,
            roles: roles, lapNumber: lap.number)
    }

    /// A stable id for a lap of a group, so following it survives a rebuild.
    nonisolated static func lapID(_ groupID: String, _ number: Int) -> UUID {
        var hasher = Hasher()
        hasher.combine(groupID)
        hasher.combine(number)
        let value = UInt64(bitPattern: Int64(hasher.finalize()))
        return UUID(
            uuid: (
                UInt8(value >> 56 & 0xff), UInt8(value >> 48 & 0xff), UInt8(value >> 40 & 0xff),
                UInt8(value >> 32 & 0xff),
                UInt8(value >> 24 & 0xff), UInt8(value >> 16 & 0xff), UInt8(value >> 8 & 0xff), UInt8(value & 0xff),
                0x52, 0x45, 0x50, 0x4c, 0x41, 0x59, UInt8(number & 0xff), UInt8(groupID.count & 0xff)
            ))
    }

    /// The choice id a replay lap came from.
    func choice(of lap: ReplayLap) -> ReplayLapChoice? {
        for group in groups {
            if let choice = group.choices.first(where: { Self.lapID(group.id, $0.number) == lap.id }) { return choice }
        }
        return nil
    }
}
