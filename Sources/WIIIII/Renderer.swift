import MetalKit
import PurismCore

private let shader = """
#include <metal_stdlib>
using namespace metal;
struct Vertex { float4 position [[position]]; float2 uv; };
vertex Vertex project(uint i [[vertex_id]], const device float2 *xy [[buffer(0)]],
                      const device float2 *uv [[buffer(1)]], constant float4 &transform [[buffer(2)]]) {
    return { float4((xy[i] - transform.xy) * transform.zw, 0, 1), float2(uv[i].x, 1-uv[i].y) };
}
constexpr sampler s(filter::linear, address::clamp_to_edge);
fragment float4 coverage(Vertex v [[stage_in]], texture2d<float> atlas [[texture(0)]]) {
    return float4(atlas.sample(s, v.uv).a);
}
struct Material { float4 multiply, screen; float opacity, mask; };
fragment float4 shade(Vertex v [[stage_in]], texture2d<float> atlas [[texture(0)]],
                     texture2d<float> mask [[texture(1)]], constant Material &m [[buffer(0)]]) {
    float4 color = atlas.sample(s, v.uv);
    color.rgb *= m.multiply.rgb;
    color.rgb += (color.a - color.rgb) * m.screen.rgb;
    if (m.mask != 0) {
        float a = mask.read(uint2(v.position.xy)).r;
        color *= m.mask > 0 ? a : 1 - a;
    }
    return color * m.opacity;
}
"""

private struct Material {
    var multiply, screen: SIMD4<Float>
    var opacity, mask: Float
}

private extension csmVector4 {
    var vector: SIMD4<Float> { SIMD4(X, Y, Z, W) }
}

final class Painter {
    let device: MTLDevice
    fileprivate let queue: MTLCommandQueue
    fileprivate let pipelines: [MTLRenderPipelineState]

    init() throws {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else {
            throw AvatarError("Для отрисовки требуется Metal.")
        }
        self.device = device
        self.queue = queue
        let library = try device.makeLibrary(source: shader, options: nil)
        pipelines = try (0...3).map { mode in
            let p = MTLRenderPipelineDescriptor()
            p.vertexFunction = library.makeFunction(name: "project")
            p.fragmentFunction = library.makeFunction(name: mode == 3 ? "coverage" : "shade")
            let a = p.colorAttachments[0]!
            a.pixelFormat = mode == 3 ? .r8Unorm : .bgra8Unorm
            a.isBlendingEnabled = true
            a.sourceRGBBlendFactor = mode == 2 ? .destinationColor : .one
            a.destinationRGBBlendFactor = mode == 1 ? .one : .oneMinusSourceAlpha
            let keepAlpha = mode == 1 || mode == 2
            a.sourceAlphaBlendFactor = keepAlpha ? .zero : .one
            a.destinationAlphaBlendFactor = keepAlpha ? .one : .oneMinusSourceAlpha
            return try device.makeRenderPipelineState(descriptor: p)
        }
    }

    fileprivate func texture(_ url: URL) throws -> MTLTexture {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              image.width <= 8192, image.height <= 8192,
              let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8,
                                      bytesPerRow: image.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let bytes = context.data else { throw AvatarError("Не удалось прочитать \(url.lastPathComponent).") }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let spec = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: image.width,
                                                            height: image.height, mipmapped: false)
        spec.usage = .shaderRead
        guard let texture = device.makeTexture(descriptor: spec) else { throw AvatarError("Недостаточно памяти для текстуры.") }
        texture.replace(region: MTLRegionMake2D(0, 0, image.width, image.height), mipmapLevel: 0,
                        withBytes: bytes, bytesPerRow: context.bytesPerRow)
        return texture
    }
}

final class Scene {
    private struct Mesh {
        let atlas: MTLTexture
        let uv, indices: MTLBuffer
        let byteOffset, byteCount, indexCount, blend: Int
        let masks: [Int]
        let inverted: Bool
    }

    let avatar: Avatar
    let painter: Painter
    private let meshes: [Mesh]
    private let vertexBytes: Int
    private let center, extent: SIMD2<Float>
    var aspect: CGFloat { CGFloat(extent.x / extent.y) }

    init(_ avatar: Avatar, painter: Painter) throws {
        self.avatar = avatar
        self.painter = painter
        let textures = try avatar.textures.map(painter.texture)
        let model = avatar.rig.model
        let count = Int(csmGetDrawableCount(model))
        var bytes = 0, parts = [Mesh]()
        var low = SIMD2<Float>(repeating: .infinity), high = -low
        for i in 0..<count {
            let index = Int(csmGetDrawableTextureIndices(model)[i])
            let vertices = Int(csmGetDrawableVertexCounts(model)[i])
            let length = vertices * MemoryLayout<csmVector2>.stride
            let n = Int(csmGetDrawableIndexCounts(model)[i])
            guard textures.indices.contains(index), vertices > 0, n > 0,
                  let positions = csmGetDrawableVertexPositions(model)[i],
                  let uv = csmGetDrawableVertexUvs(model)[i], let indices = csmGetDrawableIndices(model)[i],
                  UnsafeBufferPointer(start: indices, count: n).allSatisfy({ Int($0) < vertices }),
                  let uvBuffer = painter.device.makeBuffer(bytes: uv, length: length),
                  let indexBuffer = painter.device.makeBuffer(bytes: indices, length: 2 * n) else {
                throw AvatarError("Не удалось загрузить геометрию слоя \(i + 1).")
            }
            if csmGetDrawableOpacities(model)[i] > 0 {
                for j in 0..<vertices {
                    let p = SIMD2(positions[j].X, positions[j].Y)
                    low = simd_min(low, p)
                    high = simd_max(high, p)
                }
            }
            var masks: [Int] = []
            if let mask = csmGetDrawableMasks(model)[i] {
                masks = (0..<Int(csmGetDrawableMaskCounts(model)[i])).map { Int(mask[$0]) }.filter { (0..<count).contains($0) }
            }
            let flags = Int(csmGetDrawableConstantFlags(model)[i])
            parts.append(Mesh(atlas: textures[index], uv: uvBuffer, indices: indexBuffer, byteOffset: bytes,
                              byteCount: length, indexCount: n, blend: min(2, flags & 3),
                              masks: masks, inverted: flags & Int(csmIsInvertedMask) != 0))
            bytes += length
        }
        guard low.x < high.x, low.y < high.y, (high - low).max().isFinite else {
            throw AvatarError("В начальной позе нет видимых слоёв.")
        }
        center = (high + low) * 0.5
        extent = high - low
        meshes = parts
        vertexBytes = bytes
    }

    func makeMask(width: Int, height: Int) -> MTLTexture? {
        let spec = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r8Unorm, width: width,
                                                            height: height, mipmapped: false)
        spec.storageMode = .private
        spec.usage = [.renderTarget, .shaderRead]
        return painter.device.makeTexture(descriptor: spec)
    }

    // One per-frame position buffer keeps GPU reads isolated from the next model update.
    func encode(to target: MTLTexture, mask: MTLTexture, zoom: Float) -> MTLCommandBuffer? {
        let model = avatar.rig.model
        let w = Float(target.width), h = Float(target.height)
        let fit = min(w / extent.x, h / extent.y) * 0.93
        let scale = fit * zoom
        var transform = SIMD4(center.x, center.y + extent.y * 0.5 * max(0, 1 - 1 / zoom), 2 * scale / w, 2 * scale / h)
        guard let command = painter.queue.makeCommandBuffer(),
              let vertices = painter.device.makeBuffer(length: vertexBytes) else { return nil }
        let positions = csmGetDrawableVertexPositions(model)!
        for (i, mesh) in meshes.enumerated() {
            memcpy(vertices.contents() + mesh.byteOffset, positions[i]!, mesh.byteCount)
        }
        func pass(_ texture: MTLTexture, clear: Bool) -> MTLRenderCommandEncoder? {
            let descriptor = MTLRenderPassDescriptor()
            let color = descriptor.colorAttachments[0]!
            color.texture = texture
            color.loadAction = clear ? .clear : .load
            color.storeAction = .store
            color.clearColor = MTLClearColorMake(0, 0, 0, 0)
            let encoder = command.makeRenderCommandEncoder(descriptor: descriptor)
            encoder?.setVertexBytes(&transform, length: MemoryLayout.size(ofValue: transform), index: 2)
            return encoder
        }
        func draw(_ part: Mesh, encoder: MTLRenderCommandEncoder, mode: Int) {
            encoder.setRenderPipelineState(painter.pipelines[mode])
            encoder.setVertexBuffer(vertices, offset: part.byteOffset, index: 0)
            encoder.setVertexBuffer(part.uv, offset: 0, index: 1)
            encoder.setFragmentTexture(part.atlas, index: 0)
            encoder.drawIndexedPrimitives(type: .triangle, indexCount: part.indexCount, indexType: .uint16,
                                          indexBuffer: part.indices, indexBufferOffset: 0)
        }

        let orders = csmGetRenderOrders(model)!
        let opacity = csmGetDrawableOpacities(model)!
        let multiply = csmGetDrawableMultiplyColors(model)!
        let screen = csmGetDrawableScreenColors(model)!
        var activeMask: [Int] = []
        guard var main = pass(target, clear: true) else { return nil }
        main.setFragmentTexture(mask, index: 1)
        for i in meshes.indices.sorted(by: { orders[$0] < orders[$1] }) where opacity[i] > 0 {
            let part = meshes[i]
            if !part.masks.isEmpty, part.masks != activeMask {
                main.endEncoding()
                guard let clipping = pass(mask, clear: true) else { return nil }
                for j in part.masks { draw(meshes[j], encoder: clipping, mode: 3) }
                clipping.endEncoding()
                activeMask = part.masks
                guard let next = pass(target, clear: false) else { return nil }
                main = next
                main.setFragmentTexture(mask, index: 1)
            }
            var params = Material(multiply: multiply[i].vector, screen: screen[i].vector,
                                  opacity: opacity[i], mask: part.masks.isEmpty ? 0 : (part.inverted ? -1 : 1))
            main.setFragmentBytes(&params, length: MemoryLayout<Material>.stride, index: 0)
            draw(part, encoder: main, mode: part.blend)
        }
        main.endEncoding()
        return command
    }
}

@MainActor
final class StageView: MTKView {
    private var mask: MTLTexture?
    var scene: Scene?
    var zoom: Float = 1

    override var isOpaque: Bool { false }
    override var mouseDownCanMoveWindow: Bool { true }
    override func mouseDown(with event: NSEvent) { window?.performDrag(with: event) }

    init(_ painter: Painter) {
        super.init(frame: .zero, device: painter.device)
        layer?.isOpaque = false
        colorPixelFormat = .bgra8Unorm
        isPaused = true
        enableSetNeedsDisplay = false
    }

    required init(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        draw()
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let scene, let window, !window.isMiniaturized, window.isVisible,
              bounds.width > 1, bounds.height > 1, let frame = currentDrawable else { return }
        let target = frame.texture
        if mask?.width != target.width || mask?.height != target.height {
            mask = scene.makeMask(width: target.width, height: target.height)
        }
        guard let mask, let command = scene.encode(to: target, mask: mask, zoom: zoom) else { return }
        command.present(frame)
        command.commit()
    }
}
