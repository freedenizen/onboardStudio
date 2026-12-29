import ProjectModel
import SwiftUI

extension AttributeMappingWindow {
    /// What this level does, and — where it covers more than one file — which file the automatic
    /// values in the table are being read from, so they are not mistaken for something true of all.
    func explanation(_ place: AttributeWindowPlace) -> String {
        var sentences: [String] = []
        switch place.scope {
        case .global:
            sentences.append(
                "Every session, and every video made from one, follows this, unless a car or a session "
                    + "sets its own.")
            if levels.hasVideoLevel { sentences.append("So does this video, unless it sets its own.") }
        case .car:
            sentences.append(
                "Every session in this car, and every video that follows one, follows this, unless a "
                    + "session sets its own.")
        case .session:
            sentences.append("This session only, and the videos that follow it, when it is the exception.")
            // #936 is what reads a session's other loggers.
            if subjectSession(of: place)?.furtherFiles.isEmpty == false {
                sentences.append("Its other loggers’ files are not read with it.")
            }
        case .project:
            sentences.append(
                "The files of this video that do not follow the Logbook; a file and an object can still "
                    + "differ.")
            if levels.files.isEmpty { return "No file of this video reads this: they all follow the Logbook." }
        case .input:
            guard let settings = videoSettings(place), settings.logbookMapping != nil else {
                return "This file only, when it is the exception."
            }
            return (settings.mappingDetached ? MappingWording.keepsCopy : MappingWording.keepsSessionsCopy)
                + " You change it here."
        case nil: return ""
        }
        if readsVideo(place) {
            if videoSession(place) != nil, let label = videoInput(place)?.label {
                sentences.append("Reading from \(label).")
            } else {
                // A column's name can still be typed, which is what a mapping for later imports needs.
                sentences.append("Open a data file to choose from its columns, or type a column’s name.")
            }
        } else if place.scope != .session, sample.state == .ready, let entry = sample.entry {
            sentences.append("Reading from \(entry.nameAndTime).")
        } else if sample.state == .none {
            sentences.append("There is no session to choose columns from; type a column’s name.")
        }
        return sentences.joined(separator: " ")
    }
}
