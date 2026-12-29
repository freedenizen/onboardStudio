import Foundation
import Testing

@testable import TelemetryKit

/// #935: what is said of a calculated field's expression while it is typed.
@Suite("What is wrong with an expression (#935)")
struct ExpressionFaultTests {
    @Test(arguments: [
        "speed * 3.6", "if(brake > 50, 1, 0)", "[aux:Oil temp] - obd:Coolant", "MAX(1, rpm, 3)", "-5", "!(gear == 2)",
        "clamp(abs(lateralG), 0, 1.5)", "min(speed)",
    ])
    func nothingIsWrongWithAGoodOne(_ text: String) {
        #expect(ExpressionFault.of(text) == nil)
    }

    @Test(arguments: [
        ("speed *", "missing at the end"), ("(speed + 1", "“)” is missing"), ("speed )", "“)” is out of place"),
        ("* 2", "“*” is out of place"), ("Oil temp", "before “temp”"), ("[aux:Oil", "needs a “]”"),
        ("1.2.3", "not a number"), ("kph = speed * 3.6", "after the “=”"), ("speed × 2", "Use “*”"),
        ("speed $ 2", "“$” means nothing"),
    ])
    func whatCannotBeReadSaysWhy(_ text: String, _ said: String) throws {
        let message = try #require(ExpressionFault.of(text)).message
        #expect(message.contains(said), "\(message)")
    }

    /// These are read without an error and never have a value, so the field would silently be nothing.
    @Test(arguments: [
        ("average(speed, rpm)", "no function called “average”"), ("clamp(speed, 1)", "clamp(value, lowest, highest)"),
        ("abs()", "abs(value)"), ("tyre + 1", "no channel called “tyre”"), ("RPM / 2", "is written rpm"),
        ("1 + max(2, abs(tyre))", "[aux:tyre]"),
    ])
    func whatCanNeverHaveAValueSaysWhy(_ text: String, _ said: String) throws {
        #expect(try Expression(text).evaluate { ChannelRole(identifier: $0) == nil ? nil : 1 } == nil)
        let message = try #require(ExpressionFault.of(text)).message
        #expect(message.contains(said), "\(message)")
    }

    /// Every function the message lists is one the language has, called as it says.
    @Test func theFunctionsNamedAreTheOnesThereAre() throws {
        for call in [
            "abs(1)", "sqrt(1)", "floor(1)", "ceil(1)", "round(1)", "min(1, 2)", "max(1, 2)", "pow(1, 2)",
            "clamp(1, 0, 2)", "if(1, 2, 3)",
        ] {
            #expect(ExpressionFault.of(call) == nil)
            #expect(try Expression(call).evaluate { _ in nil } != nil)
        }
    }

    @Test(arguments: [
        ChannelRole.speed, .aux("Oil temp"), .aux("2nd"), .obd("Coolant"), .canbus("analog_1"), .aux("a-b"), .aux("é"),
    ])
    func aChannelIsWrittenSoThatItIsReadBack(_ role: ChannelRole) throws {
        let text = Expression.reference(to: role)
        #expect(try Expression("\(text) + 1").references == [role.identifier])
        #expect(try Expression("1 + \(text)").references == [role.identifier])
    }
}
