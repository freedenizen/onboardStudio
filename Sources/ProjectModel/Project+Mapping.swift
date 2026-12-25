import Foundation

extension Project {
    /// What a data input of this video is read and shown with: the one place that says which attribute
    /// mapping is in force for it (#933).
    ///
    /// An input that follows the Logbook has its copy of the Logbook's chain (`logbookMapping`) and nothing
    /// else: not its own table, not the video's, and not `allSessions`, the mapping in Settings, which the
    /// copy has in it already. So it draws the same on a Mac with other settings, or with no Logbook. Any
    /// other input has the chain it always had: its own, then the video's, then the one in Settings.
    public func mappingResolver(
        for settings: DataInputSettings, allSessions: AttributeMappingTable
    ) -> AttributeMappingResolver {
        if let copy = settings.logbookMapping { return AttributeMappingResolver(input: copy) }
        return AttributeMappingResolver(
            global: allSessions, project: self.settings.attributeMappings, input: settings.attributeMappings)
    }
}

extension AttributeMappingResolver {
    /// The chain as one table: for every attribute, what `resolved(_:)` says.
    public var folded: AttributeMappingTable { input.filled(from: project).filled(from: global) }
}
