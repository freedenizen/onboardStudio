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

    /// The photo on its terrain, in the place of the one before.
    func layGround() {
        terrain?.removeFromParentNode()
        terrain = nil
        if let ground {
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
            let node = SCNNode(geometry: geometry)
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
    }
}
