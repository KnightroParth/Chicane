#version 460 core
#include <flutter/runtime_effect.glsl>

// Indices 0 and 1 are auto-populated by Impeller ImageFilter.shader with the backdrop size.
uniform vec2 u_size;
// Panel rectangle in physical screen pixels (top-left origin).
uniform vec2 u_origin;            // setFloat(2), setFloat(3)
uniform vec2 u_panel_size;        // setFloat(4), setFloat(5)
uniform float u_corner_radius_px; // setFloat(6)
uniform float u_dpr;              // setFloat(7)
uniform float u_is_dark;          // setFloat(8): 1.0 dark, 0.0 daylight
uniform float u_refraction;       // setFloat(9): optical bend strength in dp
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

// Converts top-left screen pixel coords to backdrop texture UV safely on Vulkan and GLES.
vec2 toSampleUv(vec2 screenPx) {
    vec2 uv = screenPx / max(u_size, vec2(1.0));
    #ifdef IMPELLER_TARGET_OPENGLES
    uv.y = 1.0 - uv.y;
    #endif
    return clamp(uv, vec2(0.001), vec2(0.999));
}

// Manual bilinear filter prevents jagged stair-stepping when bending thin roads.
vec4 sampleBilinear(vec2 screenPx) {
    vec2 texel = 1.0 / max(u_size, vec2(1.0));
    vec2 uv = toSampleUv(screenPx);
    vec2 coord = uv * u_size - 0.5;
    vec2 f = fract(coord);
    vec2 base = (floor(coord) + 0.5) * texel;

    vec4 c00 = texture(u_texture, clamp(base, vec2(0.001), vec2(0.999)));
    vec4 c10 = texture(u_texture, clamp(base + vec2(texel.x, 0.0), vec2(0.001), vec2(0.999)));
    vec4 c01 = texture(u_texture, clamp(base + vec2(0.0, texel.y), vec2(0.001), vec2(0.999)));
    vec4 c11 = texture(u_texture, clamp(base + texel, vec2(0.001), vec2(0.999)));

    return mix(mix(c00, c10, f.x), mix(c01, c11, f.x), f.y);
}

// Fast 5-tap frosted sample in screen-pixel space.
vec3 sampleSoft(vec2 screenPx, float spreadPx) {
    vec3 c = sampleBilinear(screenPx).rgb * 0.34;
    c += sampleBilinear(screenPx + vec2(spreadPx, 0.0)).rgb * 0.165;
    c += sampleBilinear(screenPx - vec2(spreadPx, 0.0)).rgb * 0.165;
    c += sampleBilinear(screenPx + vec2(0.0, spreadPx)).rgb * 0.165;
    c += sampleBilinear(screenPx - vec2(0.0, spreadPx)).rgb * 0.165;
    return c;
}

vec3 adjustVibrancy(vec3 col, float sat, float contrast) {
    float luma = dot(col, vec3(0.299, 0.587, 0.114));
    vec3 saturated = mix(vec3(luma), col, sat);
    return clamp((saturated - 0.5) * contrast + 0.5, 0.0, 1.0);
}

void main() {
    vec2 frag = FlutterFragCoord().xy;

    // Fallback when panel rect has not been measured yet on first frame.
    if (u_panel_size.x < 1.0 || u_panel_size.y < 1.0) {
        frag_color = texture(u_texture, toSampleUv(frag));
        return;
    }

    vec2 halfSize = u_panel_size * 0.5;
    vec2 center = u_origin + halfSize;
    vec2 p = frag - center;
    float r = clamp(u_corner_radius_px, 2.0, min(halfSize.x, halfSize.y) - 0.5);

    float dist = roundedBoxSdf(p, halfSize, r);
    if (dist > 0.75) {
        frag_color = texture(u_texture, toSampleUv(frag));
        return;
    }

    float dpr = max(u_dpr, 1.0);
    vec2 n = roundedBoxNormal(p, halfSize, r);

    // Bezel width scales cleanly for buttons vs pills.
    float bezelWidth = clamp(min(halfSize.x, halfSize.y) * 0.8, 12.0 * dpr, 28.0 * dpr);
    float t = clamp(-dist / bezelWidth, 0.0, 1.0);

    // Apple-style convex glass edge profile: strong magnification & bending near rim, calm center.
    float edgeSlope = pow(1.0 - t, 2.0);
    float bendPx = (u_refraction * dpr) * edgeSlope;

    // Pull sample inward along outward normal to mimic convex optical refraction.
    vec2 refractOffset = -n * bendPx;
    // Slight chromatic dispersion only inside the curved glass bevel.
    vec2 chromaOffset = -n * (bendPx * 0.18);

    float spreadPx = mix(1.0, 2.4, t) * dpr;
    vec3 col;
    col.r = sampleSoft(frag + refractOffset + chromaOffset, spreadPx).r;
    col.g = sampleSoft(frag + refractOffset, spreadPx).g;
    col.b = sampleSoft(frag + refractOffset - chromaOffset, spreadPx).b;

    // Optical vibrancy and subtle translucent glass body.
    col = adjustVibrancy(col, u_is_dark > 0.5 ? 1.28 : 1.16, 1.05);
    vec3 darkTint = vec3(0.06, 0.075, 0.095);
    vec3 lightTint = vec3(0.97, 0.965, 0.95);
    col = mix(col, u_is_dark > 0.5 ? darkTint : lightTint, u_is_dark > 0.5 ? 0.28 : 0.34);

    // Crisp Fresnel specular edge highlight (top-left key + subtle bottom-right bounce).
    vec2 keyLight = normalize(vec2(-0.65, -0.76));
    float keySpec = pow(max(dot(n, keyLight), 0.0), 2.2);
    float bounceSpec = pow(max(dot(n, -keyLight), 0.0), 2.8);
    float outerRim = smoothstep(2.2 * dpr, 0.0, abs(dist + 0.5 * dpr));
    float innerSheen = pow(1.0 - t, 3.5) * 0.16;

    float boost = u_is_dark > 0.5 ? 0.65 : 0.9;
    vec3 specCol = vec3(1.0, 1.0, 1.0);
    col += specCol * (outerRim * (0.20 + 0.58 * keySpec + 0.28 * bounceSpec) * boost + innerSheen * keySpec);

    // Anti-alias outer edge back into backdrop cleanly.
    float alphaEdge = smoothstep(0.75, -0.75, dist);
    vec3 bg = texture(u_texture, toSampleUv(frag)).rgb;
    frag_color = vec4(mix(bg, clamp(col, 0.0, 1.0), alphaEdge), 1.0);
}
