//
// For licensing see accompanying LICENSE file.
// Copyright (C) 2026 Apple Inc. All Rights Reserved.
//


// Modified for Depth Studio. See NOTICE.md and Licenses/LICENSE.
import MetalKit

let renderShader = """

    struct Varyings { float4 position [[position]]; float2 uv; };

    vertex Varyings fullscreen(uint vid [[vertex_id]]) {
        float2 p = float2((vid << 1) & 2, vid & 2);
        return { float4(p * 2.0 - 1.0, 0.0, 1.0), float2(p.x, 1.0 - p.y) };
    }

    // Turbo colormap, polynomial approximation by Ruofei Du of Anton Mikhailov's design:
    // https://gist.github.com/mikhailov-work/0d177465a8151eb6ede1768d51d476c7
    // Copyright 2019 Google LLC. SPDX-License-Identifier: Apache-2.0
    float3 turbo(float x) {
        const float4 r4 = float4(0.13572138, 4.61539260, -42.66032258, 132.13108234);
        const float4 g4 = float4(0.09140261, 2.19418839, 4.84296658, -14.18503333);
        const float4 b4 = float4(0.10667330, 12.64194608, -60.58204836, 110.36276771);
        const float2 r2 = float2(-152.94239396, 59.28637943);
        const float2 g2 = float2(4.27729857, 2.82956604);
        const float2 b2 = float2(-89.90310912, 27.34824973);
        float4 v4 = float4(1.0, x, x * x, x * x * x);
        float2 v2 = v4.zw * v4.z;
        return float3(dot(v4, r4) + dot(v2, r2), dot(v4, g4) + dot(v2, g2), dot(v4, b4) + dot(v2, b2));
    }

    fragment half4 side_by_side(Varyings in [[stage_in]],
                                texture2d<half> camera [[texture(0)]],
                                texture2d<float> inverseDepth [[texture(1)]],
                                constant float3& scaleNearFar [[buffer(0)]], constant int4& mode [[buffer(1)]],
                                constant float4& first [[buffer(2)]], constant float4& second [[buffer(3)]],
                                constant float& split [[buffer(4)]]) {
        constexpr sampler s(filter::linear, address::clamp_to_edge);
        bool right = mode.x == 0 && in.uv.x >= split;
        float4 box = right ? second : first;
        float2 uv = (in.uv-box.xy) / box.zw;
        if (any(uv < 0.0) || any(uv > 1.0)) return half4(0.035h,0.04h,0.05h,1.0h);
        if (mode.y != 0) uv.x = 1.0 - uv.x;
        half4 color;
        if (mode.x == 0 && !right) {
            color = camera.sample(s, uv);
        } else {
            float meters = scaleNearFar.x / max(inverseDepth.sample(s, uv).r, 1e-6);
            float t = 1.0 - saturate(log(meters / scaleNearFar.y) / log(scaleNearFar.z / scaleNearFar.y));
            color = half4(mode.z == 1 ? half3(t) : half3(turbo(t)), 1.0h);
            if (mode.x == 2) color = mix(camera.sample(s, uv), color, 0.55h);
        }
        return color;
    }

    """

@MainActor
final class Renderer: NSObject, MTKViewDelegate {
    private let gpu: GPU
    private let pipeline: MTLRenderPipelineState
    private let worker: Worker
    private let metrics: Metrics
    var mode = SIMD4<Int32>.zero
    var viewport = Viewport(canvas:.zero,ratio:16/9,split:0.5,fill:false,zoom:1,offset:.zero)
    private var lastPresented = -1
    var freeze = false
    private var held: (ResultPool, ResultSlot)?
    func keepFrame(_ value: Bool) {
        if let (pool, slot) = held { pool.release(slot); held = nil }
        if value, let pool = worker.pool, let slot = pool.acquireLatest() { held = (pool, slot) }
        freeze = held != nil
    }
    func sample(_ point: CGPoint) -> Double? {
        if let slot = held?.1 { return slot.depth(at: point) }
        guard let pool = worker.pool, let slot = pool.acquireLatest() else { return nil }
        defer { pool.release(slot) }
        return slot.depth(at: point)
    }

    init(gpu: GPU, view: MTKView, worker: Worker, metrics: Metrics) throws {
        self.gpu = gpu
        self.worker = worker
        self.metrics = metrics
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = gpu.library.makeFunction(name: "fullscreen")
        descriptor.fragmentFunction = gpu.library.makeFunction(name: "side_by_side")
        descriptor.colorAttachments[0].pixelFormat = view.colorPixelFormat
        pipeline = try gpu.device.makeRenderPipelineState(descriptor: descriptor)
        super.init()
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) { if freeze { DispatchQueue.main.async { view.draw() } } }

    func draw(in view: MTKView) {
        let pool: ResultPool
        let slot: ResultSlot
        let frozen = freeze
        if let held { (pool, slot) = held }
        else if let current = worker.pool, let next = current.acquireLatest() { (pool, slot) = (current, next) }
        else { return }
        guard let pass = view.currentRenderPassDescriptor,
            let drawable = view.currentDrawable, let commands = gpu.queue.makeCommandBuffer(),
            let encoder = commands.makeRenderCommandEncoder(descriptor: pass)
        else {
            if !frozen { pool.release(slot) }
            return
        }
        var layout = viewport
        layout.canvas = view.bounds.size
        var first = layout.shader(false), second = layout.shader(true), cut = Float(layout.split)
        encoder.setFragmentBytes(&first,length:16,index:2)
        encoder.setFragmentBytes(&second,length:16,index:3)
        encoder.setFragmentBytes(&cut,length:4,index:4)
        var flags = mode
        encoder.setFragmentBytes(&flags, length: 16, index: 1)
        var scaleNearFar = SIMD3(slot.metricScale, slot.depthRange.x, slot.depthRange.y)
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentTexture(slot.camera, index: 0)
        encoder.setFragmentTexture(slot.inverseDepthTexture, index: 1)
        encoder.setFragmentBytes(&scaleNearFar, length: MemoryLayout<SIMD3<Float>>.size, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()

        let (times, metrics) = (slot.times, metrics)
        let fresh = times.seq != lastPresented
        lastPresented = times.seq
        drawable.addPresentedHandler { drawable in
            guard fresh, !frozen, drawable.presentedTime > 0 else { return }
            metrics.displayed(times, at: drawable.presentedTime)
        }
        commands.present(drawable)
        if !frozen { commands.addCompletedHandler { _ in pool.release(slot) } }
        commands.commit()
    }
}

extension ResultSlot {
    func depth(at point: CGPoint) -> Double? {
        let buf = inverseDepth
        let w = CVPixelBufferGetWidth(buf), h = CVPixelBufferGetHeight(buf)
        guard w > 0, h > 0, CVPixelBufferLockBaseAddress(buf, .readOnly) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(buf, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buf) else { return nil }
        let x = min(w-1, max(0, Int(point.x * CGFloat(w))))
        let y = min(h-1, max(0, Int(point.y * CGFloat(h))))
        var values = [Double]()
        for j in max(0,y-1)...min(h-1,y+1) {
            let row = (base + j * CVPixelBufferGetBytesPerRow(buf)).assumingMemoryBound(to: Float16.self)
            for i in max(0,x-1)...min(w-1,x+1) where row[i].isFinite && row[i] > 0 {
                values.append(Double(metricScale) / Double(row[i]))
            }
        }
        return values.isEmpty ? nil : values.sorted()[values.count/2]
    }
}
