import CoreGraphics
import Foundation
import ProjectModel
import TelemetryKit

/// A picture of what a template lays out (#44), for the Templates window's cards and the Save as
/// Template sheet: its camera areas as a dim stand-in for footage, and its overlays drawn as they
/// are before any data is loaded — which is how they look in a new project from it — except a map,
/// which draws a made-up circuit rather than nothing (#845).
public enum TemplateThumbnail {
    public static func image(of template: ProjectTemplate, width: Int = 320) -> CGImage? {
        DrawingTurn.take { drawn(template, width: width) }
    }

    private static func drawn(_ template: ProjectTemplate, width: Int) -> CGImage? {
        let settings = template.settings
        let aspect = Double(max(1, settings.outputHeight)) / Double(max(1, settings.outputWidth))
        let height = max(1, Int((Double(width) * aspect).rounded()))
        guard
            let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: PixelBuffers.colorSpace,
                bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue)
        else { return nil }
        let size = CGSize(width: width, height: height)
        context.translateBy(x: 0, y: size.height)
        context.scaleBy(x: 1, y: -1)

        let project = Project(settings: settings, displayObjects: template.displayObjects, timeline: template.timeline)
        // A template has no data, and a map with none draws nothing, so its maps are given a
        // made-up circuit to draw, as a gauge draws its face with no reading (#845).
        let objects = project.displayObjects(at: 0).map { object in
            guard case .trackMap = object.kind, object.inputID == nil else { return object }
            var placed = object
            placed.inputID = placeholderInput
            return placed
        }
        drawBackdrop(in: context, size: size)
        for object in objects where object.isVisible {
            guard case .video = object.kind else { continue }
            drawCameraArea(object.frame.scaled(toWidth: size.width, height: size.height), in: context)
        }
        context.saveGState()
        context.setAlpha(settings.overlayOpacity)
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        let sessions = [placeholderInput: placeholderCircuit]
        for overlay in RenderPlanner.overlays(for: project, objects: objects, sessions: sessions) {
            context.saveGState()
            overlay.draw(in: context, size: size, time: 0)
            context.restoreGState()
        }
        context.endTransparencyLayer()
        context.restoreGState()
        return context.makeImage()
    }

    /// What a template's maps read: no input of the template's, which has none.
    static let placeholderInput = InputID()

    /// One lap of a circuit nobody drives, for a template's map to draw: a closed loop with a
    /// hairpin, a long straight and a few bends, about 2 km round, driven at a steady 30 m/s.
    static let placeholderCircuit: TelemetrySession = {
        let steps = 240
        let lapTime = 70.0
        var times: [Double] = []
        var latitudes: [Double] = []
        var longitudes: [Double] = []
        for step in 0...steps {
            let fraction = Double(step) / Double(steps)
            let angle = fraction * 2 * .pi
            // A star-shaped loop in polar form: never crosses itself while the radius stays above 0.
            let radius = 1 + 0.32 * sin(2 * angle + 0.4) + 0.12 * cos(3 * angle) - 0.08 * sin(5 * angle)
            let east = radius * cos(angle) * 360
            let north = radius * sin(angle) * 220
            times.append(fraction * lapTime)
            latitudes.append(north / 111_000)
            longitudes.append(east / 111_000)
        }
        return TelemetrySession(
            info: SessionInfo(sourceFormat: "placeholder"),
            channels: [
                Channel(role: .latitude, name: "Latitude", unit: .degrees, times: times, values: latitudes),
                Channel(role: .longitude, name: "Longitude", unit: .degrees, times: times, values: longitudes),
                Channel(
                    role: .speed, name: "Speed", unit: .metersPerSecond, times: times,
                    values: Array(repeating: 30, count: times.count)),
            ],
            laps: [Lap(number: 1, start: 0, end: lapTime, isComplete: true)])
    }()

    /// Dusk over tarmac: dark enough that white overlays read, not so dark it looks like an error.
    static func drawBackdrop(in context: CGContext, size: CGSize) {
        let colors = [
            PixelBuffers.color(red: 0.24, green: 0.28, blue: 0.34),
            PixelBuffers.color(red: 0.10, green: 0.10, blue: 0.11),
        ]
        guard let gradient = CGGradient(colorsSpace: PixelBuffers.colorSpace, colors: colors as CFArray, locations: nil)
        else { return }
        context.drawLinearGradient(
            gradient, start: .zero, end: CGPoint(x: 0, y: size.height), options: [.drawsAfterEndLocation])
    }

    /// A second camera's picture-in-picture, outlined so the layout reads without footage.
    static func drawCameraArea(_ rect: CGRect, in context: CGContext) {
        // The main camera fills the frame and is what the backdrop already stands for.
        guard rect.width < CGFloat(context.width) * 0.98 || rect.height < CGFloat(context.height) * 0.98 else { return }
        context.setFillColor(PixelBuffers.color(red: 0.32, green: 0.36, blue: 0.42))
        context.fill(rect)
        context.setStrokeColor(PixelBuffers.color(red: 0.6, green: 0.64, blue: 0.7))
        context.setLineWidth(1)
        context.stroke(rect.insetBy(dx: 0.5, dy: 0.5))
    }
}
