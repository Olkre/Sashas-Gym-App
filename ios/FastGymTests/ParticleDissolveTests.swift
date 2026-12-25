import XCTest
import Metal
@testable import FastGym

final class ParticleDissolveTests: XCTestCase {
    /// Exercise the compiled shader on the GPU: the snapshot starts intact,
    /// scatters over time, and leaves no opaque pixels at the end.
    func testDissolveClearsSnapshotWithoutLeavingParticles() throws {
        let device = try XCTUnwrap(MTLCreateSystemDefaultDevice())
        let library = try XCTUnwrap(device.makeDefaultLibrary())
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = library.makeFunction(name: "dissolveVertex")
        descriptor.fragmentFunction = library.makeFunction(name: "dissolveFragment")
        descriptor.colorAttachments[0].pixelFormat = .rgba8Unorm
        let pipeline = try device.makeRenderPipelineState(descriptor: descriptor)
        let queue = try XCTUnwrap(device.makeCommandQueue())
        let sourceDescriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: 64, height: 32, mipmapped: false)
        sourceDescriptor.storageMode = .shared
        sourceDescriptor.usage = .shaderRead
        let source = try XCTUnwrap(device.makeTexture(descriptor: sourceDescriptor))
        let red = Array(repeating: [UInt8](arrayLiteral: 255, 0, 0, 255), count: 64 * 32).flatMap { $0 }
        red.withUnsafeBytes { source.replace(region: MTLRegionMake2D(0, 0, 64, 32), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: 64 * 4) }

        func opaquePixels(at time: Float) throws -> Int {
            let targetDescriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: 128, height: 112, mipmapped: false)
            targetDescriptor.storageMode = .shared
            targetDescriptor.usage = [.renderTarget]
            let target = try XCTUnwrap(device.makeTexture(descriptor: targetDescriptor))
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = target
            pass.colorAttachments[0].loadAction = .clear
            pass.colorAttachments[0].storeAction = .store
            pass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)
            let command = try XCTUnwrap(queue.makeCommandBuffer())
            let encoder = try XCTUnwrap(command.makeRenderCommandEncoder(descriptor: pass))
            var uniforms = [SIMD4<Float>(128, 112, 64, 32), SIMD4<Float>(32, 40, 4, 16), SIMD4<Float>(time, 0.48, 0, 0)]
            encoder.setRenderPipelineState(pipeline)
            uniforms.withUnsafeMutableBytes { encoder.setVertexBytes($0.baseAddress!, length: $0.count, index: 0) }
            encoder.setFragmentTexture(source, index: 0)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: 16 * 8)
            encoder.endEncoding()
            command.commit()
            command.waitUntilCompleted()
            XCTAssertNil(command.error)
            var pixels = [UInt8](repeating: 0, count: 128 * 112 * 4)
            pixels.withUnsafeMutableBytes { target.getBytes($0.baseAddress!, bytesPerRow: 128 * 4, from: MTLRegionMake2D(0, 0, 128, 112), mipmapLevel: 0) }
            return stride(from: 3, to: pixels.count, by: 4).filter { pixels[$0] > 0 }.count
        }
        let initial = try opaquePixels(at: 0)
        let middle = try opaquePixels(at: 0.24)
        let final = try opaquePixels(at: 0.48)
        XCTAssertEqual(initial, 64 * 32)
        XCTAssertGreaterThan(middle, 0)
        XCTAssertLessThan(middle, initial)
        XCTAssertEqual(final, 0)
    }
}
