import Foundation
import MediaKit
import ProjectModel
import TelemetryKit

// MARK: - Circuits' aerial photos (#918)

extension LogbookModel {
    /// After every reload: the photo of each circuit that has had a session added and has none, or has
    /// one the new laps run out of, when Settings says so. A failure is not reported; the next launch
    /// tries again. Not an edit, so no step of Undo.
    func fetchNewAerialPhotos() {
        let defaults = UserDefaults.standard
        guard defaults.value(for: Preferences.aerialSince) > 0 else {
            // The first run of a build that fetches photos: what is already here is not swept.
            defaults.set(Date().timeIntervalSince1970, for: Preferences.aerialSince)
            return
        }
        guard !AerialPhotos.shared.isGoingThroughLogbook, let due = nextAerialPhoto() else { return }
        AerialPhotos.shared.isGoingThroughLogbook = true
        Task { @MainActor in
            defer { AerialPhotos.shared.isGoingThroughLogbook = false }
            var next: AerialPhotoPlan.Due? = due
            // Asked for again each time, as sessions may have been added while a photo came.
            while let due = next {
                let photos = AerialPhotos.shared
                if let laps = await laps(of: due) {
                    let outcome = await photos.get(due.circuit, for: laps, through: due.through)
                    if case .notAsked = outcome { photos.giveUp(on: due.circuit) }
                } else {
                    photos.giveUp(on: due.circuit)
                }
                let after = nextAerialPhoto()
                // Not twice over the same sessions, as when the folder cannot be written to.
                if let after, after.circuit == due.circuit, after.through == due.through {
                    photos.giveUp(on: due.circuit)
                    next = nextAerialPhoto()
                } else {
                    next = after
                }
            }
        }
    }

    private func nextAerialPhoto() -> AerialPhotoPlan.Due? {
        let since = Date(timeIntervalSince1970: UserDefaults.standard.value(for: Preferences.aerialSince))
        return AerialPhotoPlan.due(in: entries, since: since, records: AerialPhotos.shared.records)
            .first {
                AerialPhotos.shared.mayAsk(about: $0.circuit) && !AerialPhotos.shared.fetching.contains($0.circuit.id)
            }
    }

    /// Get Aerial Photo on a circuit's card: the button is the request, whatever Settings says. What
    /// went wrong, in words, or `nil`: the card says the rest by itself.
    func getAerialPhoto(of circuit: Circuit) async -> String? {
        guard let due = AerialPhotoPlan.due(at: circuit, in: entries), let laps = await laps(of: due) else {
            return "No session here could be read, so the app cannot tell where the track is. Check that a "
                + "session's file is where it was, and try again."
        }
        switch await AerialPhotos.shared.get(circuit, for: laps, through: due.through, byHand: true) {
        case .photo, .noPhoto: return nil
        case .notAsked: return "The sessions here were not driven near this circuit, so no photo was asked for."
        case .failed: return "The aerial photo could not be fetched. Check the connection and try again."
        }
    }

    /// The space the sessions' laps took together. Nothing kept in the logbook says it, so each file is
    /// read again, away from the main thread, unless it already has been. A session that was not driven
    /// at the circuit it is filed under has no say.
    private func laps(of due: AerialPhotoPlan.Due) async -> GeoBox? {
        let tracks = TrackLibrary.app
        var together: GeoBox?
        for entry in due.sessions {
            let read = sessions[entry.id]
            let laps = await Task.detached(priority: .utility) {
                (read ?? LogbookReferences.load(entry, tracks: tracks)).flatMap(AerialPhotoLookup.driven(in:))
            }.value
            guard let laps, AerialPhotoLookup.box(for: laps, at: due.circuit) != nil else { continue }
            together = together?.union(laps) ?? laps
        }
        return together
    }
}
