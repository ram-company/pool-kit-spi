internal import CoreGraphics
import Foundation
@_spi(PoolCLI) public import PoolFaces
internal import SwiftMacros
internal import Vision

/// The face vector macOS makes for its own Photos app. It is not public API, so every name is
/// resolved at run time and anything unexpected (no such class, no answer, another shape) reads as
/// "not available here": the caller then uses an open model. The request's revision is only ever
/// read, never set: an older one raises an Objective-C exception, which Swift cannot catch.
public struct AppleFaceprintEmbedder: FaceEmbedder {
    public var source: String { FaceEmbedders.appleSourceID }

    private static let requestClass: VNImageBasedRequest.Type? = {
        let name: String = #Obfuscate("VNCreateFaceprintRequest")
        guard let found = NSClassFromString(name) as? VNImageBasedRequest.Type else { return nil }
        // Takes faces the public way, or at least has the setter Vision's own requests have.
        guard found.conforms(to: (any VNFaceObservationAccepting).self) || found.instancesRespond(to: inputSetter) else { return nil }
        return found
    }()

    private static let inputSetter = NSSelectorFromString("setInputFaceObservations:")

    /// Whether this macOS gives the vector in the shape this code knows: decided once, by asking for
    /// the vector of a made-up face box on a blank picture, so a pass never changes its mind midway.
    private static let isAvailable: Bool = {
        guard requestClass != nil, let context = CGContext(
            data: nil, width: 128, height: 128, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue,
        ) else { return false }
        context.setFillColor(CGColor(gray: 0.5, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 128, height: 128))
        guard let image = context.makeImage() else { return false }
        let face = VNFaceObservation(boundingBox: CGRect(x: 0.25, y: 0.25, width: 0.5, height: 0.5))
        let photo = FacePhoto(image: image, handler: VNImageRequestHandler(cgImage: image, options: [:]), faces: [face])
        return AppleFaceprintEmbedder().vectors(for: photo)?.first.flatMap(\.self) != nil
    }()

    /// The embedder where this macOS gives the vector, else nil; the self-test runs on first ask.
    public static var available: (any FaceEmbedder)? { isAvailable ? AppleFaceprintEmbedder() : nil }

    public var revision: String { Self.requestClass.map { "\($0.defaultRevision)" } ?? "none" }

    public func vectors(for photo: FacePhoto) -> [FaceVector?]? {
        guard let requestClass = Self.requestClass else { return nil }
        let request = requestClass.init()
        if let accepting = request as? any VNFaceObservationAccepting {
            accepting.inputFaceObservations = photo.faces
        } else if request.responds(to: Self.inputSetter) {
            request.setValue(photo.faces, forKey: "inputFaceObservations")
        } else {
            return nil
        }
        guard (try? photo.handler.perform([request])) != nil, let results = request.results else { return nil }
        var vectors = [FaceVector?](repeating: nil, count: photo.faces.count)
        for result in results {
            guard let face = result as? VNFaceObservation else { return nil }
            let vector: FaceVector?
            switch Self.vector(of: face) {
            case .vector(let found): vector = found
            // A face macOS made no vector for stays without one; the photo's other faces keep theirs.
            case .none: vector = nil
            case .unknownShape: return nil
            }
            let nearest = photo.faces.indices.max { overlap(photo.faces[$0], face) < overlap(photo.faces[$1], face) }
            if let nearest, overlap(photo.faces[nearest], face) >= FaceAnchor.minimumOverlap { vectors[nearest] = vector }
        }
        return vectors
    }

    private func overlap(_ one: VNFaceObservation, _ other: VNFaceObservation) -> Double {
        let shared = one.boundingBox.intersection(other.boundingBox)
        guard !shared.isNull else { return 0 }
        let area = Double(shared.width * shared.height)
        return area / (Double(one.boundingBox.width * one.boundingBox.height + other.boundingBox.width * other.boundingBox.height) - area)
    }

    private enum Read {
        case vector(FaceVector)
        /// This face has no vector.
        case none
        /// The result is not the one this code knows: another macOS changed it.
        case unknownShape
    }

    /// Reads the vector off a result by name, checking each accessor exists first: asking an object
    /// for a key it does not have raises an exception.
    private static func vector(of face: VNFaceObservation) -> Read {
        let printKey: String = #Obfuscate("faceprint")
        guard face.responds(to: NSSelectorFromString(printKey)) else { return .unknownShape }
        guard let print = face.value(forKey: printKey) as? NSObject else { return .none }
        func read(_ key: String) -> Any? {
            print.responds(to: NSSelectorFromString(key)) ? print.value(forKey: key) : nil
        }
        guard let data = read(#Obfuscate("descriptorData")) as? Data,
              let type = read(#Obfuscate("elementType")) as? NSNumber, let count = read(#Obfuscate("elementCount")) as? NSNumber,
              let length = read(#Obfuscate("lengthInBytes")) as? NSNumber, let revision = read(#Obfuscate("requestRevision")) as? NSNumber else { return .unknownShape }
        guard let values = floats(data, type: type.intValue, count: count.intValue, length: length.intValue) else { return .unknownShape }
        // A vector of nothing points nowhere: it would be as alike to every face as to none.
        guard values.allSatisfy(\.isFinite), values.contains(where: { $0 != 0 }) else { return .none }
        let confidence: String = #Obfuscate("confidence")
        return .vector(FaceVector(
            source: FaceEmbedders.appleSourceID, revision: "\(revision.uintValue)", confidence: (read(confidence) as? NSNumber)?.doubleValue,
            values: FaceVector.normalized(values)))
    }
}

extension AppleFaceprintEmbedder {
    /// How many numbers macOS's vector has. Another length is another model, whatever it is called.
    static let dimension = 128

    /// The numbers of a descriptor, only in the one shape this code knows: 32-bit floats (element
    /// type 1), exactly `dimension` of them, in exactly the bytes that takes. Nil for any other.
    static func floats(_ data: Data, type: Int, count: Int, length: Int) -> [Float]? {
        guard type == 1, count == dimension, length == data.count, data.count == count * MemoryLayout<Float>.size else { return nil }
        return data.withUnsafeBytes { raw in (0..<count).map { raw.loadUnaligned(fromByteOffset: $0 * MemoryLayout<Float>.size, as: Float.self) } }
    }
}
