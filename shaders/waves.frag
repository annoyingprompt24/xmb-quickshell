#version 440
// Three drifting wave layers for the XMB backdrop, drawn on the GPU.
// Mirrors the old Canvas version: pixel-space amplitude/frequency, bass-driven swell.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 size;
    float t;
    float bass;
};

void main() {
    vec2 p = qt_TexCoord0 * size;
    // amplitude (px), frequency, speed, baseline (fraction of height), alpha
    const vec4 L0 = vec4(90.0, 0.004, 1.0, 0.40);
    const vec4 L1 = vec4(60.0, 0.006, -1.4, 0.46);
    const vec4 L2 = vec4(40.0, 0.009, 1.9, 0.52);
    const float A0 = 0.10, A1 = 0.08, A2 = 0.06;
    float swell = 1.0 + bass * 0.9;
    vec4 col = vec4(0.0);                       // premultiplied
    vec3 ink = vec3(150.0, 230.0, 255.0) / 255.0;
    for (int i = 0; i < 3; i++) {
        vec4 L = i == 0 ? L0 : (i == 1 ? L1 : L2);
        float al = i == 0 ? A0 : (i == 1 ? A1 : A2);
        float y = size.y * L.w + sin(p.x * L.y + t * L.z) * L.x * swell;
        float a = al * smoothstep(-0.75, 0.75, p.y - y);     // 1.5px antialiased edge
        col = vec4(ink * a, a) + col * (1.0 - a);
    }
    fragColor = col * qt_Opacity;
}
