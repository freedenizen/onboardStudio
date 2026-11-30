import Foundation
import Testing

@testable import ProjectModel

@Suite("Temperature and distance units (#651)")
struct DisplayUnitsTests {
    let us = Locale(identifier: "en_US")
    let uk = Locale(identifier: "en_GB")
    let germany = Locale(identifier: "de_DE")

    @Test func theRegionChoosesWhileNothingIsChosen() {
        #expect(TemperatureDisplayUnit.regional(us) == .fahrenheit)
        #expect(TemperatureDisplayUnit.regional(uk) == .celsius)
        #expect(TemperatureDisplayUnit.regional(germany) == .celsius)
        // Miles where the roads are signed in them: the UK reads Celsius and drives miles.
        #expect(DistanceDisplayUnit.regional(us) == .miles)
        #expect(DistanceDisplayUnit.regional(uk) == .miles)
        #expect(DistanceDisplayUnit.regional(germany) == .kilometres)
        #expect(TemperatureDisplayUnit.chosen("", locale: us) == .fahrenheit)
        #expect(DistanceDisplayUnit.chosen("", locale: germany) == .kilometres)
    }

    @Test func aChoiceStandsWhateverTheRegion() {
        #expect(TemperatureDisplayUnit.chosen("C", locale: us) == .celsius)
        #expect(TemperatureDisplayUnit.chosen("F", locale: germany) == .fahrenheit)
        #expect(DistanceDisplayUnit.chosen("km", locale: us) == .kilometres)
        #expect(DistanceDisplayUnit.chosen("mi", locale: germany) == .miles)
        // Text that is neither is no choice.
        #expect(TemperatureDisplayUnit.chosen("kelvin", locale: germany) == .celsius)
    }

    @Test func aTemperatureIsWrittenToTheDegree() {
        #expect(TemperatureDisplayUnit.celsius.text(celsius: 23.6) == "24 °C")
        #expect(TemperatureDisplayUnit.fahrenheit.text(celsius: 24) == "75 °F")
        #expect(TemperatureDisplayUnit.fahrenheit.text(celsius: 0) == "32 °F")
        #expect(TemperatureDisplayUnit.celsius.range(celsius: 15, 25) == "15–25 °C")
        #expect(TemperatureDisplayUnit.fahrenheit.range(celsius: 15, 25) == "59–77 °F")
    }

    @Test func aFieldShowsATenthAtMostAndReadsBackWhatWasTyped() throws {
        #expect(TemperatureDisplayUnit.celsius.fieldText(celsius: 24) == "24")
        #expect(TemperatureDisplayUnit.celsius.fieldText(celsius: 21.5) == "21.5")
        #expect(TemperatureDisplayUnit.fahrenheit.fieldText(celsius: 21.5) == "70.7")
        #expect(TemperatureDisplayUnit.fahrenheit.fieldText(celsius: 25) == "77")
        // Seventy-five typed in Fahrenheit is seventy-five shown again, whatever Celsius holds it.
        let stored = try #require(TemperatureDisplayUnit.fahrenheit.celsius(fromField: "75"))
        #expect(abs(stored - 23.888_888) < 0.001)
        #expect(TemperatureDisplayUnit.fahrenheit.fieldText(celsius: stored) == "75")
        #expect(TemperatureDisplayUnit.celsius.celsius(fromField: " 21,5 ") == 21.5)
        #expect(TemperatureDisplayUnit.fahrenheit.celsius(fromField: "warm") == nil)
    }

    @Test func aDistanceIsWrittenToTheWholeUnit() {
        #expect(DistanceDisplayUnit.kilometres.text(meters: 412_400) == "412 km")
        #expect(DistanceDisplayUnit.miles.text(meters: 412_400) == "256 mi")
        #expect(abs(DistanceDisplayUnit.miles.value(meters: 1609.344) - 1) < 1e-9)
    }

    @Test func aSessionsConditionsSayTheAirInTheUnit() {
        let conditions = SessionConditions(weather: .sunny, track: .dry, ambientCelsius: 24, tyres: "RE-71RS")
        #expect(conditions.summary == "Sunny · Dry · 24 °C · RE-71RS")
        #expect(conditions.summary(temperature: .fahrenheit) == "Sunny · Dry · 75 °F · RE-71RS")
        #expect(SessionConditions().summary(temperature: .fahrenheit).isEmpty)
    }

    @Test func aSeasonsDistanceIsInTheUnit() {
        var summary = SeasonSummary.make(entries: [], year: 2026)
        summary.distanceMeters = 412_400
        #expect(summary.lines.contains("412 km driven"))
        #expect(summary.lines(distance: .miles).contains("256 mi driven"))
        #expect(!summary.lines(distance: .miles).contains { $0.contains(" km") })
    }
}
