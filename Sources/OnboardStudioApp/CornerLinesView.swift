import ProjectModel
import SwiftUI
import TelemetryKit

/// The two lines through the corner, drawn from GPS, with the brake points and slowest points
/// marked, on the road between the circuit's real edges where it has them (#918). A relative picture,
/// not a survey: lap-to-lap spread is about a metre and absolute accuracy one to three, and the help
/// tag says so. What it draws is worked out by `CornerPicture`.
struct CornerLinesView: View {
    let analysis: CoachingAnalysis
    let comparison: CornerComparison
    let units: CoachingUnits
    var others: [LapProfile] = []
    var road: CoachingRoad?

    /// What makes GPS poor, from Settings, as the Logbook and the caution above the corners rate it.
    @AppStorage(Preferences.gpsThresholds.key) private var thresholds = Preferences.gpsThresholds.unset

    private var format: CoachingNotes.Formatter { CoachingNotes.Formatter(units: units) }

    var body: some View {
        let picture = CornerPicture(
            analysis: analysis, comparison: comparison, others: others, road: road?.model,
            gps: road?.gps?.rated(with: GPSQuality.Options(preferenceText: thresholds)))
        return VStack(alignment: .leading, spacing: 4) {
            Canvas { context, size in
                draw(picture, in: &context, size: size)
            }
            .frame(height: 200)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
            .accessibilityLabel(description(of: picture))
            .accessibilityIdentifier("coaching.lines")
            .help(picture.help(road?.edges, format: format))
            // Rows of whole entries: an `HStack` shared the width out and broke each over two lines,
            // one of them inside a word (#457).
            FlowLayout {
                Group {
                    Label("This lap", systemImage: "line.diagonal").foregroundStyle(Color.accentColor)
                    Label(analysis.reference.label, systemImage: "line.diagonal").foregroundStyle(.secondary)
                    if !others.isEmpty {
                        Label("Other laps", systemImage: "line.diagonal").foregroundStyle(.tertiary)
                    }
                    Label("Brake point", systemImage: "circle.fill")
                    Label("Slowest", systemImage: "square.fill")
                    if picture.hasRoad {
                        Label("Road edges", systemImage: "road.lanes")
                    }
                }
                .lineLimit(1)
                .padding(.trailing, 6)
            }
            .font(.caption).foregroundStyle(.secondary)
            if let road, let caption = picture.roadCaption(road.edges, format: format) {
                Text(caption)
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("coaching.lines.road")
            }
            if let offset = analysis.delta.lateralOffset(atDistance: comparison.reference.corner.apexDistance) {
                let side = offset > 0 ? "right" : "left"
                let distance = format.metres(abs(offset))
                // Wrapped in full: in the walkthrough's column, at the window's first size, it was cut
                // to one line with nothing to give the rest (#870).
                Text("At the apex this lap ran \(distance) to the \(side) of \(analysis.referencePhrase)'s line.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func description(of picture: CornerPicture) -> String {
        let lines = picture.reference + picture.lap
        var across = ""
        if let minX = lines.map(\.x).min(), let maxX = lines.map(\.x).max(), let minY = lines.map(\.y).min(),
            let maxY = lines.map(\.y).max()
        {
            across = " It shows about \(format.metres(max(maxX - minX, maxY - minY))) from side to side."
        }
        let spoken = road.map { picture.spokenRoad($0.edges, format: format) } ?? ""
        return "Map of turn \(comparison.label): this lap's line and \(analysis.reference.label)'s line, "
            + "with the brake points and slowest points marked.\(across)\(spoken.isEmpty ? "" : " " + spoken)"
    }

    /// 1 for metres, 0.3048 for feet: the unit the scale bar is round in.
    private var metresPerUnit: Double { units.distance == .feet ? 0.3048 : 1 }

    private func draw(_ picture: CornerPicture, in context: inout GraphicsContext, size: CGSize) {
        let padding = 14.0
        // Clear of the scale bar in the bottom corner: as wide as `drawScale` makes it, with its number above.
        let bar = SIMD2(padding + size.width / 4 + 6, 30)
        guard let fit = picture.fit(in: SIMD2(size.width, size.height), padding: padding, clearing: bar) else { return }
        func place(_ point: SIMD2<Double>) -> CGPoint {
            let at = fit.place(point)
            return CGPoint(x: at.x, y: at.y)
        }
        func path(_ points: [SIMD2<Double>]) -> Path {
            var path = Path()
            path.addLines(points.map(place))
            return path
        }
        drawRoad(picture, in: &context, path: path)
        for other in picture.others {
            context.stroke(path(other), with: .color(.secondary.opacity(0.35)), lineWidth: 1)
        }
        context.stroke(path(picture.reference), with: .color(.secondary), lineWidth: 2)
        context.stroke(path(picture.lap), with: .color(.accentColor), lineWidth: 2)
        drawScale(in: &context, size: size, pointsPerMetre: fit.scale, padding: padding)
        for mark in picture.marks {
            let at = place(mark.point)
            let rect = CGRect(x: at.x - 4, y: at.y - 4, width: 8, height: 8)
            let shading: GraphicsContext.Shading = .color(mark.isReference ? .secondary : .accentColor)
            switch mark.kind {
            case .brakePoint: context.fill(Path(ellipseIn: rect), with: shading)
            case .slowest: context.fill(Path(rect), with: shading)
            }
        }
    }

    /// The road under the lines: a quiet surface and a thin edge to either side, dashed where it is still to be
    /// checked. In the reference line's colour at half its width, so that with Increase Contrast too the
    /// lines stay what is looked at.
    private func drawRoad(
        _ picture: CornerPicture, in context: inout GraphicsContext, path: ([SIMD2<Double>]) -> Path
    ) {
        for surface in picture.surface {
            var area = path(surface)
            area.closeSubpath()
            context.fill(area, with: .color(Color(nsColor: .secondarySystemFill)))
        }
        for edge in picture.edges {
            context.stroke(
                path(edge.points), with: .color(.secondary),
                style: StrokeStyle(lineWidth: 1, dash: edge.isUncertain ? [4, 3] : []))
        }
    }
}

extension CornerLinesView {
    /// A scale bar in the bottom corner, a round length in the user's distance unit (#760): the
    /// map had no numbers and no unit.
    func drawScale(in context: inout GraphicsContext, size: CGSize, pointsPerMetre: Double, padding: Double) {
        guard pointsPerMetre > 0 else { return }
        let metres = DistanceTicks.scaleLength(atMost: size.width / 4 / pointsPerMetre, metresPerUnit: metresPerUnit)
        guard metres > 0 else { return }
        let length = metres * pointsPerMetre
        let y = size.height - 8
        var bar = Path()
        bar.move(to: CGPoint(x: padding, y: y - 4))
        bar.addLine(to: CGPoint(x: padding, y: y))
        bar.addLine(to: CGPoint(x: padding + length, y: y))
        bar.addLine(to: CGPoint(x: padding + length, y: y - 4))
        context.stroke(bar, with: .color(.secondary), lineWidth: 1)
        let label = "\(Int((metres / metresPerUnit).rounded())) \(units.distance.symbol)"
        context.draw(
            Text(label).font(.caption2).foregroundStyle(.secondary), at: CGPoint(x: padding, y: y - 5),
            anchor: .bottomLeading)
    }
}
