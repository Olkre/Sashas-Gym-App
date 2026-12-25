#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

// Two separable Gaussian passes. Pixels above the ramp take one unmodified sample.
[[ stitchable ]] half4 progressivePhotoBlur(
    float2 position,
    SwiftUI::Layer layer,
    float originY,
    float startY,
    float rampHeight,
    float maximumRadius,
    float easing,
    float displayScale,
    float2 axis
) {
    float progress = smoothstep(startY, startY + rampHeight, position.y + originY);
    float radius = maximumRadius * pow(progress, easing);
    if (radius < 0.05) {
        return layer.sample(position);
    }

    half4 color = half4(0);
    float totalWeight = 0;
    // Keep taps within two physical pixels even at high strength, avoiding
    // visible repeated text or a sampling grid on Retina displays.
    int tapCount = max(1, int(ceil(radius * displayScale / 2.0)));
    for (int tap = -tapCount; tap <= tapCount; ++tap) {
        float distance = float(tap) / float(tapCount);
        float weight = exp(-4.5 * distance * distance);
        color += layer.sample(position + axis * distance * radius) * half(weight);
        totalWeight += weight;
    }
    return color / half(totalWeight);
}
