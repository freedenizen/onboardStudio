import Foundation
import ProjectModel
import SceneKit
import simd

// What the road lies on: the plain and, at a circuit that has one, its aerial photo (#918).
extension TrackScene {
    /// The plain, 20 km of it just under the `lowest` of the road.
    func addGround(at lowest: SIMD3<Float>) {
        let plane = SCNPlane(width: 20_000, height: 20_000)
        plane.firstMaterial?.diffuse.contents = style.ground.cgColor
        plane.firstMaterial?.lightingModel = .lambert
        flatGround.geometry = plane
        flatGround.eulerAngles.x = -.pi / 2
        flatGround.position = SCNVector3(lowest - SIMD3(0, Float(AerialGround.flatGroundDrop), 0))
        flatGround.name = "ground"
        scene.rootNode.addChildNode(flatGround)
    }

    /// The photo on its terrain, in the place of the one before; `drawn` when another scene has it already.
    func layGround(as drawn: SCNGeometry? = nil) {
        terrain?.removeFromParentNode()
        terrain = nil
        if let ground {
            let node = SCNNode(geometry: drawn ?? Self.geometry(of: ground))
            node.name = "terrain"
            scene.rootNode.addChildNode(node)
            terrain = node
        }
        showGround()
    }

    /// With the photo on show the flat ground is drawn first and is behind everything: the terrain meets
    /// it at the border and lies centimetres above it where the road is lowest, too close to tell apart
    /// by depth from a distance.
    func showGround() {
        let shown = terrain != nil && showsPhoto
        terrain?.isHidden = !shown
        flatGround.renderingOrder = shown ? -10 : 0
        flatGround.geometry?.firstMaterial?.writesToDepthBuffer = !shown
        standOnGround()
    }

    private static func geometry(of ground: AerialGround) -> SCNGeometry {
        let geometry = ground.terrain.mesh.geometry()
        let photo = SCNMaterial()
        photo.diffuse.contents = ground.picture
        photo.diffuse.wrapS = .clamp
        photo.diffuse.wrapT = .clamp
        // Seen from behind a car the ground is nearly edge on, where a plain texture is a blur.
        photo.diffuse.mipFilter = .linear
        photo.diffuse.maxAnisotropy = 16
        photo.lightingModel = .lambert
        photo.isDoubleSided = true
        geometry.materials = [photo]
        return geometry
    }

    /// How high the photo's ground is at `place`, when it is on show and reaches there.
    private func groundHeight(at place: SIMD3<Float>) -> Float? {
        guard terrain?.isHidden == false else { return nil }
        return ground?.terrain.height(at: SIMD2(Double(place.x), Double(-place.z))).map(Float.init)
    }

    /// Puts the trackside camera's places and the corners' signs where the ground on show is. Another leg of
    /// the circuit beside this one makes a hill or a hollow there, which the plain ground does not have.
    private func standOnGround() {
        posts = Self.tracksidePosts(field.track).map { post in
            // Never lower than it is over the plain: from down in a hollow the road is out of sight.
            guard let ground = groundHeight(at: post) else { return post }
            return SIMD3(post.x, max(post.y, ground + Self.postHeight), post.z)
        }
        for sign in signs {
            let ground = groundHeight(at: sign.foot) ?? sign.foot.y
            // The label is as high over the road as ever, or over the ground where that is higher; its post
            // is as long as it takes to reach the ground.
            let top = max(sign.foot.y, ground) + Sign.height
            sign.label.position = SCNVector3(sign.foot.x, top, sign.foot.z)
            (sign.post.geometry as? SCNCylinder)?.height = CGFloat(top - ground)
            sign.post.position = SCNVector3(sign.foot.x, (top + ground) / 2, sign.foot.z)
        }
    }

    /// The least height for a camera at `place`: a metre over the photo's ground, so that none looks at a hill
    /// from the inside. The free camera orbits low, and one behind a car may be over another leg.
    func lowestCamera(at place: SIMD3<Float>) -> Float {
        groundHeight(at: place).map { $0 + 1 } ?? -.infinity
    }
}
