import Foundation
@testable import PoolVisionSPI
import Testing

@Suite struct AppleFaceprintEmbedderTests {
    @Test func theMacsOwnVectorIsTakenInOneShapeOnly() {
        let size = MemoryLayout<Float>.size
        let right = Data(count: 128 * size)
        #expect(AppleFaceprintEmbedder.floats(right, type: 1, count: 128, length: 128 * size)?.count == 128)
        // Twice the numbers, another element type, or a length that is not its bytes: another model.
        #expect(AppleFaceprintEmbedder.floats(Data(count: 256 * size), type: 1, count: 256, length: 256 * size) == nil)
        #expect(AppleFaceprintEmbedder.floats(right, type: 2, count: 128, length: 128 * size) == nil)
        #expect(AppleFaceprintEmbedder.floats(right, type: 1, count: 128, length: 64 * size) == nil)
    }
}
