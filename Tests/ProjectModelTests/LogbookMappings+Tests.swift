import ProjectModel

extension LogbookMappings {
    /// For tests of the mapping alone. The app says every level, and has no such defaults (#935).
    init(allSessions: AttributeMappingTable = AttributeMappingTable(), cars: [Car] = []) {
        self.init(allSessions: allSessions, processing: DataProcessing(), cars: cars)
    }
}
