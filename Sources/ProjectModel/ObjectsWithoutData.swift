import Foundation

extension DisplayObjectKind {
    /// The channels this object reads to draw anything at all, by identifier: the ones its
    /// inspector warns about when its data file has none of that name. An empty identifier is a
    /// channel not chosen yet. Objects drawn from laps or position — timers, the map, the panels
    /// — read none by name and are not listed.
    public var neededChannels: [String] {
        switch self {
        case .speedometer(let params), .tachometer(let params), .gauge(let params): [params.channel]
        case .bar(let params): [params.channel]
        case .textData(let params): [params.channel]
        case .gear(let params): [params.channel]
        case .graph(let params): params.series.map(\.channel)
        case .indicator(let params): [params.channel]
        case .steeringWheel(let params): [params.channel]
        case .gForce(let params):
            [
                params.lateralChannel.isEmpty ? "lateralG" : params.lateralChannel,
                params.longitudinalChannel.isEmpty ? "longitudinalG" : params.longitudinalChannel,
            ]
        default: []
        }
    }
}

extension Project {
    /// The objects on show that have nothing to draw: their data file is read, and it has none of
    /// the channels they need. `channels` is what each data input offers once loaded; an object
    /// whose input has not been read yet is not judged.
    ///
    /// A project made from a session lays its template out whole, and a file with no engine
    /// channels left the tachometer on zero, the gear a dash and the G plot at 0.00 — said only in
    /// each object's inspector, while the window's next step was Export (#658).
    public func objectsWithoutData(_ channels: [InputID: [ChannelSummary]]) -> [DisplayObject] {
        displayObjects.filter { object in
            guard object.isVisible, let inputID = object.inputID, let offered = channels[inputID], !offered.isEmpty
            else { return false }
            let needed = object.kind.neededChannels
            guard !needed.isEmpty else { return false }
            let names = Set(offered.map(\.identifier))
            return needed.allSatisfy { !names.contains($0) }
        }
    }

    /// The channels the objects without data are waiting for, each with the labels of the objects
    /// waiting, in the order the objects are drawn. These are what *Map Attributes…* sends the
    /// user to map, so the attribute window lists them whatever else it shows (#755). `input`
    /// narrows it to the objects reading that data input.
    public func channelsWaitingForData(
        _ channels: [InputID: [ChannelSummary]], input: InputID? = nil
    ) -> [WaitingChannel] {
        var waiting: [WaitingChannel] = []
        for object in objectsWithoutData(channels) where input == nil || object.inputID == input {
            for identifier in object.kind.neededChannels where !identifier.isEmpty {
                if let index = waiting.firstIndex(where: { $0.identifier == identifier }) {
                    if !waiting[index].objects.contains(object.label) { waiting[index].objects.append(object.label) }
                } else {
                    waiting.append(WaitingChannel(identifier: identifier, objects: [object.label]))
                }
            }
        }
        return waiting
    }
}

/// A channel that objects on show need and their data file does not have (#755).
public struct WaitingChannel: Hashable, Sendable {
    /// The channel's identifier: an attribute's, such as `rpm`, for the objects a template lays out.
    public var identifier: String
    /// The labels of the objects waiting for it.
    public var objects: [String]

    public init(identifier: String, objects: [String]) {
        self.identifier = identifier
        self.objects = objects
    }

    /// What the attribute's row says of it: "RPM on the video has no data".
    public var reason: String {
        let names = ListFormatter.localizedString(byJoining: objects)
        return "\(names) on the video \(objects.count == 1 ? "has" : "have") no data"
    }
}

/// What the window says about objects with nothing to draw, before it suggests exporting (#658).
public enum ObjectsWithoutDataWording {
    /// "Give 3 gauges their data", "Give 1 gauge its data".
    public static func title(_ count: Int) -> String {
        count == 1 ? "Give 1 gauge its data" : "Give \(count) gauges their data"
    }

    /// "RPM, Gear and G have no channel in the data file and draw nothing. Map its columns to
    /// them, or remove them before you export."
    ///
    /// When the data file has channels known only by the logger's numbers (`unnamedChannels`), that
    /// is the likelier reason, and saying it is what tells the user the data is there (#755).
    public static func detail(_ labels: [String], unnamedChannels: Int = 0) -> String {
        let shown = Array(labels.prefix(3))
        let rest = labels.count - shown.count
        let names = ListFormatter.localizedString(byJoining: rest > 0 ? shown + ["\(rest) more"] : shown)
        let one = labels.count == 1
        let them = one ? "it" : "them"
        if unnamedChannels > 0 {
            // Short enough for three lines beside the bar's buttons at the window's narrowest: the
            // bar is not allowed to make the window taller (#755).
            let channels =
                unnamedChannels == 1
                ? "1 channel named only by the logger's number"
                : "\(unnamedChannels) channels named only by the logger's numbers"
            return "\(names) \(one ? "draws" : "draw") nothing: the file has \(channels). "
                + "Say which is the RPM, throttle or brake in Map Attributes."
        }
        return "\(names) \(one ? "has" : "have") no channel in the data file and \(one ? "draws" : "draw") nothing. "
            + "Map its columns to \(them), or remove \(them) before you export."
    }

    /// "Remove It" / "Remove Them".
    public static func removeTitle(_ count: Int) -> String { count == 1 ? "Remove It" : "Remove Them" }
}
