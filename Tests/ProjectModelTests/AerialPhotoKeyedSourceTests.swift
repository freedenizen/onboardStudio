import Foundation
import TelemetryKit
import Testing

@testable import ProjectModel

/// #942: the publishers that give their photos to those with a key.
@Suite("Aerial photo sources behind a key (#942)")
struct AerialPhotoKeyedSourceTests {
    @Test func theyAreThreeAndEachSaysWhereAKeyIsGot() throws {
        let keyed = AerialPhotoSource.keyed.filter { $0.measuringOnly == nil }
        #expect(AerialPhotoSource.keyed == keyed + AerialPhotoSource.measuring)
        #expect(keyed.map(\.place) == ["Denmark", "Finland", "New Zealand"])
        #expect(Set(keyed.map(\.host)).isDisjoint(with: AerialPhotoSource.all.filter { $0.key == nil }.map(\.host)))
        for source in keyed {
            let need = try #require(source.key)
            #expect(need.page.scheme == "https" && need.page.host() != nil && !need.holder.isEmpty, "\(source.id)")
            let check = try #require(source.checkURL)
            #expect(source.isOwn(check) && check.absoluteString.hasPrefix(source.endpoint.url?.absoluteString ?? "-"))
            // Only one takes it in the address alone.
            if case .query = need.place { #expect(source == .denmark) }
        }
        #expect(AerialPhotoSource.usgs.key == nil && AerialPhotoSource.usgs.checkURL == nil)
    }

    @Test func eachCoversItsOwnCountrysCircuits() {
        let expected = ["DK": "GeoDanmark Ortofoto", "FI": "MML Orthophoto", "NZ": "LINZ Basemaps"]
        for (country, id) in expected {
            let circuits = CircuitCatalog.all.filter { $0.country == country }
            #expect(circuits.count > 5, "\(country)")
            for circuit in circuits {
                #expect(AerialPhotoSource.covering(circuit).map(\.id) == [id], "\(circuit.name)")
            }
        }
    }

    @Test func theCreditIsAsTheLicenceAsks() throws {
        let day = try Date("2026-12-22T12:00:00Z", strategy: .iso8601)
        #expect(
            AerialPhotoSource.finland.credit(year: nil, fetched: day)
                == "Contains data from the National Land Survey of Finland Orthophoto 22.12.2026, CC BY 4.0")
        #expect(
            AerialPhotoSource.finland.credit
                == "Contains data from the National Land Survey of Finland Orthophoto, CC BY 4.0")
        #expect(
            AerialPhotoSource.newZealand.credit(year: nil, fetched: day)
                == "© LINZ CC BY 4.0 © Imagery Basemap contributors")
        #expect(AerialPhotoSource.denmark.credit(year: nil, fetched: day).contains("GeoDanmark"))
    }

    @Test func aRefusalIsToldFromOtherAnswers() throws {
        let words = Data(#"{"status":400,"message":"API Key Invalid: malformed"}"#.utf8)
        let linz = try #require(AerialPhotoSource.newZealand.key)
        #expect(linz.isRefusal(status: 400, words) && !linz.isRefusal(status: 400, Data("Invalid tile".utf8)))
        let finland = try #require(AerialPhotoSource.finland.key)
        #expect(finland.isRefusal(status: 401, Data()) && finland.isRefusal(status: 403, Data()))
        #expect(!finland.isRefusal(status: 400, words) && !finland.isRefusal(status: 404, Data()))
        #expect(!finland.isRefusal(status: 429, Data()) && !finland.isRefusal(status: 503, Data()))
    }
}
