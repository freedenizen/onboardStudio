import MediaKit
import ProjectModel

extension AerialPhotoKeys {
    /// The driver's keys, in the login keychain; under UI tests in memory, with nothing sent.
    static let shared = AerialPhotoKeys(
        store: UITestSupport.isActive ? InMemoryAerialPhotoKeyStore() : KeychainAerialPhotoKeyStore(),
        load: AerialPhotoService.answer
    ) { source in
        AerialPhotos.shared.keyChanged(of: source)
        LogbookModel.shared.fetchNewAerialPhotos()
    }

    /// Opens Settings at the field for `source`.
    func show(_ source: AerialPhotoSource, in openSettings: () -> Void) {
        wanted = source.id
        openSettings()
    }
}
