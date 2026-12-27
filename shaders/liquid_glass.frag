#version 460 core
#include <flutter/runtime_effect.glsl>

// Indices 0 and 1 are auto-populated by Impeller ImageFilter.shader with the
// full-screen backdrop texture size in physical pixels.
uniform vec2 u_size;
// Panel rectangle in physical screen pixels (top-left origin).
uniform vec2 u_origin;            // setFloat(2), setFloat(3)
uniform vec2 u_panel_size;        // setFloat(4), setFloat(5)
uniform float u_corner_radius_px; // setFloat(6)
uniform float u_dpr;              // setFloat(7)
uniform float u_is_dark;          // setFloat(8): 1.0 dark, 0.0 daylight
uniform float u_refraction;       // setFloat(9): bezel refraction strength in dp
uniform sampler2D u_texture;

out vec4 frag_color;

float roundedBoxSdf(vec2 p, vec2 halfSize, float radius) {
    vec2 q = abs(p) - halfSize + vec2(radius);
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - radius;
}

vec2 roundedBoxNormal(vec2 p, vec2 halfSize, float radius) {
    float eps = 1.0;
    float dx = roundedBoxSdf(p + vec2(eps, 0.0), halfSize, radius) -
               roundedBoxSdf(p - vec2(eps, 0.0), halfSize, radius);
    float dy = roundedBoxSdf(p + vec2(0.0, eps), halfSize, radius) -
               roundedBoxSdf(p - vec2(0.0, eps), halfSize, radius);
    vec2 g = vec2(dx, dy);
    float len = length(g);
    return len > 0.0001 ? g / len : vec2(0.0, -1.0);
}

// Flutter 3.50 Impeller already provides top-left aligned coordinates for u_texture
// on this Android backend. Do not manually invert uv.y here or reflections flip
// vertically to the opposite end of the screen.
vec2 screenToUv(vec2 screenPx) {
    return clamp(screenPx / max(u_size, vec2(1.0)), vec2(0.001), vec2(0.999));
}

// Fast 5-tap glass sample for smooth frame pacing.
vec3 sampleFastSoft(vec2 screenPx, float spreadPx) {
    vec3 c = texture(u_texture, screenToUv(screenPx)).rgb * 0.36;
    c += texture(u_texture, screenToUv(screenPx + vec2(spreadPx, 0.0))).rgb * 0.16;
    c += texture(u_texture, screenToUv(screenPx - vec2(spreadPx, 0.0))).rgb * 0.16;
    c += texture(u_texture, screenToUv(screenPx + vec2(0.0, spreadPx))).rgb * 0.16;
    c += texture(u_texture, screenToUv(screenPx - vec2(0.0, spreadPx))).rgb * 0.16;
    return c;
}

vec3 adjustVibrancy(vec3 col, float sat, float contrast) {
    float luma = dot(col, vec3(0.299, 0.587, 0.114));
    vec3 saturated = mix(vec3(luma), col, sat);
    return clamp((saturated - 0.5) * contrast + 0.5, 0.0, 1.0);
}

void main() {
    vec2 frag = FlutterFragCoord().xy;

    if (u_panel_size.x < 1.0 || u_panel_size.y < 1.0) {
        frag_color = texture(u_texture, screenToUv(frag));
        return;
    }

    vec2 halfSize = u_panel_size * 0.5;
    vec2 center = u_origin + halfSize;
    vec2 p = frag - center;

    float r = clamp(u_corner_radius_px, 2.0, min(halfSize.x, halfSize.y) - 0.5);
    float dist = roundedBoxSdf(p, halfSize, r);

    if (dist > 0.75) {
        frag_color = texture(u_texture, screenToUv(frag));
        return;
    }

    float dpr = max(u_dpr, 1.0);
    vec2 n = roundedBoxNormal(p, halfSize, r);

    // Bezel width scales cleanly for compact pills vs tall capsule.
    float bezelWidth = clamp(min(halfSize.x, halfSize.y) * 0.75, 10.0 * dpr, 24.0 * dpr);
    float t = clamp(-dist / bezelWidth, 0.0, 1.0);

    // Realistic gentle convex refraction near the rim only.
    float edgeSlope = pow(1.0 - t, 2.2);
    float bendPx = clamp(u_refraction * dpr, 0.0, 14.0 * dpr) * edgeSlope;
    vec2 samplePt = frag - n * bendPx;

    // Subtle RGB edge dispersion right on the curved glass rim.
    float chromaPx = bendPx * 0.12;
    float spreadPx = mix(0.9, 1.8, t) * dpr;

    vec3 col;
    col.r = sampleFastSoft(samplePt - n * chromaPx, spreadPx).r;
    col.g = sampleFastSoft(samplePt, spreadPx).g;
    col.b = sampleFastSoft(samplePt + n * chromaPx, spreadPx).b;

    col = adjustVibrancy(col, u_is_dark > 0.5 ? 1.24 : 1.14, 1.04);
    vec3 tint = u_is_dark > 0.5 ? vec3(0.06, 0.075, 0.095) : vec3(0.97, 0.965, 0.95);
    col = mix(col, tint, u_is_dark > 0.5 ? 0.24 : 0.30);

    // Directional Fresnel specular highlight (top-left key + subtle bottom-right bounce).
    vec2 keyLight = normalize(vec2(-0.65, -0.76));
    float keySpec = pow(max(dot(n, keyLight), 0.0), 2.3);
    float bounceSpec = pow(max(dot(n, -keyLight), 0.0), 3.0);
    float outerRim = smoothstep(2.0 * dpr, 0.0, abs(dist + 0.5 * dpr));
    float innerSheen = pow(1.0 - t, 3.6) * 0.13;

    float boost = u_is_dark > 0.5 ? 0.62 : 0.88;
    col += vec3(1.0) * (outerRim * (0.18 + 0.54 * keySpec + 0.24 * bounceSpec) * boost + innerSheen * keySpec);

    float alphaEdge = smoothstep(0.75, -0.75, dist);
    vec3 bg = texture(u_texture, screenToUv(frag)).rgb;
    frag_color = vec4(mix(bg, clamp(col, 0.0, 1.0), alphaEdge), 1.0);
}
