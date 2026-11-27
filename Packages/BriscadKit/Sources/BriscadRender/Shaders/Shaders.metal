#include <metal_stdlib>
using namespace metal;

struct FrameUniforms {
    float4x4 viewProjection;
    float3 lightDirection;   // towards the light, world space
    float3 cameraPosition;
    float2 viewportSize;     // drawable pixels
    float clipZ;             // world height above which geometry is hidden
    float useClip;           // 1 = clipping on
};

struct ObjectUniforms {
    float4x4 model;
    float4x4 normalMatrix;
    float4 color;
    float4 backColor;
    float4 texture;   // x: mm per tile, y: 1 = textured
};

// ---- Shaded faces ----

struct MeshVertexIn {
    float3 position [[attribute(0)]];
    float3 normal   [[attribute(1)]];
};

struct MeshVertexOut {
    float4 position [[position]];
    float3 worldPosition;
    float3 worldNormal;
};

vertex MeshVertexOut mesh_vertex(MeshVertexIn in [[stage_in]],
                                 constant FrameUniforms &frame [[buffer(1)]],
                                 constant ObjectUniforms &object [[buffer(2)]]) {
    MeshVertexOut out;
    float4 world = object.model * float4(in.position, 1.0);
    out.position = frame.viewProjection * world;
    out.worldPosition = world.xyz;
    out.worldNormal = normalize((object.normalMatrix * float4(in.normal, 0.0)).xyz);
    return out;
}

fragment float4 mesh_fragment(MeshVertexOut in [[stage_in]],
                              bool isFront [[front_facing]],
                              constant FrameUniforms &frame [[buffer(1)]],
                              constant ObjectUniforms &object [[buffer(2)]],
                              texture2d<float> tex [[texture(0)]]) {
    if (frame.useClip > 0.5 && in.worldPosition.z > frame.clipZ) discard_fragment();
    float3 n = isFront ? in.worldNormal : -in.worldNormal;
    float3 l = normalize(frame.lightDirection);
    float diffuse = max(dot(n, l), 0.0);
    float fill = max(dot(n, -l), 0.0) * 0.25;
    float ambient = 0.42;
    float shade = ambient + 0.55 * diffuse + fill;
    float4 base = isFront ? object.color : object.backColor;
    if (object.texture.y > 0.5) {
        // Triplanar projection in world space: no UVs needed, seams hidden by the blend.
        constexpr sampler s(filter::linear, address::repeat, mip_filter::linear);
        float3 p = in.worldPosition / max(object.texture.x, 1.0);
        float3 an = abs(in.worldNormal);
        float3 w = pow(an, 4.0);
        w /= max(w.x + w.y + w.z, 1e-5);
        float3 cx = tex.sample(s, p.yz).rgb;
        float3 cy = tex.sample(s, p.xz).rgb;
        float3 cz = tex.sample(s, p.xy).rgb;
        float3 c = cx * w.x + cy * w.y + cz * w.z;
        float back = isFront ? 1.0 : 0.85;
        return float4(c * shade * back, base.a);
    }
    return float4(base.rgb * shade, base.a);
}

/// Flat colour, used for highlights and previews.
fragment float4 flat_fragment(MeshVertexOut in [[stage_in]],
                              constant FrameUniforms &frame [[buffer(1)]],
                              constant ObjectUniforms &object [[buffer(2)]]) {
    if (frame.useClip > 0.5 && in.worldPosition.z > frame.clipZ) discard_fragment();
    return object.color;
}

// ---- 1px lines with per-vertex colour (grid, axes) ----

struct LineVertexIn {
    float3 position [[attribute(0)]];
    float4 color    [[attribute(1)]];
};

struct LineVertexOut {
    float4 position [[position]];
    float4 color;
    float worldZ;
    float clipped;   // 1 = subject to the clip plane
};

vertex LineVertexOut line_vertex(LineVertexIn in [[stage_in]],
                                 constant FrameUniforms &frame [[buffer(1)]],
                                 constant ObjectUniforms &object [[buffer(2)]]) {
    LineVertexOut out;
    out.position = frame.viewProjection * object.model * float4(in.position, 1.0);
    out.color = in.color * object.color;
    out.worldZ = 0.0;
    out.clipped = 0.0;
    return out;
}

fragment float4 line_fragment(LineVertexOut in [[stage_in]],
                              constant FrameUniforms &frame [[buffer(1)]]) {
    if (in.clipped > 0.5 && frame.useClip > 0.5 && in.worldZ > frame.clipZ) discard_fragment();
    return in.color;
}

/// Mesh-layout vertices drawn as lines in the object colour (entity edges).
vertex LineVertexOut edge_vertex(MeshVertexIn in [[stage_in]],
                                 constant FrameUniforms &frame [[buffer(1)]],
                                 constant ObjectUniforms &object [[buffer(2)]]) {
    LineVertexOut out;
    float4 world = object.model * float4(in.position, 1.0);
    out.position = frame.viewProjection * world;
    out.color = object.color;
    out.worldZ = world.z;
    out.clipped = 1.0;
    return out;
}

// ---- Screen-space thick lines (overlays, highlighted edges) ----

struct ThickVertexIn {
    float3 a     [[attribute(0)]];
    float3 b     [[attribute(1)]];
    float2 side  [[attribute(2)]];   // x: 0 = at a, 1 = at b; y: -1/+1 across the line
    float4 color [[attribute(3)]];
    float  width [[attribute(4)]];   // pixels
};

vertex LineVertexOut thick_vertex(ThickVertexIn in [[stage_in]],
                                  constant FrameUniforms &frame [[buffer(1)]]) {
    float4 ca = frame.viewProjection * float4(in.a, 1.0);
    float4 cb = frame.viewProjection * float4(in.b, 1.0);
    // Keep both ends in front of the eye so the screen direction is meaningful.
    ca.w = max(ca.w, 1e-3);
    cb.w = max(cb.w, 1e-3);
    float2 halfSize = frame.viewportSize * 0.5;
    float2 sa = ca.xy / ca.w * halfSize;
    float2 sb = cb.xy / cb.w * halfSize;
    float2 d = sb - sa;
    float len = length(d);
    float2 dir = len > 1e-4 ? d / len : float2(1.0, 0.0);
    float2 nrm = float2(-dir.y, dir.x);
    float4 base = in.side.x < 0.5 ? ca : cb;
    float2 offset = nrm * in.side.y * in.width * 0.5;
    base.xy += offset / halfSize * base.w;
    LineVertexOut out;
    out.position = base;
    out.color = in.color;
    out.worldZ = 0.0;
    out.clipped = 0.0;
    return out;
}

// ---- Points ----

struct PointVertexIn {
    float3 position [[attribute(0)]];
    float4 color    [[attribute(1)]];
    float  size     [[attribute(2)]];
};

struct PointVertexOut {
    float4 position [[position]];
    float4 color;
    float size [[point_size]];
};

vertex PointVertexOut point_vertex(PointVertexIn in [[stage_in]],
                                   constant FrameUniforms &frame [[buffer(1)]]) {
    PointVertexOut out;
    out.position = frame.viewProjection * float4(in.position, 1.0);
    out.color = in.color;
    out.size = in.size;
    return out;
}

fragment float4 point_fragment(PointVertexOut in [[stage_in]], float2 pc [[point_coord]]) {
    // Square with a thin dark border.
    float2 d = abs(pc - 0.5) * 2.0;
    float m = max(d.x, d.y);
    if (m > 1.0) discard_fragment();
    float border = smoothstep(0.7, 0.85, m);
    return float4(mix(in.color.rgb, float3(0.1), border * 0.8), in.color.a);
}

// ---- Textured underlay quads ----

struct TexVertexIn {
    float3 position [[attribute(0)]];
    float2 uv       [[attribute(1)]];
};

struct TexVertexOut {
    float4 position [[position]];
    float2 uv;
    float worldZ;
};

vertex TexVertexOut tex_vertex(TexVertexIn in [[stage_in]],
                               constant FrameUniforms &frame [[buffer(1)]],
                               constant ObjectUniforms &object [[buffer(2)]]) {
    TexVertexOut out;
    float4 world = object.model * float4(in.position, 1.0);
    out.position = frame.viewProjection * world;
    out.uv = in.uv;
    out.worldZ = world.z;
    return out;
}

fragment float4 tex_fragment(TexVertexOut in [[stage_in]],
                             constant FrameUniforms &frame [[buffer(1)]],
                             constant ObjectUniforms &object [[buffer(2)]],
                             texture2d<float> tex [[texture(0)]]) {
    if (frame.useClip > 0.5 && in.worldZ > frame.clipZ) discard_fragment();
    constexpr sampler s(filter::linear, address::clamp_to_edge, mip_filter::linear);
    float4 c = tex.sample(s, in.uv);
    return float4(c.rgb, c.a * object.color.a);
}
