#include <metal_stdlib>
using namespace metal;

struct FrameUniforms {
    float4x4 viewProjection;
    float3 lightDirection;   // towards the light, world space
    float3 cameraPosition;
};

struct ObjectUniforms {
    float4x4 model;
    float4x4 normalMatrix;
    float4 color;
    float4 backColor;
};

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
                              constant ObjectUniforms &object [[buffer(2)]]) {
    float3 n = isFront ? in.worldNormal : -in.worldNormal;
    float3 l = normalize(frame.lightDirection);
    float diffuse = max(dot(n, l), 0.0);
    // Soft fill from the opposite side so undersides are not black.
    float fill = max(dot(n, -l), 0.0) * 0.25;
    float ambient = 0.42;
    float shade = ambient + 0.55 * diffuse + fill;
    float4 base = isFront ? object.color : object.backColor;
    return float4(base.rgb * shade, base.a);
}

struct LineVertexIn {
    float3 position [[attribute(0)]];
    float4 color    [[attribute(1)]];
};

struct LineVertexOut {
    float4 position [[position]];
    float4 color;
};

vertex LineVertexOut line_vertex(LineVertexIn in [[stage_in]],
                                 constant FrameUniforms &frame [[buffer(1)]],
                                 constant ObjectUniforms &object [[buffer(2)]]) {
    LineVertexOut out;
    out.position = frame.viewProjection * object.model * float4(in.position, 1.0);
    out.color = in.color * object.color;
    return out;
}

fragment float4 line_fragment(LineVertexOut in [[stage_in]]) {
    return in.color;
}

// Edges of a mesh: reads the mesh vertex layout, colour comes from the object uniform.
vertex LineVertexOut edge_vertex(MeshVertexIn in [[stage_in]],
                                 constant FrameUniforms &frame [[buffer(1)]],
                                 constant ObjectUniforms &object [[buffer(2)]]) {
    LineVertexOut out;
    out.position = frame.viewProjection * object.model * float4(in.position, 1.0);
    out.color = object.color;
    return out;
}
