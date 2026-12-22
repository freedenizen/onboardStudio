import CoreGraphics
import Foundation
import TelemetryKit
import Testing

@testable import MediaKit
@testable import ProjectModel

/// #942: who is asked, and what is said, where a publisher wants a key.
@Suite("What a circuit's photo wants a key for (#942)")
struct AerialPhotoPlanKeysTests {
    typealias Plan = AerialPhotoPlan
    static let denmark = AerialPhotoSource.denmark

    static func danish() throws -> Circuit { try #require(CircuitCatalog.circuit(id: "Q194546")) }
    static let entered = Plan.Keys(entered: [denmark.id])
    static let refused = Plan.Keys(entered: [denmark.id], refused: [denmark.id])
    static let notRead = Plan.Keys(entered: [denmark.id], notRead: [denmark.id])

    @Test func aSourceIsAskedOnlyWithItsKey() throws {
        let circuit = try Self.danish()
        #expect(Plan.sources(at: circuit, record: nil).isEmpty)
        #expect(Plan.sources(at: circuit, record: nil, keys: .init(entered: ["LINZ Basemaps"])).isEmpty)
        #expect(Plan.sources(at: circuit, record: nil, keys: Self.entered) == [Self.denmark])
        // A refused one is left alone until it changes, but for the button: a new key takes a while to work.
        #expect(Plan.sources(at: circuit, record: nil, keys: Self.refused).isEmpty)
        #expect(Plan.sources(at: circuit, record: nil, keys: Self.refused, byHand: true) == [Self.denmark])
        #expect(Plan.sources(at: circuit, record: nil, keys: Self.notRead).isEmpty)
        #expect(Plan.sources(at: circuit, record: nil, keys: Self.notRead, byHand: true) == [Self.denmark])
        // A refusal of a key that has been removed is of nothing.
        #expect(Plan.sources(at: circuit, record: nil, keys: .init(refused: [Self.denmark.id]), byHand: true).isEmpty)
    }

    @Test func theLogbooksSessionsAreDueOnceThereIsAKey() throws {
        let circuit = try Self.danish()
        let entries = [AerialPhotoPlanTests.session(at: circuit.id, day: 3)]
        func due(_ keys: Plan.Keys, _ record: AerialPhotoRecord? = nil) -> Int {
            let records = record.map { [circuit.id: $0] } ?? [:]
            return Plan.due(
                in: entries, since: AerialPhotoPlanTests.began, records: records, keys: keys,
                now: AerialPhotoPlanTests.began.addingTimeInterval(4 * 86_400)
            ).count
        }
        #expect(due(.none) == 0 && due(Self.entered) == 1 && due(Self.refused) == 0)
        // With a neighbour's photo of a part of the place, held against these sessions already.
        var part = try AerialPhotoPlanTests.record(circuit, photo: true, through: 3)
        part.source = "Some neighbour"
        #expect(due(Self.entered, part) == 0)
        part.wantingKey = [Self.denmark.id]
        #expect(due(.none, part) == 0 && due(Self.entered, part) == 1 && due(Self.refused, part) == 0)
    }

    @Test func theCardSaysThatAKeyIsWantedOrWasRefused() throws {
        let circuit = try Self.danish()
        #expect(Plan.line(for: circuit, record: nil) == "Aerial photos of Denmark need a free key of your own")
        #expect(Plan.keyWanted(at: circuit, record: nil, keys: .none) == .init(source: Self.denmark, reason: .missing))
        #expect(Plan.line(for: circuit, record: nil, keys: Self.entered) == nil, "nobody has asked yet")
        #expect(Plan.keyWanted(at: circuit, record: nil, keys: Self.entered) == nil)
        #expect(
            Plan.line(for: circuit, record: nil, keys: Self.refused)
                == "No aerial photo yet: the Danish data service Datafordeleren refused your key")
        #expect(
            Plan.keyWanted(at: circuit, record: nil, keys: Self.refused)
                == .init(source: Self.denmark, reason: .refused)
        )

        // One the keychain does not give is neither missing nor refused, and no fault of the connection.
        #expect(
            Plan.line(for: circuit, record: nil, keys: Self.notRead)
                == "No aerial photo yet: the keychain did not give your key for Denmark")
        #expect(
            Plan.keyWanted(at: circuit, record: nil, keys: Self.notRead)
                == .init(source: Self.denmark, reason: .notRead))

        // It answered that it has none, and its key is of no use there now.
        var none = try AerialPhotoPlanTests.record(circuit, photo: false)
        none.source = Self.denmark.id
        #expect(Plan.line(for: circuit, record: none, keys: Self.refused) == "No aerial photo for this area")
        #expect(Plan.keyWanted(at: circuit, record: none, keys: Self.refused) == nil)

        // A photo that is there stays, with its credit, when the key has gone.
        var kept = try AerialPhotoPlanTests.record(circuit, photo: true)
        kept.source = Self.denmark.id
        #expect(
            Plan.line(for: circuit, record: kept)
                == "Aerial photo: GeoDanmark-ortofoto, GeoDanmark and Klimadatastyrelsen, CC BY 4.0")
        #expect(Plan.keyWanted(at: circuit, record: kept, keys: .none) == nil)
        // Where nobody has any, key or not, nothing has changed.
        let silverstone = try AerialPhotoPlanTests.circuit("Silverstone")
        #expect(
            Plan.line(for: silverstone, record: nil) == "No open aerial photos for this country (United Kingdom)")
    }

    @Test func trackEdgesSaysWhereTheKeyGoesAndWhatIsSent() throws {
        let circuit = try Self.danish()
        #expect(
            Plan.whyNoPhoto(of: circuit, record: nil)
                == "A circuit's edges are measured on its aerial photo, and put right on it. Photos of Denmark come "
                + "from the Danish data service Datafordeleren, which gives them to anybody with a free key of "
                + "their own. Enter yours in Settings.")
        #expect(
            Plan.whyNoPhoto(of: circuit, record: nil, keys: Self.refused)
                == "The Danish data service Datafordeleren refused your key, so there is no photo to measure the "
                + "edges on. Check the key in Settings. A new one can take some minutes to begin to work.")
        #expect(
            Plan.whyNoPhoto(of: circuit, record: nil, keys: Self.notRead)
                == "The keychain did not give your key for Denmark, so nobody was asked for a photo to measure the "
                + "edges on. Unlock the keychain or let the app use the key, and try again.")
        #expect(
            Plan.whyNoPhoto(of: circuit, record: nil, keys: Self.entered)
                .hasSuffix("is sent a box around the circuit and your key."))
        let thunderhill = try AerialPhotoPlanTests.circuit("Thunderhill")
        #expect(
            Plan.whyNoPhoto(of: thunderhill, record: nil)
                .hasSuffix("is sent a box around the circuit and nothing else."))
    }

    /// Finland's free photos go no finer than about 1.2 m: the fixture's, seen as coarsely, is still measured.
    @Test func edgesCanBeMeasuredOnAPhotoAsCoarseAsFinlands() throws {
        let photo = try FixtureCircuitEdgesTests.photo()
        let fine = photo.background.image
        func drawn(_ image: CGImage, _ width: Int, _ height: Int) throws -> CGImage {
            let context = try #require(
                CGContext(
                    data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return try #require(context.makeImage())
        }
        let small = try drawn(fine, fine.width / 2, fine.height / 2)
        let coarse = try #require(
            AerialPhoto(
                record: photo.record, extent: try #require(photo.record.asked),
                image: try drawn(small, fine.width, fine.height)))
        let laps = try #require(EdgeMeasurement.Laps(of: try FixtureCircuitEdgesTests.session.get()))
        let edges = try EdgeMeasurement.measure(coarse, along: laps).get()
        let offsets = try #require(EdgeOffsets.read(edges, reference: laps.reference, laps: laps.all))
        #expect(offsets.left.allSatisfy { abs($0.offset - 5.5) < 1.2 })
        #expect(offsets.right.allSatisfy { abs($0.offset - 6.5) < 1.2 })
    }
}
