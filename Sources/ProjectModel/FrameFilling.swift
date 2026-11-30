import Foundation

/// A camera whose shape is not the frame's, filling it (#705).
///
/// A picture is aspect-fitted into its object, so a 4:3 recording in a 16:9 project had a bar
/// either side, and the default layout's gauges sat half on the picture and half on a bar. A video
/// added to fill the frame is cropped to the frame's shape instead, as **Crop** with a shape
/// chosen does. It is done once, when the video is added — never on opening a project, which
/// keeps the framing it was saved with — and it is an ordinary crop: **Reset Crop** shows the
/// whole picture again.
public enum FrameFilling {
    /// Shapes this close are the same shape: 1920 × 1088 in a 1920 × 1080 frame.
    public static let sameShape = 0.01
    /// The least of a picture filling may keep. 4:3 in 16:9 keeps three quarters and a GoPro's 8:7
    /// about two thirds; a phone held upright would keep a third, and is left whole instead.
    public static let leastKept = 0.5

    /// What is left of a picture inside `crop`, as a share of its area.
    public static func kept(_ crop: CropInsets) -> Double {
        max(0, 1 - crop.left - crop.right) * max(0, 1 - crop.top - crop.bottom)
    }

    /// Whether a picture of `pictureAspect` (width over height) leaves no bars in a box of `boxAspect`.
    public static func fills(pictureAspect: Double, boxAspect: Double) -> Bool {
        guard pictureAspect > 0, boxAspect > 0 else { return true }
        return abs(pictureAspect / boxAspect - 1) <= sameShape
    }

    /// The centred crop, as the picture is shown, that makes a picture of `pictureAspect` fill a box
    /// of `boxAspect`; `nil` when it fills it already, or when filling would cut more than
    /// `leastKept` allows.
    public static func crop(pictureAspect: Double, boxAspect: Double) -> CropInsets? {
        guard pictureAspect > 0, boxAspect > 0, !fills(pictureAspect: pictureAspect, boxAspect: boxAspect)
        else { return nil }
        let crop = CropEditing.fitted(ratio: boxAspect, pictureAspect: pictureAspect)
        guard kept(crop) >= leastKept, let cropped = shape(pictureAspect, cropped: crop),
            fills(pictureAspect: cropped, boxAspect: boxAspect)
        else { return nil }
        return crop
    }

    private static func shape(_ aspect: Double, cropped crop: CropInsets) -> Double? {
        let height = 1 - crop.top - crop.bottom
        guard height > 0 else { return nil }
        return aspect * (1 - crop.left - crop.right) / height
    }
}

/// A video file's picture in pixels, upright as the file says to show it.
public struct PictureSize: Hashable, Sendable {
    public var width: Int
    public var height: Int

    public init(width: Int, height: Int) {
        self.width = width
        self.height = height
    }
}

extension Project {
    /// Width over height of the finished video.
    public var outputAspect: Double {
        Double(settings.outputWidth) / Double(max(settings.outputHeight, 1))
    }

    /// The video object that shows `id` across the whole frame, if one does.
    func wholeFrameObject(of id: InputID) -> DisplayObject? {
        displayObjects.first { object in
            guard object.inputID == id, case .video = object.kind else { return false }
            let frame = object.frame
            return abs(frame.x) < 0.001 && abs(frame.y) < 0.001 && abs(frame.width - 1) < 0.001
                && abs(frame.height - 1) < 0.001
        }
    }

    /// The crop a video just added takes so that it fills the frame, or `nil` to leave it as it is.
    ///
    /// It is left alone when it does not play across the whole frame (picture-in-picture, a
    /// template's band or half), when it is cropped already, when the frame every video shares
    /// trims its edges, and when a video before it shows bars: a recording added to a project made
    /// with bars keeps them, so its clips stay framed alike. `sizes` are the pictures of the
    /// project's videos; one that is not known is passed over.
    public func fillingCrop(forNew id: InputID, sizes: [InputID: PictureSize]) -> CropInsets? {
        guard let input = input(id), case .video(let settings) = input.kind, let size = sizes[id],
            settings.crop == .none, self.settings.framing.crop == .none, wholeFrameObject(of: id) != nil
        else { return nil }
        let frame = outputAspect
        for earlier in videoInputs.prefix(while: { $0.id != id }) {
            guard case .video(let other) = earlier.kind, wholeFrameObject(of: earlier.id) != nil,
                let its = sizes[earlier.id],
                let aspect = FramingEditing.pictureAspect(
                    width: its.width, height: its.height, crop: other.crop, rotation: other.rotation)
            else { continue }
            if !FrameFilling.fills(pictureAspect: aspect, boxAspect: frame) { return nil }
        }
        guard
            let aspect = FramingEditing.pictureAspect(
                width: size.width, height: size.height, rotation: settings.rotation),
            let shown = FrameFilling.crop(pictureAspect: aspect, boxAspect: frame)
        else { return nil }
        return CropEditing.source(shown, rotation: settings.rotation, mirror: settings.mirror)
    }

    /// Crops the video `id`, just added, to fill the frame (`fillingCrop(forNew:sizes:)`). Returns
    /// whether it did.
    @discardableResult
    public mutating func fillFrame(withNew id: InputID, sizes: [InputID: PictureSize]) -> Bool {
        guard let crop = fillingCrop(forNew: id, sizes: sizes),
            let index = inputs.firstIndex(where: { $0.id == id }), case .video(var settings) = inputs[index].kind
        else { return false }
        settings.crop = crop
        inputs[index].kind = .video(settings)
        return true
    }
}
