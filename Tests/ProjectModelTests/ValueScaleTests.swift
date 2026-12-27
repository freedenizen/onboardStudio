import Foundation
import Testing

@testable import ProjectModel

/// The box beside each slider shows and takes the value as the user thinks of it (#266).
@Suite struct ValueScaleTests {
    @Test func percentReadsAsWholeNumbers() {
        #expect(ValueScale.percent.shown(0.12) == 12)
        #expect(ValueScale.percent.stored(12, in: 0...0.45) == 0.12)
        #expect(ValueScale.percent.shown(0...0.45) == 0...45)
    }

    @Test func typedValuesAreHeldToTheSlidersRange() {
        #expect(ValueScale.percent.stored(500, in: 0...0.45) == 0.45)
        #expect(ValueScale.percent.stored(-3, in: 0...0.45) == 0)
        #expect(ValueScale.plain().stored(200, in: -180...180) == 180)
    }

    @Test func aZoomReadsAsWhatItAdds() {
        let scale = ValueScale.percentAboveOne
        #expect(abs(scale.shown(1.08) - 8) < 1e-9)
        #expect(abs(scale.stored(8, in: 1...1.5) - 1.08) < 1e-9)
        #expect(scale.shown(1...1.5) == 0...50)
    }

    @Test func arrowKeysStepAsTheSliderDoes() {
        #expect(ValueScale.percent.keyStep(sliderStep: nil) == 1)
        #expect(ValueScale.percent.keyStep(sliderStep: 0.05) == 5)
        #expect(ValueScale.plain(fractionDigits: 1).keyStep(sliderStep: nil) == 0.1)
        #expect(ValueScale.plain().keyStep(sliderStep: 1) == 1)
    }

    @Test func aValueThatIsNotANumberFallsToTheBottom() {
        #expect(ValueScale.percent.stored(.nan, in: 0.2...1) == 0.2)
    }

    @Test func newGraphsPutNowInTheMiddle() {
        #expect(GraphParams(series: []).playheadPosition == GraphParams.middlePlayheadPosition)
        #expect(GraphParams.middlePlayheadPosition == 0.5)
    }
}

/// A number field reads its own text back when it is left (#934).
@Suite struct TypedNumberTests {
    @Test func aValueShownWithFewerDecimalsIsNotTyped() {
        #expect(!TypedNumber.isTyped(47.000905, over: 47.000_904_6, fractionDigits: 6))
        #expect(!TypedNumber.isTyped(-122.460_417, over: -122.460_416_667, fractionDigits: 6))
        #expect(!TypedNumber.isTyped(10.071, over: 10.071_428, fractionDigits: 3))
        #expect(!TypedNumber.isTyped(3, over: 3.4, fractionDigits: 0))
        #expect(!TypedNumber.isTyped(90, over: 90, fractionDigits: 3))
    }

    @Test func anotherNumberIs() {
        #expect(TypedNumber.isTyped(47.000906, over: 47.000_904_6, fractionDigits: 6))
        #expect(TypedNumber.isTyped(-1, over: 1, fractionDigits: 0))
        // More decimals than are shown can only have been typed.
        #expect(TypedNumber.isTyped(10.0712, over: 10.0714, fractionDigits: 3))
    }

    /// A field shows one of the two numbers beside a value halfway between them; the other can only have been typed.
    @Test(arguments: [(2.5, 0), (3.5, 0), (-2.5, 0), (0.125, 2), (0.375, 2)])
    func halfwayOnlyTheOneShownIsNot(value: Double, digits: Int) throws {
        let style = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(0...digits))
        let shown = try Double(style.format(value), format: style)
        let other = 2 * value - shown
        #expect(shown != value)
        #expect(!TypedNumber.isTyped(shown, over: value, fractionDigits: digits))
        #expect(TypedNumber.isTyped(other, over: value, fractionDigits: digits))
    }

    @Test func clearingAFieldAndFillingAnEmptyOneAre() {
        #expect(TypedNumber.isTyped(nil, over: 2, fractionDigits: 3))
        #expect(TypedNumber.isTyped(2, over: nil, fractionDigits: 3))
        #expect(!TypedNumber.isTyped(nil, over: nil, fractionDigits: 3))
    }
}
