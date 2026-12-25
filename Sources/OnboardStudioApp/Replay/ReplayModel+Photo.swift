import Foundation
import MediaKit
import ProjectModel
import RenderKit
import TelemetryKit

/// The circuit's aerial photo as the ground of one road (#918), and what it was made from.
nonisolated struct ReplayGround: Sendable {
    let road: ReplayModel.RoadKey
    /// The picture's file, which a new photo changes.
    let picture: String?
    let credit: String
    let ground: AerialGround

    /// The photo kept for `circuit` laid on `track`: work for another thread. `cached` when that is what it
    /// would make again; `nil` with no photo there, or one that does not reach round the road.
    static func make(
        circuit: String, road: ReplayModel.RoadKey, track: TrackModel, in photos: AerialPhotoStore,
        cached: ReplayGround?
    ) -> ReplayGround? {
        guard !circuit.isEmpty, let record = photos.record(for: circuit), record.hasPhoto else { return nil }
        if let cached, cached.road == road, cached.picture == record.picture { return cached }
        guard let photo = photos.photo(for: circuit),
            let ground = AerialGround.make(photo: photo.background, track: track)
        else { return nil }
        return ReplayGround(road: road, picture: photo.record.picture, credit: photo.record.credit, ground: ground)
    }
}

extension ReplayModel {
    /// The circuit whose photo is the ground: its configurations share one. Empty where there can be none.
    var photoCircuit: String { AerialPhotoPlan.circuit(forKey: definitionKey)?.id ?? "" }

    /// Why there is no photo to lay, where the edges came from a picture that is not kept (#942).
    var whyNoGround: String? {
        AerialPhotoPlan.circuit(forKey: definitionKey).flatMap {
            AerialPhotoPlan.whyNoGround(
                at: $0, record: AerialPhotos.shared.records[$0.id],
                edges: TrackLibrary.app.definition(id: definitionKey)?.edges)
        }
    }

    /// Asks for the circuit's photo when there is none, or none that reaches these laps, if Settings says
    /// so. The replay does not wait for it.
    func getAerialPhoto(for session: TelemetrySession) {
        guard let circuit = AerialPhotoPlan.circuit(forKey: definitionKey), AerialPhotos.shared.mayAsk(about: circuit)
        else { return }
        Task { @MainActor in
            await AerialPhotos.shared.get(circuit) {
                await Task.detached(priority: .utility) { AerialPhotoPlan.driven(in: session) }.value
            }
        }
    }

    /// A photo of `circuit` has come: it is laid under the road on show, which stays as it is, with the
    /// cars and the camera where they are.
    func aerialPhotoChanged(at circuit: String) {
        guard !isWindowClosed, circuit == photoCircuit else { return }
        // A build under way may have looked before the photo was there.
        guard !isBuilding, let track else { return isBuilding ? rebuild() : () }
        let (photos, cached, myGeneration) = (AerialPhotoStore.app, ground, generation)
        Task { @MainActor in
            let made = await Task.detached(priority: .userInitiated) {
                ReplayGround.make(circuit: circuit, road: track.key, track: track.model, in: photos, cached: cached)
            }.value
            guard generation == myGeneration, !isWindowClosed else { return }
            ground = made
            scene?.ground = made?.ground
        }
    }

    /// The window has gone: the photo, some 64 MB of picture, goes with it. The laps chosen, the road and
    /// where the replay was stay for the next time.
    func windowClosed() {
        isWindowClosed = true
        ground = nil
        scene?.ground = nil
    }

    /// The window is back, on what it showed or on laps chosen for it since.
    func windowOpened() {
        guard isWindowClosed else { return }
        isWindowClosed = false
        // What it could not show may be there now (#981); nothing was read for a window nobody sees.
        if let entry = entryNotShown { return show(entry: entry) }
        aerialPhotoChanged(at: photoCircuit)
    }
}
