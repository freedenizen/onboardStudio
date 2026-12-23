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
                let outcome = await photos.get(due.circuit, through: due.through) { await laps(of: due) }
                next = nextAerialPhoto()
                switch outcome {
                case .underWay, .failed, .wantsKey: continue
                case .noLaps, .notThere: break
                case .photo, .noPhoto:
                    // Kept, so these sessions are not due again, unless the folder cannot be written to.
                    guard let next, next.circuit == due.circuit, next.through == due.through else { continue }
                }
                photos.passedOver.insert(due.circuit.id)
                next = nextAerialPhoto()
            }
        }
    }

    private func nextAerialPhoto() -> AerialPhotoPlan.Due? {
        let photos = AerialPhotos.shared
        let since = Date(timeIntervalSince1970: UserDefaults.standard.value(for: Preferences.aerialSince))
        return AerialPhotoPlan.due(
            in: entries, since: since, records: photos.records, keys: AerialPhotoKeys.shared.known
        ).first {
            photos.mayAsk(about: $0.circuit) && !photos.underWay.contains($0.circuit.id)
                && !photos.passedOver.contains($0.circuit.id)
        }
    }

    /// Get Aerial Photo on a circuit's card: the button is the request, whatever Settings says. What
    /// went wrong, in words, or `nil`: the card says the rest by itself.
    func getAerialPhoto(of circuit: Circuit) async -> String? {
        guard let due = AerialPhotoPlan.due(at: circuit, in: entries) else { return nil }
        let outcome = await AerialPhotos.shared.get(circuit, through: due.through, byHand: true) {
            await laps(of: due)
        }
        switch outcome {
        case .photo, .noPhoto, .underWay: return nil
        // The card and Track Edges… say whose key it was, and have the button to change it.
        case .wantsKey: return nil
        case .noLaps:
            return "No session here could be read, so the app cannot tell where the track is. Check that a "
                + "session's file is where it was, and try again."
        case .notThere: return "The sessions here were not driven near this circuit, so no photo was asked for."
        case .failed:
            // Where another had none of the place, the card and Track Edges… say who did not answer.
            let record = AerialPhotos.shared.records[circuit.id]
            guard record?.unanswered == nil else { return nil }
            return "The aerial photo could not be fetched. Check the connection and try again."
        }
    }

    /// Why there is no satellite picture, in words for whoever asked for one.
    struct NoPicture: Error { let words: String }

    /// A company's satellite picture of `circuit` to measure its edges on (#942), for Track Edges… to hold while it is
    /// open: it is written nowhere. Only ever asked for by a button, as the companies' terms have it, and only where
    /// no open photo is to be had. It reaches the laps of `entry`, which the sheet shows, and of every configuration.
    func measuringPicture(of circuit: Circuit, showing entry: LogbookEntry) async throws -> AerialPhoto {
        let sources = AerialPhotoPlan.measuringSources(
            at: circuit, record: AerialPhotos.shared.records[circuit.id], keys: AerialPhotoKeys.shared.known)
        let there = AerialPhotoPlan.sessionsToMeasure(at: circuit, in: entries, showing: entry)
        guard let laps = await AerialPhotoPlan.laps(of: there, at: circuit, from: sources, driven: driven) else {
            throw NoPicture(
                words: "No session here could be read, so the app cannot tell where the track is. Check that a "
                    + "session's file is where it was, and try again.")
        }
        guard let box = AerialPhotoLookup.box(for: laps, at: circuit, from: sources) else {
            throw NoPicture(words: "The sessions here were not driven near this circuit, so no picture was asked for.")
        }
        do {
            return try await AerialPhotoKeys.shared.measuringPicture(of: box, for: circuit.id, from: sources)
        } catch let nobody as NoMeasuringPicture {
            throw NoPicture(words: nobody.words)
        }
    }

    /// The space the sessions' laps took together, for a photo to be asked of the publishers of open ones.
    private func laps(of due: AerialPhotoPlan.Due) async -> GeoBox? {
        await AerialPhotoPlan.laps(
            of: due.sessions.map { [$0] }, at: due.circuit, from: AerialPhotoSource.covering(due.circuit),
            driven: driven)
    }

    /// The space a session's laps took. Nothing kept in the logbook says it, so the file is read again, away from the
    /// main thread, unless it already has been.
    private func driven(in entry: LogbookEntry) async -> GeoBox? {
        let (read, tracks) = (sessions[entry.id], TrackLibrary.app)
        return await Task.detached(priority: .utility) {
            (read ?? LogbookReferences.load(entry, tracks: tracks)).flatMap(AerialPhotoLookup.driven(in:))
        }.value
    }
}
