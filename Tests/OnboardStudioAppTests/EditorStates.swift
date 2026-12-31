import AppKit
import ProjectModel
import SwiftUI

@testable import OnboardStudioApp

/// What the editor can show above, under and over its preview, one after the other (#935). The projects name files that
/// are not there.
@MainActor
enum EditorState: String, CaseIterable {
    case empty = "nothing added"
    case nextStep = "the next step's bar"
    case twoFiles = "a second data file's lane"
    case logger = "the inspector of a second logger that follows its session"
    case split = "a split file's lane, the segment lane and the status line"
    case retimed = "the lane of slowed and held parts"
    case frame = "the bar of Frame"
    case crop = "the bar of Crop"
    case sync = "the manual sync panel, with a split file"
    case question = "the question of an old video, with a split file"
    case questionAndSync = "that question and the sync panel"
    case lineUpQuestion = "the question of an old video's second logger, with it split"
    case trafficQuestion = "the question of an old video's traffic marks, with a split file and another's data"

    static let long = String(repeating: "Something the status line has to say. ", count: 12)

    /// Has `editor` show it, and nothing of the others.
    func show(in editor: EditorModel) throws {
        let clip = Input(
            label: "clip", source: MediaReference(path: "/nowhere/clip.mp4"), kind: .video(VideoInputSettings()))
        var data = Input(
            label: "a data file.csv", source: MediaReference(path: "/nowhere/data.csv"),
            kind: .data(DataInputSettings()))
        editor.pictureTool = nil
        editor.showSyncWizard = self == .sync || self == .questionAndSync
        editor.statusMessage = self == .empty || self == .nextStep ? nil : Self.long
        editor.mapping.sessionFiles = [:]
        editor.selectedInputID = nil

        var session: UUID?
        if self == .question || self == .questionAndSync {
            // Asked for a file that is a session's own, and is not worked on as the session is.
            let entry = LogbookEntry(
                file: .init(path: "/nowhere/data.csv", contentHash: "a", byteCount: 1, importerID: "racerender-csv"))
            try AppLogbook.shared.save(entry)
            if LogbookModel.shared.hasLoaded { LogbookModel.shared.reload() }
            session = entry.id
            data.changeDataSettings {
                $0.logbookEntryID = entry.id
                $0.isProcessingUnanswered = true
                $0.takeProcessing(DataProcessing(resampleHertz: 5, smoothingSeconds: 3))
            }
        }
        var second = data
        (second.id, second.label) = (InputID(), "a data file 2.csv")
        if self == .logger { second = try Self.logger(besides: &data) }
        if self == .trafficQuestion { try Self.markTraffic(on: &data) }
        if self == .lineUpQuestion {
            second = try Self.logger(besides: &data)
            second.sync.startPositionInInput = 5
            second.changeDataSettings {
                ($0.followsLogbookLineUp, $0.logbookLineUp, $0.isLineUpUnanswered) = (false, nil, true)
            }
            session = data.dataSettings?.logbookEntryID
        }
        editor.edit("Show a State") { project in
            project.inputs = self == .empty ? [] : [clip, data]
            project.timeline.segments = []
            project.retimes = self == .retimed ? [Retime(start: 0, kind: .speed(end: 1, rate: 0.5))] : []
            guard ![.empty, .nextStep].contains(self) else { return }
            project.inputs.append(second)
            if self == .lineUpQuestion || self == .trafficQuestion {
                var half = self == .lineUpQuestion ? second : data
                half.id = InputID()
                project.inputs.append(half)
            }
            project.coaching = self == .trafficQuestion ? Self.marked(data.id) : nil
            if self != .twoFiles, self != .logger { project.timeline.addSegment(at: 1, label: "Split") }
        }
        if let session {
            editor.mapping.sessionFiles = Dictionary(
                uniqueKeysWithValues: editor.project.dataInputs.map { ($0.id, session) })
        }
        if self == .logger { editor.selectedInputID = second.id }
        if self == .frame { editor.pictureTool = .frame }
        if self == .crop { editor.pictureTool = .crop(clip.id, aspect: .free) }
    }

    /// Another logger's file, lined up with `data` in the Logbook.
    private static func logger(besides data: inout Input) throws -> Input {
        var entry = LogbookEntry(
            file: .init(path: "/nowhere/data.csv", contentHash: "b", byteCount: 1, importerID: "racerender-csv"))
        entry.furtherFiles = [
            .init(
                path: "/nowhere/ecu.csv", contentHash: "c", byteCount: 1, importerID: "racerender-csv",
                lineUp: .init(offset: 3, origin: .match(role: "rpm", score: 0.99)))
        ]
        try AppLogbook.shared.save(entry)
        if LogbookModel.shared.hasLoaded { LogbookModel.shared.reload() }
        data.changeDataSettings { $0.logbookEntryID = entry.id }
        var settings = DataInputSettings()
        settings.joinedLogbookEntryID = entry.id
        (settings.followsLogbookLineUp, settings.logbookLineUp) = (true, entry.furtherFiles[0].lineUp)
        return Input(label: long, source: MediaReference(path: "/nowhere/ecu.csv"), kind: .data(settings))
    }

    /// Marks in the video of `data`, which its session has none of.
    private static func marked(_ data: InputID) -> CoachingSettings {
        CoachingSettings(
            dataInputID: data, traffic: [.init(start: 1, end: 2), .init(start: 3, end: 4)],
            lapMarks: [.init(time: 1, reason: .traffic), .init(time: 9, reason: .flag)])
    }

    private static func markTraffic(on data: inout Input) throws {
        var entry = LogbookEntry(
            file: .init(path: "/nowhere/data.csv", contentHash: "d", byteCount: 1, importerID: "racerender-csv"),
            date: Date(timeIntervalSince1970: 86_400))
        entry.coaching = CoachingSettings(dataInputID: InputID(entry.id), traffic: [.init(start: 5, end: 6)])
        try AppLogbook.shared.save(entry)
        if LogbookModel.shared.hasLoaded { LogbookModel.shared.reload() }
        data.changeDataSettings { ($0.logbookEntryID, $0.legacyOwnTraffic) = (entry.id, true) }
    }

    /// Whether `editor` shows what this state is there for.
    func isShown(in editor: EditorModel) -> Bool {
        switch self {
        case .question, .questionAndSync: editor.processingQuestion?.inputs.count == 2 && editor.pictureTool == nil
        case .lineUpQuestion:
            editor.processingQuestion == nil && editor.lineUpQuestion?.inputs.count == 2
                && editor.lineUpQuestion?.logbooks != nil && editor.lineUpQuestion?.own != nil
        case .trafficQuestion:
            editor.processingQuestion == nil && editor.lineUpQuestion == nil
                && editor.trafficQuestion?.inputs.count == 2
                && editor.trafficQuestion?.sessions.count == 1 && editor.trafficQuestion?.canSave == true
        case .frame, .crop: editor.pictureTool != nil
        case .logger: editor.selectedInput.map { editor.lineUpSources(of: $0) == [.logbook, .own] } ?? false
        default: editor.processingQuestion == nil && editor.lineUpQuestion == nil && editor.pictureTool == nil
        }
    }
}
