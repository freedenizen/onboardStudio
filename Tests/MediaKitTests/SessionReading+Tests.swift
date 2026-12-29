import ProjectModel

extension SessionReading {
    /// For tests of a session's own file. The app says which other loggers are read, and has no such default (#936).
    init(mapping: AttributeMappingTable, processing: DataProcessing) {
        self.init(mapping: mapping, processing: processing, loggers: [])
    }
}
