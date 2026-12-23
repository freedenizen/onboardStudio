import CryptoKit
import Foundation
import Testing

@testable import ProjectModel

/// #942: a company's logo goes on its picture as it came. That the built app has both is
/// `SatellitePictureUITests.testTheAppHasBothCompaniesLogos`: the app shows nothing for an image it has not got.
@Suite("The logos on satellite pictures (#942)")
struct SatelliteLogoTests {
    static let app = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../App").standardized

    /// The files the companies give for a map. A newer one is put here with its own hash.
    static let hashes = [
        "MapboxLogo": "5264953cff7019fac1291eb3e2220f8b52f0551ab652a0803484c537ec6eb438",
        "MapTilerLogo": "c2fef38a1e77e9ff774dc1b21a2e931c81eab12191395be726c594404e4bf332",
    ]

    @Test func eachCompanysLogoIsThereAsItCame() throws {
        let companies = AerialPhotoSource.measuring.compactMap(\.measuringOnly)
        #expect(Set(companies.map(\.logo)) == Set(Self.hashes.keys))
        for company in companies {
            let file = try Data(contentsOf: Self.app.appending(path: "Logos/\(company.logo).svg"))
            let hash = SHA256.hash(data: file).map { String(format: "%02x", $0) }.joined()
            #expect(hash == Self.hashes[company.logo], "\(company.logo) was changed")
            #expect(company.home.scheme == "https" && company.home.host()?.hasPrefix("www.map") == true)
        }
    }
}
