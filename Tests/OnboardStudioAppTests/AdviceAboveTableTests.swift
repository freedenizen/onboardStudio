import AppKit
import SwiftUI
import Testing

@testable import OnboardStudioApp

/// The advice over the corners table, in a window that is not seen: who has how much of its height (#1077).
@MainActor
@Suite("The advice above the corners table (#1077)", .serialized)
struct AdviceAboveTableTests {
    init() throws { try AppTestSupport.requireOwnFolders() }

    @Observable @MainActor
    final class Stage {
        var adviceHeight: CGFloat = 0
        var planLines = 0
        @ObservationIgnored var table = CGRect.zero
        @ObservationIgnored var adviceBottom = CGFloat.zero
    }

    private struct Staged: View {
        let stage: Stage

        var body: some View {
            AdviceAboveTable(planLines: stage.planLines) {
                Color.clear.frame(height: stage.adviceHeight)
                    .onGeometryChange(for: CGFloat.self) {
                        $0.frame(in: .global).maxY
                    } action: {
                        stage.adviceBottom = $0
                    }
            } table: {
                Color.clear.onGeometryChange(for: CGRect.self) {
                    $0.frame(in: .global)
                } action: {
                    stage.table = $0
                }
            }
            .ignoresSafeArea()
        }
    }

    private static func window(_ stage: Stage, height: CGFloat) -> NSWindow {
        let window = NSWindow(contentViewController: NSHostingController(rootView: Staged(stage: stage)))
        window.isReleasedWhenClosed = false
        window.styleMask = [.borderless]
        window.alphaValue = 0
        window.setContentSize(CGSize(width: 600, height: height))
        window.setFrameOrigin(CGPoint(x: -9_000, y: -9_000))
        window.orderBack(nil)
        return window
    }

    /// Until `holds`, or a few seconds.
    private static func wait(_ window: NSWindow, until holds: () -> Bool) async throws {
        for _ in 0..<60 {
            window.layoutIfNeeded()
            if holds() { return }
            try await Task.sleep(for: .milliseconds(50))
        }
    }

    /// 12 points are between the two.
    @Test(arguments: [
        // Room for both: the advice has its height, and the table all the rest.
        (window: CGFloat(600), advice: CGFloat(300), table: CGFloat(288)),
        (window: 412, advice: 300, table: 100),
        // Not enough: the table has its least, however tall the advice.
        (window: 411, advice: 300, table: 100),
        (window: 400, advice: 500, table: 100),
        (window: 250, advice: 2_000, table: 100),
    ]) func theTableHasItsRowsAndTheAdviceWhatItNeeds(window height: CGFloat, advice: CGFloat, table: CGFloat)
        async throws
    {
        let stage = Stage()
        stage.adviceHeight = advice
        let window = Self.window(stage, height: height)
        defer { window.close() }
        try await Self.wait(window) { abs(stage.table.height - table) < 1 && abs(stage.table.maxY - height) < 1 }
        #expect(abs(stage.table.height - table) < 1, "\(stage.table)")
        #expect(abs(stage.table.maxY - height) < 1, "it ends where the window does: \(stage.table)")
    }

    /// As when a corner's detail opens beside it, and closes.
    @Test func theAdviceGrowsAndShrinksWithoutTheTablesRows() async throws {
        let stage = Stage()
        stage.adviceHeight = 200
        let window = Self.window(stage, height: 500)
        defer { window.close() }
        for (advice, table) in [(200, 288), (450, 100), (200, 288)] as [(CGFloat, CGFloat)] {
            stage.adviceHeight = advice
            try await Self.wait(window) { abs(stage.table.height - table) < 1 }
            #expect(abs(stage.table.height - table) < 1, "\(advice): \(stage.table)")
        }
    }

    /// Lines the plan is given come below what is on show: its end is brought there. Taller advice alone is not.
    @Test func thePlansNewLinesAreShown() async throws {
        let stage = Stage()
        stage.adviceHeight = 400
        let window = Self.window(stage, height: 400)
        defer { window.close() }
        try await Self.wait(window) { abs(stage.adviceBottom - 400) < 1 && stage.table.height > 0 }
        stage.adviceHeight = 450
        try await Self.wait(window) { abs(stage.adviceBottom - 450) < 1 }
        #expect(abs(stage.adviceBottom - 450) < 1, "it scrolled by itself: \(stage.adviceBottom)")
        (stage.adviceHeight, stage.planLines) = (520, 3)
        try await Self.wait(window) { abs(stage.adviceBottom - 288) < 1 }
        #expect(abs(stage.adviceBottom - 288) < 1, "\(stage.adviceBottom)")
    }
}
