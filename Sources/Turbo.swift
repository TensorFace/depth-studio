// Turbo colormap, polynomial approximation by Ruofei Du of Anton Mikhailov's design:
// https://gist.github.com/mikhailov-work/0d177465a8151eb6ede1768d51d476c7
// Copyright 2019 Google LLC. SPDX-License-Identifier: Apache-2.0
func turbo(_ x: Float) -> SIMD3<Float> {
    let v4 = SIMD4<Float>(1, x, x * x, x * x * x)
    let v2 = SIMD2<Float>(v4.z * v4.z, v4.w * v4.z)
    let r = (v4 * SIMD4(0.13572138, 4.61539260, -42.66032258, 132.13108234)).sum() + (v2 * SIMD2(-152.94239396, 59.28637943)).sum()
    let g = (v4 * SIMD4(0.09140261, 2.19418839, 4.84296658, -14.18503333)).sum() + (v2 * SIMD2(4.27729857, 2.82956604)).sum()
    let b = (v4 * SIMD4(0.10667330, 12.64194608, -60.58204836, 110.36276771)).sum() + (v2 * SIMD2(-89.90310912, 27.34824973)).sum()
    return SIMD3(r, g, b).clamped(lowerBound: SIMD3(repeating: 0), upperBound: SIMD3(repeating: 1))
}
