import Foundation

public enum InputKind: Hashable, Codable, Sendable {
    case video(VideoInputSettings)
    case audio
    case image(ImageInputSettings)
    case data(DataInputSettings)

    public var isVideo: Bool {
        if case .video = self { return true }
        return false
    }

    public var isData: Bool {
        if case .data = self { return true }
        return false
    }

    public var isImage: Bool {
        if case .image = self { return true }
        return false
    }
}

/// A source file (video, audio, image or telemetry) with its own sync settings.
public struct Input: Identifiable, Hashable, Codable, Sendable {
    public var id: InputID
    public var label: String
    public var source: MediaReference
    public var kind: InputKind
    public var sync: SyncSettings

    public init(
        id: InputID = InputID(), label: String, source: MediaReference, kind: InputKind, sync: SyncSettings = .identity
    ) {
        self.id = id
        self.label = label
        self.source = source
        self.kind = kind
        self.sync = sync
    }
}
