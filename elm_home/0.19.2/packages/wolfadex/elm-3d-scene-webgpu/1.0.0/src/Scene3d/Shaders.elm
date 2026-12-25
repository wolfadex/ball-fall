module Scene3d.Shaders exposing (cloudNoiseSource, environmentSource, particleSource, postSource, sourceWith, waterWaveSource)

{-| WGSL port of the shaders in elm-3d-scene's `Scene3d.UnoptimizedShaders`.

The original has a separate GLSL program for every combination of vertex type
and material. Here there is one shader module: a vertex entry point per
`VertexKind` and a single fragment entry point that switches on the material
type stored in the draw uniforms, so that the number of pipelines only depends
on render state.

Uniforms are split into two dynamically offset bind groups:

  - group 0, `Scene`: camera and scene properties, shared by every draw of a
    scene, plus storage buffers with the lights of every scene
    (`Scene.lightRange` selects a scene's lights) and the shadow views, and the
    shadow maps.
  - group 1, `Draw`: per-object transformation and material.

Shadows use shadow maps: the first lights of a scene (up to eight) are the
shadow casting ones, and `Scene.shadowCasters` says which layers of the shadow
map array hold their shadow maps (cascades for directional lights, cube faces
for point lights). Shadow map passes render the shadow geometry of the scene
(`vsShadowMap*`) into each layer, depth only, with bind group 0 holding just
the shadow views.

Textures are in group 2: eight slots, each an image with its own sampler and
texture coordinate transformation, which `Draw.textureFlags` assigns to
material properties (several properties can share a slot, like glTF's packed
occlusion, roughness and metallic image). Unused slots hold a 1x1 placeholder.

Projection matrices are the OpenGL style ones from elm-3d-camera, with depth
from -1 to 1; vertex shaders remap it to WebGPU's 0 to 1, reversed (1 at the
near plane, 0 at the far plane) for better depth precision.

Scenes render into a high dynamic range texture, in linear color relative to
the reference white, with a second render target holding how much each pixel
should be tone mapped: 1 for lit and emissive materials, 0 for constant colors
(which are exact display colors, as in the original). `postSource` then tone
maps and gamma corrects into the canvas.

-}

import Scene3d.Types as Types


{-| Drawing particles (see `Scene3d.Particles`), with everything in `source`
for lighting: each particle is a quad facing the camera, an instance of a
triangle strip, taken in the order of the sort for blended and lit particles.
Lit particles are lit once per vertex at their center (bind group 0 and the
environment are visible to vertex shaders for this). The fragment shader
rounds them off and fades them near the opaque surfaces in the depth buffer
(`depthTexture` is the WGSL type of the depth texture, which depends on
multisampling). Everything is premultiplied, blended over what's behind;
glowing particles have no alpha, so they add.

Bind group 1 uses bindings from 20, away from `Draw`.

-}
particleSource : Bool -> Bool -> String -> String
particleSource globalIllumination reflectionProbes depthTexture =
    sourceWith globalIllumination reflectionProbes
        ++ Types.particleStructs
        ++ """
@group(1) @binding(20) var<storage, read> particleList : array<Particle>;
@group(1) @binding(21) var<storage, read> particleOrder : array<u32>;
@group(1) @binding(22) var<storage, read> particleFrame : ParticleFrame;
@group(1) @binding(23) var particleDepth : """
        ++ depthTexture
        ++ """;

struct ParticleOutput {
    @builtin(position) position : vec4f,
    // -1 to 1 across the particle
    @location(0) corner : vec2f,
    // premultiplied linear color, before rounding off and fading
    @location(1) color : vec4f,
    @location(2) viewDistance : f32,
}

@vertex
fn vsParticle(@builtin(vertex_index) vertexIndex : u32, @builtin(instance_index) instanceIndex : u32) -> ParticleOutput {
    var out : ParticleOutput;
    out.position = vec4f(0.0);
    var index = instanceIndex;
    if (particleFrame.sorted == 1u) {
        index = particleOrder[instanceIndex];
    }
    if (index >= particleFrame.maxParticles) {
        return out;
    }
    var p = particleList[index];
    if (!(p.age < p.lifetime) || p.size <= 0.0) {
        return out;
    }
    if (particleFrame.placement.local == 1u) {
        p = placeParticle(particleFrame.placement, p);
    }
    let corner = 2.0 * quadCorner(vertexIndex) - 1.0;
    let view = scene.viewMatrix * vec4f(p.position, 1.0);
    let cornerView = vec4f(view.xy + corner * (0.5 * p.size), view.z, 1.0);
    let clip = scene.projectionMatrix * cornerView;
    out.position = vec4f(clip.xy + scene.temporal.xy * clip.w, 0.5 * (clip.w - clip.z), clip.w);
    out.corner = corner;
    out.viewDistance = -view.z;
    let alpha = clamp(p.color.a, 0.0, 1.0);
    let color = max(p.color.rgb, vec3f(0.0));
    if (particleFrame.kind == 0u) {
        out.color = vec4f(color * (particleFrame.luminance * alpha), 0.0);
    } else if (particleFrame.kind == 1u) {
        out.color = vec4f(color * alpha, alpha);
    } else {
        // as if half the light falls on the side facing the camera, half on
        // the other side, which lets light through to the camera
        let toCamera = getDirectionToCamera(p.position);
        let front = lambertianLighting(p.position, toCamera, color, 1.0);
        let back = lambertianLighting(p.position, -toCamera, color, 1.0);
        out.color = vec4f((0.5 * (front + back)) * alpha, alpha);
    }
    if (particleFrame.kind != 1u) {
        out.color = foggedColor(out.color, p.position);
    }
    return out;
}

@fragment
fn fsParticle(input : ParticleOutput) -> FragmentOutput {
    let r2 = dot(input.corner, input.corner);
    if (r2 >= 1.0) {
        discard;
    }
    let edge = 1.0 - r2;
    var coverage = edge * edge;
    let softness = particleFrame.softness;
    if (softness > 0.0) {
        let depth = textureLoad(particleDepth, vec2i(input.position.xy), 0);
        if (depth > 0.0) {
            // back from reversed WebGPU depth to the distance in front of the camera
            let ndcZ = 1.0 - 2.0 * depth;
            let m = scene.projectionMatrix;
            let denominator = ndcZ * m[2][3] - m[2][2];
            if (abs(denominator) > 1.0e-9) {
                let surface = -(m[3][2] - ndcZ * m[3][3]) / denominator;
                coverage *= clamp((surface - input.viewDistance) / softness, 0.0, 1.0);
            }
        }
    }
    let color = input.color * coverage;
    if (particleFrame.kind == 1u) {
        // exact colors, not tone mapped
        return FragmentOutput(color, vec4f(0.0, 0.0, 0.0, color.a));
    }
    return sceneOutput(color);
}
"""


{-| Everything for drawing scenes. Devices that can bind a 17th texture in
fragment shaders (see `Types.GlobalIlluminationResources`) sample the probes
of global illumination; elsewhere `giProbeTexel` has nothing. Devices that can
bind an 18th sample reflection probes (see `Types.ReflectionProbeResources`);
elsewhere `reflectionProbeLight` has nothing.
-}
sourceWith : Bool -> Bool -> String
sourceWith globalIllumination reflectionProbes =
    mainSource
        ++ (if reflectionProbes then
                reflectionProbeSource

            else
                """
fn reflectionProbeLight(position : vec3f, direction : vec3f, roughness : f32) -> vec4f {
    return vec4f(0.0);
}
"""
           )
        ++ globalIlluminationSource
        ++ (if globalIllumination then
                """
fn giProbeTexel(uv : vec2f, layer : i32) -> vec4f {
    return textureSampleLevel(giProbes, transmissionSampler, uv, layer, 0.0);
}
"""

            else
                """
fn giProbeTexel(uv : vec2f, layer : i32) -> vec4f {
    return vec4f(0.0);
}
"""
           )
        ++ toneMappingSource


{-| Reflection probes (see `Scene3d.reflectionProbe`): each one's view of the
scene from its position, rendered every frame into a cube map and prefiltered
like environment maps (one roughness per mip level), in `reflectionProbes`.
A surface inside a probe's box reflects the point where its reflection
direction leaves the box, as seen from the probe (parallax correction, which
is exact for the walls of a box shaped room), fading out just outside it.
-}
reflectionProbeSource : String
reflectionProbeSource =
    """
// REFLECTION PROBES

struct ReflectionProbe {
    // where it sees from, and how far outside its box it fades out
    position_fade : vec4f,
    boxMin : vec4f,
    boxMax : vec4f,
}

@group(0) @binding(14) var reflectionProbeMaps : texture_cube_array<f32>;
@group(0) @binding(15) var<uniform> reflectionProbes : array<ReflectionProbe, 4>;

const kReflectionProbeLevels = 5.0;

fn reflectionProbeAt(index : u32) -> ReflectionProbe {
    let probes = reflectionProbes;
    if (index == 0u) { return probes[0]; }
    if (index == 1u) { return probes[1]; }
    if (index == 2u) { return probes[2]; }
    return probes[3];
}

// The reflected light (in the units of the scene's light, like the
// environment's) along a direction from a point, and how much of the
// reflections of the environment and soft lights it replaces: 1 inside a
// probe's box (walls included), fading out to 0 at its fade distance outside.
// Where boxes overlap, the smallest one wins.
fn reflectionProbeLight(position : vec3f, direction : vec3f, roughness : f32) -> vec4f {
    let first = scene.lightRange.z;
    let count = min(scene.lightRange.w, 4u);
    var best = -1;
    var bestWeight = 0.0;
    var bestVolume = 0.0;
    for (var i = 0u; i < count; i++) {
        // let probe = reflectionProbes[first + i];
        let probe = reflectionProbeAt(first + i);
        let inside = min(position - probe.boxMin.xyz, probe.boxMax.xyz - position);
        let margin = min(inside.x, min(inside.y, inside.z));
        let weight = clamp(1.0 + margin / max(probe.position_fade.w, 1.0e-4), 0.0, 1.0);
        let extent = probe.boxMax.xyz - probe.boxMin.xyz;
        let volume = extent.x * extent.y * extent.z;
        if (weight > 0.0 && (weight > bestWeight || (weight == bestWeight && volume < bestVolume))) {
            best = i32(first + i);
            bestWeight = weight;
            bestVolume = volume;
        }
    }
    if (best < 0) {
        return vec4f(0.0);
    }
    let probe = reflectionProbes[best];
    // let probe = reflectionProbeAt(best);
    // where the reflection leaves the box
    let safe = select(direction, vec3f(1.0e-6), abs(direction) < vec3f(1.0e-6));
    let exits = max((probe.boxMax.xyz - position) / safe, (probe.boxMin.xyz - position) / safe);
    let distance = min(exits.x, min(exits.y, exits.z));
    let lookup = position + direction * max(distance, 0.0) - probe.position_fade.xyz;
    let level = roughness * kReflectionProbeLevels;
    let radiance = textureSampleLevel(reflectionProbeMaps, environmentSampler, lookup, best, level).rgb;
    // (the probes' views are in units of the reference white, see
    // `sceneOutput`)
    return vec4f(radiance * scene.sceneProperties[2].rgb, bestWeight);
}
"""


globalIlluminationSource : String
globalIlluminationSource =
    """
// GLOBAL ILLUMINATION
//
// Light bouncing off surfaces onto others, with a grid of light probes
// (dynamic diffuse global illumination, after Majercik, Guertin,
// Nowrouzezahrai and McGuire, "Dynamic Diffuse Global Illumination with
// Ray-Traced Irradiance Fields", 2019), traced through voxels instead of
// triangles. Each frame (see `Scene3d.globalIllumination`):
//
//   - `csGiClear` empties the voxels, and three voxel passes draw the opaque
//     meshes of the scene along each axis, one pixel per voxel, writing the
//     surface they cross into the voxels (`fsVoxelize`): its diffuse color
//     (alpha 1 where there's something), normal and emission.
//   - `csGiInject` lights both sides of every voxel's surface: the lights of
//     the scene, if nothing in the voxels is in the way, the light the probes
//     saw in the last frames (so light bounces once more each frame) and
//     emission.
//   - `csGiTrace` sends rays from every probe through the lit voxels, in
//     directions turned at random each frame; rays that leave the voxels see
//     the sky (the environment and soft lights).
//   - `csGiUpdate` blends those into the probes: for every direction, an
//     octahedral map of the irradiance (over pi, as `irradianceMap`) and of
//     the distance to what's there and its square (for visibility).
//
// Surfaces then take their ambient light from the eight probes around them
// (see `giPrepare`), instead of the environment's irradiance and soft
// lights, weighing each by how much it faces them and whether it can see
// them.

struct GlobalIllumination {
    // where the first probe is, 1 if there is global illumination
    origin_active : vec4f,
    // the distance between probes along each axis, the furthest distance the
    // probes keep
    spacing_range : vec4f,
    // the number of probes along each axis, rays per probe each frame
    probes : vec4u,
    // the corner of the voxels and their size
    voxelOrigin_size : vec4f,
    // the number of voxels along each axis, 1 to keep updating (0 to stop
    // once the probes have settled)
    voxels : vec4u,
    // a hash of the settings (the probes start over when it changes), unused
    state : vec4u,
}

// interior texels of each probe's octahedral maps, and with the border
const kGiProbeTexels = 8u;
const kGiProbeTile = 10u;
// frames until the probes have settled, after which they stop updating
// unless they keep updating
const kGiSettleFrames = 120u;

var<private> giWeight : f32 = 0.0;
var<private> giLight : vec3f = vec3f(0.0);
var<private> giSpecular : f32 = 1.0;

fn giSignNotZero(v : vec2f) -> vec2f {
    return select(vec2f(-1.0), vec2f(1.0), v >= vec2f(0.0));
}

fn giOctEncode(n : vec3f) -> vec2f {
    let p = n.xy / (abs(n.x) + abs(n.y) + abs(n.z));
    if (n.z < 0.0) {
        return (1.0 - abs(p.yx)) * giSignNotZero(p);
    }
    return p;
}

fn giOctDecode(e : vec2f) -> vec3f {
    var v = vec3f(e, 1.0 - abs(e.x) - abs(e.y));
    if (v.z < 0.0) {
        v = vec3f((1.0 - abs(v.yx)) * giSignNotZero(v.xy), v.z);
    }
    return normalize(v);
}

fn giProbeCount() -> u32 {
    let p = scene.gi.probes;
    return p.x * p.y * p.z;
}

fn giProbeCell(index : u32) -> vec3u {
    let p = scene.gi.probes;
    return vec3u(index % p.x, (index / p.x) % p.y, index / (p.x * p.y));
}

fn giProbePosition(cell : vec3u) -> vec3f {
    return scene.gi.origin_active.xyz + vec3f(cell) * scene.gi.spacing_range.xyz;
}

// where a probe's tile is in the atlas, in texels
fn giProbeTileOrigin(cell : vec3u) -> vec2u {
    return vec2u(cell.x + cell.z * scene.gi.probes.x, cell.y) * kGiProbeTile;
}

fn giAtlasUv(cell : vec3u, direction : vec3f) -> vec2f {
    let size = vec2f(f32(scene.gi.probes.x * scene.gi.probes.z * kGiProbeTile), f32(scene.gi.probes.y * kGiProbeTile));
    let texel = vec2f(giProbeTileOrigin(cell)) + 1.0 + (giOctEncode(direction) * 0.5 + 0.5) * f32(kGiProbeTexels);
    return texel / size;
}

// The ambient light at a point from the probes around it, into `giLight`,
// with how much it counts (`giWeight`, fading out at the edges of the
// probes) and how much of the sky's reflections get there (`giSpecular`)
fn giPrepare(position : vec3f, normal : vec3f, view : vec3f) {
    giWeight = 0.0;
    giLight = vec3f(0.0);
    giSpecular = 1.0;
    let g = scene.gi;
    if (g.origin_active.w == 0.0) {
        return;
    }
    let spacing = g.spacing_range.xyz;
    let counts = vec3i(g.probes.xyz);
    let last = g.origin_active.xyz + vec3f(counts - 1) * spacing;
    // fade out over half the distance between probes beyond the box
    let outside = max(max(g.origin_active.xyz - 0.5 * spacing - position, position - last - 0.5 * spacing), vec3f(0.0)) / (0.5 * spacing);
    let fade = clamp(1.0 - max(outside.x, max(outside.y, outside.z)), 0.0, 1.0);
    if (fade <= 0.0) {
        return;
    }
    // away from the surface and towards the viewer, so that probes just
    // behind the surface don't leak through
    let minSpacing = min(spacing.x, min(spacing.y, spacing.z));
    let biased = position + (normal * 0.2 + view * 0.8) * (0.3 * minSpacing);
    let gridPosition = (biased - g.origin_active.xyz) / spacing;
    let base = clamp(vec3i(floor(gridPosition)), vec3i(0), counts - 2);
    let alpha = clamp(gridPosition - vec3f(base), vec3f(0.0), vec3f(1.0));
    var sum = vec3f(0.0);
    var weights = 0.0;
    for (var i = 0u; i < 8u; i++) {
        let offset = vec3u(i & 1u, (i >> 1u) & 1u, (i >> 2u) & 1u);
        let cell = vec3u(base) + offset;
        let probePosition = giProbePosition(cell);
        let trilinear = mix(1.0 - alpha, alpha, vec3f(offset));
        var weight = 1.0;
        // facing the probe (wrapped, so that probes behind still count a bit)
        let towardsProbe = normalize(probePosition - position);
        let facing = (dot(towardsProbe, normal) + 1.0) * 0.5;
        weight *= facing * facing + 0.2;
        // whether the probe can see the point (Chebyshev's inequality)
        let fromProbe = biased - probePosition;
        let distanceToProbe = length(fromProbe);
        let moments = giProbeTexel(giAtlasUv(cell, fromProbe / max(distanceToProbe, 1.0e-6)), 1);
        if (moments.b < 0.5) {
            continue;
        }
        if (distanceToProbe > moments.r) {
            let variance = abs(moments.g - moments.r * moments.r);
            let d = distanceToProbe - moments.r;
            let chebyshev = variance / (variance + d * d);
            weight *= max(0.05, chebyshev * chebyshev * chebyshev);
        }
        weight = max(weight, 1.0e-6);
        // small weights crushed, so that the dark side of walls goes dark
        let crush = 0.2;
        if (weight < crush) {
            weight *= weight * weight / (crush * crush);
        }
        weight *= trilinear.x * trilinear.y * trilinear.z;
        let irradiance = max(giProbeTexel(giAtlasUv(cell, normal), 0).rgb, vec3f(0.0));
        sum += weight * sqrt(irradiance);
        weights += weight;
    }
    if (weights <= 0.0) {
        return;
    }
    let mean = sum / weights;
    giLight = mean * mean;
    giWeight = fade;
    // specular occlusion: the sky's reflections dimmed as much as the probes
    // see less light than the open sky would give
    let sky = giSkyIrradiance(normal);
    let luminanceWeights = vec3f(0.2126, 0.7152, 0.0722);
    let skyLuminance = dot(sky, luminanceWeights);
    if (skyLuminance > 1.0e-6) {
        giSpecular = mix(1.0, clamp(dot(giLight, luminanceWeights) / skyLuminance, 0.0, 1.0), fade);
    }
}

// The irradiance (over pi) of the sky alone: the environment and soft lights
fn giSkyIrradiance(normal : vec3f) -> vec3f {
    var light = vec3f(0.0);
    if (scene.environment.x != 0.0) {
        light += skyLight(textureSampleLevel(irradianceMap, environmentSampler, environmentRotation() * normal, 0.0).rgb) * scene.environment.y;
    }
    for (var i = 0u; i < scene.lightRange.y; i++) {
        let l = lights[scene.lightRange.x + i];
        if (l.xyz_type.w == kSoftLighting) {
            light += softLightingLuminance(l.rgb_parameter.rgb, l.rgb_parameter.a * l.rgb_parameter.rgb, l.xyz_type.xyz, normal);
        }
    }
    return light;
}

// The radiance of the sky in a direction, for rays that leave the voxels
fn giSky(direction : vec3f) -> vec3f {
    var light = vec3f(0.0);
    if (scene.environment.x != 0.0) {
        light += skyLight(textureSampleLevel(prefilteredMap, environmentSampler, environmentRotation() * direction, 0.6 * scene.environment.z).rgb) * scene.environment.y;
    }
    for (var i = 0u; i < scene.lightRange.y; i++) {
        let l = lights[scene.lightRange.x + i];
        if (l.xyz_type.w == kSoftLighting) {
            light += softLightingLuminance(l.rgb_parameter.rgb, l.rgb_parameter.a * l.rgb_parameter.rgb, l.xyz_type.xyz, direction);
        }
    }
    return light;
}

// Voxels

@group(3) @binding(90) var giAlbedoOutput : texture_storage_2d_array<rgba8unorm, write>;
@group(3) @binding(91) var giNormalOutput : texture_storage_2d_array<rgba8unorm, write>;
@group(3) @binding(92) var giEmissionOutput : texture_storage_2d_array<rgba16float, write>;
// `giState`, for the voxel passes
@group(3) @binding(93) var<storage, read> giVoxelState : array<u32, 4>;

@group(1) @binding(80) var giAlbedo : texture_2d_array<f32>;
@group(1) @binding(81) var giNormal : texture_2d_array<f32>;
@group(1) @binding(82) var giEmission : texture_2d_array<f32>;
// the light leaving each voxel's surface: layers 0 to nz - 1 on the side its
// normal points to, then the other side
@group(1) @binding(83) var giRadianceOutput : texture_storage_2d_array<rgba16float, write>;
@group(1) @binding(84) var giRadiance : texture_2d_array<f32>;
// for each probe (row) and ray (column): the light it saw and how far,
// negative for the backs of surfaces
@group(1) @binding(85) var giRaysOutput : texture_storage_2d<rgba16float, write>;
@group(1) @binding(86) var giRays : texture_2d<f32>;
@group(1) @binding(87) var giAtlasOutput : texture_storage_2d_array<rgba16float, write>;
// frame number since the probes started over, hash of their settings
@group(1) @binding(88) var<storage, read_write> giState : array<u32, 4>;

fn giSettled() -> bool {
    return scene.gi.voxels.w == 0u && giState[0] >= kGiSettleFrames;
}

fn giVoxelsSettled() -> bool {
    return scene.gi.voxels.w == 0u && giVoxelState[0] >= kGiSettleFrames;
}

fn giVoxelCell(position : vec3f) -> vec3i {
    return vec3i(floor((position - scene.gi.voxelOrigin_size.xyz) / scene.gi.voxelOrigin_size.w));
}

fn giInVoxels(cell : vec3i) -> bool {
    return all(cell >= vec3i(0)) && all(cell < vec3i(scene.gi.voxels.xyz));
}

@fragment
fn fsVoxelize(input : VertexOutput) {
    sampleSlots(input.uv, input.uv1, input.uv);
    let cell = giVoxelCell(input.worldPosition);
    if (!giInVoxels(cell) || giVoxelsSettled() || clipped(input.worldPosition)) {
        return;
    }
    let materialType = draw.params.w;
    var color = draw.color;
    if (draw.textureFlags.x != 0.0) {
        color *= fromSrgb(slotSamples[0]);
    }
    if (draw.extra.y == 1.0) {
        color *= vec4f(input.color.rgb * input.color.a, input.color.a);
    }
    if (draw.textureParams.w > 0.0 && color.a < draw.textureParams.w) {
        return;
    }
    var albedo = vec3f(0.0);
    var emission = vec3f(0.0);
    if (materialType == kConstantMaterial) {
        emission = select(fromSrgb(draw.color).rgb, color.rgb, draw.textureFlags.x != 0.0);
    } else if (materialType == kEmissiveMaterial) {
        emission = color.rgb;
        if (draw.textureFlags.x != 0.0) {
            emission = fromSrgb(slotSamples[0]).rgb * draw.color.x;
        }
    } else {
        let metallic = select(floatProperty(draw.params.y, draw.textureFlags.z), 0.0, materialType != kPhysicalMaterial);
        albedo = color.rgb * (1.0 - metallic);
        if (materialType == kPhysicalMaterial) {
            emission = colorProperty(draw.emission.rgb, textureFlag(kEmissionTexture));
        }
    }
    // (which side faces the voxel pass's camera doesn't matter)
    let normal = safeNormalize(input.worldNormal);
    let texel = vec2i(cell.xy);
    textureStore(giAlbedoOutput, texel, cell.z, vec4f(clamp(albedo, vec3f(0.0), vec3f(1.0)), 1.0));
    textureStore(giNormalOutput, texel, cell.z, vec4f(normal * 0.5 + 0.5, 1.0));
    textureStore(giEmissionOutput, texel, cell.z, vec4f(min(emission, vec3f(60000.0)), 1.0));
}

@compute @workgroup_size(4, 4, 4)
fn csGiClear(@builtin(global_invocation_id) id : vec3u) {
    if (any(id >= scene.gi.voxels.xyz) || giVoxelsSettled()) {
        return;
    }
    textureStore(giAlbedoOutput, vec2i(id.xy), i32(id.z), vec4f(0.0));
    textureStore(giNormalOutput, vec2i(id.xy), i32(id.z), vec4f(0.0));
    textureStore(giEmissionOutput, vec2i(id.xy), i32(id.z), vec4f(0.0));
}

@compute @workgroup_size(1)
fn csGiAdvance() {
    if (giState[1] != scene.gi.state.x || giState[2] != 1u) {
        giState[0] = 0u;
        giState[1] = scene.gi.state.x;
        giState[2] = 1u;
    } else if (giState[0] < 1000000u) {
        giState[0] += 1u;
    }
}

// What a ray through the voxels (in voxel units, from `start`, for up to
// `maxDistance` voxels) hits first, with where there's something in the alpha
// of `occupancy` (`giAlbedo` when lighting voxels, `giRadiance` when
// tracing): the cell and how far, or -1 for nothing.
struct GiHit {
    cell : vec3i,
    distance : f32,
}

fn giMarch(occupancy : texture_2d_array<f32>, start : vec3f, direction : vec3f, maxDistance : f32) -> GiHit {
    let size = vec3i(scene.gi.voxels.xyz);
    var cell = vec3i(floor(start));
    let stepDirection = vec3i(sign(direction));
    let inverse = 1.0 / max(abs(direction), vec3f(1.0e-8));
    var next = (select(vec3f(cell), vec3f(cell + 1), direction > vec3f(0.0)) - start) * sign(direction) * inverse;
    next = select(next, vec3f(1.0e30), abs(direction) < vec3f(1.0e-8));
    let delta = inverse;
    var travelled = 0.0;
    let maxSteps = u32(size.x + size.y + size.z) + 2u;
    for (var i = 0u; i < maxSteps; i++) {
        // the next cell
        if (next.x < next.y && next.x < next.z) {
            travelled = next.x;
            next.x += delta.x;
            cell.x += stepDirection.x;
        } else if (next.y < next.z) {
            travelled = next.y;
            next.y += delta.y;
            cell.y += stepDirection.y;
        } else {
            travelled = next.z;
            next.z += delta.z;
            cell.z += stepDirection.z;
        }
        if (travelled > maxDistance || !giInVoxels(cell)) {
            break;
        }
        if (textureLoad(occupancy, cell.xy, cell.z, 0).a > 0.5) {
            return GiHit(cell, travelled);
        }
    }
    return GiHit(vec3i(-1), -1.0);
}

@compute @workgroup_size(4, 4, 4)
fn csGiInject(@builtin(global_invocation_id) id : vec3u) {
    let g = scene.gi;
    if (any(id >= g.voxels.xyz) || giSettled()) {
        return;
    }
    let cell = vec3i(id);
    let back = cell.z + i32(g.voxels.z);
    let albedo = textureLoad(giAlbedo, cell.xy, cell.z, 0);
    if (albedo.a < 0.5) {
        textureStore(giRadianceOutput, cell.xy, cell.z, vec4f(0.0));
        textureStore(giRadianceOutput, cell.xy, back, vec4f(0.0));
        return;
    }
    let voxelSize = g.voxelOrigin_size.w;
    let normal = safeNormalize(textureLoad(giNormal, cell.xy, cell.z, 0).xyz * 2.0 - 1.0);
    let emission = textureLoad(giEmission, cell.xy, cell.z, 0).rgb;
    let center = g.voxelOrigin_size.xyz + (vec3f(cell) + 0.5) * voxelSize;
    for (var side = 0; side < 2; side++) {
        let n = select(-normal, normal, side == 0);
        let position = center + n * (0.75 * voxelSize);
        var light = vec3f(0.0);
        for (var i = 0u; i < scene.lightRange.y; i++) {
            let l = lights[scene.lightRange.x + i];
            let lightType = l.xyz_type.w;
            if (lightType == kDisabledLight || lightType == kSoftLighting) {
                continue;
            }
            let sample = sampleLight(l, position, n, n, 1.0);
            if (all(sample.diffuse <= vec3f(0.0))) {
                continue;
            }
            var maxDistance = 1.0e9;
            if (lightType != kDirectionalLight) {
                maxDistance = length(l.xyz_type.xyz - position) / voxelSize;
            }
            let start = (position - g.voxelOrigin_size.xyz) / voxelSize;
            let hit = giMarch(giAlbedo, start, sample.direction, maxDistance);
            if (hit.distance >= 0.0 && any(hit.cell != cell)) {
                continue;
            }
            light += sample.diffuse * cloudShadow(i, position);
        }
        // light that bounced here before
        giPrepare(position, n, n);
        let bounced = giLight * giWeight;
        let radiance = albedo.rgb * (light / kPi + bounced) + emission;
        textureStore(giRadianceOutput, cell.xy, select(back, cell.z, side == 0), vec4f(min(radiance, vec3f(60000.0)), 1.0));
    }
}

fn giHash(x : u32) -> u32 {
    var h = x;
    h ^= h >> 16u;
    h *= 0x7feb352du;
    h ^= h >> 15u;
    h *= 0x846ca68bu;
    h ^= h >> 16u;
    return h;
}

// A random rotation each frame, the same for every probe
fn giRotation(frame : u32) -> mat3x3f {
    let u1 = f32(giHash(frame * 3u + 1u)) / 4294967296.0;
    let u2 = f32(giHash(frame * 3u + 2u)) / 4294967296.0;
    let u3 = f32(giHash(frame * 3u + 3u)) / 4294967296.0;
    // a random unit quaternion (Shoemake)
    let q = vec4f(sqrt(1.0 - u1) * sin(2.0 * kPi * u2), sqrt(1.0 - u1) * cos(2.0 * kPi * u2), sqrt(u1) * sin(2.0 * kPi * u3), sqrt(u1) * cos(2.0 * kPi * u3));
    let x = q.x;
    let y = q.y;
    let z = q.z;
    let w = q.w;
    return mat3x3f(
        vec3f(1.0 - 2.0 * (y * y + z * z), 2.0 * (x * y + w * z), 2.0 * (x * z - w * y)),
        vec3f(2.0 * (x * y - w * z), 1.0 - 2.0 * (x * x + z * z), 2.0 * (y * z + w * x)),
        vec3f(2.0 * (x * z + w * y), 2.0 * (y * z - w * x), 1.0 - 2.0 * (x * x + y * y))
    );
}

// Evenly spread directions on the sphere (spherical Fibonacci)
fn giRayDirection(ray : u32, count : u32) -> vec3f {
    let golden = 2.39996323;
    let z = 1.0 - (2.0 * f32(ray) + 1.0) / f32(count);
    let r = sqrt(max(0.0, 1.0 - z * z));
    let phi = f32(ray) * golden;
    return vec3f(r * cos(phi), r * sin(phi), z);
}

@compute @workgroup_size(64)
fn csGiTrace(@builtin(global_invocation_id) id : vec3u) {
    let g = scene.gi;
    let ray = id.x;
    let probe = id.y;
    if (ray >= g.probes.w || probe >= giProbeCount() || giSettled()) {
        return;
    }
    let direction = giRotation(giState[0]) * giRayDirection(ray, g.probes.w);
    let voxelSize = g.voxelOrigin_size.w;
    let position = giProbePosition(giProbeCell(probe));
    let start = (position - g.voxelOrigin_size.xyz) / voxelSize;
    let startCell = vec3i(floor(start));
    if (giInVoxels(startCell) && textureLoad(giRadiance, startCell.xy, startCell.z, 0).a > 0.5) {
        // inside something
        textureStore(giRaysOutput, vec2u(ray, probe), vec4f(0.0, 0.0, 0.0, -1.0e-3));
        return;
    }
    let hit = giMarch(giRadiance, start, direction, 1.0e9);
    if (hit.distance < 0.0) {
        textureStore(giRaysOutput, vec2u(ray, probe), vec4f(min(giSky(direction), vec3f(60000.0)), 1.0e4));
        return;
    }
    // the side of the surface facing the probe (both sides are lit, for
    // thin surfaces)
    let normal = safeNormalize(textureLoad(giNormal, hit.cell.xy, hit.cell.z, 0).xyz * 2.0 - 1.0);
    let front = dot(direction, normal) < 0.0;
    let layer = select(hit.cell.z + i32(g.voxels.z), hit.cell.z, front);
    let radiance = textureLoad(giRadiance, hit.cell.xy, layer, 0).rgb;
    let hitDistance = max(hit.distance * voxelSize, 1.0e-3);
    textureStore(giRaysOutput, vec2u(ray, probe), vec4f(radiance, select(-hitDistance, hitDistance, front)));
}

const kGiMaxRays = 256u;

// (no workgroup ray cache: indexing a workgroup array by the loop variable
// makes Safari's shader compiler emit hundreds of nested bounds clamps,
// exceeding Metal's 256 bracket-nesting limit, so every thread reads the rays
// it needs directly)
@compute @workgroup_size(8, 8, 1)
fn csGiUpdate(@builtin(local_invocation_id) local : vec3u, @builtin(workgroup_id) groupId : vec3u) {
    let g = scene.gi;
    let probe = groupId.x;
    if (probe >= giProbeCount() || giSettled()) {
        return;
    }
    let frame = giState[0];
    let rayCount = min(g.probes.w, kGiMaxRays);
    let rotation = giRotation(frame);
    let cell = giProbeCell(probe);
    let tile = giProbeTileOrigin(cell);
    let texelDirection = giOctDecode((vec2f(local.xy) + 0.5) / f32(kGiProbeTexels) * 2.0 - 1.0);
    let range = g.spacing_range.w;
    var irradiance = vec3f(0.0);
    var irradianceWeight = 0.0;
    var moments = vec2f(0.0);
    var momentWeight = 0.0;
    var backs = 0u;
    for (var r = 0u; r < rayCount; r++) {
        let sample = textureLoad(giRays, vec2u(r, probe), 0);
        if (sample.a < 0.0) {
            backs++;
        }
        let cosine = dot(texelDirection, rotation * giRayDirection(r, g.probes.w));
        if (cosine > 0.0) {
            irradiance += sample.rgb * cosine;
            irradianceWeight += cosine;
            let w = pow(cosine, 50.0);
            let d = min(abs(sample.a), range);
            moments += vec2f(d, d * d) * w;
            momentWeight += w;
        }
    }
    // probes that see mostly the backs of surfaces are inside something
    let probeActive = 2u * backs < rayCount;
    irradiance = select(vec3f(0.0), irradiance / max(irradianceWeight, 1.0e-6), irradianceWeight > 0.0);
    moments = select(vec2f(range, range * range), moments / max(momentWeight, 1.0e-6), momentWeight > 0.0);
    let keep = select(min(0.97, f32(frame) / f32(frame + 1u)), 0.0, frame == 0u);
    let texel = vec2i(tile + local.xy + 1u);
    let previousIrradiance = textureLoad(giProbes, texel, 0, 0);
    let previousMoments = textureLoad(giProbes, texel, 1, 0);
    var newIrradiance = vec4f(mix(irradiance, previousIrradiance.rgb, keep), 1.0);
    var newMoments = vec4f(mix(moments, previousMoments.rg, keep), select(0.0, 1.0, probeActive), 1.0);
    if (!probeActive) {
        newIrradiance = vec4f(0.0);
    }
    giStoreProbe(tile, local.xy, newIrradiance, newMoments);
}

// Writes a texel of a probe, and the border texels that copy it (each border
// mirrors the edge next to it, so that bilinear filtering wraps around the
// octahedron)
fn giStoreProbe(tile : vec2u, at : vec2u, irradiance : vec4f, moments : vec4f) {
    let last = kGiProbeTexels - 1u;
    let edge = kGiProbeTile - 1u;
    giStoreTexel(tile + at + 1u, irradiance, moments);
    if (at.y == 0u) {
        giStoreTexel(tile + vec2u(edge - 1u - at.x, 0u), irradiance, moments);
    }
    if (at.y == last) {
        giStoreTexel(tile + vec2u(edge - 1u - at.x, edge), irradiance, moments);
    }
    if (at.x == 0u) {
        giStoreTexel(tile + vec2u(0u, edge - 1u - at.y), irradiance, moments);
    }
    if (at.x == last) {
        giStoreTexel(tile + vec2u(edge, edge - 1u - at.y), irradiance, moments);
    }
    if (at.x == last && at.y == last) {
        giStoreTexel(tile, irradiance, moments);
    }
    if (at.x == 0u && at.y == last) {
        giStoreTexel(tile + vec2u(edge, 0u), irradiance, moments);
    }
    if (at.x == last && at.y == 0u) {
        giStoreTexel(tile + vec2u(0u, edge), irradiance, moments);
    }
    if (at.x == 0u && at.y == 0u) {
        giStoreTexel(tile + vec2u(edge, edge), irradiance, moments);
    }
}

fn giStoreTexel(texel : vec2u, irradiance : vec4f, moments : vec4f) {
    textureStore(giAtlasOutput, texel, 0, irradiance);
    textureStore(giAtlasOutput, texel, 1, moments);
}
"""


mainSource : String
mainSource =
    """
struct Scene {
    // [ multisampled  cameraX         whiteR  supersampling ]
    // [ *             cameraY         whiteG  sceneDiameter ]
    // [ *             cameraZ         whiteB  toneMapType   ]
    // [ *             projectionType  *       toneMapParam  ]
    sceneProperties : mat4x4f,
    viewMatrix : mat4x4f,
    projectionMatrix : mat4x4f,
    // number of shadow casting lights (the first lights of the scene), size of
    // the shadow maps, 1 if there is screen space ambient occlusion, 1 if
    // instanced draws only draw the instances in `visibleInstances` (0 for
    // picking)
    shadowParameters : vec4f,
    // width and height of the render target in pixels, for points, 1 if the
    // scene has screen space reflections, 1 if it uses another scene's
    // shadow views (see `sharesShadowViews`)
    viewport : vec4f,
    // first index and number of this scene's lights in `lights`, and of its
    // reflection probes in `reflectionProbes`
    lightRange : vec4u,
    // turns world directions into environment cube map directions
    environmentRotation : mat4x4f,
    // 1 if there is environment lighting, luminance scale, prefiltered mip
    // level for roughness 1, unused
    environment : vec4f,
    // direction towards the sun in cube map directions and the cosine of its
    // angular radius (0 if there is no sun), for drawing the sun in skyboxes
    sun : vec4f,
    sunRadiance : vec4f,
    // for each shadow casting light: first shadow view, number of shadow
    // views, light type, unused
    shadowCasters : array<vec4u, 8>,
    // number of fogs, volumetric light range (0 without it), its number of
    // depth slices, unused
    fogParameters : vec4f,
    fogs : array<Fog, 4>,
    // the subpixel jitter of temporal antialiasing in normalized device
    // coordinates (written each frame by `csTemporalJitter`), this scene's
    // row in `previousViews`, 1 to jitter
    temporal : vec4f,
    clouds : Clouds,
    water : Water,
    gi : GlobalIllumination,
}

struct Light {
    xyz_type : vec4f,
    rgb_parameter : vec4f,
    // spot lights: the direction they point in and the cosine of half the
    // cone angle (`rgb_parameter.w` is the cosine where it starts to fade);
    // tube lights: half their axis; rectangle lights: half their first
    // axis; disc lights: the direction they shine in
    direction_cone : vec4f,
    // rectangle lights: half their second axis; w: the radius of point,
    // spot, tube and disc lights, the tangent of the angular radius of
    // directional lights (see `Scene3d.Light`)
    axis_size : vec4f,
}

// A view of the scene from a light, rendered into one shadow map layer
struct ShadowView {
    viewProjection : mat4x4f,
    // direction to the light (directional lights, w = 1) or its position
    // (point and spot lights, w = 2)
    light : vec4f,
    // view depth up to which this cascade is used (directional lights),
    // size of a shadow map texel in world units (at a distance of 1 for
    // perspective views), the far plane (perspective views, whose near
    // plane is the far plane over 4000) or the depth range (orthographic
    // views), and the size of the light for soft shadows (its radius, or
    // the tangent of the angular radius of directional lights; 0 for hard
    // shadows)
    parameters : vec4f,
}

struct Draw {
    modelMatrix : mat4x4f,
    modelScale : vec4f,
    vertexPositions : mat4x4f,
    color : vec4f,
    // roughness, metallic, ambientOcclusion, materialType
    params : vec4f,
    // Where color, roughness, metallic and ambientOcclusion come from: 0 for
    // the constant values above, otherwise 1 + 8 * texture slot + channel (0
    // for the luminance or color, 1 to 4 for red, green, blue or alpha), and
    // the values above multiply the texture's (see `floatProperty`)
    textureFlags : vec4f,
    // normalMapType (0 none, 1 OpenGL, -1 DirectX) times the normal map's
    // strength, pointRadius (half the
    // width for thick lines), distance range for text (see `fsGlyph`), alpha
    // cutoff (see `cutoutCoverage`)
    textureParams : vec4f,
    // Enterprise PBR (see `makeSurface`): dielectric f0 color, specular
    // strength. Triplanar materials (see `triplanarProjection`) use the
    // fields from here to `attenuation` for their constants instead.
    specular : vec4f,
    // sheen color, sheen roughness
    sheen : vec4f,
    // clearcoat, clearcoat roughness, anisotropy, anisotropy rotation
    layers : vec4f,
    // emission in nits, 1 for Enterprise PBR
    emission : vec4f,
    // transmission, thickness, attenuation distance, index of refraction
    transmission : vec4f,
    // attenuation color, unused
    attenuation : vec4f,
    // Instanced draws (see `useInstance`): the transformation of the instanced
    // entity, which instances are relative to
    instanceParent : mat4x4f,
    // first instance in `instances` (or first item of a batch, see
    // `vsGlyph`), number of instances (0 for draws that aren't instanced),
    // first entry in `visibleInstances`, pick id (see `fsPick`)
    instancing : vec4u,
    // Like `textureFlags`, for the normal map, emission, clearcoat, clearcoat
    // roughness; clearcoat normal map, sheen color, sheen roughness, specular;
    // specular color, transmission, thickness, anisotropy (see `textureFlag`)
    moreTextureFlags : array<vec4f, 3>,
    // For each texture slot, how mesh texture coordinates map to the image's
    // (see `slotUv`): the two rows of an affine transformation, with `w` of
    // the first 1 for the mesh's second set of texture coordinates, and `w`
    // of the second 1 for pixel art (see `pixelArtUv`)
    slotTransforms : array<vec4f, 16>,
    // clearcoat normal map type times strength (like `textureParams.x`),
    // where the morph target weights are in `instances` and how many targets
    // there are (0 for no morphing, see `morph`), one more than where the
    // joint matrices are in `instances` (0 for no skinning, see `skin`)
    clearcoatNormalParams : vec4f,
    // Thin film interference (see `evalIridescence`): strength, the film's
    // index of refraction, minimum thickness and thickness range in
    // nanometers
    iridescence : vec4f,
    // diffuse transmission strength and color
    diffuseTransmission : vec4f,
    // Like `textureFlags`, for iridescence, iridescence thickness, diffuse
    // transmission and diffuse transmission color
    extraTextureFlags : vec4f,
    // dispersion (see `transmittedLight`), 1 for meshes with vertex colors
    // (see `vertexColors`) or 2 for ambient occlusion in the second texture
    // coordinates (isosurfaces), 1 for dual quaternion skinning (see `skin`),
    // debug view (see `debugColor`)
    extra : vec4f,
    // Slicing (see `Scene3d.clip`): the planes the draw is clipped by, in
    // world coordinates (a point is kept if dot(xyz, point) + w >= 0 for
    // each), then how many there are and 1 to draw caps where the mesh is
    // cut open (see `findCap`)
    clipPlanes : array<vec4f, 4>,
    clipping : vec4f,
}

@group(0) @binding(0) var<uniform> scene : Scene;
@group(0) @binding(1) var<storage, read> lights : array<Light>;
@group(0) @binding(2) var<storage, read> shadowViews : array<ShadowView>;
@group(0) @binding(3) var shadowMap : texture_depth_2d_array;
@group(0) @binding(4) var shadowSampler : sampler_comparison;
// the opaque objects of the frame so far, with mip levels, for transmission
@group(0) @binding(5) var transmissionTexture : texture_2d<f32>;
@group(0) @binding(6) var transmissionSampler : sampler;
// screen space ambient occlusion of the opaque objects, if enabled
@group(0) @binding(7) var screenAmbientOcclusionMap : texture_2d<f32>;
// the transformation of every instance, and which instances survived GPU
// culling for each instanced draw (see `csCull`)
@group(0) @binding(8) var<storage, read> instances : array<mat4x4f>;
@group(0) @binding(9) var<storage, read> visibleInstances : array<u32>;
// the view normal and depth of the nearest back faces of transmissive objects
// (see `fsGeometry`), for how thick they are
@group(0) @binding(10) var transmissiveBackFaces : texture_2d<f32>;
// the light probes of global illumination, irradiance in layer 0 and
// distances in layer 1 (see `GLOBAL ILLUMINATION`), on devices that can
// bind them (see `giProbeTexel`)
@group(0) @binding(12) var giProbes : texture_2d_array<f32>;
@group(1) @binding(0) var<uniform> draw : Draw;

// Material textures (see `Draw.textureFlags`). A color texture is always in
// slot 0 (see `materialAlpha`), as is the font atlas of text (see
// `glyphAlpha`).
@group(2) @binding(0) var slot0Texture : texture_2d<f32>;
@group(2) @binding(1) var slot0Sampler : sampler;
@group(2) @binding(2) var slot1Texture : texture_2d<f32>;
@group(2) @binding(3) var slot1Sampler : sampler;
@group(2) @binding(4) var slot2Texture : texture_2d<f32>;
@group(2) @binding(5) var slot2Sampler : sampler;
@group(2) @binding(6) var slot3Texture : texture_2d<f32>;
@group(2) @binding(7) var slot3Sampler : sampler;
@group(2) @binding(8) var slot4Texture : texture_2d<f32>;
@group(2) @binding(9) var slot4Sampler : sampler;
@group(2) @binding(10) var slot5Texture : texture_2d<f32>;
@group(2) @binding(11) var slot5Sampler : sampler;
@group(2) @binding(12) var slot6Texture : texture_2d<f32>;
@group(2) @binding(13) var slot6Sampler : sampler;
@group(2) @binding(14) var slot7Texture : texture_2d<f32>;
@group(2) @binding(15) var slot7Sampler : sampler;
// morph targets of the mesh, see `morph`
@group(2) @binding(16) var<storage, read> morphDeltas : array<vec4f>;
// joints and weights of a skinned mesh's vertices, see `skin`
@group(2) @binding(17) var<storage, read> skinVertices : array<vec4f>;
// linear RGBA colors of a mesh's vertices, see `vsMesh`
@group(2) @binding(18) var<storage, read> vertexColors : array<vec4f>;

// Environment lighting, see `environmentSource`
@group(3) @binding(0) var prefilteredMap : texture_cube<f32>;
@group(3) @binding(1) var irradianceMap : texture_cube<f32>;
@group(3) @binding(2) var environmentSampler : sampler;
// layer 0: the split-sum scale and bias of the specular BRDF and the sheen
// albedo; layers 1 and 2: the linearly transformed cosine tables for
// rectangle lights (see `ltcPolygon`)
@group(3) @binding(3) var brdfLookup : texture_2d_array<f32>;
@group(3) @binding(4) var environmentMap : texture_cube<f32>;

struct VertexInput {
    @location(0) position : vec3f,
    @location(1) normal : vec3f,
    @location(2) uv : vec2f,
    @location(3) tangent : vec4f,
    @location(4) uv1 : vec2f,
}

struct VertexOutput {
    @builtin(position) position : vec4f,
    @location(0) worldPosition : vec3f,
    @location(1) worldNormal : vec3f,
    @location(2) uv : vec2f,
    @location(3) worldTangent : vec4f,
    // which instance this is, for picking
    @location(4) @interpolate(flat) instance : u32,
    // the second set of texture coordinates
    @location(5) uv1 : vec2f,
    // the vertex color (linear RGBA), only set for meshes with vertex colors
    // (see `draw.extra`)
    @location(6) color : vec4f,
}

// INSTANCING
//
// Instanced draws draw an entity many times, each copy transformed by its own
// matrix in `instances` (after the draw's own transformation, and before the
// transformation of the instanced entity in `draw.instanceParent`). In the
// main render passes and shadow map passes, `csCull` has left only the visible
// instances, listed in `visibleInstances`, and the draw call is indirect;
// picking (and the voxel passes of global illumination) draw every instance.

// In shadow map passes: the shadow view, and which of its scene's shadow views
// it is (the visible instances of each view follow each other, see `csCull`)
@group(0) @binding(13) var<uniform> shadowPass : vec4u;

var<private> instanceMatrix : mat4x4f = mat4x4f(
    vec4f(1.0, 0.0, 0.0, 0.0),
    vec4f(0.0, 1.0, 0.0, 0.0),
    vec4f(0.0, 0.0, 1.0, 0.0),
    vec4f(0.0, 0.0, 0.0, 1.0)
);
var<private> instanceScale : f32 = 1.0;
var<private> instanceId : u32 = 0u;

fn setInstance(id : u32) {
    instanceId = id;
    instanceMatrix = draw.instanceParent * instances[draw.instancing.x + id];
    instanceScale = length(instanceMatrix[0].xyz);
}

// For the main render passes and picking
fn useInstance(instanceIndex : u32) {
    if (draw.instancing.y == 0u) {
        return;
    }
    if (scene.shadowParameters.w == 1.0) {
        setInstance(visibleInstances[draw.instancing.z + instanceIndex] - draw.instancing.x);
    } else {
        setInstance(instanceIndex);
    }
}

// For shadow map passes; returns the shadow view
fn useShadowInstance(instanceIndex : u32) -> u32 {
    if (draw.instancing.y != 0u) {
        setInstance(visibleInstances[draw.instancing.z + shadowPass.y * draw.instancing.y + instanceIndex] - draw.instancing.x);
    }
    return shadowPass.x;
}

// VERTEX

fn getWorldPosition(modelPosition : vec3f) -> vec4f {
    let scaledPosition = vec4f(draw.modelScale.xyz * modelPosition, 1.0);
    return instanceMatrix * (draw.modelMatrix * scaledPosition);
}

fn safeNormalize(vector : vec3f) -> vec3f {
    if (all(vector == vec3f(0.0))) {
        return vector;
    }
    return normalize(vector);
}

fn getWorldNormal(modelNormal : vec3f) -> vec3f {
    let modelScale = draw.modelScale;
    let normalScale = vec3f(modelScale.w / modelScale.x, modelScale.w / modelScale.y, modelScale.w / modelScale.z);
    return (instanceMatrix * (draw.modelMatrix * vec4f(safeNormalize(normalScale * modelNormal), 0.0))).xyz;
}

fn getWorldTangent(modelTangent : vec4f) -> vec4f {
    let modelScale = draw.modelScale;
    return vec4f((instanceMatrix * (draw.modelMatrix * vec4f(safeNormalize(modelScale.xyz * modelTangent.xyz), 0.0))).xyz, modelScale.w * modelTangent.w);
}

// SLICING
//
// Draws inside `Scene3d.clip` leave out everything on the far side of their
// clip planes. Closed meshes are capped where they are cut open: through the
// opening, their back faces show, so they're drawn a second time with only
// their back faces (the `...Clipped` fragment entry points), shaded as the
// cut surface where the view ray crosses into the kept side of the planes.
// These keep (about) the back faces' depth, so that depth testing finds
// whether the cut surface is really there: the nearest surface of the mesh
// behind the crossing is a back face only if the crossing is inside the mesh
// (otherwise a front face is in the way), and only things inside the mesh
// could be wrongly drawn in front of the cut surface. That includes surfaces
// the mesh rests on, like a block's bottom on the ground, so the cut surface
// is nudged towards the camera a little (see `capDepth`).

// Constant indices only: a dynamic index into draw.clipPlanes inside a loop
// makes Safari's shader compiler emit hundreds of nested clamps.
fn clipPlaneAt(index : u32) -> vec4f {
    let planes = draw.clipPlanes;
    if (index == 0u) { return planes[0]; }
    if (index == 1u) { return planes[1]; }
    if (index == 2u) { return planes[2]; }
    return planes[3];
}

fn clipped(worldPosition : vec3f) -> bool {
    // let count = u32(draw.clipping.x);
    let count = min(u32(draw.clipping.x), 4u);
    for (var i = 0u; i < count; i++) {
        // let plane = draw.clipPlanes[i];
        let plane = clipPlaneAt(i);
        if (dot(plane.xyz, worldPosition) + plane.w < 0.0) {
            return true;
        }
    }
    return false;
}

struct Cap {
    found : bool,
    position : vec3f,
    normal : vec3f,
}

// Where the cut surface is in front of a back face at `worldPosition`: where
// the ray from the camera last enters the kept side of a clip plane (the cut
// surface faces away from the kept side). Without such a plane (the camera is
// on the kept side of all of them), the back face is drawn as it is.
fn findCap(worldPosition : vec3f) -> Cap {
    var origin = cameraPosition();
    if (scene.projectionMatrix[3][3] == 1.0) {
        // orthographic: rays are parallel to the view direction
        let v = scene.viewMatrix;
        let forward = -vec3f(v[0].z, v[1].z, v[2].z);
        origin = worldPosition - forward * 1.0e4;
    }
    var cap = Cap(false, worldPosition, vec3f(0.0, 0.0, 1.0));
    if (draw.clipping.y != 1.0) {
        return cap;
    }
    var nearest = -1.0;
    // let count = u32(draw.clipping.x);
    let count = min(u32(draw.clipping.x), 4u);
    for (var i = 0u; i < count; i++) {
        // let plane = draw.clipPlanes[i];
        let plane = clipPlaneAt(i);
        let atOrigin = dot(plane.xyz, origin) + plane.w;
        if (atOrigin < 0.0) {
            let atPosition = dot(plane.xyz, worldPosition) + plane.w;
            let t = atOrigin / (atOrigin - atPosition);
            if (t > nearest) {
                nearest = t;
                cap.normal = -normalize(plane.xyz);
            }
        }
    }
    if (nearest >= 0.0) {
        cap.found = true;
        cap.position = mix(origin, worldPosition, nearest);
    }
    return cap;
}

// A back face turned into the cut surface: shaded as facing the camera, with
// the material's constant values (`capping` leaves out textures and vertex
// colors, which have no meaning inside the mesh)
var<private> capping : bool = false;
// Set by `fsDecal`: shade the material as if opaque, and keep its alpha here
// (so that specular light fades out with it too, unlike glass)
var<private> decalShading : bool = false;
var<private> decalAlpha : f32 = 1.0;
// Screen space reflections (see `withScreenReflections`): whether this draw
// gets them, the pixel, and the reflections of the environment and soft
// lights that they stand in for
var<private> screenReflectionsAllowed : bool = false;
var<private> fragmentPixel : vec2f = vec2f(0.0);
var<private> indirectSpecular : vec3f = vec3f(0.0);
var<private> softSpecular : vec3f = vec3f(0.0);

// The depth of a back face drawn as the cut surface, nudged nearer (depth is
// reversed) by half its slope across a pixel (multisampled surfaces it rests
// on have their own depth at each sample, while this is the same for all of
// them), but by no more than a thousandth of the distance, so that it doesn't
// poke through things at silhouettes, where the slope is steep. `slope` is
// `fwidth(position.z)`, which needs uniform control flow.
fn capDepth(position : vec4f, slope : f32) -> f32 {
    return position.z + min(0.5 * slope + position.z / 65536.0, position.z / 1024.0);
}

fn capSurface(input : VertexOutput, cap : Cap) -> VertexOutput {
    var surface = input;
    surface.worldPosition = cap.position;
    surface.worldNormal = cap.normal;
    surface.color = vec4f(1.0);
    capping = true;
    return surface;
}

fn project(worldPosition : vec4f) -> vec4f {
    let clip = scene.projectionMatrix * (scene.viewMatrix * worldPosition);
    // OpenGL depth range (-1..1) to reversed WebGPU depth (1..0), moved by
    // the jitter of temporal antialiasing
    return vec4f(clip.xy + scene.temporal.xy * clip.w, 0.5 * (clip.w - clip.z), clip.w);
}

fn output(modelPosition : vec3f, modelNormal : vec3f, uv : vec2f, worldTangent : vec4f) -> VertexOutput {
    let worldPosition = getWorldPosition(modelPosition);
    var out : VertexOutput;
    out.position = project(worldPosition);
    out.worldPosition = worldPosition.xyz;
    out.worldNormal = getWorldNormal(modelNormal);
    out.uv = uv;
    out.uv1 = uv;
    out.worldTangent = worldTangent;
    out.instance = instanceId;
    out.color = vec4f(1.0);
    return out;
}

// MORPH TARGETS
//
// A morphing mesh's vertices move by the deltas of its targets (in
// `morphDeltas`: for each vertex, for each target, position, normal and
// tangent) times the targets' weights (16 per matrix in `instances`, written
// each frame like batches).

fn instanceAt(index : u32) -> mat4x4f {
    return instances[index];
}

fn morph(vertexIndex : u32, input : VertexInput) -> VertexInput {
    return morphWith(vertexIndex, input, draw.clearcoatNormalParams);
}

// SKINNING
//
// A skinned mesh's vertices move with up to eight joints, whose matrices are
// in `instances` (written each frame like batches), after morphing.
// `skinVertices` starts with the number of joints per vertex (4 or 8), then
// for each vertex, for each group of four joints, their indices and weights.
// The joints are blended as matrices (linear blend skinning, as in glTF) or,
// for `Scene3d.dualQuaternionSkin`, as dual quaternions.

fn skin(vertexIndex : u32, input : VertexInput) -> VertexInput {
    return skinWith(vertexIndex, input, draw.clearcoatNormalParams.w, draw.extra.z != 0.0);
}

// The rotation of a rotation matrix as a quaternion (xyz, w)
fn quaternionFromMatrix(m : mat3x3f) -> vec4f {
    let trace = m[0].x + m[1].y + m[2].z;
    if (trace > 0.0) {
        let r = sqrt(1.0 + trace) * 2.0;
        return vec4f((m[1].z - m[2].y) / r, (m[2].x - m[0].z) / r, (m[0].y - m[1].x) / r, 0.25 * r);
    } else if (m[0].x > m[1].y && m[0].x > m[2].z) {
        let r = sqrt(1.0 + m[0].x - m[1].y - m[2].z) * 2.0;
        return vec4f(0.25 * r, (m[1].x + m[0].y) / r, (m[2].x + m[0].z) / r, (m[1].z - m[2].y) / r);
    } else if (m[1].y > m[2].z) {
        let r = sqrt(1.0 + m[1].y - m[0].x - m[2].z) * 2.0;
        return vec4f((m[1].x + m[0].y) / r, 0.25 * r, (m[2].y + m[1].z) / r, (m[2].x - m[0].z) / r);
    } else {
        let r = sqrt(1.0 + m[2].z - m[0].x - m[1].y) * 2.0;
        return vec4f((m[2].x + m[0].z) / r, (m[2].y + m[1].z) / r, 0.25 * r, (m[0].y - m[1].x) / r);
    }
}

fn quaternionProduct(a : vec4f, b : vec4f) -> vec4f {
    return vec4f(a.w * b.xyz + b.w * a.xyz + cross(a.xyz, b.xyz), a.w * b.w - dot(a.xyz, b.xyz));
}

fn quaternionRotate(q : vec4f, v : vec3f) -> vec3f {
    return v + 2.0 * cross(q.xyz, cross(q.xyz, v) + q.w * v);
}

// Component of a vector by a variable index (see `waterCorner` for why not a
// dynamic index)
fn vec4fAt(v : vec4f, i : u32) -> f32 {
    switch i {
        case 0u: { return v.x; }
        case 1u: { return v.y; }
        case 2u: { return v.z; }
        default: { return v.w; }
    }
}

fn vec4uAt(v : vec4u, i : u32) -> u32 {
    switch i {
        case 0u: { return v.x; }
        case 1u: { return v.y; }
        case 2u: { return v.z; }
        default: { return v.w; }
    }
}

// Morphing and skinning with the morph target weights and joint matrices in
// `instances`, and for motion vectors, the same with the last frame's (see
// `skinningSource`)
"""
        ++ skinningSource "" "instanceAt"
        ++ skinningSource "Previous" "previousMatrix"
        ++ """


@vertex
fn vsMesh(original : VertexInput, @builtin(vertex_index) vertexIndex : u32, @builtin(instance_index) instanceIndex : u32) -> VertexOutput {
    useInstance(instanceIndex);
    let input = skin(vertexIndex, morph(vertexIndex, original));
    var out = output(input.position, input.normal, input.uv, getWorldTangent(input.tangent));
    out.uv1 = input.uv1;
    if (draw.extra.y == 1.0) {
        out.color = vertexColors[vertexIndex];
    }
    return out;
}

// The quad mesh stores (u, v, vertexIndex) in `position`. As in the original,
// the quad tangent is not transformed into world coordinates.
@vertex
fn vsQuad(input : VertexInput, @builtin(instance_index) instanceIndex : u32) -> VertexOutput {
    useInstance(instanceIndex);
    let positions = draw.vertexPositions;
    let quadVertexIndex = i32(input.position.z);
    var prev : vec3f;
    var position : vec3f;
    var next : vec3f;
    var tangent : vec4f;
    if (quadVertexIndex == 0) {
        prev = positions[3].xyz;
        position = positions[0].xyz;
        next = positions[1].xyz;
        tangent = vec4f(normalize(next - position), 1.0);
    } else if (quadVertexIndex == 1) {
        prev = positions[0].xyz;
        position = positions[1].xyz;
        next = positions[2].xyz;
        tangent = vec4f(normalize(position - prev), 1.0);
    } else if (quadVertexIndex == 2) {
        prev = positions[1].xyz;
        position = positions[2].xyz;
        next = positions[3].xyz;
        tangent = vec4f(normalize(position - next), 1.0);
    } else {
        prev = positions[2].xyz;
        position = positions[3].xyz;
        next = positions[0].xyz;
        tangent = vec4f(normalize(prev - position), 1.0);
    }
    let normal = normalize(cross(next - position, prev - position));
    return output(position, normal, input.position.xy, tangent);
}

// The triangle mesh stores the vertex index in `position.x`.
@vertex
fn vsTriangle(input : VertexInput, @builtin(instance_index) instanceIndex : u32) -> VertexOutput {
    useInstance(instanceIndex);
    let positions = draw.vertexPositions;
    let p1 = positions[0].xyz;
    let p2 = positions[1].xyz;
    let p3 = positions[2].xyz;
    let normal = normalize(cross(p2 - p1, p3 - p2));
    let triangleVertexIndex = i32(input.position.x);
    let t1 = f32(triangleVertexIndex == 0);
    let t2 = f32(triangleVertexIndex == 1);
    let t3 = f32(triangleVertexIndex == 2);
    return output(t1 * p1 + t2 * p2 + t3 * p3, normal, vec2f(0.0), vec4f(0.0));
}

// The line segment mesh stores the interpolation parameter in `position.x`.
@vertex
fn vsLineSegment(input : VertexInput, @builtin(instance_index) instanceIndex : u32) -> VertexOutput {
    useInstance(instanceIndex);
    let positions = draw.vertexPositions;
    let t = input.position.x;
    let position = (1.0 - t) * positions[0].xyz + t * positions[1].xyz;
    return output(position, vec3f(0.0), vec2f(0.0), vec4f(0.0));
}

// SHADOW MAPS
//
// Shadow geometry is rendered into a shadow map layer as is (the shadow volume
// extrusion of the original is gone), once for each shadow view, after `csCull`
// and `csCullDraws` have left out what's outside it (see `useShadowInstance`).
// Spheres are drawn as a disc facing the light, the same size as their
// silhouette.

fn shadowMapPosition(worldPosition : vec3f, view : u32) -> vec4f {
    let clip = shadowViews[view].viewProjection * vec4f(worldPosition, 1.0);
    // OpenGL style depth (-1 to 1) to WebGPU's 0 to 1
    return vec4f(clip.xy, 0.5 * (clip.z + clip.w), clip.w);
}

@vertex
fn vsShadowMapMesh(input : VertexInput, @builtin(vertex_index) vertexIndex : u32, @builtin(instance_index) instanceIndex : u32) -> @builtin(position) vec4f {
    let view = useShadowInstance(instanceIndex);
    return shadowMapPosition(getWorldPosition(skin(vertexIndex, morph(vertexIndex, input)).position).xyz, view);
}

// The triangle shadow mesh stores (vertex index, normal sign) in `position`.
@vertex
fn vsShadowMapTriangle(input : VertexInput, @builtin(instance_index) instanceIndex : u32) -> @builtin(position) vec4f {
    let view = useShadowInstance(instanceIndex);
    let positions = draw.vertexPositions;
    let index = u32(input.position.x);
    return shadowMapPosition(getWorldPosition(positions[index].xyz).xyz, view);
}

// Quads whose material has see-through parts (see `cutoutCoverage`) are
// drawn from the regular quad mesh, which stores (u, v, vertex index) in
// `position`, and leave out those parts
struct CutoutShadowOutput {
    @builtin(position) position : vec4f,
    @location(0) uv : vec2f,
    @location(1) worldPosition : vec3f,
}

@vertex
fn vsShadowMapCutoutQuad(input : VertexInput, @builtin(instance_index) instanceIndex : u32) -> CutoutShadowOutput {
    let view = useShadowInstance(instanceIndex);
    let index = u32(input.position.z);
    let worldPosition = getWorldPosition(draw.vertexPositions[index].xyz).xyz;
    return CutoutShadowOutput(shadowMapPosition(worldPosition, view), input.position.xy, worldPosition);
}

@fragment
fn fsShadowMapCutout(input : CutoutShadowOutput) {
    if (materialAlpha(input.uv, input.uv) < alphaCutoff(0.5) || clipped(input.worldPosition)) {
        discard;
    }
}

// Shadows of sliced meshes, quads and triangles (see `SLICING`) leave out
// what's clipped away
struct ClippedShadowOutput {
    @builtin(position) position : vec4f,
    @location(0) worldPosition : vec3f,
}

fn clippedShadowOutput(worldPosition : vec3f, view : u32) -> ClippedShadowOutput {
    return ClippedShadowOutput(shadowMapPosition(worldPosition, view), worldPosition);
}

@vertex
fn vsShadowMapMeshClipped(input : VertexInput, @builtin(vertex_index) vertexIndex : u32, @builtin(instance_index) instanceIndex : u32) -> ClippedShadowOutput {
    let view = useShadowInstance(instanceIndex);
    return clippedShadowOutput(getWorldPosition(skin(vertexIndex, morph(vertexIndex, input)).position).xyz, view);
}

// (quads and triangles alike)
@vertex
fn vsShadowMapPositionsClipped(input : VertexInput, @builtin(instance_index) instanceIndex : u32) -> ClippedShadowOutput {
    let view = useShadowInstance(instanceIndex);
    let index = u32(input.position.x);
    return clippedShadowOutput(getWorldPosition(draw.vertexPositions[index].xyz).xyz, view);
}

@fragment
fn fsShadowMapClipped(input : ClippedShadowOutput) {
    if (clipped(input.worldPosition)) {
        discard;
    }
}

// The quad shadow mesh stores (vertex index, normal sign) in `position`.
@vertex
fn vsShadowMapQuad(input : VertexInput, @builtin(instance_index) instanceIndex : u32) -> @builtin(position) vec4f {
    let view = useShadowInstance(instanceIndex);
    let positions = draw.vertexPositions;
    let index = u32(input.position.x);
    return shadowMapPosition(getWorldPosition(positions[index].xyz).xyz, view);
}

fn perpendicularTo(d : vec3f) -> vec3f {
    let absX = abs(d.x);
    let absY = abs(d.y);
    let absZ = abs(d.z);
    if (absX <= absY) {
        if (absX <= absZ) {
            let scale = 1.0 / length(d.zy);
            return vec3f(0.0, -d.z * scale, d.y * scale);
        } else {
            let scale = 1.0 / length(d.xy);
            return vec3f(-d.y * scale, d.x * scale, 0.0);
        }
    } else {
        if (absY <= absZ) {
            let scale = 1.0 / length(d.xz);
            return vec3f(d.z * scale, 0.0, -d.x * scale);
        } else {
            let scale = 1.0 / length(d.xy);
            return vec3f(-d.y * scale, d.x * scale, 0.0);
        }
    }
}

// The sphere shadow mesh stores (radiusScale, angle, offsetScale) in
// `position`: a disc (with radiusScale 0 at its center) and an extruded copy,
// which collapses onto the disc here.
@vertex
fn vsShadowMapSphere(input : VertexInput, @builtin(instance_index) instanceIndex : u32) -> @builtin(position) vec4f {
    let view = useShadowInstance(instanceIndex);
    let radiusScale = input.position.x;
    let angle = input.position.y;
    let light = shadowViews[view].light;
    let center = getWorldPosition(vec3f(0.0)).xyz;
    let r = draw.modelScale.x * instanceScale;
    var zDirection = light.xyz;
    var radius = r;
    if (light.w == 2.0) {
        // a disc through the center covering the cone of the silhouette
        let displacement = light.xyz - center;
        let distance = max(length(displacement), r * 1.001);
        zDirection = displacement / distance;
        radius = r * distance / sqrt(distance * distance - r * r);
    }
    let xDirection = perpendicularTo(zDirection);
    let yDirection = cross(zDirection, xDirection);
    let worldPosition = center + (xDirection * cos(angle) + yDirection * sin(angle)) * radius * radiusScale;
    return shadowMapPosition(worldPosition, view);
}

// Whether a shadow view's map covers a point
fn shadowViewCovers(view : u32, position : vec3f) -> bool {
    let clip = shadowViews[view].viewProjection * vec4f(position, 1.0);
    let ndc = clip.xyz / clip.w;
    return all(abs(ndc.xy) <= vec2f(1.0)) && 0.5 * ndc.z + 0.5 < 1.0;
}

// Whether this scene uses another scene's shadow views (the faces of
// reflection probes use their scene's, see `Scene3d.reflectionProbe`), so
// cascades are picked by what they cover rather than by view depth
fn sharesShadowViews() -> bool {
    return scene.viewport.w == 1.0;
}

// A shadow caster from `scene.shadowCasters`, selected with a switch over
// constant indices: a dynamic index into a uniform array makes Safari's shader
// compiler emit hundreds of nested bounds clamps, exceeding Metal's 256
// bracket-nesting limit.
fn shadowCasterAt(index : u32) -> vec4u {
    let casters = scene.shadowCasters;
    switch index {
        case 0u: { return casters[0]; }
        case 1u: { return casters[1]; }
        case 2u: { return casters[2]; }
        case 3u: { return casters[3]; }
        case 4u: { return casters[4]; }
        case 5u: { return casters[5]; }
        case 6u: { return casters[6]; }
        default: { return casters[7]; }
    }
}

// How much of a shadow casting light reaches a point: 0 in shadow, 1 lit,
// filtered over a few shadow map texels
fn shadowFactor(caster : u32, surfacePosition : vec3f, surfaceNormal : vec3f) -> f32 {
    let info = shadowCasterAt(caster);
    if (info.y == 0u) {
        return 1.0;
    }
    // Offset the lookup along the normal by a few shadow map texels, more so
    // at grazing angles, to avoid shadow acne. All views of a point or spot
    // light have the same light position and texel size (at a distance of
    // 1); cascades of directional lights each have their own texel size.
    let first = shadowViews[info.x];
    var texelSize = first.parameters.y;
    var directionToLight = first.light.xyz;
    if (first.light.w == 2.0) {
        let displacement = first.light.xyz - surfacePosition;
        texelSize *= length(displacement);
        directionToLight = normalize(displacement);
    } else {
        // the cascade the point is in decides the texel size
        let viewDepth = -(scene.viewMatrix * vec4f(surfacePosition, 1.0)).z;
        let sharedViews = sharesShadowViews();
        for (var c = info.y; c > 0u; c--) {
            let cascade = info.x + c - 1u;
            if (select(viewDepth <= shadowViews[cascade].parameters.x, shadowViewCovers(cascade, surfacePosition), sharedViews)) {
                texelSize = shadowViews[cascade].parameters.y;
            }
        }
    }
    let cosine = clamp(dot(surfaceNormal, directionToLight), 0.0, 1.0);
    let position = surfacePosition + surfaceNormal * texelSize * (1.0 + 2.0 * sqrt(1.0 - cosine * cosine));
    // pick the view the offset position falls in
    var view = info.x;
    if (info.z == u32(kDirectionalLight)) {
        // the first cascade that reaches far enough
        let viewDepth = -(scene.viewMatrix * vec4f(position, 1.0)).z;
        var found = false;
        let sharedViews = sharesShadowViews();
        for (var c = 0u; c < info.y; c++) {
            if (!found && select(viewDepth <= shadowViews[info.x + c].parameters.x, shadowViewCovers(info.x + c, position), sharedViews)) {
                view = info.x + c;
                found = true;
            }
        }
        if (!found) {
            return 1.0;
        }
    } else if (info.z == u32(kPointLight)) {
        // the cube face (+X, -X, +Y, -Y, +Z, -Z) in the direction of the point
        let d = position - first.light.xyz;
        let a = abs(d);
        var face = 0u;
        if (a.x >= a.y && a.x >= a.z) {
            face = select(1u, 0u, d.x > 0.0);
        } else if (a.y >= a.z) {
            face = select(3u, 2u, d.y > 0.0);
        } else {
            face = select(5u, 4u, d.z > 0.0);
        }
        view = info.x + face;
    }
    let shadowView = shadowViews[view];
    let clip = shadowView.viewProjection * vec4f(position, 1.0);
    let ndc = clip.xyz / clip.w;
    let uv = vec2f(0.5 * ndc.x + 0.5, 0.5 - 0.5 * ndc.y);
    let depth = 0.5 * ndc.z + 0.5;
    if (depth >= 1.0 || any(uv < vec2f(0.0)) || any(uv > vec2f(1.0))) {
        return 1.0;
    }
    if (shadowView.parameters.w > 0.0) {
        return softShadow(shadowView, view, uv, depth);
    }
    // 3x3 bilinear comparisons, a smooth 4x4 texel filter
    let texel = 1.0 / scene.shadowParameters.y;
    var sum = 0.0;
    for (var y = -1; y <= 1; y++) {
        for (var x = -1; x <= 1; x++) {
            sum += textureSampleCompareLevel(shadowMap, shadowSampler, uv + vec2f(f32(x), f32(y)) * texel, view, depth);
        }
    }
    return sum / 9.0;
}

// Points on a disc of radius 1, spread out evenly (a Poisson disc)
const kShadowDisc = array<vec2f, 16>(
    vec2f(-0.94201624, -0.39906216), vec2f(0.94558609, -0.76890725),
    vec2f(-0.09418410, -0.92938870), vec2f(0.34495938, 0.29387760),
    vec2f(-0.91588581, 0.45771432), vec2f(-0.81544232, -0.87912464),
    vec2f(-0.38277543, 0.27676845), vec2f(0.97484398, 0.75648379),
    vec2f(0.44323325, -0.97511554), vec2f(0.53742981, -0.47373420),
    vec2f(-0.26496911, -0.41893023), vec2f(0.79197514, 0.19090188),
    vec2f(-0.24188840, 0.99706507), vec2f(-0.81409955, 0.91437590),
    vec2f(0.19984126, 0.78641367), vec2f(0.14383161, -0.14100790)
);

const kMaxShadowFilterTexels = 24.0;

// How far from the light (along the view) a shadow map depth is: from the
// near plane for orthographic views
fn shadowViewDistance(v : ShadowView, depth : f32) -> f32 {
    if (v.light.w == 1.0) {
        return depth * v.parameters.z;
    }
    let far = v.parameters.z;
    let near = far / 4000.0;
    let ndc = 2.0 * depth - 1.0;
    return 2.0 * far * near / ((far + near) - ndc * (far - near));
}

// The size in world units of the whole width of a shadow map, at a
// distance from the light
fn shadowMapWidth(v : ShadowView, distance : f32) -> f32 {
    let texel = select(v.parameters.y * distance, v.parameters.y, v.light.w == 1.0);
    return texel * scene.shadowParameters.y;
}

// One tap of the blocker search of `softShadow`. Takes the disc offset as a
// parameter so that the caller can pass each `kShadowDisc[k]` with a literal
// index: indexing a constant array by a loop variable makes Safari's shader
// compiler emit hundreds of nested bounds clamps, exceeding Metal's 256
// bracket-nesting limit.
fn shadowBlockerTap(v : ShadowView, layer : u32, uv : vec2f, turn : mat2x2f,
                    searchRadius : f32, mapSize : f32, last : vec2i, depth : f32,
                    offset : vec2f) -> vec2f {
    let at = uv + turn * offset * searchRadius;
    let texelAt = clamp(vec2i(at * mapSize), vec2i(0), last);
    let sampleDepth = textureLoad(shadowMap, texelAt, i32(layer), 0);
    if (sampleDepth < depth) {
        // x: whether it blocks, y: how far from the light
        return vec2f(1.0, shadowViewDistance(v, sampleDepth));
    }
    return vec2f(0.0, 0.0);
}

// One tap of the filtering pass of `softShadow` (see `shadowBlockerTap` for
// why the offset is a parameter)
fn shadowFilterTap(layer : u32, uv : vec2f, turn : mat2x2f, radius : f32,
                   depth : f32, offset : vec2f) -> f32 {
    return textureSampleCompareLevel(
        shadowMap, shadowSampler, uv + turn * offset * radius, layer, depth);
}

// Soft shadows of a light with a size (percentage closer soft shadows):
// first the average distance of what blocks the light around the point,
// which decides how wide the penumbra is (wider the further the point is
// behind what blocks the light, and the bigger the light), then the
// fraction of the shadow map around the point over that width that the
// light reaches. Both sample a Poisson disc, turned differently from one
// texel to the next.
fn softShadow(v : ShadowView, layer : u32, uv : vec2f, depth : f32) -> f32 {
    let mapSize = scene.shadowParameters.y;
    let size = v.parameters.w;
    let receiver = shadowViewDistance(v, depth);
    let width = shadowMapWidth(v, receiver);
    let maxRadius = kMaxShadowFilterTexels / mapSize;
    let texel = 1.0 / mapSize;
    // perspective views: what is between a third of the way to the light
    // and the point; orthographic views: anything in front of the point
    var searchWorld = 2.0 * size;
    if (v.light.w == 1.0) {
        searchWorld = receiver * size;
    }
    let searchRadius = clamp(searchWorld / width, texel, maxRadius);
    let noise = fract(52.9829189 * fract(dot(floor(uv * mapSize), vec2f(0.06711056, 0.00583715))));
    let angle = 2.0 * kPi * noise;
    let turn = mat2x2f(cos(angle), sin(angle), -sin(angle), cos(angle));
    let last = vec2i(i32(mapSize) - 1);

    // the 16 taps, unrolled so that kShadowDisc is only ever indexed by a
    // literal
    var blocked = vec2f(0.0);
    blocked += shadowBlockerTap(v, layer, uv, turn, searchRadius, mapSize, last, depth, kShadowDisc[0]);
    blocked += shadowBlockerTap(v, layer, uv, turn, searchRadius, mapSize, last, depth, kShadowDisc[1]);
    blocked += shadowBlockerTap(v, layer, uv, turn, searchRadius, mapSize, last, depth, kShadowDisc[2]);
    blocked += shadowBlockerTap(v, layer, uv, turn, searchRadius, mapSize, last, depth, kShadowDisc[3]);
    blocked += shadowBlockerTap(v, layer, uv, turn, searchRadius, mapSize, last, depth, kShadowDisc[4]);
    blocked += shadowBlockerTap(v, layer, uv, turn, searchRadius, mapSize, last, depth, kShadowDisc[5]);
    blocked += shadowBlockerTap(v, layer, uv, turn, searchRadius, mapSize, last, depth, kShadowDisc[6]);
    blocked += shadowBlockerTap(v, layer, uv, turn, searchRadius, mapSize, last, depth, kShadowDisc[7]);
    blocked += shadowBlockerTap(v, layer, uv, turn, searchRadius, mapSize, last, depth, kShadowDisc[8]);
    blocked += shadowBlockerTap(v, layer, uv, turn, searchRadius, mapSize, last, depth, kShadowDisc[9]);
    blocked += shadowBlockerTap(v, layer, uv, turn, searchRadius, mapSize, last, depth, kShadowDisc[10]);
    blocked += shadowBlockerTap(v, layer, uv, turn, searchRadius, mapSize, last, depth, kShadowDisc[11]);
    blocked += shadowBlockerTap(v, layer, uv, turn, searchRadius, mapSize, last, depth, kShadowDisc[12]);
    blocked += shadowBlockerTap(v, layer, uv, turn, searchRadius, mapSize, last, depth, kShadowDisc[13]);
    blocked += shadowBlockerTap(v, layer, uv, turn, searchRadius, mapSize, last, depth, kShadowDisc[14]);
    blocked += shadowBlockerTap(v, layer, uv, turn, searchRadius, mapSize, last, depth, kShadowDisc[15]);
    let blockers = blocked.x;
    let blockerDistance = blocked.y;
    if (blockers == 0.0) {
        return 1.0;
    }
    let blocker = blockerDistance / blockers;
    var penumbraWorld = (receiver - blocker) * size;
    if (v.light.w != 1.0) {
        penumbraWorld = size * (receiver - blocker) / max(blocker, 1.0e-4);
    }
    let radius = clamp(penumbraWorld / width, 1.5 * texel, maxRadius);

    var sum = 0.0;
    sum += shadowFilterTap(layer, uv, turn, radius, depth, kShadowDisc[0]);
    sum += shadowFilterTap(layer, uv, turn, radius, depth, kShadowDisc[1]);
    sum += shadowFilterTap(layer, uv, turn, radius, depth, kShadowDisc[2]);
    sum += shadowFilterTap(layer, uv, turn, radius, depth, kShadowDisc[3]);
    sum += shadowFilterTap(layer, uv, turn, radius, depth, kShadowDisc[4]);
    sum += shadowFilterTap(layer, uv, turn, radius, depth, kShadowDisc[5]);
    sum += shadowFilterTap(layer, uv, turn, radius, depth, kShadowDisc[6]);
    sum += shadowFilterTap(layer, uv, turn, radius, depth, kShadowDisc[7]);
    sum += shadowFilterTap(layer, uv, turn, radius, depth, kShadowDisc[8]);
    sum += shadowFilterTap(layer, uv, turn, radius, depth, kShadowDisc[9]);
    sum += shadowFilterTap(layer, uv, turn, radius, depth, kShadowDisc[10]);
    sum += shadowFilterTap(layer, uv, turn, radius, depth, kShadowDisc[11]);
    sum += shadowFilterTap(layer, uv, turn, radius, depth, kShadowDisc[12]);
    sum += shadowFilterTap(layer, uv, turn, radius, depth, kShadowDisc[13]);
    sum += shadowFilterTap(layer, uv, turn, radius, depth, kShadowDisc[14]);
    sum += shadowFilterTap(layer, uv, turn, radius, depth, kShadowDisc[15]);
    return sum / 16.0;
}

fn lightShadow(index : u32, surfacePosition : vec3f, surfaceNormal : vec3f) -> f32 {
    var shadow = cloudShadow(index, surfacePosition);
    if (index < u32(scene.shadowParameters.x) && shadow > 0.0) {
        shadow *= shadowFactor(index, surfacePosition, surfaceNormal);
    }
    return shadow;
}

// SKYBOX

struct SkyboxOutput {
    @builtin(position) position : vec4f,
    @location(0) ndc : vec2f,
}

// A triangle covering the whole render target, at the far plane
@vertex
fn vsSkybox(@builtin(vertex_index) vertexIndex : u32) -> SkyboxOutput {
    let ndc = vec2f(f32((vertexIndex << 1u) & 2u), f32(vertexIndex & 2u)) * 2.0 - 1.0;
    return SkyboxOutput(vec4f(ndc, 0.0, 1.0), ndc);
}

fn environmentRotation() -> mat3x3f {
    let m = scene.environmentRotation;
    return mat3x3f(m[0].xyz, m[1].xyz, m[2].xyz);
}

@fragment
fn fsSkybox(input : SkyboxOutput) -> FragmentOutput {
    let p = scene.projectionMatrix;
    var viewDirection = vec3f(0.0, 0.0, -1.0);
    if (scene.sceneProperties[1].w == 0.0) {
        // perspective
        viewDirection = vec3f(input.ndc.x / p[0][0], input.ndc.y / p[1][1], -1.0);
    }
    let v = scene.viewMatrix;
    // the inverse of the view rotation is its transpose
    let worldDirection = viewDirection * mat3x3f(v[0].xyz, v[1].xyz, v[2].xyz);
    let direction = normalize(environmentRotation() * worldDirection);
    var radiance = textureSampleLevel(environmentMap, environmentSampler, direction, 0.0).rgb * scene.environment.y;
    if (scene.sun.w > 0.0 && dot(direction, scene.sun.xyz) > scene.sun.w) {
        radiance += scene.sunRadiance.rgb;
    }
    return sceneOutput(vec4f(radiance, 1.0));
}

// POINTS
//
// WebGPU only has one pixel points, so each point (one instance) is drawn as a
// square triangle strip the size of `gl_PointSize` in the original, and
// `pointCoord` stands in for `gl_PointCoord`.

struct PointOutput {
    @builtin(position) position : vec4f,
    @location(0) pointCoord : vec2f,
    // for picking
    @location(1) worldPosition : vec3f,
    @location(2) @interpolate(flat) index : u32,
}

// Points are instanced quads, one instance per point (so points can't be
// drawn with instancing as well)
@vertex
fn vsPoint(input : VertexInput, @builtin(vertex_index) vertexIndex : u32, @builtin(instance_index) pointIndex : u32) -> PointOutput {
    let worldPosition = getWorldPosition(input.position);
    let clip = project(worldPosition);
    let supersampling = scene.sceneProperties[3][0];
    let pointSize = 2.0 * draw.textureParams.y * supersampling + 2.0;
    let corner = vec2f(f32(vertexIndex & 1u), f32((vertexIndex >> 1u) & 1u));
    let offset = (corner - 0.5) * pointSize * 2.0 / scene.viewport.xy;
    var out : PointOutput;
    out.position = vec4f(clip.xy + offset * clip.w, clip.z, clip.w);
    out.pointCoord = corner;
    out.worldPosition = worldPosition.xyz;
    out.index = pointIndex;
    return out;
}

// BATCHES
//
// Text and thick lines are drawn as one instanced quad (a triangle strip) per
// item of a batch, whose data is in `instances` starting at
// `draw.instancing.x`.

fn quadCorner(vertexIndex : u32) -> vec2f {
    return vec2f(f32(vertexIndex & 1u), f32((vertexIndex >> 1u) & 1u));
}

// A glyph: its rectangle in the XY plane (x0, y0, x1, y1) and the matching
// part of the font atlas (u, v at x0, y0 then at x1, y1)
@vertex
fn vsGlyph(@builtin(vertex_index) vertexIndex : u32, @builtin(instance_index) glyphIndex : u32) -> VertexOutput {
    let glyph = instances[draw.instancing.x + glyphIndex];
    let corner = quadCorner(vertexIndex);
    let position = mix(glyph[0].xy, glyph[0].zw, corner);
    let uv = mix(glyph[1].xy, glyph[1].zw, corner);
    var out = output(vec3f(position, 0.0), vec3f(0.0, 0.0, 1.0), uv, getWorldTangent(vec4f(1.0, 0.0, 0.0, 1.0)));
    out.instance = glyphIndex;
    return out;
}

// A line segment, from the first column to the second: a rectangle around it
// in screen space, `pointRadius` pixels (plus one for antialiasing) from it on
// every side. `lineCoord` is in pixels along and across the segment, for
// round caps (see `lineAlpha`).
//
// Where segments join (w of the first or second column is 1, and the third or
// fourth column is the previous segment's start or the next segment's end),
// their round caps would overlap, blending twice; instead, each segment only
// draws its side of the line that bisects the angle between them.
// `bisectors` are the normals of those lines (pointing into the segment at
// its start and out of it at its end), or zero.
struct LineOutput {
    @builtin(position) position : vec4f,
    @location(0) @interpolate(linear) lineCoord : vec2f,
    @location(1) @interpolate(flat) lineLength : f32,
    // for picking
    @location(2) worldPosition : vec3f,
    @location(3) @interpolate(flat) index : u32,
    @location(4) @interpolate(flat) bisectors : vec4f,
}

// The direction from `origin` (on screen) to `toward` (in model coordinates)
// on screen, in a segment's (along, across) coordinates, or zero if `toward`
// is behind the camera
fn screenDirection(origin : vec2f, toward : vec3f, direction : vec2f, across : vec2f) -> vec2f {
    let clip = project(getWorldPosition(toward));
    if (clip.w < 1.0e-5) {
        return vec2f(0.0);
    }
    let offset = clip.xy / clip.w * 0.5 * scene.viewport.xy - origin;
    if (length(offset) < 1.0e-6) {
        return vec2f(0.0);
    }
    let unit = normalize(offset);
    return vec2f(dot(unit, direction), dot(unit, across));
}

@vertex
fn vsThickLine(@builtin(vertex_index) vertexIndex : u32, @builtin(instance_index) segmentIndex : u32) -> LineOutput {
    let segment = instances[draw.instancing.x + segmentIndex];
    let worldStart = getWorldPosition(segment[0].xyz);
    let worldEnd = getWorldPosition(segment[1].xyz);
    var start = project(worldStart);
    var end = project(worldEnd);
    var out : LineOutput;
    out.index = segmentIndex;
    // Clip against the plane through the camera, so both ends can be divided
    // by w
    let minW = 1.0e-5;
    if (start.w < minW && end.w < minW) {
        out.position = vec4f(0.0, 0.0, 0.0, 1.0);
        return out;
    }
    var startClipped = false;
    var endClipped = false;
    if (start.w < minW) {
        start = mix(start, end, (minW - start.w) / (end.w - start.w));
        startClipped = true;
    } else if (end.w < minW) {
        end = mix(end, start, (minW - end.w) / (start.w - end.w));
        endClipped = true;
    }
    let halfViewport = 0.5 * scene.viewport.xy;
    let screenStart = start.xy / start.w * halfViewport;
    let screenEnd = end.xy / end.w * halfViewport;
    let screenLength = distance(screenStart, screenEnd);
    var direction = vec2f(1.0, 0.0);
    if (screenLength > 1.0e-6) {
        direction = (screenEnd - screenStart) / screenLength;
    }
    let across = vec2f(-direction.y, direction.x);
    out.bisectors = vec4f(0.0);
    if (segment[0].w == 1.0 && !startClipped) {
        let incoming = -screenDirection(screenStart, segment[2].xyz, direction, across);
        if (any(incoming != vec2f(0.0))) {
            out.bisectors = vec4f(incoming + vec2f(1.0, 0.0), out.bisectors.zw);
        }
    }
    if (segment[1].w == 1.0 && !endClipped) {
        let outgoing = screenDirection(screenEnd, segment[3].xyz, direction, across);
        if (any(outgoing != vec2f(0.0))) {
            out.bisectors = vec4f(out.bisectors.xy, outgoing + vec2f(1.0, 0.0));
        }
    }
    let extent = draw.textureParams.y * scene.sceneProperties[3][0] + 1.0;
    let corner = quadCorner(vertexIndex);
    let atEnd = corner.x == 1.0;
    let clip = select(start, end, atEnd);
    let along = select(-extent, extent, atEnd);
    let side = (2.0 * corner.y - 1.0) * extent;
    let screen = select(screenStart, screenEnd, atEnd) + direction * along + across * side;
    out.position = vec4f(screen / halfViewport * clip.w, clip.z, clip.w);
    out.lineCoord = vec2f(select(-extent, screenLength + extent, atEnd), side);
    out.lineLength = screenLength;
    out.worldPosition = select(worldStart, worldEnd, atEnd).xyz;
    return out;
}

// FRAGMENT

const kPerspectiveProjection = 0.0;
const kOrthographicProjection = 1.0;
const kDirectionalLight = 1.0;
const kPointLight = 2.0;
const kPi = 3.14159265359;
const kMediumpFloatMax = 65504.0;
const kDisabledLight = 0.0;
const kSoftLighting = 3.0;
const kSpotLight = 4.0;
const kTubeLight = 5.0;
const kRectangleLight = 6.0;
const kDiscLight = 7.0;

const kConstantMaterial = 0.0;
const kEmissiveMaterial = 1.0;
const kLambertianMaterial = 2.0;
const kPhysicalMaterial = 3.0;
// see `triplanarLighting`
const kTriplanarMaterial = 4.0;
const kScreenMaterial = 5.0;

fn getDirectionToCamera(surfacePosition : vec3f) -> vec3f {
    let sceneProperties = scene.sceneProperties;
    let projectionType = sceneProperties[1].w;
    if (projectionType == kPerspectiveProjection) {
        let cameraPoint = sceneProperties[1].xyz;
        return normalize(cameraPoint - surfacePosition);
    } else if (projectionType == kOrthographicProjection) {
        return sceneProperties[1].xyz;
    }
    return vec3f(0.0);
}

struct LightDirection {
    directionToLight : vec3f,
    normalIlluminance : vec3f,
}

fn getDirectionToLightAndNormalIlluminance(light : Light, surfacePosition : vec3f) -> LightDirection {
    let xyz_type = light.xyz_type;
    let rgb_parameter = light.rgb_parameter;
    var result = LightDirection(vec3f(0.0), vec3f(0.0));
    let lightType = xyz_type.w;
    if (lightType == kDirectionalLight) {
        result.directionToLight = xyz_type.xyz;
        result.normalIlluminance = rgb_parameter.rgb;
    } else if (lightType == kPointLight) {
        let lightPosition = xyz_type.xyz;
        let displacement = lightPosition - surfacePosition;
        let distance = length(displacement);
        result.directionToLight = displacement / distance;
        result.normalIlluminance = rgb_parameter.rgb / (4.0 * kPi * distance * distance);
    } else if (lightType == kSpotLight) {
        let displacement = xyz_type.xyz - surfacePosition;
        let distance = length(displacement);
        result.directionToLight = displacement / distance;
        // rgb is the luminous intensity, fading out towards the edge of the
        // cone
        let cosAngle = dot(-result.directionToLight, light.direction_cone.xyz);
        let falloff = smoothstep(light.direction_cone.w, rgb_parameter.w, cosAngle);
        result.normalIlluminance = rgb_parameter.rgb * (falloff / (distance * distance));
    } else if (lightType == kTubeLight || lightType == kRectangleLight || lightType == kDiscLight) {
        // towards the middle of the light, as if it were a point light
        let sample = sampleLight(light, surfacePosition, vec3f(0.0, 0.0, 1.0), vec3f(0.0, 0.0, 1.0), 1.0);
        result.directionToLight = sample.direction;
        result.normalIlluminance = sample.normalIlluminance;
    }
    return result;
}

// LIGHT SHAPES
//
// The light of a light at a point on a surface, split in two: the light on
// the surface (irradiance, with the cosine of the angle to the normal) for
// diffuse reflection, computed over the whole shape of the light, and a
// representative direction for specular reflection, the direction within
// the light nearest to the reflection of the view (after Karis, "Real
// Shading in Unreal Engine 4"), with the illuminance it would have if all of
// the light came from there, less as much as the light's size spreads the
// highlight out. For lights without a size, the diffuse light is the normal
// illuminance times the cosine, and the specular direction the direction to
// the light, so that they are lit as they always were.

struct LightSample {
    diffuse : vec3f,
    // towards the middle of the light, and the illuminance on a surface
    // facing it (for transmission)
    direction : vec3f,
    normalIlluminance : vec3f,
    specularDirection : vec3f,
    specular : vec3f,
    // for rectangle lights, the specular light from linearly transformed
    // cosines instead: `ltc` times (f0 * (x - y) + f90 * y) of `ltcScale`
    ltc : vec3f,
    ltcScale : vec2f,
}

fn noLight() -> LightSample {
    return LightSample(vec3f(0.0), vec3f(0.0, 0.0, 1.0), vec3f(0.0), vec3f(0.0, 0.0, 1.0), vec3f(0.0), vec3f(0.0), vec2f(0.0));
}

// The specular light of a sample with linearly transformed cosines, for a
// Fresnel term going from `f0` to `f90`
fn ltcSpecular(sample : LightSample, f0 : vec3f, f90 : vec3f) -> vec3f {
    return sample.ltc * (f0 * (sample.ltcScale.x - sample.ltcScale.y) + f90 * sample.ltcScale.y);
}

// The specular highlight of a polygon of luminance 1, with linearly
// transformed cosines (Heitz, Dupuy, Hill and Neubelt, "Real-Time
// Polygonal-Light Shading with Linearly Transformed Cosines"): in a frame
// around the normal with x towards the view, the GGX lobe for this view and
// roughness is a transformed cosine lobe, so the polygon, transformed back by
// the inverse, gets the light a cosine lobe would, its form factor (clipped
// to the horizon). Returns that and the two Fresnel scales. Vertices are
// relative to the surface point.
fn ltcPolygon(v0 : vec3f, v1 : vec3f, v2 : vec3f, v3 : vec3f, normal : vec3f, view : vec3f, alpha : f32) -> vec3f {
    let dotNV = clamp(dot(normal, view), 0.0, 1.0);
    let uv = vec2f(sqrt(clamp(alpha, 0.0, 1.0)), sqrt(1.0 - dotNV)) * (63.0 / 64.0) + vec2f(0.5 / 64.0);
    let t1 = textureSampleLevel(brdfLookup, environmentSampler, uv, 1, 0.0);
    let t2 = textureSampleLevel(brdfLookup, environmentSampler, uv, 2, 0.0);
    var across = view - normal * dot(view, normal);
    if (dot(across, across) < 1.0e-10) {
        across = select(vec3f(1.0, 0.0, 0.0), vec3f(0.0, 1.0, 0.0), abs(normal.x) > 0.9);
        across -= normal * dot(across, normal);
    }
    let x = normalize(across);
    let y = cross(normal, x);
    let toLocal = transpose(mat3x3f(x, y, normal));
    let inverse = mat3x3f(vec3f(t1.x, 0.0, t1.y), vec3f(0.0, 1.0, 0.0), vec3f(t1.z, 0.0, t1.w));
    let m = inverse * toLocal;
    let formFactor = polygonIrradiance(m * v0, m * v1, m * v2, m * v3, vec3f(0.0, 0.0, 1.0)) / kPi;
    return vec3f(formFactor, t2.x, t2.y);
}

// The illuminance from a ball or disc of luminance 1 (Frostbite, "Moving
// Frostbite to Physically Based Rendering", 4.7.2): from a ball, on a surface
// at an angle whose cosine is `cosTheta` to it, `sinSigmaSqr` being the
// square of the sine of half the angle it covers; partly below the horizon,
// only the part above it counts
fn illuminanceOfBallOrDisc(cosTheta : f32, sinSigmaSqr : f32) -> f32 {
    if (cosTheta * cosTheta > sinSigmaSqr) {
        return kPi * sinSigmaSqr * max(cosTheta, 0.0);
    }
    let sinTheta = sqrt(max(1.0 - cosTheta * cosTheta, 1.0e-8));
    let x = sqrt(max(1.0 / sinSigmaSqr - 1.0, 0.0));
    let y = clamp(-x * (cosTheta / sinTheta), -1.0, 1.0);
    let sinThetaSqrtY = sinTheta * sqrt(1.0 - y * y);
    return max((cosTheta * acos(y) - x * sinThetaSqrtY) * sinSigmaSqr + atan2(sinThetaSqrtY, x), 0.0);
}

// How much a light of a size spreads out a highlight of a roughness: the
// highlight of a point light, widened to (roughly) the size of the light,
// keeps its energy (Karis)
fn spread(alpha : f32, halfAngle : f32) -> f32 {
    return alpha / clamp(alpha + 0.5 * halfAngle, 1.0e-4, 1.0);
}

// The point of a ball (relative to the surface point) nearest to a ray from
// the surface point
fn nearestOnBall(center : vec3f, radius : f32, ray : vec3f) -> vec3f {
    let centerToRay = dot(center, ray) * ray - center;
    let distanceToRay = length(centerToRay);
    if (distanceToRay < 1.0e-6) {
        return center;
    }
    return center + centerToRay * clamp(radius / distanceToRay, 0.0, 1.0);
}

// The point of a plane (through `center`, relative to the surface point,
// with a normal facing the surface point) nearest to where a ray from the
// surface point hits it, or towards where it would, for a ray going away
// from it
fn rayOnPlane(center : vec3f, normal : vec3f, ray : vec3f) -> vec3f {
    let along = dot(normal, ray);
    if (along < -1.0e-4) {
        return ray * (dot(normal, center) / along);
    }
    let flat = ray - normal * along;
    return center + flat * 1000.0;
}

// The integral, along a line through `a` (relative to the surface point) in
// the direction `d`, from `s0` to `s1`, of n . l / |l|^3, where l goes from
// the surface point to the point at s: the light on a surface of normal n
// from a line light of intensity 1 per meter. `minDistance` keeps the line
// from coming closer than that to the surface point.
fn lineIntegral(a : vec3f, d : vec3f, n : vec3f, s0 : f32, s1 : f32, minDistance : f32) -> f32 {
    let b = dot(a, d);
    let h2 = max(dot(a, a) - b * b, minDistance * minDistance);
    let c0 = dot(n, a);
    let c1 = dot(n, d);
    let u0 = s0 + b;
    let u1 = s1 + b;
    let r0 = sqrt(u0 * u0 + h2);
    let r1 = sqrt(u1 * u1 + h2);
    let k = c0 - c1 * b;
    return (k * u1 / (h2 * r1) - c1 / r1) - (k * u0 / (h2 * r0) - c1 / r0);
}

// The light from a line light on a surface: only the part of the line above
// the surface's horizon
fn lineIrradiance(a : vec3f, d : vec3f, len : f32, n : vec3f, minDistance : f32) -> f32 {
    let c0 = dot(n, a);
    let c1 = dot(n, d);
    var s0 = 0.0;
    var s1 = len;
    if (abs(c1) < 1.0e-6) {
        if (c0 <= 0.0) {
            return 0.0;
        }
    } else if (c1 > 0.0) {
        s0 = max(s0, -c0 / c1);
    } else {
        s1 = min(s1, -c0 / c1);
    }
    if (s1 <= s0) {
        return 0.0;
    }
    return max(lineIntegral(a, d, n, s0, s1, minDistance), 0.0);
}

// One edge's contribution to the polygon's form factor: the angle the edge
// covers times the cosine of its plane's normal to n.
fn edgeAngle(a : vec3f, b : vec3f, n : vec3f) -> f32 {
    let x = normalize(a);
    let y = normalize(b);
    let c = cross(x, y);
    let sine = length(c);
    if (sine <= 1.0e-7) {
        return 0.0;
    }
    return atan2(sine, dot(x, y)) * dot(c, n) / sine;
}

// corners[i] with a constant index (see `shadowCasterAt`)
fn cornerAt(corners : array<vec3f, 4>, i : u32) -> vec3f {
    switch i {
        case 0u: { return corners[0]; }
        case 1u: { return corners[1]; }
        case 2u: { return corners[2]; }
        default: { return corners[3]; }
    }
}

fn polygonIrradiance(v0 : vec3f, v1 : vec3f, v2 : vec3f, v3 : vec3f, n : vec3f) -> f32 {
    let corners = array<vec3f, 4>(v0, v1, v2, v3);
    var first = vec3f(0.0);
    var prev = vec3f(0.0);
    var started = false;
    var count = 0u;
    var sum = 0.0;
    for (var i = 0u; i < 4u; i++) {
        let a = cornerAt(corners, i);
        let b = cornerAt(corners, (i + 1u) & 3u);
        let da = dot(a, n);
        let db = dot(b, n);
        if (da >= 0.0) {
            if (started) {
                sum += edgeAngle(prev, a, n);
            } else {
                first = a;
                started = true;
            }
            prev = a;
            count += 1u;
        }
        if ((da >= 0.0) != (db >= 0.0)) {
            let p = mix(a, b, da / (da - db));
            if (started) {
                sum += edgeAngle(prev, p, n);
            } else {
                first = p;
                started = true;
            }
            prev = p;
            count += 1u;
        }
    }
    if (!started || count < 3u) {
        return 0.0;
    }
    sum += edgeAngle(prev, first, n);
    return 0.5 * abs(sum);
}

fn sampleLight(light : Light, position : vec3f, normal : vec3f, view : vec3f, alpha : f32) -> LightSample {
    let lightType = light.xyz_type.w;
    let size = light.axis_size.w;
    let ray = reflect(-view, normal);
    var result = noLight();
    if (lightType == kDirectionalLight) {
        let l = light.xyz_type.xyz;
        let illuminance = light.rgb_parameter.rgb;
        result.direction = l;
        result.normalIlluminance = illuminance;
        result.diffuse = illuminance * max(dot(normal, l), 0.0);
        result.specularDirection = l;
        result.specular = illuminance;
        if (size > 0.0) {
            // the direction within the disc of the sun nearest to the ray
            let cosine = 1.0 / sqrt(1.0 + size * size);
            let sine = size * cosine;
            let along = dot(ray, l);
            let across = ray - l * along;
            if (along < cosine && length(across) > 1.0e-6) {
                result.specularDirection = normalize(l * cosine + normalize(across) * sine);
            } else if (along >= cosine) {
                result.specularDirection = ray;
            }
            let s = spread(alpha, size);
            result.specular = illuminance * (s * s);
        }
        return result;
    }
    if (lightType == kPointLight || lightType == kSpotLight) {
        let toLight = light.xyz_type.xyz - position;
        let distance = max(length(toLight), 1.0e-6);
        let l = toLight / distance;
        // the luminous intensity towards the point
        var intensity = light.rgb_parameter.rgb / (4.0 * kPi);
        if (lightType == kSpotLight) {
            let falloff = smoothstep(light.direction_cone.w, light.rgb_parameter.w, dot(-l, light.direction_cone.xyz));
            intensity = light.rgb_parameter.rgb * falloff;
        }
        result.direction = l;
        result.normalIlluminance = intensity / (distance * distance);
        result.specularDirection = l;
        result.specular = result.normalIlluminance;
        if (size <= 0.0) {
            result.diffuse = result.normalIlluminance * max(dot(normal, l), 0.0);
            return result;
        }
        // a ball of light, whose luminance makes the same intensity
        let sinSigmaSqr = min(size * size / (distance * distance), 1.0);
        result.diffuse = intensity / (kPi * size * size) * illuminanceOfBallOrDisc(dot(normal, l), sinSigmaSqr);
        result.specularDirection = normalize(nearestOnBall(toLight, size, ray));
        let s = spread(alpha, size / max(distance, size));
        result.specular = intensity * (s * s) / max(distance * distance, size * size);
        return result;
    }
    if (lightType == kTubeLight) {
        let halfAxis = light.direction_cone.xyz;
        let halfLength = length(halfAxis);
        let len = 2.0 * halfLength;
        let flux = light.rgb_parameter.rgb;
        let a = light.xyz_type.xyz - halfAxis - position;
        let b = light.xyz_type.xyz + halfAxis - position;
        let middle = light.xyz_type.xyz - position;
        // the intensity of all of it, towards a point far away
        let intensity = flux / (4.0 * kPi);
        if (len < 1.0e-4) {
            let distance = max(length(middle), size);
            let l = normalize(middle);
            result.direction = l;
            result.normalIlluminance = intensity / (distance * distance);
            result.diffuse = result.normalIlluminance * max(dot(normal, l), 0.0);
            result.specularDirection = l;
            result.specular = result.normalIlluminance;
            return result;
        }
        let d = halfAxis / halfLength;
        let perMeter = intensity / len;
        // towards its nearest point
        let nearest = a + d * clamp(-dot(a, d), 0.0, len);
        let l = normalize(nearest);
        result.direction = l;
        result.normalIlluminance = perMeter * lineIrradiance(a, d, len, l, size);
        result.diffuse = perMeter * lineIrradiance(a, d, len, normal, size);
        // the point of the line nearest to the ray (Karis), then of a ball
        // of the tube's radius around it
        let ab = b - a;
        let rayAlong = dot(ray, ab);
        let denominator = dot(ab, ab) - rayAlong * rayAlong;
        var t = 0.5;
        if (abs(denominator) > 1.0e-8) {
            t = clamp((dot(ray, a) * rayAlong - dot(a, ab)) / denominator, 0.0, 1.0);
        }
        let onLine = a + ab * t;
        let toward = nearestOnBall(onLine, size, ray);
        let distance = max(length(toward), size);
        result.specularDirection = normalize(toward);
        let alongLine = spread(alpha, halfLength / distance);
        let acrossLine = spread(alpha, size / distance);
        result.specular = intensity * (alongLine * acrossLine * acrossLine) / (distance * distance);
        return result;
    }
    if (lightType == kRectangleLight) {
        let u = light.direction_cone.xyz;
        let v = light.axis_size.xyz;
        let center = light.xyz_type.xyz - position;
        let lightNormal = normalize(cross(u, v));
        // it only shines on what is in front of it
        if (dot(lightNormal, center) >= 0.0) {
            return result;
        }
        let area = 4.0 * length(u) * length(v);
        let luminance = light.rgb_parameter.rgb / (kPi * area);
        let distance = length(center);
        let l = center / distance;
        result.direction = l;
        result.normalIlluminance = luminance * (area * max(dot(lightNormal, -l), 0.0) / (distance * distance));
        result.diffuse = luminance * polygonIrradiance(center - u - v, center + u - v, center + u + v, center - u + v, normal);
        // the representative point (for the sheen and clearcoat of
        // Enterprise PBR materials), and the base highlight from the LTC
        // tables
        let hit = rayOnPlane(center, lightNormal, ray) - center;
        let toward = center + u * clamp(dot(hit, u) / dot(u, u), -1.0, 1.0) + v * clamp(dot(hit, v) / dot(v, v), -1.0, 1.0);
        let towardDistance = length(toward);
        let ls = toward / towardDistance;
        result.specularDirection = ls;
        let s = spread(alpha, sqrt(area / kPi) / towardDistance);
        result.specular = luminance * (area * max(dot(lightNormal, -ls), 0.0) * s * s / (towardDistance * towardDistance));
        let ltc = ltcPolygon(center - u - v, center + u - v, center + u + v, center - u + v, normal, view, alpha);
        result.ltc = luminance * ltc.x;
        result.ltcScale = max(ltc.yz, vec2f(1.0e-6, 0.0));
        return result;
    }
    if (lightType == kDiscLight) {
        let lightNormal = light.direction_cone.xyz;
        let center = light.xyz_type.xyz - position;
        if (dot(lightNormal, center) >= 0.0) {
            return result;
        }
        let area = kPi * size * size;
        let luminance = light.rgb_parameter.rgb / (kPi * area);
        let distance = length(center);
        let l = center / distance;
        let facing = max(dot(lightNormal, -l), 0.0);
        result.direction = l;
        result.normalIlluminance = luminance * (area * facing / (distance * distance));
        let sinSigmaSqr = size * size / (size * size + distance * distance);
        result.diffuse = luminance * (illuminanceOfBallOrDisc(dot(normal, l), sinSigmaSqr) * facing);
        var hit = rayOnPlane(center, lightNormal, ray) - center;
        hit -= lightNormal * dot(hit, lightNormal);
        let hitDistance = length(hit);
        if (hitDistance > size) {
            hit *= size / hitDistance;
        }
        let toward = center + hit;
        let towardDistance = length(toward);
        let ls = toward / towardDistance;
        result.specularDirection = ls;
        let s = spread(alpha, size / towardDistance);
        result.specular = luminance * (area * max(dot(lightNormal, -ls), 0.0) * s * s / (towardDistance * towardDistance));
        return result;
    }
    return result;
}

fn positiveDotProduct(v1 : vec3f, v2 : vec3f) -> f32 {
    return clamp(dot(v1, v2), 0.0, 1.0);
}

fn softLightingLuminance(aboveLuminance : vec3f, belowLuminance : vec3f, localUpDirection : vec3f, localLightDirection : vec3f) -> vec3f {
    let sinElevation = dot(localLightDirection, localUpDirection);
    let t = (sinElevation + 1.0) / 2.0;
    return aboveLuminance * t + belowLuminance * (1.0 - t);
}

// Lambertian

fn lambertianLight(surfacePosition : vec3f, surfaceNormal : vec3f, materialColor : vec3f, ambientOcclusion : f32, lightIndex : u32) -> vec3f {
    let light = lights[scene.lightRange.x + lightIndex];
    let xyz_type = light.xyz_type;
    let rgb_parameter = light.rgb_parameter;
    let lightType = xyz_type.w;
    if (lightType == kDisabledLight) {
        return vec3f(0.0);
    } else if (lightType == kSoftLighting) {
        let upDirection = xyz_type.xyz;
        let aboveLuminance = rgb_parameter.rgb;
        let belowLuminance = rgb_parameter.a * aboveLuminance;
        let luminance = softLightingLuminance(aboveLuminance, belowLuminance, upDirection, surfaceNormal);
        return luminance * materialColor * (ambientOcclusion * (1.0 - giWeight));
    }
    let sample = sampleLight(light, surfacePosition, surfaceNormal, surfaceNormal, 1.0);
    if (all(sample.diffuse == vec3f(0.0))) {
        return vec3f(0.0);
    }
    return (sample.diffuse * lightShadow(lightIndex, surfacePosition, surfaceNormal)) * (materialColor / kPi);
}

// Light from the environment, greyer the more clouds cover the sky (the
// environment is the clear sky)
fn skyLight(light : vec3f) -> vec3f {
    if (scene.clouds.parameters.w == 0.0) {
        return light;
    }
    let coverage = scene.clouds.origin_coverage.w;
    let grey = dot(light, vec3f(0.2126, 0.7152, 0.0722));
    return mix(light, vec3f(grey), 0.85 * coverage * coverage);
}

// Light from the environment: diffuse irradiance, and specular reflections
// from the prefiltered radiance using the split sum approximation
fn environmentLighting(normalDirection : vec3f, directionToCamera : vec3f, diffuseBaseColor : vec3f, specularBaseColor : vec3f, roughness : f32, ambientOcclusion : f32) -> vec3f {
    if (scene.environment.x == 0.0) {
        return vec3f(0.0);
    }
    let rotation = environmentRotation();
    let irradiance = skyLight(textureSampleLevel(irradianceMap, environmentSampler, rotation * normalDirection, 0.0).rgb);
    // global illumination stands in for the diffuse light of the sky, and
    // dims its reflections where the sky can't be seen
    var color = irradiance * diffuseBaseColor * (1.0 - giWeight);
    if (any(specularBaseColor > vec3f(0.0))) {
        let dotNV = positiveDotProduct(normalDirection, directionToCamera);
        let reflected = rotation * reflect(-directionToCamera, normalDirection);
        let prefiltered = skyLight(textureSampleLevel(prefilteredMap, environmentSampler, reflected, roughness * scene.environment.z).rgb);
        let lookup = textureSampleLevel(brdfLookup, environmentSampler, vec2f(dotNV, roughness), 0, 0.0).xy;
        let specular = prefiltered * (specularBaseColor * lookup.x + lookup.y) * giSpecular;
        color += specular;
        indirectSpecular += specular * (ambientOcclusion * scene.environment.y);
    }
    return color * ambientOcclusion * scene.environment.y;
}

fn lambertianLighting(surfacePosition : vec3f, surfaceNormal : vec3f, materialColor : vec3f, ambientOcclusion : f32) -> vec3f {
    giPrepare(surfacePosition, surfaceNormal, getDirectionToCamera(surfacePosition));
    var color = environmentLighting(surfaceNormal, surfaceNormal, materialColor, vec3f(0.0), 1.0, ambientOcclusion);
    for (var i = 0u; i < scene.lightRange.y; i++) {
        color += lambertianLight(surfacePosition, surfaceNormal, materialColor, ambientOcclusion, i);
    }
    return color + giLight * materialColor * (giWeight * ambientOcclusion);
}

// Physically based

// Adapted from https://google.github.io/filament/Filament.md.html#materialsystem/specularbrdf/normaldistributionfunction(speculard)
fn specularD(alpha : f32, dotNH : f32, normalDirection : vec3f, halfDirection : vec3f) -> f32 {
    let crossNH = cross(normalDirection, halfDirection);
    let a = dotNH * alpha;
    let k = alpha / (dot(crossNH, crossNH) + a * a);
    let d = k * k * (1.0 / kPi);
    return min(d, kMediumpFloatMax);
}

fn safeQuotient(numerator : f32, denominator : f32) -> f32 {
    if (denominator == 0.0) {
        return 0.0;
    }
    return numerator / denominator;
}

fn g1(dotNV : f32, alphaSquared : f32) -> f32 {
    return safeQuotient(2.0 * dotNV, dotNV + sqrt(alphaSquared + (1.0 - alphaSquared) * dotNV * dotNV));
}

fn specularG(dotNL : f32, dotNV : f32, alphaSquared : f32) -> f32 {
    return g1(dotNV, alphaSquared) * g1(dotNL, alphaSquared);
}

fn fresnelColor(specularBaseColor : vec3f, dotVH : f32) -> vec3f {
    let scale = exp2((-5.55473 * dotVH - 6.98316) * dotVH);
    return specularBaseColor + (vec3f(1.0) - specularBaseColor) * scale;
}

fn brdf(normalDirection : vec3f, directionToCamera : vec3f, directionToLight : vec3f, alpha : f32, dotNV : f32, dotNL : f32, specularBaseColor : vec3f) -> vec3f {
    let halfDirection = normalize(directionToCamera + directionToLight);
    let dotVH = positiveDotProduct(directionToCamera, halfDirection);
    let dotNH = positiveDotProduct(normalDirection, halfDirection);
    let d = specularD(alpha, dotNH, normalDirection, halfDirection);
    let g = specularG(dotNL, dotNV, alpha * alpha);
    let f = fresnelColor(specularBaseColor, dotVH);
    return safeQuotient(d * g, 4.0 * dotNL * dotNV) * f;
}

fn sampleFacetNormal(vH : vec3f, vT1 : vec3f, vT2 : vec3f, s : f32, alpha : f32) -> vec3f {
    let t2 = 1.0 - s;
    let vNh = t2 * vT2 + sqrt(max(0.0, 1.0 - t2 * t2)) * vH;
    return normalize(vec3f(alpha * vNh.x, alpha * vNh.y, max(0.0, vNh.z)));
}

fn softLightingSpecularSample(aboveLuminance : vec3f, belowLuminance : vec3f, localUpDirection : vec3f, localViewDirection : vec3f, localLightDirection : vec3f, localHalfDirection : vec3f, alphaSquared : f32, specularBaseColor : vec3f) -> vec3f {
    let luminance = softLightingLuminance(aboveLuminance, belowLuminance, localUpDirection, localLightDirection);
    let dotVH = positiveDotProduct(localViewDirection, localHalfDirection);
    let dotNL = localLightDirection.z;
    return luminance * (fresnelColor(specularBaseColor, dotVH) * g1(dotNL, alphaSquared));
}

fn softLighting(normalDirection : vec3f, diffuseBaseColor : vec3f, specularBaseColor : vec3f, alpha : f32, directionToCamera : vec3f, viewY : vec3f, xyz_type : vec4f, rgb_parameter : vec4f) -> vec3f {
    let alphaSquared = alpha * alpha;
    let upDirection = xyz_type.xyz;
    let luminanceAbove = rgb_parameter.rgb;
    let luminanceBelow = rgb_parameter.a * luminanceAbove;
    let crossProduct = cross(normalDirection, directionToCamera);
    let crossMagnitude = length(crossProduct);
    var xDirection : vec3f;
    var yDirection : vec3f;
    if (crossMagnitude > 1.0e-6) {
        yDirection = (1.0 / crossMagnitude) * crossProduct;
        xDirection = cross(yDirection, normalDirection);
    } else {
        xDirection = normalize(cross(viewY, normalDirection));
        yDirection = cross(normalDirection, xDirection);
    }
    let localViewX = dot(directionToCamera, xDirection);
    let localViewZ = dot(directionToCamera, normalDirection);
    let localViewDirection = vec3f(localViewX, 0.0, localViewZ);
    let localUpDirection = vec3f(dot(upDirection, xDirection), dot(upDirection, yDirection), dot(upDirection, normalDirection));

    let vH = normalize(vec3f(alpha * localViewX, 0.0, localViewZ));
    let vT1 = vec3f(0.0, 1.0, 0.0);
    let vT2 = cross(vH, vT1);
    let s = 0.5 * (1.0 + vH.z);

    let localHalfDirection = sampleFacetNormal(vH, vT1, vT2, s, alpha);
    let specularLightDirection = -reflect(localViewDirection, localHalfDirection);
    let specular = softLightingSpecularSample(luminanceAbove, luminanceBelow, localUpDirection, localViewDirection, specularLightDirection, localHalfDirection, alphaSquared, specularBaseColor);

    let diffuseLightDirection = vec3f(0.0, 0.0, 1.0);
    let diffuse = softLightingLuminance(luminanceAbove, luminanceBelow, localUpDirection, diffuseLightDirection) * diffuseLightDirection.z;

    softSpecular = specular * giSpecular;
    return specular * giSpecular + diffuse * diffuseBaseColor * (1.0 - giWeight);
}

fn physicalLight(lightIndex : u32, surfacePosition : vec3f, normalDirection : vec3f, directionToCamera : vec3f, viewY : vec3f, dotNV : f32, diffuseBaseColor : vec3f, specularBaseColor : vec3f, alpha : f32, ambientOcclusion : f32) -> vec3f {
    let light = lights[scene.lightRange.x + lightIndex];
    let xyz_type = light.xyz_type;
    let rgb_parameter = light.rgb_parameter;
    let lightType = xyz_type.w;
    if (lightType == kDisabledLight) {
        return vec3f(0.0);
    } else if (lightType == kSoftLighting) {
        let lit = softLighting(normalDirection, diffuseBaseColor, specularBaseColor, alpha, directionToCamera, viewY, xyz_type, rgb_parameter);
        indirectSpecular += softSpecular * ambientOcclusion;
        return lit * ambientOcclusion;
    }
    let sample = sampleLight(light, surfacePosition, normalDirection, directionToCamera, alpha);
    let dotNL = positiveDotProduct(normalDirection, sample.specularDirection);
    var specular = vec3f(0.0);
    if (sample.ltcScale.x > 0.0) {
        specular = ltcSpecular(sample, specularBaseColor, vec3f(1.0));
    } else if (dotNL > 0.0) {
        specular = sample.specular * (dotNL * brdf(normalDirection, directionToCamera, sample.specularDirection, alpha, dotNV, dotNL, specularBaseColor));
    }
    let reflected = sample.diffuse * (diffuseBaseColor / kPi) + specular;
    if (all(reflected == vec3f(0.0))) {
        return vec3f(0.0);
    }
    return reflected * lightShadow(lightIndex, surfacePosition, normalDirection);
}

fn physicalLighting(surfacePosition : vec3f, surfaceNormal : vec3f, baseColor : vec3f, directionToCamera : vec3f, roughness : f32, metallic : f32, ambientOcclusion : f32) -> vec3f {
    let dotNV = positiveDotProduct(surfaceNormal, directionToCamera);
    let alpha = roughness * roughness;
    let nonmetallic = 1.0 - metallic;
    let diffuseBaseColor = nonmetallic * 0.96 * baseColor;
    let specularBaseColor = nonmetallic * 0.04 * vec3f(1.0) + metallic * baseColor;
    let viewMatrix = scene.viewMatrix;
    let viewY = vec3f(viewMatrix[0][1], viewMatrix[1][1], viewMatrix[2][1]);
    giPrepare(surfacePosition, surfaceNormal, directionToCamera);
    indirectSpecular = vec3f(0.0);
    var color = environmentLighting(surfaceNormal, directionToCamera, diffuseBaseColor, specularBaseColor, roughness, ambientOcclusion);
    for (var i = 0u; i < scene.lightRange.y; i++) {
        color += physicalLight(i, surfacePosition, surfaceNormal, directionToCamera, viewY, dotNV, diffuseBaseColor, specularBaseColor, alpha, ambientOcclusion);
    }
    color += giLight * diffuseBaseColor * (giWeight * ambientOcclusion);
    // reflection probes see what's around in place of the environment and
    // soft lights (see `reflectionProbeLight`)
    let probe = reflectionProbeLight(surfacePosition, reflect(-directionToCamera, surfaceNormal), roughness);
    if (probe.a > 0.0) {
        let lookup = textureSampleLevel(brdfLookup, environmentSampler, vec2f(dotNV, roughness), 0, 0.0).xy;
        let probeSpecular = probe.rgb * (specularBaseColor * lookup.x + lookup.y) * ambientOcclusion;
        color += probe.a * (probeSpecular - indirectSpecular);
        indirectSpecular = mix(indirectSpecular, probeSpecular, probe.a);
    }
    return withScreenReflections(color, dotNV, specularBaseColor, roughness, ambientOcclusion);
}

// Screen space reflections (see `fsScreenReflections` in `postSource`), in
// the opaque pass of a scene with them, where bind group 0 has them in place
// of the back faces of transmissive objects: reflected light and how much to
// trust it, which replaces that much of the reflections of the environment
// and soft lights. They're blurred more for rougher surfaces, and fade out
// for rough ones.
fn withScreenReflections(color : vec3f, dotNV : f32, specularBaseColor : vec3f, roughness : f32, ambientOcclusion : f32) -> vec3f {
    if (!screenReflectionsAllowed) {
        return color;
    }
    let fade = 1.0 - smoothstep(0.25, 0.55, roughness);
    if (fade <= 0.0) {
        return color;
    }
    let size = vec2i(textureDimensions(transmissiveBackFaces));
    let center = vec2i(fragmentPixel);
    var sum = textureLoad(transmissiveBackFaces, clamp(center, vec2i(0), size - 1), 0);
    var reflection = vec4f(sum.rgb * sum.a, sum.a);
    let radius = roughness * 20.0;
    if (radius >= 1.0) {
        for (var i = 0; i < 8; i++) {
            let angle = f32(i) * 0.785398163;
            let offset = vec2i(round(vec2f(cos(angle), sin(angle)) * radius * select(0.5, 1.0, (i & 1) == 1)));
            let tap = textureLoad(transmissiveBackFaces, clamp(center + offset, vec2i(0), size - 1), 0);
            reflection += vec4f(tap.rgb * tap.a, tap.a);
        }
        reflection = reflection / 9.0;
    }
    let weight = reflection.a * fade;
    if (weight <= 0.0) {
        return color;
    }
    // (the reflected light is in units of the reference white, see
    // `sceneOutput`)
    let radiance = reflection.rgb / reflection.a * scene.sceneProperties[2].rgb;
    return color + weight * (radiance * environmentBrdf(specularBaseColor, roughness, dotNV) * ambientOcclusion - indirectSpecular);
}

// The split sum approximation of the reflectance of a surface for light from
// all around (Karis, "Physically Based Shading on Mobile")
fn environmentBrdf(specularBaseColor : vec3f, roughness : f32, dotNV : f32) -> vec3f {
    let r = roughness * vec4f(-1.0, -0.0275, -0.572, 0.022) + vec4f(1.0, 0.0425, 1.04, -0.04);
    let a004 = min(r.x * r.x, exp2(-9.28 * dotNV)) * r.x + r.y;
    let ab = vec2f(-1.04, 1.04) * a004 + r.zw;
    return specularBaseColor * ab.x + ab.y;
}

// Enterprise PBR (https://dassaultsystemes-technology.github.io/EnterprisePBRShadingModel/),
// for physically based materials with layers (`draw.emission.w == 1`):
// dielectric specular from the index of refraction and specular strength and
// color, anisotropic GGX, sheen, clearcoat, emission and compensation for
// energy lost to multiple scattering. The formulas are mostly Filament's
// (https://google.github.io/filament/Filament.md.html).

struct Surface {
    position : vec3f,
    normal : vec3f,
    clearcoatNormal : vec3f,
    view : vec3f,
    tangent : vec3f,
    bitangent : vec3f,
    dotNV : f32,
    diffuseColor : vec3f,
    f0 : vec3f,
    f90 : f32,
    roughness : f32,
    alpha : f32,
    anisotropy : f32,
    clearcoat : f32,
    clearcoatRoughness : f32,
    sheenColor : vec3f,
    sheenRoughness : f32,
    energyCompensation : vec3f,
    sheenScaling : f32,
    ambientOcclusion : f32,
    baseColor : vec3f,
    transmission : f32,
    thickness : f32,
    emission : vec3f,
    iridescence : f32,
    iridescenceFresnel : vec3f,
    // diffusely transmitted light, as a diffuse color for light from behind
    diffuseTransmissionColor : vec3f,
}

const kMinRoughness = 0.045;

fn max3(v : vec3f) -> f32 {
    return max(v.x, max(v.y, v.z));
}

fn fresnelSchlick(f0 : vec3f, f90 : f32, dotVH : f32) -> vec3f {
    return f0 + (vec3f(f90) - f0) * pow(1.0 - dotVH, 5.0);
}

fn distributionGgx(alpha : f32, dotNH : f32) -> f32 {
    let alphaSquared = alpha * alpha;
    let f = (dotNH * alphaSquared - dotNH) * dotNH + 1.0;
    return alphaSquared / (kPi * f * f);
}

fn distributionAnisotropic(at : f32, ab : f32, dotTH : f32, dotBH : f32, dotNH : f32) -> f32 {
    let a2 = at * ab;
    let d = vec3f(ab * dotTH, at * dotBH, a2 * dotNH);
    let b2 = a2 / dot(d, d);
    return a2 * b2 * b2 * (1.0 / kPi);
}

fn visibilityAnisotropic(at : f32, ab : f32, dotTV : f32, dotBV : f32, dotTL : f32, dotBL : f32, dotNV : f32, dotNL : f32) -> f32 {
    let lambdaV = dotNL * length(vec3f(at * dotTV, ab * dotBV, dotNV));
    let lambdaL = dotNV * length(vec3f(at * dotTL, ab * dotBL, dotNL));
    return 0.5 / (lambdaV + lambdaL);
}

fn distributionCharlie(alpha : f32, dotNH : f32) -> f32 {
    let inverseAlpha = 1.0 / alpha;
    let sinSquared = max(1.0 - dotNH * dotNH, 0.0078125);
    return (2.0 + inverseAlpha) * pow(sinSquared, inverseAlpha * 0.5) / (2.0 * kPi);
}

fn visibilityNeubelt(dotNV : f32, dotNL : f32) -> f32 {
    return 1.0 / (4.0 * (dotNL + dotNV - dotNL * dotNV));
}

fn visibilityKelemen(dotLH : f32) -> f32 {
    return 0.25 / max(dotLH * dotLH, 1.0e-4);
}

fn makeSurface(position : vec3f, normal : vec3f, geometricNormal : vec3f, tangent : vec4f, view : vec3f, baseColor : vec3f, roughness : f32, metallic : f32, ambientOcclusion : f32) -> Surface {
    var s : Surface;
    s.position = position;
    s.normal = normal;
    s.clearcoatNormal = normalMapped(geometricNormal, tangent, kClearcoatNormalTexture, draw.clearcoatNormalParams.x);
    s.view = view;
    s.dotNV = max(dot(normal, view), 1.0e-4);
    s.ambientOcclusion = ambientOcclusion;

    // Brushing direction: the mesh's tangents if it has them, otherwise
    // circles around the model's Z axis
    var t = tangent.xyz;
    if (dot(t, t) < 0.25) {
        let axis = normalize((draw.modelMatrix * vec4f(0.0, 0.0, 1.0, 0.0)).xyz);
        let origin = (draw.modelMatrix * vec4f(0.0, 0.0, 0.0, 1.0)).xyz;
        t = cross(axis, position - origin);
        if (dot(t, t) < 1.0e-12) {
            // on the axis itself
            t = cross(axis, normal);
            if (dot(t, t) < 1.0e-6) {
                t = cross(normalize((draw.modelMatrix * vec4f(1.0, 0.0, 0.0, 0.0)).xyz), normal);
            }
        }
    }
    t = t - normal * dot(normal, t);
    if (dot(t, t) < 1.0e-12) {
        t = cross(normal, vec3f(0.0, 0.0, 1.0));
        if (dot(t, t) < 1.0e-6) {
            t = cross(normal, vec3f(1.0, 0.0, 0.0));
        }
    }
    t = normalize(t);
    let b = cross(normal, t);
    var rotation = draw.layers.w;
    s.anisotropy = draw.layers.z;
    // as in glTF's `KHR_materials_anisotropy`: direction in tangent space,
    // strength
    let anisotropyFlag = textureFlag(kAnisotropyTexture);
    if (anisotropyFlag != 0.0) {
        let anisotropySample = flaggedSample(anisotropyFlag).rgb;
        let direction = 2.0 * anisotropySample.rg - 1.0;
        rotation += atan2(direction.y, direction.x);
        s.anisotropy *= anisotropySample.b;
    }
    s.tangent = t * cos(rotation) + b * sin(rotation);
    s.bitangent = cross(normal, s.tangent);

    let dielectricF0 = colorProperty(draw.specular.rgb, textureFlag(kSpecularColorTexture)) * floatProperty(1.0, textureFlag(kSpecularTexture));
    s.f0 = mix(dielectricF0, baseColor, metallic);
    // fade out grazing reflections along with weak head-on ones (so that a
    // specular strength of 0 really means no reflection)
    s.f90 = clamp(dot(s.f0, vec3f(50.0 * 0.33)), 0.0, 1.0);
    s.baseColor = baseColor;
    // metals don't let light through; light that does isn't diffusely
    // reflected
    s.transmission = floatProperty(draw.transmission.x, textureFlag(kTransmissionTexture)) * (1.0 - metallic);
    s.thickness = floatProperty(draw.transmission.y, textureFlag(kThicknessTexture));
    s.emission = colorProperty(draw.emission.rgb, textureFlag(kEmissionTexture));
    s.diffuseColor = baseColor * (1.0 - metallic) * (1.0 - max3(dielectricF0)) * (1.0 - s.transmission);
    // diffuse transmission takes some of the diffusely reflected light
    let diffuseTransmission = floatProperty(draw.diffuseTransmission.x, textureFlag(kDiffuseTransmissionTexture));
    s.diffuseTransmissionColor = vec3f(0.0);
    if (diffuseTransmission > 0.0) {
        let transmissionColor = colorProperty(draw.diffuseTransmission.yzw, textureFlag(kDiffuseTransmissionColorTexture));
        s.diffuseTransmissionColor = s.diffuseColor * transmissionColor * diffuseTransmission;
        s.diffuseColor *= 1.0 - diffuseTransmission;
    }
    s.roughness = clamp(roughness, kMinRoughness, 1.0);
    s.alpha = s.roughness * s.roughness;

    s.clearcoat = floatProperty(draw.layers.x, textureFlag(kClearcoatTexture));
    s.clearcoatRoughness = clamp(floatProperty(draw.layers.y, textureFlag(kClearcoatRoughnessTexture)), kMinRoughness, 1.0);
    s.sheenColor = colorProperty(draw.sheen.rgb, textureFlag(kSheenColorTexture));
    s.sheenRoughness = clamp(floatProperty(draw.sheen.w, textureFlag(kSheenRoughnessTexture)), 0.07, 1.0);

    // The lookup table holds the directional albedo of the specular lobe
    // (as a scale and bias for f0), and of the sheen lobe in `b`
    let lookup = textureSampleLevel(brdfLookup, environmentSampler, vec2f(s.dotNV, s.roughness), 0, 0.0);
    s.energyCompensation = vec3f(1.0) + s.f0 * (1.0 / max(lookup.x + lookup.y, 1.0e-4) - 1.0);
    let sheenAlbedo = textureSampleLevel(brdfLookup, environmentSampler, vec2f(s.dotNV, s.sheenRoughness), 0, 0.0).b;
    s.sheenScaling = 1.0 - max3(s.sheenColor) * sheenAlbedo;

    s.iridescence = floatProperty(draw.iridescence.x, textureFlag(kIridescenceTexture));
    s.iridescenceFresnel = s.f0;
    if (s.iridescence > 0.0) {
        let filmThickness = draw.iridescence.z + floatProperty(draw.iridescence.w, textureFlag(kIridescenceThicknessTexture));
        if (filmThickness > 0.0) {
            s.iridescenceFresnel = evalIridescence(1.0, draw.iridescence.y, s.dotNV, filmThickness, s.f0);
        } else {
            s.iridescence = 0.0;
        }
    }
    return s;
}

// THIN FILM INTERFERENCE
//
// Iridescence as in glTF's `KHR_materials_iridescence` (Belcour and Barla,
// 2017, as in the Khronos glTF sample viewer): the Fresnel reflectance of a
// thin film of the given thickness (in nanometers) on top of the surface, from
// the interference of light reflected at its two sides, integrated against the
// color matching functions in closed form.

fn iorToFresnel0(transmittedIor : vec3f, incidentIor : f32) -> vec3f {
    let r = (transmittedIor - vec3f(incidentIor)) / (transmittedIor + vec3f(incidentIor));
    return r * r;
}

fn fresnel0ToIor(f0 : vec3f) -> vec3f {
    let root = sqrt(f0);
    return (vec3f(1.0) + root) / (vec3f(1.0) - root);
}

fn schlick(f0 : vec3f, cosTheta : f32) -> vec3f {
    return f0 + (vec3f(1.0) - f0) * pow(clamp(1.0 - cosTheta, 0.0, 1.0), 5.0);
}

fn evalSensitivity(opd : f32, shift : vec3f) -> vec3f {
    let phase = 2.0 * kPi * opd * 1.0e-9;
    let val = vec3f(5.4856e-13, 4.4201e-13, 5.2481e-13);
    let pos = vec3f(1.6810e+06, 1.7953e+06, 2.2084e+06);
    let variance = vec3f(4.3278e+09, 9.3046e+09, 6.6121e+09);
    var xyz = val * sqrt(2.0 * kPi * variance) * cos(pos * phase + shift) * exp(-phase * phase * variance);
    xyz.x += 9.7470e-14 * sqrt(2.0 * kPi * 4.5282e+09) * cos(2.2399e+06 * phase + shift.x) * exp(-4.5282e+09 * phase * phase);
    xyz /= 1.0685e-7;
    let xyzToRec709 = mat3x3f(
        vec3f(3.2404542, -0.9692660, 0.0556434),
        vec3f(-1.5371385, 1.8760108, -0.2040259),
        vec3f(-0.4985314, 0.0415560, 1.0572252)
    );
    return xyzToRec709 * xyz;
}

fn evalIridescence(outsideIor : f32, eta2 : f32, cosTheta1 : f32, thinFilmThickness : f32, baseF0 : vec3f) -> vec3f {
    // the film disappears as it gets very thin
    let filmIor = mix(outsideIor, eta2, smoothstep(0.0, 0.03, thinFilmThickness));
    let sinTheta2Squared = (outsideIor / filmIor) * (outsideIor / filmIor) * (1.0 - cosTheta1 * cosTheta1);
    let cosTheta2Squared = 1.0 - sinTheta2Squared;
    if (cosTheta2Squared < 0.0) {
        // total internal reflection
        return vec3f(1.0);
    }
    let cosTheta2 = sqrt(cosTheta2Squared);

    // first interface
    let r0 = iorToFresnel0(vec3f(filmIor), outsideIor).x;
    let r12 = schlick(vec3f(r0), cosTheta1).x;
    let t121 = 1.0 - r12;
    let phi12 = select(0.0, kPi, filmIor < outsideIor);
    let phi21 = kPi - phi12;

    // second interface
    let baseIor = fresnel0ToIor(clamp(baseF0, vec3f(0.0), vec3f(0.9999)));
    let r1 = iorToFresnel0(baseIor, filmIor);
    let r23 = schlick(r1, cosTheta2);
    let phi23 = select(vec3f(0.0), vec3f(kPi), baseIor < vec3f(filmIor));

    // phase shift
    let opd = 2.0 * filmIor * thinFilmThickness * cosTheta2;
    let phi = vec3f(phi21) + phi23;

    // compound terms
    let r123 = clamp(r12 * r23, vec3f(1.0e-5), vec3f(0.9999));
    let rootR123 = sqrt(r123);
    let rs = t121 * t121 * r23 / (vec3f(1.0) - r123);

    // reflectance for m = 0, then pairs of diracs for m > 0
    var result = vec3f(r12) + rs;
    var cm = rs - vec3f(t121);
    for (var m = 1; m <= 2; m++) {
        cm *= rootR123;
        result += cm * 2.0 * evalSensitivity(f32(m) * opd, f32(m) * phi);
    }
    return max(result, vec3f(0.0));
}

// The light reflected by a surface from a light (see `sampleLight`): its
// `diffuse` light for diffuse reflection; its `specular` illuminance from
// `specularDirection` for the specular lobes, sheen and clearcoat, except
// that rectangle lights give the base specular lobe with LTC instead
fn enterpriseReflection(s : Surface, sample : LightSample) -> vec3f {
    let diffuse = sample.diffuse;
    let specularIlluminance = sample.specular;
    let l = sample.specularDirection;
    let h = normalize(s.view + l);
    let dotNL = clamp(dot(s.normal, l), 0.0, 1.0);
    let dotLH = clamp(dot(l, h), 0.0, 1.0);
    var color = diffuse * (s.diffuseColor / kPi) * s.sheenScaling;
    if (sample.ltcScale.x > 0.0) {
        // the base highlight from the LTC tables (ignoring anisotropy), the
        // sheen from the representative point
        let f0 = mix(s.f0, s.iridescenceFresnel, s.iridescence);
        color += ltcSpecular(sample, f0, vec3f(s.f90)) * s.energyCompensation * s.sheenScaling;
        if (dotNL > 0.0) {
            let dotNH = clamp(dot(s.normal, h), 0.0, 1.0);
            let sheen = s.sheenColor * (distributionCharlie(s.sheenRoughness * s.sheenRoughness, dotNH) * visibilityNeubelt(s.dotNV, dotNL));
            color += sheen * (dotNL * specularIlluminance);
        }
    } else if (dotNL > 0.0) {
        let dotNH = clamp(dot(s.normal, h), 0.0, 1.0);
        // `KHR_materials_anisotropy`: the roughness along the (rotated)
        // tangent goes up to 1 with the anisotropy strength
        let at = max(mix(s.alpha, 1.0, s.anisotropy * s.anisotropy), 0.001);
        let ab = max(s.alpha, 0.001);
        let d = distributionAnisotropic(at, ab, dot(s.tangent, h), dot(s.bitangent, h), dotNH);
        let v = visibilityAnisotropic(at, ab, dot(s.tangent, s.view), dot(s.bitangent, s.view), dot(s.tangent, l), dot(s.bitangent, l), s.dotNV, dotNL);
        let fresnel = mix(fresnelSchlick(s.f0, s.f90, dotLH), s.iridescenceFresnel, s.iridescence);
        let specular = min(d * v, kMediumpFloatMax) * fresnel * s.energyCompensation;
        let sheen = s.sheenColor * (distributionCharlie(s.sheenRoughness * s.sheenRoughness, dotNH) * visibilityNeubelt(s.dotNV, dotNL));
        color += (specular * s.sheenScaling + sheen) * (dotNL * specularIlluminance);
    }
    if (s.clearcoat > 0.0) {
        let dotNLc = clamp(dot(s.clearcoatNormal, l), 0.0, 1.0);
        let dotNHc = clamp(dot(s.clearcoatNormal, h), 0.0, 1.0);
        let alphaC = s.clearcoatRoughness * s.clearcoatRoughness;
        let fc = fresnelSchlick(vec3f(0.04), 1.0, dotLH).x * s.clearcoat;
        let clearcoat = min(distributionGgx(alphaC, dotNHc), kMediumpFloatMax) * visibilityKelemen(dotLH) * fc;
        color = color * (1.0 - fc) + specularIlluminance * (clearcoat * dotNLc);
    }
    return color;
}

fn enterpriseEnvironment(s : Surface) -> vec3f {
    if (scene.environment.x == 0.0) {
        return vec3f(0.0);
    }
    let rotation = environmentRotation();
    let maxLevel = scene.environment.z;
    // Anisotropic reflections: bend the normal towards the direction of
    // higher roughness, which stretches reflections along it (as in the
    // Khronos sample viewer)
    var bentNormal = s.normal;
    if (s.anisotropy != 0.0) {
        let anisotropicTangent = cross(s.tangent, s.view);
        let anisotropicNormal = cross(anisotropicTangent, s.tangent);
        let bend = 1.0 - s.anisotropy * (1.0 - s.roughness);
        let bend2 = bend * bend;
        bentNormal = normalize(mix(anisotropicNormal, s.normal, bend2 * bend2));
    }
    let reflected = rotation * reflect(-s.view, bentNormal);
    let lookup = textureSampleLevel(brdfLookup, environmentSampler, vec2f(s.dotNV, s.roughness), 0, 0.0);
    let specularAlbedo = mix(s.f0, s.iridescenceFresnel, s.iridescence) * lookup.x + s.f90 * lookup.y;
    let specular = skyLight(textureSampleLevel(prefilteredMap, environmentSampler, reflected, s.roughness * maxLevel).rgb) * specularAlbedo * (s.energyCompensation * giSpecular);
    var diffuse = skyLight(textureSampleLevel(irradianceMap, environmentSampler, rotation * s.normal, 0.0).rgb) * s.diffuseColor;
    if (any(s.diffuseTransmissionColor > vec3f(0.0))) {
        let behind = skyLight(textureSampleLevel(irradianceMap, environmentSampler, rotation * -s.normal, 0.0).rgb);
        if (s.thickness > 0.0) {
            // inside a volume, the average of the light around it
            let front = skyLight(textureSampleLevel(irradianceMap, environmentSampler, rotation * s.normal, 0.0).rgb);
            diffuse += 0.5 * (front + behind) * s.diffuseTransmissionColor;
        } else {
            diffuse += behind * s.diffuseTransmissionColor;
        }
    }
    var color = (diffuse * (1.0 - giWeight) + specular) * s.sheenScaling;
    if (max3(s.sheenColor) > 0.0) {
        let sheenAlbedo = textureSampleLevel(brdfLookup, environmentSampler, vec2f(s.dotNV, s.sheenRoughness), 0, 0.0).b;
        color += s.sheenColor * skyLight(textureSampleLevel(prefilteredMap, environmentSampler, reflected, s.sheenRoughness * maxLevel).rgb) * (sheenAlbedo * giSpecular);
    }
    if (s.clearcoat > 0.0) {
        let dotNVc = clamp(dot(s.clearcoatNormal, s.view), 0.0, 1.0);
        let fc = fresnelSchlick(vec3f(0.04), 1.0, dotNVc).x * s.clearcoat;
        let reflectedC = rotation * reflect(-s.view, s.clearcoatNormal);
        color = color * (1.0 - fc) + skyLight(textureSampleLevel(prefilteredMap, environmentSampler, reflectedC, s.clearcoatRoughness * maxLevel).rgb) * (fc * giSpecular);
    }
    return color * s.ambientOcclusion * scene.environment.y;
}

// Soft lighting (`Light.soft`): the base layers as for plain physically based
// materials, plus the sheen as if it were diffuse and the clearcoat as an
// extra specular lobe
fn enterpriseSoftLighting(s : Surface, viewY : vec3f, xyz_type : vec4f, rgb_parameter : vec4f) -> vec3f {
    var color = softLighting(s.normal, s.diffuseColor, s.f0, s.alpha, s.view, viewY, xyz_type, rgb_parameter) * s.sheenScaling;
    if (max3(s.sheenColor) > 0.0) {
        let luminance = softLightingLuminance(rgb_parameter.rgb, rgb_parameter.a * rgb_parameter.rgb, xyz_type.xyz, s.normal);
        let sheenAlbedo = textureSampleLevel(brdfLookup, environmentSampler, vec2f(s.dotNV, s.sheenRoughness), 0, 0.0).b;
        color += s.sheenColor * luminance * sheenAlbedo;
    }
    if (any(s.diffuseTransmissionColor > vec3f(0.0))) {
        let behind = softLightingLuminance(rgb_parameter.rgb, rgb_parameter.a * rgb_parameter.rgb, xyz_type.xyz, -s.normal);
        if (s.thickness > 0.0) {
            let front = softLightingLuminance(rgb_parameter.rgb, rgb_parameter.a * rgb_parameter.rgb, xyz_type.xyz, s.normal);
            color += s.diffuseTransmissionColor * 0.5 * (front + behind);
        } else {
            color += s.diffuseTransmissionColor * behind;
        }
    }
    if (s.clearcoat > 0.0) {
        let dotNVc = clamp(dot(s.clearcoatNormal, s.view), 0.0, 1.0);
        let fc = fresnelSchlick(vec3f(0.04), 1.0, dotNVc).x * s.clearcoat;
        let alphaC = s.clearcoatRoughness * s.clearcoatRoughness;
        let clearcoat = softLighting(s.clearcoatNormal, vec3f(0.0), vec3f(0.04), alphaC, s.view, viewY, xyz_type, rgb_parameter);
        color = color * (1.0 - fc) + clearcoat * s.clearcoat;
    }
    return color * s.ambientOcclusion;
}

// TRANSMISSION
//
// Light coming through a transmissive surface is the opaque objects behind it
// (in `transmissionTexture`, with their depth), or the environment where
// there's nothing behind it. Thin surfaces let it straight through; volumes
// refract it twice, on the way in and out of a sphere touching the surface
// whose diameter is the thickness. Roughness spreads it out over a cone, wider
// than the reflections of the same roughness, as rough glass both scatters
// light going in and coming out.

// How much wider the cone of transmitted light is than reflections, for thin
// surfaces and volumes
const kThinTransmissionSpread = 1.5;
const kVolumeTransmissionSpread = 0.5;

// The roughness (alpha, as for reflections) of transmitted light
fn transmissionAlpha(s : Surface) -> f32 {
    let indexOfRefraction = draw.transmission.w;
    let spread = select(kVolumeTransmissionSpread, kThinTransmissionSpread, s.thickness <= 0.0);
    // the cone is round, so anisotropic roughness counts with the average
    // along and across the tangent; without the minimum roughness, so that
    // clear glass stays sharp
    let along = mix(s.alpha, 1.0, s.anisotropy * s.anisotropy);
    let alpha = 0.5 * (s.alpha + along) - kMinRoughness * kMinRoughness;
    return clamp(spread * alpha * clamp(indexOfRefraction * 2.0 - 2.0, 0.0, 1.0), 1.0e-3, 2.0);
}

// The distance in front of the camera of a point
fn viewDepth(position : vec3f) -> f32 {
    return -(scene.viewMatrix * vec4f(position, 1.0)).z;
}

// Where a point (w = 1) or direction (w = 0) is in the transmission texture,
// in texture coordinates; outside of 0 to 1 for points behind the camera
fn transmissionUv(point : vec4f) -> vec2f {
    let clip = scene.projectionMatrix * scene.viewMatrix * point;
    if (clip.w <= 1.0e-6) {
        return vec2f(-1.0);
    }
    let ndc = clip.xy / clip.w;
    return vec2f(0.5 * ndc.x + 0.5, 0.5 - 0.5 * ndc.y);
}

fn onScreen(uv : vec2f) -> bool {
    return all(uv >= vec2f(0.0)) && all(uv <= vec2f(1.0));
}

// The distance in front of the camera of the opaque objects at a point of the
// transmission texture, 0 where there's nothing
fn backgroundDepth(uv : vec2f) -> f32 {
    let size = vec2i(textureDimensions(transmissionTexture));
    let pixel = clamp(vec2i(uv * vec2f(size)), vec2i(0), size - 1);
    let depth = textureLoad(transmissionTexture, pixel, 0).a;
    if (depth <= 0.0) {
        return 0.0;
    }
    // back from reversed WebGPU depth to OpenGL depth, then to view space
    let ndcZ = 1.0 - 2.0 * depth;
    let p = scene.projectionMatrix;
    let denominator = ndcZ * p[2][3] - p[2][2];
    if (abs(denominator) < 1.0e-9) {
        return 0.0;
    }
    return -(p[3][2] - ndcZ * p[3][3]) / denominator;
}

// Where light leaves a transmissive surface towards the eye (on the far side
// of a volume), and the direction it comes from from there (reversed)
struct TransmissionPath {
    exitPoint : vec3f,
    direction : vec3f,
    length : f32,
}

fn transmissionPath(s : Surface, indexOfRefraction : f32) -> TransmissionPath {
    if (s.thickness <= 0.0) {
        return TransmissionPath(s.position, -s.view, 0.0);
    }
    let entering = refract(-s.view, s.normal, 1.0 / indexOfRefraction);
    // refracted twice through a sphere as thick as the material
    let thickness = s.thickness * draw.modelScale.x;
    let radius = 0.5 * thickness;
    let center = s.position - s.normal * radius;
    let sphereLength = 2.0 * radius * max(dot(entering, -s.normal), 0.0);
    let sphereExit = s.position + entering * sphereLength;
    let sphereExitNormal = normalize(sphereExit - center);
    let sphereLeaving = refract(entering, -sphereExitNormal, indexOfRefraction);
    // reflected back inside (total internal reflection): carry on anyway
    let sphereDirection = select(reflect(entering, -sphereExitNormal), sphereLeaving, dot(sphereLeaving, sphereLeaving) > 0.0);
    var backFace = nearestBackFace(s.position, s.position);
    if (backFace.w <= 0.0) {
        // without a back face in view (a closed mesh seen from inside, or an
        // open one)
        return TransmissionPath(sphereExit, sphereDirection, sphereLength);
    }
    // Through the volume to its nearest back face (as the path tracers that
    // validation scenes come from see it, so a hollow shell is only as thick
    // as its wall), and out through it: find where the refracted ray reaches
    // the depth of the back face there
    let frontDepth = viewDepth(s.position);
    let depthPerDistance = max(-(scene.viewMatrix * vec4f(entering, 0.0)).z, 0.1);
    var pathLength = (backFace.w - frontDepth) / depthPerDistance;
    for (var i = 0; i < 4; i++) {
        let next = nearestBackFace(s.position, s.position + entering * pathLength);
        if (next.w <= 0.0) {
            break;
        }
        backFace = next;
        pathLength = (backFace.w - frontDepth) / depthPerDistance;
    }
    let exitPoint = s.position + entering * pathLength;
    // the back face's normal faces the camera, into the volume
    let inwardNormal = normalize((vec4f(backFace.xyz, 0.0) * scene.viewMatrix).xyz);
    let leaving = refract(entering, inwardNormal, indexOfRefraction);
    let direction = select(reflect(entering, inwardNormal), leaving, dot(leaving, leaving) > 0.0);
    // at grazing angles the ray runs along the surface and the back faces it
    // finds on screen are unreliable, so fade to the sphere there
    let reliable = smoothstep(0.05, 0.3, s.dotNV);
    return TransmissionPath(
        mix(sphereExit, exitPoint, reliable),
        normalize(mix(sphereDirection, direction, reliable)),
        mix(sphereLength, pathLength, reliable)
    );
}

// The view normal and depth of the nearest back face of a transmissive object
// where a point is on screen (depth 0 if there's none behind the front point),
// interpolated between pixels (the texture can't be filtered), so that
// refraction through it is smooth
fn nearestBackFace(front : vec3f, point : vec3f) -> vec4f {
    let size = vec2f(textureDimensions(transmissiveBackFaces));
    let uv = transmissionUv(vec4f(point, 1.0));
    if (size.x < 2.0 || !onScreen(uv)) {
        return vec4f(0.0);
    }
    let frontDepth = viewDepth(front);
    let position = clamp(uv * size - 0.5, vec2f(0.0), size - 1.0);
    let corner = vec2i(floor(position));
    let f = fract(position);
    var sum = vec4f(0.0);
    var weight = 0.0;
    for (var i = 0; i < 4; i++) {
        let offset = vec2i(i % 2, i / 2);
        let pixel = min(corner + offset, vec2i(size) - 1);
        let texel = textureLoad(transmissiveBackFaces, pixel, 0);
        let w = select(1.0 - f.x, f.x, offset.x == 1) * select(1.0 - f.y, f.y, offset.y == 1);
        // only back faces behind the front point
        if (texel.w > frontDepth && w > 0.0) {
            sum += texel * w;
            weight += w;
        }
    }
    if (weight < 1.0e-3) {
        return vec4f(0.0);
    }
    return sum / weight;
}

// Light from behind, seen through the surface: tinted by the base color and
// absorbed along the way. With dispersion, the index of refraction differs
// for red, green and blue (as in the Khronos glTF sample viewer), so each
// follows its own path.
fn transmittedLight(s : Surface) -> vec3f {
    if (s.transmission == 0.0) {
        return vec3f(0.0);
    }
    let indexOfRefraction = draw.transmission.w;
    let path = transmissionPath(s, indexOfRefraction);
    let alpha = transmissionAlpha(s);
    var background = transmittedBackground(s, path, alpha);
    let dispersion = draw.extra.x;
    if (dispersion > 0.0 && s.thickness > 0.0) {
        let halfSpread = (indexOfRefraction - 1.0) * 0.025 * dispersion;
        background.r = transmittedBackground(s, transmissionPath(s, indexOfRefraction - halfSpread), alpha).r;
        background.b = transmittedBackground(s, transmissionPath(s, indexOfRefraction + halfSpread), alpha).b;
    }
    var attenuation = vec3f(1.0);
    let attenuationDistance = draw.transmission.z;
    if (path.length > 0.0 && attenuationDistance > 0.0) {
        attenuation = pow(max(draw.attenuation.rgb, vec3f(1.0e-4)), vec3f(path.length / attenuationDistance));
    }
    // what isn't reflected, less what rough microfacets scatter away (as
    // single scattering loses it in reflection)
    let lookup = textureSampleLevel(brdfLookup, environmentSampler, vec2f(s.dotNV, s.roughness), 0, 0.0);
    let reflected = s.f0 * lookup.x + s.f90 * lookup.y;
    let microfacetAlbedo = lookup.x + lookup.y;
    return (vec3f(1.0) - reflected) * microfacetAlbedo * background * s.baseColor * attenuation * s.transmission;
}

// What's behind a transmissive surface along a path: the opaque objects there,
// or the environment
fn transmittedBackground(s : Surface, path : TransmissionPath, alpha : f32) -> vec3f {
    let size = vec2f(textureDimensions(transmissionTexture));
    let maxLod = log2(max(size.x, size.y));
    let focalLength = scene.projectionMatrix[1][1] * 0.5 * size.y;
    let perspective = scene.sceneProperties[1].w == 0.0;
    // Find the opaque objects along the path: start with those right behind
    // the exit point, and then move to where the path reaches their depth
    let exitDepth = viewDepth(path.exitPoint);
    let depthPerDistance = -(scene.viewMatrix * vec4f(path.direction, 0.0)).z;
    var uv = transmissionUv(vec4f(path.exitPoint, 1.0));
    var distance = -1.0;
    for (var i = 0; i < 3; i++) {
        let depth = backgroundDepth(uv);
        if (depth == 0.0 || depthPerDistance <= 1.0e-3 || !onScreen(uv)) {
            distance = -1.0;
            break;
        }
        distance = max((depth - exitDepth) / depthPerDistance, 0.0);
        uv = transmissionUv(vec4f(path.exitPoint + path.direction * distance, 1.0));
    }
    // how far the cone of light has spread, in pixels
    var radius = 0.0;
    if (distance < 0.0) {
        uv = transmissionUv(vec4f(path.direction, 0.0));
        if (perspective) {
            radius = tan(min(alpha, 1.4)) * focalLength;
        } else {
            radius = alpha * scene.sceneProperties[3].y * focalLength;
        }
    } else if (perspective) {
        radius = alpha * distance * focalLength / max(exitDepth + depthPerDistance * distance, 1.0e-4);
    } else {
        radius = alpha * distance * focalLength;
    }
    let lod = clamp(log2(max(2.0 * radius, 1.0)), 0.0, maxLod);
    var background = vec3f(0.0);
    if (distance < 0.0 && scene.environment.x != 0.0 && (lod > 2.0 || !onScreen(uv))) {
        // nothing behind, and not (sharply) on screen: the environment,
        // blurred the same way
        let roughness = sqrt(alpha);
        background = textureSampleLevel(prefilteredMap, environmentSampler, environmentRotation() * path.direction, roughness * scene.environment.z).rgb * scene.environment.y;
    } else {
        // stored relative to the reference white, like everything rendered
        background = textureSampleLevel(transmissionTexture, transmissionSampler, clamp(uv, vec2f(0.0), vec2f(1.0)), lod).rgb * scene.sceneProperties[2].rgb;
    }
    return background;
}

// Direct light from behind a transmissive surface (relative to the normal
// illuminance), as if it were thin: the light mirrored to the front, through
// rough microfacets
fn transmittedDirectLight(s : Surface, l : vec3f) -> vec3f {
    let dotNL = dot(s.normal, l);
    if (s.transmission == 0.0 || dotNL >= 0.0) {
        return vec3f(0.0);
    }
    let mirrored = l - 2.0 * dotNL * s.normal;
    let h = normalize(mirrored + s.view);
    let alpha = transmissionAlpha(s);
    let alphaSquared = alpha * alpha;
    let dotNLm = -dotNL;
    let dotNV = s.dotNV;
    let d = distributionGgx(alpha, clamp(dot(s.normal, h), 0.0, 1.0));
    let v = 0.5 / max(dotNLm * sqrt(dotNV * dotNV * (1.0 - alphaSquared) + alphaSquared) + dotNV * sqrt(dotNLm * dotNLm * (1.0 - alphaSquared) + alphaSquared), 1.0e-5);
    let f = fresnelSchlick(s.f0, s.f90, clamp(dot(s.view, h), 0.0, 1.0));
    return (vec3f(1.0) - f) * s.baseColor * min(d * v, kMediumpFloatMax) * dotNLm * s.transmission;
}

fn enterpriseLighting(s : Surface) -> vec3f {
    let viewMatrix = scene.viewMatrix;
    let viewY = vec3f(viewMatrix[0][1], viewMatrix[1][1], viewMatrix[2][1]);
    giPrepare(s.position, s.normal, s.view);
    var color = enterpriseEnvironment(s) + s.emission + transmittedLight(s) + giLight * s.diffuseColor * (giWeight * s.ambientOcclusion);
    for (var i = 0u; i < scene.lightRange.y; i++) {
        let light = lights[scene.lightRange.x + i];
        let lightType = light.xyz_type.w;
        if (lightType == kSoftLighting) {
            color += enterpriseSoftLighting(s, viewY, light.xyz_type, light.rgb_parameter);
        } else if (lightType != kDisabledLight) {
            let sample = sampleLight(light, s.position, s.normal, s.view, s.alpha);
            let direction = LightDirection(sample.direction, sample.normalIlluminance);
            let reflected = enterpriseReflection(s, sample);
            if (any(reflected > vec3f(0.0))) {
                color += reflected * lightShadow(i, s.position, s.normal);
            }
            var transmitted = transmittedDirectLight(s, direction.directionToLight);
            let dotNLBehind = dot(-s.normal, direction.directionToLight);
            if (s.thickness > 0.0) {
                // Diffuse transmission through the surface of a volume: the
                // light that gets in on the lit side scatters around inside,
                // and inside a sphere (where every point sees the others the
                // same) that evens out to the average illuminance over its
                // surface, a quarter of the normal illuminance
                color += direction.normalIlluminance * s.diffuseTransmissionColor * (0.25 / kPi);
            } else if (dotNLBehind > 0.0) {
                transmitted += s.diffuseTransmissionColor * (dotNLBehind / kPi);
            }
            if (any(transmitted > vec3f(0.0))) {
                color += direction.normalIlluminance * transmitted * lightShadow(i, s.position, -s.normal);
            }
        }
    }
    return color;
}

// MOTION VECTORS
//
// For temporal antialiasing and motion blur: how far each pixel moved since
// the last frame, in texture coordinates (`postSource` reads them). A
// separate pass draws the opaque and transmissive meshes again, into its own
// depth buffer, working out where each vertex was in the last frame from the
// last frame's draw uniforms, instance buffer (instances, joints and morph
// target weights) and camera. The end of each frame copies those into
// textures of the canvas (`previousDraws`, `previousInstances`,
// `previousViews`), each draw finding its row by its slot (`drawSlot`). A slot
// that held a different kind of draw (or nothing) in the last frame only moves
// with the camera. The background is drawn first, moving with the camera's
// rotation (`fsMotionBackground`).

// the draw uniforms of the last frame, a row of 48 texels per slot
@group(1) @binding(1) var previousDraws : texture_2d<u32>;
// the instance buffer of the last frame, 4 texels per matrix, 256 matrices
// per row
@group(1) @binding(2) var previousInstances : texture_2d<f32>;
// the view and projection matrices of each scene slot in the last frame
@group(1) @binding(3) var previousViews : texture_2d<f32>;
// this draw's slot
@group(1) @binding(4) var<uniform> drawSlot : vec4u;

const kPreviousInstancesPerRow = 256u;

fn previousMatrix(index : u32) -> mat4x4f {
    let x = i32((index % kPreviousInstancesPerRow) * 4u);
    let y = i32(index / kPreviousInstancesPerRow);
    if (y >= i32(textureDimensions(previousInstances).y)) {
        return mat4x4f(vec4f(1.0, 0.0, 0.0, 0.0), vec4f(0.0, 1.0, 0.0, 0.0), vec4f(0.0, 0.0, 1.0, 0.0), vec4f(0.0, 0.0, 0.0, 1.0));
    }
    return mat4x4f(
        textureLoad(previousInstances, vec2i(x, y), 0),
        textureLoad(previousInstances, vec2i(x + 1, y), 0),
        textureLoad(previousInstances, vec2i(x + 2, y), 0),
        textureLoad(previousInstances, vec2i(x + 3, y), 0)
    );
}

// What `Draw` held in this draw's slot in the last frame (the parts that
// move vertices)
struct PreviousDraw {
    modelMatrix : mat4x4f,
    modelScale : vec4f,
    vertexPositions : mat4x4f,
    instanceParent : mat4x4f,
    instancing : vec4u,
    // `clearcoatNormalParams`: where the morph target weights and joints are
    morphSkin : vec4f,
    dualQuaternion : bool,
    // whether the slot held the same kind of draw
    valid : bool,
}

fn previousDrawTexel(index : i32) -> vec4u {
    return textureLoad(previousDraws, vec2i(index, i32(drawSlot.x)), 0);
}

fn previousDrawVector(index : i32) -> vec4f {
    return bitcast<vec4f>(previousDrawTexel(index));
}

fn previousDrawMatrix(index : i32) -> mat4x4f {
    return mat4x4f(previousDrawVector(index), previousDrawVector(index + 1), previousDrawVector(index + 2), previousDrawVector(index + 3));
}

fn previousDraw() -> PreviousDraw {
    var d : PreviousDraw;
    d.valid = false;
    if (drawSlot.x >= textureDimensions(previousDraws).y) {
        return d;
    }
    // texels at the byte offsets of the fields in `Draw`, over 16
    d.modelMatrix = previousDrawMatrix(0);
    d.modelScale = previousDrawVector(4);
    d.vertexPositions = previousDrawMatrix(5);
    d.instanceParent = previousDrawMatrix(19);
    d.instancing = previousDrawTexel(23);
    d.morphSkin = previousDrawVector(43);
    d.dualQuaternion = previousDrawVector(47).z != 0.0;
    let params = previousDrawVector(10);
    d.valid = d.modelMatrix[3].w == 1.0
        && params.w == draw.params.w
        && d.instancing.y == draw.instancing.y
        && d.morphSkin.z == draw.clearcoatNormalParams.z
        && (d.morphSkin.w == 0.0) == (draw.clearcoatNormalParams.w == 0.0);
    return d;
}

// The last frame's position of a point in model coordinates
fn previousWorldPosition(d : PreviousDraw, modelPosition : vec3f) -> vec4f {
    var instance = mat4x4f(vec4f(1.0, 0.0, 0.0, 0.0), vec4f(0.0, 1.0, 0.0, 0.0), vec4f(0.0, 0.0, 1.0, 0.0), vec4f(0.0, 0.0, 0.0, 1.0));
    if (draw.instancing.y != 0u) {
        instance = d.instanceParent * previousMatrix(d.instancing.x + instanceId);
    }
    return instance * (d.modelMatrix * vec4f(d.modelScale.xyz * modelPosition, 1.0));
}

struct PreviousView {
    view : mat4x4f,
    projection : mat4x4f,
}

// The camera of this scene in the last frame (the current one if there is
// none)
fn previousView() -> PreviousView {
    let row = i32(scene.temporal.z);
    if (row < i32(textureDimensions(previousViews).y)) {
        let view = mat4x4f(
            textureLoad(previousViews, vec2i(0, row), 0),
            textureLoad(previousViews, vec2i(1, row), 0),
            textureLoad(previousViews, vec2i(2, row), 0),
            textureLoad(previousViews, vec2i(3, row), 0)
        );
        if (view[3].w == 1.0) {
            let projection = mat4x4f(
                textureLoad(previousViews, vec2i(4, row), 0),
                textureLoad(previousViews, vec2i(5, row), 0),
                textureLoad(previousViews, vec2i(6, row), 0),
                textureLoad(previousViews, vec2i(7, row), 0)
            );
            return PreviousView(view, projection);
        }
    }
    return PreviousView(scene.viewMatrix, scene.projectionMatrix);
}

struct MotionOutput {
    @builtin(position) position : vec4f,
    // this frame's and the last frame's clip space position, without jitter
    @location(0) current : vec4f,
    @location(1) previous : vec4f,
    // for see-through parts (see `fsMotion`)
    @location(2) uv : vec2f,
    @location(3) uv1 : vec2f,
    // for slicing (see `fsMotionClipped`)
    @location(4) worldPosition : vec3f,
}

fn motionOutput(worldPosition : vec4f, previousWorldPosition : vec4f, uv : vec2f, uv1 : vec2f) -> MotionOutput {
    let before = previousView();
    var out : MotionOutput;
    out.position = project(worldPosition);
    out.current = scene.projectionMatrix * (scene.viewMatrix * worldPosition);
    out.previous = before.projection * (before.view * previousWorldPosition);
    out.uv = uv;
    out.uv1 = uv1;
    out.worldPosition = worldPosition.xyz;
    return out;
}

@vertex
fn vsMotionMesh(original : VertexInput, @builtin(vertex_index) vertexIndex : u32, @builtin(instance_index) instanceIndex : u32) -> MotionOutput {
    useInstance(instanceIndex);
    let input = skin(vertexIndex, morph(vertexIndex, original));
    let worldPosition = getWorldPosition(input.position);
    var previousWorld = worldPosition;
    let d = previousDraw();
    if (d.valid) {
        let before = skinWithPrevious(vertexIndex, morphWithPrevious(vertexIndex, original, d.morphSkin), d.morphSkin.w, d.dualQuaternion);
        previousWorld = previousWorldPosition(d, before.position);
    }
    return motionOutput(worldPosition, previousWorld, input.uv, input.uv1);
}

// See `vsQuad`
@vertex
fn vsMotionQuad(input : VertexInput, @builtin(instance_index) instanceIndex : u32) -> MotionOutput {
    useInstance(instanceIndex);
    let index = u32(input.position.z);
    let worldPosition = getWorldPosition(draw.vertexPositions[index].xyz);
    var previousWorld = worldPosition;
    let d = previousDraw();
    if (d.valid) {
        previousWorld = previousWorldPosition(d, d.vertexPositions[index].xyz);
    }
    return motionOutput(worldPosition, previousWorld, input.position.xy, input.position.xy);
}

// See `vsTriangle`
@vertex
fn vsMotionTriangle(input : VertexInput, @builtin(instance_index) instanceIndex : u32) -> MotionOutput {
    useInstance(instanceIndex);
    let index = u32(input.position.x);
    let worldPosition = getWorldPosition(draw.vertexPositions[index].xyz);
    var previousWorld = worldPosition;
    let d = previousDraw();
    if (d.valid) {
        previousWorld = previousWorldPosition(d, d.vertexPositions[index].xyz);
    }
    return motionOutput(worldPosition, previousWorld, vec2f(0.0), vec2f(0.0));
}

// From the last frame's position to this frame's, in texture coordinates
fn motionVector(current : vec4f, previous : vec4f) -> vec2f {
    if (previous.w <= 0.0 || current.w <= 0.0) {
        return vec2f(0.0);
    }
    return (current.xy / current.w - previous.xy / previous.w) * vec2f(0.5, -0.5);
}

@fragment
fn fsMotion(input : MotionOutput) -> @location(0) vec4f {
    if ((draw.textureParams.w > 0.0 && materialAlpha(input.uv, input.uv1) < draw.textureParams.w) || clipped(input.worldPosition)) {
        discard;
    }
    return vec4f(motionVector(input.current, input.previous), 0.0, 0.0);
}

struct CappedMotionOutput {
    @location(0) motion : vec4f,
    @builtin(frag_depth) depth : f32,
}

// Cut surfaces move like the back faces they're drawn instead of (close
// enough)
@fragment
fn fsMotionClipped(input : MotionOutput) -> CappedMotionOutput {
    let slope = fwidth(input.position.z);
    if (clipped(input.worldPosition) || !findCap(input.worldPosition).found) {
        discard;
    }
    return CappedMotionOutput(vec4f(motionVector(input.current, input.previous), 0.0, 0.0), capDepth(input.position, slope));
}

// The background is infinitely far away, so only turning the camera moves
// it: where the direction through each corner of a triangle covering the
// whole render target was in the last frame (which is linear across the
// screen, so it can be interpolated)
struct MotionBackgroundOutput {
    @builtin(position) position : vec4f,
    @location(0) ndc : vec2f,
    @location(1) previous : vec4f,
}

@vertex
fn vsMotionBackground(@builtin(vertex_index) vertexIndex : u32) -> MotionBackgroundOutput {
    let ndc = vec2f(f32((vertexIndex << 1u) & 2u), f32(vertexIndex & 2u)) * 2.0 - 1.0;
    let p = scene.projectionMatrix;
    let viewDirection = vec3f((ndc.x + p[2][0]) / p[0][0], (ndc.y + p[2][1]) / p[1][1], -1.0);
    let v = scene.viewMatrix;
    // the inverse of the view rotation is its transpose
    let worldDirection = viewDirection * mat3x3f(v[0].xyz, v[1].xyz, v[2].xyz);
    let before = previousView();
    var out : MotionBackgroundOutput;
    out.position = vec4f(ndc, 0.0, 1.0);
    out.ndc = ndc;
    out.previous = before.projection * (before.view * vec4f(worldDirection, 0.0));
    return out;
}

@fragment
fn fsMotionBackground(input : MotionBackgroundOutput) -> @location(0) vec4f {
    if (scene.sceneProperties[1].w != kPerspectiveProjection || input.previous.w <= 0.0) {
        return vec4f(0.0);
    }
    return vec4f((input.ndc - input.previous.xy / input.previous.w) * vec2f(0.5, -0.5), 0.0, 0.0);
}

// FOG
//
// Fog media (see `Scene3d.fog`): each has an extinction coefficient at its
// origin, falling off exponentially with height along its up direction (not
// at all for even fog), and a single scattering albedo. Light scatters in it
// with a Henyey-Greenstein phase function. Without volumetric light, the light
// in the fog is the same everywhere: the average luminance of soft and
// environment lighting, plus directional lights (unshadowed), so the fog
// between two points has a closed form (`fogBetween`). With volumetric light,
// `csFroxelScatter` works out the light in a grid of cells filling the view
// (froxels) with every light and their shadows, `csFroxelIntegrate` adds it up
// front to back, and `fsFog` looks it up.

struct Fog {
    origin_density : vec4f,
    albedo_falloff : vec4f,
    up : vec4f,
}

const kFogAnisotropy = 0.6;
// how far away the background is
const kFogSkyDistance = 100000.0;
// how much thicker than at its origin height fog can get below it (e^8)
const kFogMaxExponent = 8.0;

fn fogPhase(cosTheta : f32) -> f32 {
    let g = kFogAnisotropy;
    let g2 = g * g;
    return (1.0 - g2) / (4.0 * kPi * pow(max(1.0 + g2 - 2.0 * g * cosTheta, 1.0e-4), 1.5));
}

fn fogCount() -> u32 {
    return u32(scene.fogParameters.x);
}

// The extinction coefficient (w) and scattering coefficient (rgb) at a point
fn fogDensity(position : vec3f) -> vec4f {
    var result = vec4f(0.0);
    for (var i = 0u; i < fogCount(); i++) {
        let f = fogAt(i);
        let falloff = f.albedo_falloff.w;
        let h = dot(f.up.xyz, position - f.origin_density.xyz);
        let sigma = f.origin_density.w * exp(min(-falloff * h, kFogMaxExponent));
        result += vec4f(f.albedo_falloff.rgb * sigma, sigma);
    }
    return result;
}

// A fog medium from `scene.fogs`, selected with a switch over constant
// indices: a dynamic index into a uniform array inside a loop makes Safari's
// shader compiler emit hundreds of nested bounds clamps, exceeding Metal's
// 256 bracket-nesting limit.
fn fogAt(index : u32) -> Fog {
    let fogs = scene.fogs;
    switch index {
        case 0u: { return fogs[0]; }
        case 1u: { return fogs[1]; }
        case 2u: { return fogs[2]; }
        default: { return fogs[3]; }
    }
}

// The optical depth (w), and the same weighted by albedo (rgb), of the fog
// on the straight line from a to b
fn fogOpticalDepth(a : vec3f, b : vec3f) -> vec4f {
    let len = length(b - a);
    var result = vec4f(0.0);
    for (var i = 0u; i < fogCount(); i++) {
        let f = fogAt(i);
        let falloff = f.albedo_falloff.w;
        var depth = f.origin_density.w * len;
        if (falloff > 0.0) {
            let lowest = -kFogMaxExponent / falloff;
            let ha = max(dot(f.up.xyz, a - f.origin_density.xyz), lowest);
            let hb = max(dot(f.up.xyz, b - f.origin_density.xyz), lowest);
            let x = falloff * (hb - ha);
            // the average of exp(-falloff * h) along the line
            var average = exp(-falloff * ha);
            if (abs(x) > 1.0e-4) {
                average *= (1.0 - exp(-x)) / x;
            }
            depth *= average;
        }
        result += vec4f(f.albedo_falloff.rgb * depth, depth);
    }
    return result;
}

// The light that scatters towards the camera per unit of scattering, looking
// in the direction `view`, without shadows (or with volumetric light, just
// the soft and environment lighting): soft and environment lighting
// scatter evenly (their average luminance), directional lights with the phase
// function
fn fogLight(view : vec3f, withDirectional : bool) -> vec3f {
    var radiance = vec3f(0.0);
    for (var i = 0u; i < scene.lightRange.y; i++) {
        let light = lights[scene.lightRange.x + i];
        let lightType = light.xyz_type.w;
        if (lightType == kSoftLighting) {
            radiance += 0.5 * (1.0 + light.rgb_parameter.a) * light.rgb_parameter.rgb;
        } else if (withDirectional && lightType == kDirectionalLight) {
            radiance += light.rgb_parameter.rgb * fogPhase(dot(light.xyz_type.xyz, view));
        }
    }
    if (scene.environment.x != 0.0) {
        /// the average irradiance over all directions is pi times the average
        // luminance; six axis directions, unrolled (a loop over a constant
        // array indexed by the loop variable hits the same Metal nesting limit)
        var irradiance = vec3f(0.0);
        irradiance += skyLight(textureSampleLevel(irradianceMap, environmentSampler, vec3f( 1.0,  0.0,  0.0), 0.0).rgb);
        irradiance += skyLight(textureSampleLevel(irradianceMap, environmentSampler, vec3f(-1.0,  0.0,  0.0), 0.0).rgb);
        irradiance += skyLight(textureSampleLevel(irradianceMap, environmentSampler, vec3f( 0.0,  1.0,  0.0), 0.0).rgb);
        irradiance += skyLight(textureSampleLevel(irradianceMap, environmentSampler, vec3f( 0.0, -1.0,  0.0), 0.0).rgb);
        irradiance += skyLight(textureSampleLevel(irradianceMap, environmentSampler, vec3f( 0.0,  0.0,  1.0), 0.0).rgb);
        irradiance += skyLight(textureSampleLevel(irradianceMap, environmentSampler, vec3f( 0.0,  0.0, -1.0), 0.0).rgb);
        radiance += irradiance * (scene.environment.y / (6.0 * kPi));
    }
    return radiance;
}

struct FogSegment {
    // the light scattered towards the camera (linear, like lit colors before
    // `sceneOutput`), and how much of what's behind gets through
    inScattered : vec3f,
    transmittance : f32,
}

// The fog on the line from a (nearer the camera) to b
fn fogBetween(a : vec3f, b : vec3f) -> FogSegment {
    if (fogCount() == 0u || distance(a, b) <= 0.0) {
        return FogSegment(vec3f(0.0), 1.0);
    }
    let depth = fogOpticalDepth(a, b);
    if (depth.w <= 0.0) {
        return FogSegment(vec3f(0.0), 1.0);
    }
    let transmittance = exp(-depth.w);
    let albedo = depth.rgb / depth.w;
    let view = normalize(b - a);
    return FogSegment(albedo * fogLight(view, true) * (1.0 - transmittance), transmittance);
}

// Where the line of sight to a point starts: the camera, or for orthographic
// projections, the point on the camera's plane in front of it
fn fogEye(position : vec3f) -> vec3f {
    let sceneProperties = scene.sceneProperties;
    if (sceneProperties[1].w == kPerspectiveProjection) {
        return sceneProperties[1].xyz;
    }
    let viewDepth = -(scene.viewMatrix * vec4f(position, 1.0)).z;
    return position + sceneProperties[1].xyz * viewDepth;
}

// Fog in front of a transparent surface (or a particle), on a premultiplied
// color in output units (see `sceneOutput`)
fn foggedOutput(output : FragmentOutput, position : vec3f) -> FragmentOutput {
    if (fogCount() == 0u) {
        return output;
    }
    let segment = fogBetween(fogEye(position), position);
    let alpha = output.color.a;
    let referenceWhite = scene.sceneProperties[2].rgb;
    let color = output.color.rgb * segment.transmittance + segment.inScattered / referenceWhite * alpha;
    let weight = output.toneMapWeight.r * segment.transmittance + alpha * (1.0 - segment.transmittance);
    return FragmentOutput(vec4f(color, alpha), vec4f(weight, output.toneMapWeight.gba));
}

// The same on a premultiplied linear color (for particles)
fn foggedColor(color : vec4f, position : vec3f) -> vec4f {
    if (fogCount() == 0u) {
        return color;
    }
    let segment = fogBetween(fogEye(position), position);
    return vec4f(color.rgb * segment.transmittance + segment.inScattered * color.a, color.a);
}

// Back from the view space depth of WebGPU (reversed: 1 near, 0 at the far
// plane) to the position in view space, for a pixel at normalized device
// coordinates `ndc`; for the background (depth 0) the point in that direction
// `kFogSkyDistance` away. Also returns where its line of sight starts.
struct ViewRay {
    origin : vec3f,
    target_ : vec3f,
}

fn viewRay(ndc : vec2f, depth : f32) -> ViewRay {
    let m = scene.projectionMatrix;
    let perspective = scene.sceneProperties[1].w == kPerspectiveProjection;
    var z = -kFogSkyDistance;
    if (depth > 0.0) {
        let ndcZ = 1.0 - 2.0 * depth;
        let denominator = ndcZ * m[2][3] - m[2][2];
        if (abs(denominator) > 1.0e-12) {
            z = (m[3][2] - ndcZ * m[3][3]) / denominator;
        }
    }
    if (perspective) {
        if (depth <= 0.0) {
            let direction = normalize(vec3f(ndc.x / m[0][0], ndc.y / m[1][1], -1.0));
            return ViewRay(vec3f(0.0), direction * kFogSkyDistance);
        }
        return ViewRay(vec3f(0.0), vec3f(ndc.x * -z / m[0][0], ndc.y * -z / m[1][1], z));
    }
    let xy = vec2f((ndc.x - m[3][0]) / m[0][0], (ndc.y - m[3][1]) / m[1][1]);
    return ViewRay(vec3f(xy, 0.0), vec3f(xy, z));
}

fn viewToWorld(position : vec3f) -> vec3f {
    let v = scene.viewMatrix;
    let rotation = mat3x3f(v[0].xyz, v[1].xyz, v[2].xyz);
    return transpose(rotation) * (position - v[3].xyz);
}

// VOLUMETRIC LIGHT

@group(1) @binding(40) var fogDepth : texture_depth_2d;
@group(1) @binding(41) var fogDepthMultisampled : texture_depth_multisampled_2d;
@group(1) @binding(42) var froxels : texture_2d_array<f32>;
@group(1) @binding(43) var froxelSampler : sampler;
@group(1) @binding(44) var froxelScatterOutput : texture_storage_2d_array<rgba16float, write>;
@group(1) @binding(45) var froxelScatter : texture_2d_array<f32>;
@group(1) @binding(46) var froxelIntegratedOutput : texture_storage_2d_array<rgba16float, write>;

// Temporal smoothing: each frame lights the froxels at a different depth
// within them and blends that into what the previous frame had there
// (reprojected with its view and projection, kept in `fogHistory`). Off with
// fog in several sub-scenes, which would mix up their histories.
struct FogHistory {
    view : mat4x4f,
    projection : mat4x4f,
    // frames so far
    frame : vec4u,
}

@group(1) @binding(47) var<storage, read_write> fogHistory : FogHistory;
@group(1) @binding(48) var froxelHistory : texture_2d_array<f32>;

override froxelTemporal : bool = true;

// how much of each new frame goes into the froxels
const kFroxelBlend = 0.05;

fn interleavedGradientNoise(p : vec2f) -> f32 {
    return fract(52.9829189 * fract(dot(p, vec2f(0.06711056, 0.00583715))));
}

// The previous frame's froxels at a point (a negative alpha if it wasn't in
// view then)
fn froxelHistoryAt(position : vec3f) -> vec4f {
    let view = fogHistory.view * vec4f(position, 1.0);
    let clip = fogHistory.projection * view;
    let depth = -view.z;
    let range = volumetricRange();
    if (clip.w <= 0.0 || depth < 0.0 || depth > range) {
        return vec4f(-1.0);
    }
    let ndc = clip.xy / clip.w;
    if (any(abs(ndc) > vec2f(1.0))) {
        return vec4f(-1.0);
    }
    let uv = vec2f(ndc.x * 0.5 + 0.5, 0.5 - ndc.y * 0.5);
    let slices = f32(froxelSlices());
    // layer i is at the middle of slice i, t = (i + 0.5) / slices
    let layer = clamp(sqrt(depth / range) * slices - 0.5, 0.0, slices - 1.0);
    let l0 = floor(layer);
    let a = textureSampleLevel(froxelHistory, froxelSampler, uv, i32(l0), 0.0);
    let b = textureSampleLevel(froxelHistory, froxelSampler, uv, i32(min(l0 + 1.0, slices - 1.0)), 0.0);
    return mix(a, b, layer - l0);
}

@compute @workgroup_size(1, 1, 1)
fn csFroxelRemember() {
    fogHistory.view = scene.viewMatrix;
    fogHistory.projection = scene.projectionMatrix;
    fogHistory.frame.x += 1u;
}

fn volumetricRange() -> f32 {
    return scene.fogParameters.y;
}

fn froxelSlices() -> u32 {
    return u32(scene.fogParameters.z);
}

// Slices get deeper with distance: slice coordinate t (0 to 1) is at view
// depth range * t^2
fn froxelDepth(t : f32) -> f32 {
    return volumetricRange() * t * t;
}

fn froxelRay(cell : vec2f, gridSize : vec2f, viewDepth : f32) -> ViewRay {
    let uv = cell / gridSize;
    let ndc = vec2f(uv.x * 2.0 - 1.0, 1.0 - uv.y * 2.0);
    let m = scene.projectionMatrix;
    if (scene.sceneProperties[1].w == kPerspectiveProjection) {
        return ViewRay(vec3f(0.0), vec3f(ndc.x * viewDepth / m[0][0], ndc.y * viewDepth / m[1][1], -viewDepth));
    }
    let xy = vec2f((ndc.x - m[3][0]) / m[0][0], (ndc.y - m[3][1]) / m[1][1]);
    return ViewRay(vec3f(xy, 0.0), vec3f(xy, -viewDepth));
}

// The light scattering towards the camera per meter (rgb, in output units)
// and the extinction coefficient (w) in the middle of each froxel
@compute @workgroup_size(8, 8, 1)
fn csFroxelScatter(@builtin(global_invocation_id) id : vec3u) {
    let size = textureDimensions(froxelScatterOutput);
    let slices = froxelSlices();
    if (id.x >= size.x || id.y >= size.y || id.z >= slices) {
        return;
    }
    var jitter = 0.5;
    if (froxelTemporal) {
        let noise = interleavedGradientNoise(vec2f(id.xy) + vec2f(7.0, 13.0) * f32(id.z));
        jitter = fract(noise + 0.618034 * f32(fogHistory.frame.x % 1024u));
    }
    let t = (f32(id.z) + jitter) / f32(slices);
    let ray = froxelRay(vec2f(id.xy) + 0.5, vec2f(size), froxelDepth(t));
    let position = viewToWorld(ray.target_);
    let view = normalize(position - viewToWorld(ray.origin));
    let density = fogDensity(position);
    var scattered = vec3f(0.0);
    if (density.w > 0.0) {
        var light = fogLight(view, false);
        for (var i = 0u; i < scene.lightRange.y; i++) {
            let l = lights[scene.lightRange.x + i];
            let lightType = l.xyz_type.w;
            if (lightType == kSoftLighting || lightType == kDisabledLight) {
                continue;
            }
            let toLight = getDirectionToLightAndNormalIlluminance(l, position);
            if (all(toLight.normalIlluminance == vec3f(0.0))) {
                continue;
            }
            let shadow = lightShadow(i, position, toLight.directionToLight);
            light += toLight.normalIlluminance * (fogPhase(dot(toLight.directionToLight, view)) * shadow);
        }
        scattered = min(density.rgb * light / scene.sceneProperties[2].rgb, vec3f(60000.0));
    }
    var result = vec4f(scattered, density.w);
    if (froxelTemporal && fogHistory.frame.x > 0u) {
        let center = viewToWorld(froxelRay(vec2f(id.xy) + 0.5, vec2f(size), froxelDepth((f32(id.z) + 0.5) / f32(slices))).target_);
        let previous = froxelHistoryAt(center);
        // (a new history texture is all zeros)
        if (previous.a >= 0.0 && !(previous.a == 0.0 && density.w > 0.0)) {
            result = mix(previous, result, kFroxelBlend);
        }
    }
    textureStore(froxelScatterOutput, id.xy, id.z, result);
}

// Adds up the froxels of each column front to back: layer i holds the light
// scattered towards the camera (rgb) and the transmittance (a) from the
// camera to the far side of slice i
@compute @workgroup_size(8, 8, 1)
fn csFroxelIntegrate(@builtin(global_invocation_id) id : vec3u) {
    let size = textureDimensions(froxelIntegratedOutput);
    if (id.x >= size.x || id.y >= size.y) {
        return;
    }
    let slices = froxelSlices();
    // how much longer the line of sight through a slice is than its depth
    let ray = froxelRay(vec2f(id.xy) + 0.5, vec2f(size), 1.0);
    let stretch = length(ray.target_ - ray.origin);
    var inScattered = vec3f(0.0);
    var transmittance = 1.0;
    var near = 0.0;
    for (var i = 0u; i < slices; i++) {
        let far = froxelDepth(f32(i + 1u) / f32(slices));
        let len = (far - near) * stretch;
        near = far;
        let cell = textureLoad(froxelScatter, id.xy, i, 0);
        let sigma = cell.w;
        // the light scattered in the slice, dimmed by the fog in it in front
        // of where it scatters (energy conserving, Hillaire 2015)
        var contribution = cell.rgb * len;
        let sliceTransmittance = exp(-sigma * len);
        if (sigma > 1.0e-6) {
            contribution = cell.rgb * ((1.0 - sliceTransmittance) / sigma);
        }
        inScattered += transmittance * contribution;
        transmittance *= sliceTransmittance;
        textureStore(froxelIntegratedOutput, id.xy, i, vec4f(min(inScattered, vec3f(60000.0)), transmittance));
    }
}

// The integrated froxels at a pixel (uv) and view depth (at most the range)
fn froxelLookup(uv : vec2f, viewDepth : f32) -> vec4f {
    let slices = f32(froxelSlices());
    let t = sqrt(clamp(viewDepth / volumetricRange(), 0.0, 1.0));
    // layer i is at the far side of slice i, t = (i + 1) / slices
    let f = t * slices - 1.0;
    let i0 = floor(f);
    let w = f - i0;
    var before = vec4f(0.0, 0.0, 0.0, 1.0);
    if (i0 >= 0.0) {
        before = textureSampleLevel(froxels, froxelSampler, uv, i32(i0), 0.0);
    }
    let after = textureSampleLevel(froxels, froxelSampler, uv, i32(min(i0 + 1.0, slices - 1.0)), 0.0);
    return mix(before, after, w);
}

struct FogOutput {
    @location(0) color : vec4f,
    @location(1) toneMapWeight : vec4f,
}

// The fog from `eye` to `target_` (at `viewDepth` in front of the camera)
// on the line of sight through `uv`: the in-scattered light relative to the
// reference white, and the transmittance
fn fogTowards(uv : vec2f, eye : vec3f, target_ : vec3f, viewDepth : f32) -> vec4f {
    let referenceWhite = scene.sceneProperties[2].rgb;
    var inScattered = vec3f(0.0);
    var transmittance = 1.0;
    let range = volumetricRange();
    if (range > 0.0) {
        let froxel = froxelLookup(uv, min(viewDepth, range));
        inScattered = froxel.rgb;
        transmittance = froxel.a;
        if (viewDepth > range) {
            // beyond the froxels, fog without volumetric light
            let start = mix(eye, target_, range / viewDepth);
            let rest = fogBetween(start, target_);
            inScattered += transmittance * rest.inScattered / referenceWhite;
            transmittance *= rest.transmittance;
        }
    } else {
        let segment = fogBetween(eye, target_);
        inScattered = segment.inScattered / referenceWhite;
        transmittance = segment.transmittance;
    }
    return vec4f(inScattered, transmittance);
}

// Fog over what's been drawn (opaque and transmissive objects and the
// background), blended as color * transmittance + in-scattered light
fn fogPixel(position : vec2f, depth : f32) -> FogOutput {
    let size = scene.viewport.xy;
    let uv = position / size;
    let ndc = vec2f(uv.x * 2.0 - 1.0, 1.0 - uv.y * 2.0);
    let ray = viewRay(ndc, depth);
    let fog = fogTowards(uv, viewToWorld(ray.origin), viewToWorld(ray.target_), -ray.target_.z);
    return FogOutput(fog, vec4f(1.0 - fog.a, 0.0, 0.0, fog.a));
}

@vertex
fn vsFog(@builtin(vertex_index) vertexIndex : u32) -> @builtin(position) vec4f {
    // a triangle covering the whole render target
    let corner = vec2f(f32((vertexIndex << 1u) & 2u), f32(vertexIndex & 2u));
    return vec4f(corner * 2.0 - 1.0, 0.0, 1.0);
}

@fragment
fn fsFog(@builtin(position) position : vec4f) -> FogOutput {
    return fogPixel(position.xy, textureLoad(fogDepth, vec2i(position.xy), 0));
}

@fragment
fn fsFogMultisampled(@builtin(position) position : vec4f, @builtin(sample_index) sampleIndex : u32) -> FogOutput {
    return fogPixel(position.xy, textureLoad(fogDepthMultisampled, vec2i(position.xy), i32(sampleIndex)));
}

// CLOUDS
//
// A layer of clouds (see `Scene3d.clouds`) between two heights above a
// curved ground (a planet the size of the Earth around the clouds' origin),
// marched by `csCloudMarch` at half resolution into the canvas's cloud
// texture: the light scattered towards the camera and how much of what's
// behind gets through, and how far away the clouds are, blended with the
// previous frame (reprojected with that distance) since each frame starts its
// samples at a different offset. `fsClouds` then draws them over the
// background and anything further away than they are. Their shapes come from
// tiling noise textures (`Shaders.cloudNoiseSource`): a weather map of where
// clouds are, the shape noise (Perlin-Worley, then Worley at three
// frequencies) and detail noise eroding their edges (as in Schneider, "The
// real-time volumetric cloudscapes of Horizon Zero Dawn"). They are lit by the
// scene's directional lights, with the light reaching each sample marched
// towards the light and multiple scattering approximated by octaves of
// weaker, wider scattering (Wrenninge), and by its soft and environment
// lighting from above and below.

struct Clouds {
    // a point on the ground and the coverage
    origin_coverage : vec4f,
    // the up direction and the altitude of the cloud base
    up_altitude : vec4f,
    // how far the wind has moved the clouds, and the time in seconds
    wind_time : vec4f,
    // thickness, extinction coefficient (per meter) of the densest clouds,
    // unused, 1 if there are clouds
    parameters : vec4f,
}

const kCloudPlanetRadius = 6360.0e3;
// how far away clouds are marched, and fade out by (into the background)
const kCloudMaxDistance = 120000.0;
const kCloudFadeDistance = 40000.0;
// meters per tile of each noise texture
const kCloudShapeScale = 4500.0;
const kCloudDetailScale = 700.0;
const kCloudWeatherScale = 36000.0;
// how much light diffuses through clouds (per steradian, about the cosine
// of the sun's angle over pi)
const kCloudDiffusion = 0.12;
// the distance given to pixels without clouds
const kCloudNone = 1.0e9;

@group(1) @binding(50) var cloudShape : texture_3d<f32>;
@group(1) @binding(51) var cloudDetail : texture_3d<f32>;
@group(1) @binding(52) var cloudWeather : texture_2d<f32>;
@group(1) @binding(53) var cloudNoiseSampler : sampler;
@group(1) @binding(54) var cloudOutput : texture_storage_2d<rgba16float, write>;
@group(1) @binding(55) var cloudDistanceOutput : texture_storage_2d<r32float, write>;
@group(1) @binding(56) var cloudHistoryTexture : texture_2d<f32>;
@group(1) @binding(57) var cloudDistanceHistory : texture_2d<f32>;
@group(1) @binding(58) var<storage, read_write> cloudHistory : FogHistory;
@group(1) @binding(59) var cloudSampler : sampler;

// The shadows of the clouds of one scene (the first with clouds), for its
// first directional light: how much of the light gets through the clouds
// above each point of a grid on the plane of their base, centered where the
// camera would see the light through it, written each frame by
// `csCloudShadows` and looked up along the light by `cloudShadow`
struct CloudShadows {
    // the middle of the grid, and how far across it is
    center_extent : vec4f,
    // the directions of its rows and columns, the scene slot it's for and
    // the light's index
    u_slot : vec4f,
    v_light : vec4f,
    values : array<f32>,
}

const kCloudShadowSize = 512u;
const kCloudShadowExtent = 48000.0;

@group(0) @binding(11) var<storage, read> cloudShadows : CloudShadows;
@group(1) @binding(64) var<storage, read_write> cloudShadowOutput : CloudShadows;

@group(1) @binding(60) var cloudDepth : texture_depth_2d;
@group(1) @binding(61) var cloudDepthMultisampled : texture_depth_multisampled_2d;
@group(1) @binding(62) var cloudTexture : texture_2d<f32>;
@group(1) @binding(63) var cloudDistanceTexture : texture_2d<f32>;

override cloudTemporal : bool = true;

// how much of each new frame goes into the clouds
const kCloudBlend = 0.1;

fn cloudRemap(x : f32, low : f32, high : f32) -> f32 {
    return (x - low) / (high - low);
}

fn cloudUp() -> vec3f {
    return scene.clouds.up_altitude.xyz;
}

// Two directions along the ground
fn cloudTangents() -> mat2x3f {
    let up = cloudUp();
    var other = vec3f(1.0, 0.0, 0.0);
    if (abs(up.x) > 0.9) {
        other = vec3f(0.0, 1.0, 0.0);
    }
    let tangent = normalize(cross(other, up));
    return mat2x3f(tangent, cross(up, tangent));
}

// The height above the curved ground of a point relative to the clouds'
// origin: |q - center| - R with the center R below the origin, written so as
// not to lose precision to the size of the planet
fn cloudHeight(q : vec3f) -> f32 {
    let r = kCloudPlanetRadius;
    let excess = dot(q, q) + 2.0 * r * dot(q, cloudUp());
    return excess / (length(q + cloudUp() * r) + r);
}

// Where a ray from a point at `height` (with `b` the dot product of the ray
// and the point relative to the planet's center) is at `level` above the
// ground, nearest first; (-1, -1) if it never is
fn cloudSphere(height : f32, b : f32, level : f32) -> vec2f {
    let c = (height - level) * (2.0 * kCloudPlanetRadius + height + level);
    let discriminant = b * b - c;
    if (discriminant < 0.0) {
        return vec2f(-1.0);
    }
    let s = sqrt(discriminant);
    // the stable way round, since b can be as large as the planet
    let q = -(b + select(-s, s, b >= 0.0));
    if (q == 0.0) {
        return vec2f(0.0);
    }
    let t0 = q;
    let t1 = c / q;
    return vec2f(min(t0, t1), max(t0, t1));
}

// The part of a ray (from `q` relative to the clouds' origin) inside the
// layer: from x to y, empty if y <= x
fn cloudSegment(q : vec3f, direction : vec3f) -> vec2f {
    let base = scene.clouds.up_altitude.w;
    let top = base + scene.clouds.parameters.x;
    let height = cloudHeight(q);
    let b = dot(q, direction) + kCloudPlanetRadius * dot(cloudUp(), direction);
    let ground = cloudSphere(height, b, 0.0);
    var groundDistance = kCloudNone;
    if (height > 0.0 && ground.x > 0.0) {
        groundDistance = ground.x;
    }
    let lower = cloudSphere(height, b, base);
    let upper = cloudSphere(height, b, top);
    var segment = vec2f(0.0, -1.0);
    if (height < base) {
        // below the clouds: in through the base, out through the top
        segment = vec2f(lower.y, upper.y);
    } else if (height <= top) {
        // inside them: out through the top, or the base going down
        var end = upper.y;
        if (lower.x > 0.0) {
            end = min(end, lower.x);
        }
        segment = vec2f(0.0, end);
    } else if (upper.x > 0.0) {
        // above them: in through the top, out through the base or the top
        var end = upper.y;
        if (lower.x > 0.0) {
            end = lower.x;
        }
        segment = vec2f(upper.x, end);
    }
    segment.y = min(min(segment.y, groundDistance), segment.x + kCloudMaxDistance);
    return segment;
}

// How dense the clouds are (0 to 1) at a point relative to their origin, at a
// height above the ground; without the detail noise for the light reaching
// samples
fn cloudDensity(q : vec3f, height : f32, detail : bool) -> f32 {
    let fraction = (height - scene.clouds.up_altitude.w) / scene.clouds.parameters.x;
    if (fraction < 0.0 || fraction > 1.0) {
        return 0.0;
    }
    let tangents = cloudTangents();
    let windTime = scene.clouds.wind_time;
    let moved = q - windTime.xyz;
    let horizontal = vec2f(dot(moved, tangents[0]), dot(moved, tangents[1]));
    let weather = textureSampleLevel(cloudWeather, cloudNoiseSampler, horizontal / kCloudWeatherScale, 0.0);
    let coverage = scene.clouds.origin_coverage.w;
    // how much cloud there is here: where the weather map is above a
    // threshold (lower the more coverage), ramping up to full clouds, so that
    // the coverage decides how many clouds there are more than how thick they
    // are (a little more than the coverage, as their edges get eroded)
    let local = saturate((weather.r - (1.0 - 1.15 * coverage)) / 0.15);
    if (local <= 0.0) {
        return 0.0;
    }
    // rounded at the bottom, taller where there's more cloud
    let top = mix(0.3, 1.0, saturate(local * (0.5 + weather.g)));
    let profile = saturate(fraction / 0.1) * saturate((top - fraction) / (0.6 * top));
    if (profile <= 0.0) {
        return 0.0;
    }
    // the shapes rise slowly, so they change over time
    let shapePosition = vec3f(horizontal, height - 3.0 * windTime.w) / kCloudShapeScale;
    let shape = textureSampleLevel(cloudShape, cloudNoiseSampler, shapePosition, 0.0);
    let worley = shape.g * 0.625 + shape.b * 0.25 + shape.a * 0.125;
    let base = saturate(cloudRemap(shape.r, worley - 1.0, 1.0));
    // the shape noise is eroded more where there's less cloud, and always a
    // little unless it's overcast, so that clouds are rounded heaps rather
    // than slabs
    let threshold = 0.6 * (1.0 - local) + 0.8 * (1.0 - coverage);
    var density = saturate(cloudRemap(base * profile, threshold, 1.0)) * local;
    if (!detail || density <= 0.0) {
        return density;
    }
    let detailPosition = vec3f(horizontal, height - 8.0 * windTime.w) / kCloudDetailScale;
    let detailNoise = textureSampleLevel(cloudDetail, cloudNoiseSampler, detailPosition, 0.0);
    let fine = detailNoise.r * 0.625 + detailNoise.g * 0.25 + detailNoise.b * 0.125;
    // wispy at the bottom, billowing further up
    let erosion = mix(fine, 1.0 - fine, saturate(fraction * 5.0));
    return saturate(cloudRemap(density, erosion * 0.4, 1.0));
}

fn cloudPhase(cosTheta : f32, g : f32) -> f32 {
    let g2 = g * g;
    return (1.0 - g2) / (4.0 * kPi * pow(max(1.0 + g2 - 2.0 * g * cosTheta, 1.0e-4), 1.5));
}

// Forward scattering with some back scattering, for silver linings and lit
// cloud sides
fn cloudDualPhase(cosTheta : f32, scale : f32) -> f32 {
    return mix(cloudPhase(cosTheta, 0.8 * scale), cloudPhase(cosTheta, -0.3 * scale), 0.3);
}

// The optical depth of the clouds from a point towards a light, in growing
// steps
fn cloudOpticalDepthTowards(q : vec3f, towardsLight : vec3f) -> f32 {
    let extinction = scene.clouds.parameters.y;
    let thickness = scene.clouds.parameters.x;
    var depth = 0.0;
    var travelled = 0.0;
    var stepLength = 0.03 * thickness;
    for (var i = 0; i < 6; i++) {
        let p = q + towardsLight * (travelled + 0.5 * stepLength);
        depth += cloudDensity(p, cloudHeight(p), i < 2) * stepLength;
        travelled += stepLength;
        stepLength *= 1.8;
    }
    return depth * extinction;
}

// The light at a point in the clouds that scatters towards the camera per
// unit of scattering, looking along `view`
fn cloudLight(q : vec3f, height : f32, view : vec3f) -> vec3f {
    let fraction = saturate((height - scene.clouds.up_altitude.w) / scene.clouds.parameters.x);
    let up = cloudUp();
    // soft and environment lighting from above and below, darker deeper down
    var above = vec3f(0.0);
    var below = vec3f(0.0);
    var radiance = vec3f(0.0);
    for (var i = 0u; i < scene.lightRange.y; i++) {
        let light = lights[scene.lightRange.x + i];
        let lightType = light.xyz_type.w;
        if (lightType == kSoftLighting) {
            let alignment = dot(light.xyz_type.xyz, up);
            let aboveLuminance = light.rgb_parameter.rgb;
            let belowLuminance = light.rgb_parameter.a * aboveLuminance;
            above += mix(belowLuminance, aboveLuminance, 0.5 + 0.5 * alignment);
            below += mix(belowLuminance, aboveLuminance, 0.5 - 0.5 * alignment);
        } else if (lightType == kDirectionalLight) {
            let towardsLight = light.xyz_type.xyz;
            let depth = cloudOpticalDepthTowards(q, towardsLight);
            let cosTheta = dot(towardsLight, view);
            // multiple scattering: octaves of light that gets through more
            // easily and scatters more evenly
            var scattered = 0.0;
            var amount = 1.0;
            var reach = 1.0;
            var spread = 1.0;
            for (var octave = 0; octave < 4; octave++) {
                scattered += amount * cloudDualPhase(cosTheta, spread) * exp(-depth * reach);
                amount *= 0.95;
                reach *= 0.45;
                spread *= 0.5;
            }
            // and light diffusing through thick clouds, which falls off much
            // more slowly than exponentially (as 1 / (1 + 3/4 (1 - g) depth)
            // for diffusion, with g = 0.85), so that cloud bases and overcast
            // skies are grey rather than black; near the surface, the octaves
            // already have it
            scattered += kCloudDiffusion * max(1.0 / (1.0 + 0.11 * depth) - exp(-0.25 * depth), 0.0);
            radiance += light.rgb_parameter.rgb * scattered;
        }
    }
    if (scene.environment.x != 0.0) {
        let rotation = environmentRotation();
        let scale = scene.environment.y / kPi;
        above += textureSampleLevel(irradianceMap, environmentSampler, rotation * up, 0.0).rgb * scale;
        below += textureSampleLevel(irradianceMap, environmentSampler, rotation * -up, 0.0).rgb * scale;
    }
    let ambient = 0.5 * (above * mix(0.3, 1.0, fraction) + below * mix(0.6, 0.2, fraction));
    return radiance + ambient;
}

struct CloudSample {
    // in-scattered light relative to the reference white, and transmittance
    color : vec4f,
    // how far away the clouds are along the ray (kCloudNone without any)
    distance : f32,
}

// The clouds along a ray from `eye` (in world coordinates), with the first
// sample `jitter` (0 to 1) of a step along
fn marchClouds(eye : vec3f, direction : vec3f, jitter : f32) -> CloudSample {
    let q0 = eye - scene.clouds.origin_coverage.xyz;
    let segment = cloudSegment(q0, direction);
    if (segment.y <= segment.x) {
        return CloudSample(vec4f(0.0, 0.0, 0.0, 1.0), kCloudNone);
    }
    let thickness = scene.clouds.parameters.x;
    let extinction = scene.clouds.parameters.y;
    let span = segment.y - segment.x;
    let steps = i32(clamp(span / (thickness / 32.0), 32.0, 96.0));
    let stepLength = span / f32(steps);
    var transmittance = 1.0;
    var inScattered = vec3f(0.0);
    var weightedDistance = 0.0;
    var totalWeight = 0.0;
    for (var i = 0; i < steps; i++) {
        let t = segment.x + (f32(i) + jitter) * stepLength;
        let q = q0 + direction * t;
        let height = cloudHeight(q);
        if (cloudDensity(q, height, false) <= 0.0) {
            continue;
        }
        let density = cloudDensity(q, height, true);
        if (density <= 0.002) {
            continue;
        }
        let sigma = density * extinction;
        let stepTransmittance = exp(-sigma * stepLength);
        // the light scattered in over the step, integrated exactly for a
        // constant light and density (Hillaire); clouds hardly absorb
        let absorbed = transmittance * (1.0 - stepTransmittance);
        inScattered += absorbed * cloudLight(q, height, direction);
        weightedDistance += absorbed * t;
        totalWeight += absorbed;
        transmittance *= stepTransmittance;
        if (transmittance < 0.01) {
            break;
        }
    }
    if (totalWeight <= 0.0) {
        return CloudSample(vec4f(0.0, 0.0, 0.0, 1.0), kCloudNone);
    }
    let away = weightedDistance / totalWeight;
    // distant clouds fade into the background
    let fade = exp(-(away * away) / (kCloudFadeDistance * kCloudFadeDistance));
    let referenceWhite = scene.sceneProperties[2].rgb;
    let color = min(inScattered * fade / referenceWhite, vec3f(60000.0));
    return CloudSample(vec4f(color, 1.0 - (1.0 - transmittance) * fade), away);
}

@compute @workgroup_size(8, 8, 1)
fn csCloudMarch(@builtin(global_invocation_id) id : vec3u) {
    let size = textureDimensions(cloudOutput);
    if (id.x >= size.x || id.y >= size.y) {
        return;
    }
    let uv = (vec2f(id.xy) + 0.5) / vec2f(size);
    let ndc = vec2f(uv.x * 2.0 - 1.0, 1.0 - uv.y * 2.0);
    let ray = viewRay(ndc, 0.0);
    let eye = viewToWorld(ray.origin);
    let direction = normalize(viewToWorld(ray.target_) - eye);
    var frame = 0u;
    if (cloudTemporal) {
        frame = cloudHistory.frame.x;
    }
    let jitter = fract(interleavedGradientNoise(vec2f(id.xy)) + 0.618034 * f32(frame % 1024u));
    let current = marchClouds(eye, direction, jitter);
    var color = current.color;
    var away = current.distance;
    if (cloudTemporal && frame > 0u) {
        // where this pixel's clouds were in the previous frame
        var reprojected = away;
        if (reprojected >= kCloudNone) {
            reprojected = kCloudMaxDistance;
        }
        let world = eye + direction * reprojected;
        let clip = cloudHistory.projection * (cloudHistory.view * vec4f(world, 1.0));
        if (clip.w > 0.0) {
            let previousNdc = clip.xy / clip.w;
            if (all(abs(previousNdc) <= vec2f(1.0))) {
                let previousUv = vec2f(previousNdc.x * 0.5 + 0.5, 0.5 - previousNdc.y * 0.5);
                let history = textureSampleLevel(cloudHistoryTexture, cloudSampler, previousUv, 0.0);
                let texel = vec2u(min(previousUv * vec2f(size), vec2f(size) - 1.0));
                let historyDistance = textureLoad(cloudDistanceHistory, texel, 0).r;
                color = mix(history, color, kCloudBlend);
                if (historyDistance < kCloudNone && away < kCloudNone) {
                    away = mix(historyDistance, away, kCloudBlend);
                } else if (historyDistance < kCloudNone && color.a < 0.999) {
                    away = historyDistance;
                }
            }
        }
    }
    textureStore(cloudOutput, id.xy, color);
    textureStore(cloudDistanceOutput, id.xy, vec4f(away, 0.0, 0.0, 0.0));
}

@compute @workgroup_size(1, 1, 1)
fn csCloudRemember() {
    cloudHistory.view = scene.viewMatrix;
    cloudHistory.projection = scene.projectionMatrix;
    cloudHistory.frame.x += 1u;
}

fn firstDirectionalLight() -> i32 {
    for (var i = 0u; i < scene.lightRange.y; i++) {
        if (lights[scene.lightRange.x + i].xyz_type.w == kDirectionalLight) {
            return i32(i);
        }
    }
    return -1;
}

@compute @workgroup_size(8, 8, 1)
fn csCloudShadows(@builtin(global_invocation_id) id : vec3u) {
    if (any(id.xy >= vec2u(kCloudShadowSize))) {
        return;
    }
    let lightIndex = firstDirectionalLight();
    let up = cloudUp();
    var towardsLight = vec3f(0.0, 0.0, 1.0);
    if (lightIndex >= 0) {
        towardsLight = lights[scene.lightRange.x + u32(lightIndex)].xyz_type.xyz;
    }
    let elevation = dot(towardsLight, up);
    if (lightIndex < 0 || elevation < 0.02) {
        // no light to shadow (or it's below the horizon)
        if (all(id.xy == vec2u(0u))) {
            cloudShadowOutput.center_extent = vec4f(0.0);
            cloudShadowOutput.u_slot = vec4f(0.0, 0.0, 0.0, scene.temporal.z);
        }
        return;
    }
    let tangents = cloudTangents();
    let origin = scene.clouds.origin_coverage.xyz;
    let base = origin + up * scene.clouds.up_altitude.w;
    // the camera, seeing the light through the plane of the cloud base, at a
    // whole number of cells (so that the shadows don't crawl as it moves)
    let eye = scene.sceneProperties[1].xyz;
    let through = eye + towardsLight * (dot(base - eye, up) / elevation);
    let cell = kCloudShadowExtent / f32(kCloudShadowSize);
    let offset = round(vec2f(dot(through - base, tangents[0]), dot(through - base, tangents[1])) / cell) * cell;
    let center = base + tangents[0] * offset.x + tangents[1] * offset.y;
    let uv = (vec2f(id.xy) + 0.5) / f32(kCloudShadowSize) - 0.5;
    let point = center + (tangents[0] * uv.x + tangents[1] * uv.y) * kCloudShadowExtent;
    // the line through it towards the light, from the ground
    let start = point - towardsLight * (scene.clouds.up_altitude.w / elevation) - origin;
    let segment = cloudSegment(start, towardsLight);
    var depth = 0.0;
    if (segment.y > segment.x) {
        let steps = 12;
        let stepLength = (segment.y - segment.x) / f32(steps);
        for (var i = 0; i < steps; i++) {
            let q = start + towardsLight * (segment.x + (f32(i) + 0.5) * stepLength);
            depth += cloudDensity(q, cloudHeight(q), false) * stepLength;
        }
        depth *= scene.clouds.parameters.y;
    }
    // some light gets through thick clouds by scattering forwards
    let direct = exp(-depth);
    cloudShadowOutput.values[id.y * kCloudShadowSize + id.x] = direct + (1.0 - direct) * 0.15 / (1.0 + 0.11 * depth);
    if (all(id.xy == vec2u(0u))) {
        cloudShadowOutput.center_extent = vec4f(center, kCloudShadowExtent);
        cloudShadowOutput.u_slot = vec4f(tangents[0], scene.temporal.z);
        cloudShadowOutput.v_light = vec4f(tangents[1], f32(lightIndex));
    }
}

// How much of a light gets through the clouds to a point (1 for lights
// without cloud shadows)
fn cloudShadow(index : u32, position : vec3f) -> f32 {
    if (scene.clouds.parameters.w == 0.0) {
        return 1.0;
    }
    let header = cloudShadows.u_slot;
    let extent = cloudShadows.center_extent.w;
    if (extent == 0.0 || header.w != scene.temporal.z || u32(cloudShadows.v_light.w) != index) {
        return 1.0;
    }
    let light = lights[scene.lightRange.x + index];
    let towardsLight = light.xyz_type.xyz;
    let up = cloudUp();
    let center = cloudShadows.center_extent.xyz;
    let along = dot(center - position, up) / max(dot(towardsLight, up), 0.02);
    let onBase = position + towardsLight * along - center;
    let uv = vec2f(dot(onBase, header.xyz), dot(onBase, cloudShadows.v_light.xyz)) / extent + 0.5;
    // bilinear, fading out to no shadows at the edges
    let size = f32(kCloudShadowSize);
    let texel = clamp(uv * size - 0.5, vec2f(0.0), vec2f(size - 1.001));
    let i0 = vec2u(floor(texel));
    let f = texel - vec2f(i0);
    let row = kCloudShadowSize;
    let a = cloudShadows.values[i0.y * row + i0.x];
    let b = cloudShadows.values[i0.y * row + i0.x + 1u];
    let c = cloudShadows.values[(i0.y + 1u) * row + i0.x];
    let d = cloudShadows.values[(i0.y + 1u) * row + i0.x + 1u];
    let value = mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
    let edge = max(abs(uv.x - 0.5), abs(uv.y - 0.5)) * 2.0;
    return mix(value, 1.0, smoothstep(0.85, 1.0, edge));
}

// The clouds over what's been drawn (after fog): over the background, and
// anything further away than the clouds at that pixel. The fog in front of
// the clouds covers them; what's behind them, already fogged all the way,
// shows through as much as they let through, which together with the fog in
// front of them makes the right amount of fog.
fn cloudPixel(position : vec2f, depth : f32) -> FogOutput {
    let size = scene.viewport.xy;
    let uv = position / size;
    let ndc = vec2f(uv.x * 2.0 - 1.0, 1.0 - uv.y * 2.0);
    let cloudSize = vec2f(textureDimensions(cloudDistanceTexture));
    let texel = vec2u(min(uv * cloudSize, cloudSize - 1.0));
    let cloudDistance = textureLoad(cloudDistanceTexture, texel, 0).r;
    let nothing = FogOutput(vec4f(0.0, 0.0, 0.0, 1.0), vec4f(0.0, 0.0, 0.0, 1.0));
    if (cloudDistance >= kCloudNone) {
        return nothing;
    }
    if (depth > 0.0) {
        let ray = viewRay(ndc, depth);
        if (length(ray.target_ - ray.origin) < cloudDistance) {
            return nothing;
        }
    }
    let clouds = textureSampleLevel(cloudTexture, cloudSampler, uv, 0.0);
    var color = clouds.rgb;
    if (fogCount() > 0u) {
        let ray = viewRay(ndc, 0.0);
        let eye = viewToWorld(ray.origin);
        let direction = normalize(viewToWorld(ray.target_) - eye);
        let target_ = eye + direction * cloudDistance;
        let viewDepth = -(scene.viewMatrix * vec4f(target_, 1.0)).z;
        let fog = fogTowards(uv, eye, target_, viewDepth);
        color = color * fog.a + fog.rgb * (1.0 - clouds.a);
    }
    return FogOutput(vec4f(color, clouds.a), vec4f(1.0 - clouds.a, 0.0, 0.0, clouds.a));
}

@fragment
fn fsClouds(@builtin(position) position : vec4f) -> FogOutput {
    return cloudPixel(position.xy, textureLoad(cloudDepth, vec2i(position.xy), 0));
}

@fragment
fn fsCloudsMultisampled(@builtin(position) position : vec4f, @builtin(sample_index) sampleIndex : u32) -> FogOutput {
    return cloudPixel(position.xy, textureLoad(cloudDepthMultisampled, vec2i(position.xy), i32(sampleIndex)));
}

// WATER
//
// A water surface (see `Scene3d.water`): a grid of rings around the point of
// the surface below the camera, spaced further apart the further out they are
// (so that the cells look about the same size on screen), displaced by waves
// from three cascades of tiling textures of different sizes (see
// `waterWaveSource`, which makes them each frame with an inverse fast Fourier
// transform of an ocean wave spectrum). The fragment shader adds up the slopes
// of the cascades (and their variance in the mip levels, as roughness), and
// lights the surface: reflections of the sky (the environment, the clouds seen
// in `waterSky` and what's on screen), the lights' specular highlights, what's
// under the water (the opaque objects, refracted, through the transmission
// texture, fading into the color of the water lit from above), light shining
// through wave crests, and foam where waves break and along shores.

struct Water {
    center_time : vec4f,
    xAxis_half : vec4f,
    yAxis_half : vec4f,
    // the wind along the axes (in meters per second), how far it blows over
    // the water (in meters), 1 if there is water
    wind : vec4f,
    color_clarity : vec4f,
    unused : vec4f,
}

@group(2) @binding(74) var waterDisplacement : texture_2d_array<f32>;
@group(2) @binding(75) var waterSlopes : texture_2d_array<f32>;
@group(2) @binding(76) var waterSampler : sampler;
// the clouds in each direction (see `csWaterSky`)
@group(2) @binding(77) var waterSky : texture_2d<f32>;

const kWaterSegments = 128u;
const kWaterRings = 256u;
// 1 + 2 pi / kWaterSegments, so that cells are about square
const kWaterGrowth = 1.04908739;
const kWaterCascades = 3u;
const kWaterTextureSize = 256.0;
const kWaterF0 = 0.02;
// the roughness of water smoother than the smallest waves
const kWaterRoughness = 0.02;

// see `cascadeSize` in `waterWaveSource`
fn waterCascadeSize(cascade : u32) -> f32 {
    return select(select(7.3, 61.0, cascade == 1u), 500.0, cascade == 0u);
}

fn waterUp() -> vec3f {
    return normalize(cross(scene.water.xAxis_half.xyz, scene.water.yAxis_half.xyz));
}

// where the camera is (also for orthographic projections)
fn cameraPosition() -> vec3f {
    let v = scene.viewMatrix;
    let rotation = mat3x3f(v[0].xyz, v[1].xyz, v[2].xyz);
    return -(transpose(rotation) * v[3].xyz);
}

struct WaterPoint {
    world : vec3f,
    // where on the still surface, along its axes from its center
    local : vec2f,
    // how far the waves raise it
    height : f32,
}

// A corner of a triangle of a cell of the water grid (see `waterPoint`),
// selected by a switch rather than an array: indexing an array by
// `vertexIndex % 6u` makes Safari's shader compiler emit hundreds of nested
// bounds clamps, exceeding Metal's 256 bracket-nesting limit.
fn waterCorner(index : u32) -> vec2u {
    // (counterclockwise seen from above)
    switch index {
        case 0u: { return vec2u(0u, 0u); }
        case 1u: { return vec2u(1u, 1u); }
        case 2u: { return vec2u(1u, 0u); }
        case 3u: { return vec2u(0u, 0u); }
        case 4u: { return vec2u(0u, 1u); }
        default: { return vec2u(1u, 1u); }
    }
}

// A corner of a cell of the grid: cells go around each ring, from the
// center outwards, two triangles each
fn waterPoint(vertexIndex : u32) -> WaterPoint {
    let cell = vertexIndex / 6u;
    let corner = waterCorner(vertexIndex % 6u);
    let segment = cell % kWaterSegments + corner.x;
    let ring = cell / kWaterSegments + corner.y;
    let w = scene.water;
    let xAxis = w.xAxis_half.xyz;
    let yAxis = w.yAxis_half.xyz;
    let up = waterUp();
    let half = vec2f(w.xAxis_half.w, w.yAxis_half.w);
    let eye = cameraPosition() - w.center_time.xyz;
    let height = abs(dot(eye, up));
    // the innermost ring, a power of two (so that it doesn't change with
    // every move of the camera), and the center, moving in steps of it so
    // that the nearest vertices stay put
    let inner = exp2(round(log2(max(0.02 * height, 0.05))));
    let center = round(clamp(vec2f(dot(eye, xAxis), dot(eye, yAxis)), -half, half) / inner) * inner;
    var radius = 0.0;
    if (ring >= kWaterRings) {
        // the last ring reaches the horizon
        radius = 1.0e7;
    } else if (ring > 0u) {
        radius = inner * pow(kWaterGrowth, f32(ring - 1u));
    }
    let angle = f32(segment % kWaterSegments) * (2.0 * kPi / f32(kWaterSegments));
    let local = clamp(center + radius * vec2f(cos(angle), sin(angle)), -half, half);
    // waves as detailed as the grid is here
    let spacing = max(radius * (kWaterGrowth - 1.0), inner);
    var displacement = vec3f(0.0);
    for (var cascade = 0u; cascade < kWaterCascades; cascade++) {
        let size = waterCascadeSize(cascade);
        let lod = log2(max(spacing * kWaterTextureSize / size, 1.0));
        displacement += textureSampleLevel(waterDisplacement, waterSampler, local / size, cascade, lod).xyz;
    }
    // the edges don't move sideways
    let edge = saturate(min(half.x - abs(local.x), half.y - abs(local.y)) / 2.0);
    displacement = vec3f(displacement.xy * edge, displacement.z);
    var grid : WaterPoint;
    grid.world = w.center_time.xyz + xAxis * (local.x + displacement.x) + yAxis * (local.y + displacement.y) + up * displacement.z;
    grid.local = local;
    grid.height = displacement.z;
    return grid;
}

struct WaterOutput {
    @builtin(position) position : vec4f,
    @location(0) world : vec3f,
    @location(1) local : vec2f,
    @location(2) height : f32,
}

@vertex
fn vsWater(@builtin(vertex_index) vertexIndex : u32) -> WaterOutput {
    let grid = waterPoint(vertexIndex);
    var out : WaterOutput;
    out.position = project(vec4f(grid.world, 1.0));
    out.world = grid.world;
    out.local = grid.local;
    out.height = grid.height;
    return out;
}

@vertex
fn vsWaterMotion(@builtin(vertex_index) vertexIndex : u32) -> MotionOutput {
    let grid = waterPoint(vertexIndex);
    // (only moving with the camera)
    return motionOutput(vec4f(grid.world, 1.0), vec4f(grid.world, 1.0), vec2f(0.0), vec2f(0.0));
}

@fragment
fn fsWaterMotion(input : MotionOutput) -> @location(0) vec4f {
    return vec4f(motionVector(input.current, input.previous), 0.0, 0.0);
}

// Directions above the horizon of the clouds' ground in a square, folded like
// an octahedron (see `csWaterSky`)
fn waterSkyDirection(uv : vec2f) -> vec3f {
    let p = uv * 2.0 - 1.0;
    let q = vec2f(p.x + p.y, p.x - p.y) * 0.5;
    let tangents = cloudTangents();
    return normalize(tangents[0] * q.x + tangents[1] * q.y + cloudUp() * (1.0 - abs(q.x) - abs(q.y)));
}

fn waterSkyUv(direction : vec3f) -> vec2f {
    let tangents = cloudTangents();
    let local = vec3f(dot(direction, tangents[0]), dot(direction, tangents[1]), max(dot(direction, cloudUp()), 0.0));
    let q = local.xy / max(abs(local.x) + abs(local.y) + local.z, 1.0e-6);
    let size = vec2f(textureDimensions(waterSky));
    return clamp(vec2f(q.x + q.y, q.x - q.y) * 0.5 + 0.5, 0.5 / size, 1.0 - 0.5 / size);
}

// What a ray from the water reflects of what's on screen (the opaque objects in
// the transmission texture): its color, and how sure the hit is (fading out
// towards the edges of the screen)
fn waterScreenReflection(origin : vec3f, direction : vec3f, roughness : f32) -> vec4f {
    let originDepth = viewDepth(origin);
    var t = max(0.01 * originDepth, 0.02);
    var previousT = 0.0;
    for (var i = 0; i < 28; i++) {
        let p = origin + direction * t;
        let uv = transmissionUv(vec4f(p, 1.0));
        let rayDepth = viewDepth(p);
        if (!onScreen(uv) || rayDepth <= 0.0) {
            return vec4f(0.0);
        }
        let sceneDepth = backgroundDepth(uv);
        if (sceneDepth > 0.0 && rayDepth > sceneDepth) {
            // a hit if the ray didn't pass behind something
            if (rayDepth - sceneDepth > (t - previousT) + 0.02 * sceneDepth) {
                return vec4f(0.0);
            }
            var low = previousT;
            var high = t;
            for (var j = 0; j < 5; j++) {
                let middle = 0.5 * (low + high);
                let q = origin + direction * middle;
                let middleDepth = backgroundDepth(transmissionUv(vec4f(q, 1.0)));
                if (middleDepth > 0.0 && viewDepth(q) > middleDepth) {
                    high = middle;
                } else {
                    low = middle;
                }
            }
            let hit = transmissionUv(vec4f(origin + direction * high, 1.0));
            let edge = saturate(min(min(hit.x, 1.0 - hit.x), min(hit.y, 1.0 - hit.y)) * 12.0);
            let color = textureSampleLevel(transmissionTexture, transmissionSampler, hit, roughness * 6.0).rgb * scene.sceneProperties[2].rgb;
            return vec4f(color, edge);
        }
        previousT = t;
        t *= 1.3;
    }
    return vec4f(0.0);
}

// Diffuse light falling on a surface (environment and every light, with
// shadows) on a surface of the given color
fn waterDiffuse(position : vec3f, normal : vec3f, color : vec3f) -> vec3f {
    var light = environmentLighting(normal, normal, color, vec3f(0.0), 1.0, 1.0);
    for (var i = 0u; i < scene.lightRange.y; i++) {
        light += lambertianLight(position, normal, color, 1.0, i);
    }
    return light;
}

@fragment
fn fsWater(input : WaterOutput) -> FragmentOutput {
    let w = scene.water;
    // the slopes of the waves, their variance within the pixel (from the mip
    // levels) and whitecaps
    var slope = vec2f(0.0);
    var variance = vec2f(0.0);
    var squeeze = 0.0;
    var ripple = 0.0;
    // Mip levels for the longer side of the pixel on the surface, which blurs
    // waves seen at grazing angles rather than letting the shortest ones
    // shimmer: what's blurred away becomes roughness (the variance)
    let footprint = max(length(dpdx(input.local)), length(dpdy(input.local)));
    for (var cascade = 0u; cascade < kWaterCascades; cascade++) {
        let size = waterCascadeSize(cascade);
        let uv = input.local / size;
        let lod = log2(max(footprint * kWaterTextureSize / size, 1.0e-6)) + 0.5;
        let s = textureSampleLevel(waterSlopes, waterSampler, uv, cascade, lod);
        slope += s.xy;
        variance += max(s.zw - s.xy * s.xy, vec2f(0.0));
        let d = textureSampleLevel(waterDisplacement, waterSampler, uv, cascade, lod);
        squeeze += d.w;
        if (cascade == 1u) {
            ripple = d.z;
        }
    }
    // whitecaps where waves are about to fold over (where the Jacobian of the
    // sideways displacement, about 1 plus the squeezes of the cascades, gets
    // small): sooner the stronger the wind, since linear waves don't get
    // steep enough to break, and stronger winds break them more often
    let windSpeed = length(w.wind.xy);
    let threshold = 0.45 - 0.33 * saturate((windSpeed - 5.0) / 15.0);
    let foam = saturate((-squeeze - threshold) * 4.0);
    let xAxis = w.xAxis_half.xyz;
    let yAxis = w.yAxis_half.xyz;
    let up = waterUp();
    let position = input.world;
    let view = getDirectionToCamera(position);
    var normal = normalize(up - slope.x * xAxis - slope.y * yAxis);
    let referenceWhite = scene.sceneProperties[2].rgb;
    let color = w.color_clarity.rgb;

    // light scattered by the water itself, lit from above
    let bodyLight = waterDiffuse(position, up, color);
    if (dot(cameraPosition() - w.center_time.xyz, up) < 0.0) {
        // seen from under the water
        return sceneOutput(vec4f(bodyLight, 1.0));
    }
    // keep the normal facing the camera
    let facing = dot(normal, view);
    if (facing < 0.01) {
        normal = normalize(normal + view * (0.01 - facing));
    }
    let dotNV = max(dot(normal, view), 1.0e-4);
    let alpha = sqrt(kWaterRoughness * kWaterRoughness + variance.x + variance.y);
    let roughness = sqrt(alpha);

    // reflections: the sky, the clouds, and what's on screen
    var reflectedDirection = reflect(-view, normal);
    let rise = dot(reflectedDirection, up);
    if (rise < 0.01) {
        reflectedDirection = normalize(reflectedDirection + up * (0.01 - rise));
    }
    var sky = vec3f(0.0);
    if (scene.environment.x != 0.0) {
        sky = skyLight(textureSampleLevel(prefilteredMap, environmentSampler, environmentRotation() * reflectedDirection, roughness * scene.environment.z).rgb) * scene.environment.y;
    }
    if (scene.clouds.parameters.w == 1.0) {
        let clouds = textureSampleLevel(waterSky, waterSampler, waterSkyUv(reflectedDirection), roughness * 7.0);
        sky = sky * clouds.a + clouds.rgb * referenceWhite;
    }
    let lookup = textureSampleLevel(brdfLookup, environmentSampler, vec2f(dotNV, roughness), 0, 0.0).xy;
    let reflectance = kWaterF0 * lookup.x + lookup.y;
    var reflected = sky;
    // (hardly anything is reflected looking down into the water)
    if (reflectance > 0.03) {
        let onScreenReflection = waterScreenReflection(position, reflectedDirection, roughness);
        reflected = mix(sky, onScreenReflection.rgb, onScreenReflection.a);
    }

    // highlights of the lights
    let viewMatrix = scene.viewMatrix;
    let viewY = vec3f(viewMatrix[0][1], viewMatrix[1][1], viewMatrix[2][1]);
    var specular = vec3f(0.0);
    var throughCrests = vec3f(0.0);
    for (var i = 0u; i < scene.lightRange.y; i++) {
        specular += physicalLight(i, position, normal, view, viewY, dotNV, vec3f(0.0), vec3f(kWaterF0), alpha, 1.0);
        let light = lights[scene.lightRange.x + i];
        if (light.xyz_type.w == kDirectionalLight) {
            // light shining through the crests of waves towards the camera
            let towards = pow(saturate(dot(view, -light.xyz_type.xyz)), 4.0);
            let crest = saturate(input.height * 0.4 + 0.2) * saturate(1.0 - dot(view, up));
            throughCrests += light.rgb_parameter.rgb * color * (0.08 * towards * crest) * lightShadow(i, position, up);
        }
    }

    // what's under the water, bent by the waves, fading with depth into the
    // water's own light
    let surfaceDepth = viewDepth(position);
    let toPoint = normalize(position - cameraPosition());
    let depthPerDistance = max(-(viewMatrix * vec4f(toPoint, 0.0)).z, 1.0e-3);
    let straightUv = transmissionUv(vec4f(position, 1.0));
    var uv = straightUv;
    var bottomDepth = backgroundDepth(uv);
    var path = 1.0e9;
    if (bottomDepth > surfaceDepth) {
        path = (bottomDepth - surfaceDepth) / depthPerDistance;
        let bend = (viewMatrix * vec4f(normal - up, 0.0)).xy;
        var scale = 0.25 * min(path, 3.0);
        if (scene.sceneProperties[1].w == kPerspectiveProjection) {
            scale /= max(surfaceDepth, 0.1);
        }
        let bentUv = straightUv + bend * vec2f(0.5 * scene.projectionMatrix[0][0], -0.5 * scene.projectionMatrix[1][1]) * scale;
        let bentDepth = backgroundDepth(bentUv);
        // (not something in front of the water)
        if (onScreen(bentUv) && (bentDepth > surfaceDepth || bentDepth == 0.0)) {
            uv = bentUv;
            bottomDepth = bentDepth;
            path = select(1.0e9, (bentDepth - surfaceDepth) / depthPerDistance, bentDepth > 0.0);
        }
    } else if (bottomDepth == 0.0) {
        path = 1.0e9;
    } else {
        path = 0.0;
    }
    let clarity = w.color_clarity.w;
    let extinction = mix(vec3f(1.0), vec3f(3.0), 1.0 - color / max(max3(color), 1.0e-4)) / clarity;
    let transmittance = exp(-extinction * min(path, 1.0e4));
    var bottom = vec3f(0.0);
    if (path < 1.0e4) {
        bottom = textureSampleLevel(transmissionTexture, transmissionSampler, clamp(uv, vec2f(0.0), vec2f(1.0)), 0.0).rgb * referenceWhite;
    }
    let under = bottom * transmittance + bodyLight * (1.0 - transmittance);

    // whitecaps, and foam along shores where the water is shallow
    let verticalDepth = select(1.0e9, path * max(dot(view, up), 0.05), path < 1.0e4);
    let shore = saturate(1.0 - verticalDepth / 0.35) * saturate(0.55 + 2.0 * ripple);
    let foamAmount = saturate(foam + shore);
    var lit = reflected * reflectance + specular + under * (1.0 - reflectance) + throughCrests;
    if (foamAmount > 0.0) {
        lit = mix(lit, waterDiffuse(position, normal, vec3f(0.85)), foamAmount);
    }
    return sceneOutput(vec4f(lit, 1.0));
}

// The clouds seen in reflections on water, in every direction above the
// horizon (see `waterSkyDirection`), from the camera, blended with the
// previous frames (see `csCloudMarch`; the clouds' history counts the frames)
@compute @workgroup_size(8, 8, 1)
fn csWaterSky(@builtin(global_invocation_id) id : vec3u) {
    let size = textureDimensions(cloudOutput);
    if (id.x >= size.x || id.y >= size.y) {
        return;
    }
    let direction = waterSkyDirection((vec2f(id.xy) + 0.5) / vec2f(size));
    let frame = cloudHistory.frame.x;
    let jitter = fract(interleavedGradientNoise(vec2f(id.xy)) + 0.618034 * f32(frame % 1024u));
    var color = marchClouds(cameraPosition(), direction, jitter).color;
    if (frame > 0u) {
        color = mix(textureLoad(cloudHistoryTexture, id.xy, 0), color, kCloudBlend);
    }
    textureStore(cloudOutput, id.xy, color);
}

// Tone mapping (see `toneMappingSource` for the tone mapping functions)

fn inverseAlpha(value : f32) -> f32 {
    // the value used for alpha cannot be less than zero
    let signValue = sign(value);
    return signValue / (value + (signValue - 1.0));
}

// Fragment outputs: the high dynamic range color and how much it should be
// tone mapped, both with premultiplied alpha. The tone map weight only uses
// the red channel; alpha is there for blending.

struct FragmentOutput {
    @location(0) color : vec4f,
    @location(1) toneMapWeight : vec4f,
}

// An exact display color (sRGB, premultiplied alpha), as used by constant
// materials: stored in linear color and not tone mapped.
fn displayOutput(srgbColor : vec4f) -> FragmentOutput {
    return FragmentOutput(fromSrgb(srgbColor), vec4f(0.0, 0.0, 0.0, srgbColor.a));
}

// A lit or emissive color in linear RGB with premultiplied alpha.
fn sceneOutput(linearColor : vec4f) -> FragmentOutput {
    if (scene.sceneProperties[2].w == 1.0) {
        // Tone mapped here instead, for `composite` scenes with differing
        // tone mapping
        return displayOutput(toSrgb(linearColor));
    }
    let referenceWhite = scene.sceneProperties[2].rgb;
    // keep within the range of 16 bit floats
    let unit = min(linearColor.rgb / referenceWhite, vec3f(60000.0));
    return FragmentOutput(vec4f(unit, linearColor.a), vec4f(linearColor.a, 0.0, 0.0, linearColor.a));
}

fn scaleOutput(output : FragmentOutput, scale : f32) -> FragmentOutput {
    return FragmentOutput(output.color * scale, output.toneMapWeight * scale);
}

fn toSrgb(linearColor : vec4f) -> vec4f {
    let sceneProperties = scene.sceneProperties;
    let referenceWhite = sceneProperties[2].rgb;
    // linearColor has premultiplied alpha, but tone mapping works on
    // non-premultiplied linear RGB so we need to temporarily 'undo' the
    // premultiplication before applying tone mapping
    let invAlpha = inverseAlpha(linearColor.a);
    let unit = (linearColor.rgb * invAlpha) / referenceWhite;
    let toneMapType = sceneProperties[3][2];
    let toneMapParam = sceneProperties[3][3];
    let toneMapped = toneMap(unit, toneMapType, toneMapParam);
    // Re-apply premultiplied alpha after tone mapping
    return vec4f(toneMapped * linearColor.a, linearColor.a);
}

fn pointAlpha(pointRadius : f32, pointCoord : vec2f) -> f32 {
    let pointSize = 2.0 * pointRadius;
    let x = (pointSize + 2.0) * (pointCoord.x - 0.5);
    let y = (pointSize + 2.0) * (pointCoord.y - 0.5);
    let r = sqrt(x * x + y * y);
    let innerRadius = pointRadius;
    let outerRadius = pointRadius + 1.0;
    if (r > outerRadius) {
        return 0.0;
    } else if (r > innerRadius) {
        return outerRadius - r;
    }
    return 1.0;
}

// Coverage of a pixel by a line with round caps (antialiased over a pixel)
fn lineAlpha(input : LineOutput) -> f32 {
    // the other side of a join belongs to the neighboring segment
    if (dot(input.lineCoord, input.bisectors.xy) < 0.0 || dot(input.lineCoord - vec2f(input.lineLength, 0.0), input.bisectors.zw) > 0.0) {
        return 0.0;
    }
    let radius = draw.textureParams.y * scene.sceneProperties[3][0];
    let along = clamp(input.lineCoord.x, 0.0, input.lineLength);
    let distanceToLine = length(vec2f(input.lineCoord.x - along, input.lineCoord.y));
    return clamp(radius + 0.5 - distanceToLine, 0.0, 1.0);
}

@fragment
fn fsThickLine(input : LineOutput) -> FragmentOutput {
    if (clipped(input.worldPosition)) {
        discard;
    }
    let alpha = lineAlpha(input);
    if (draw.params.w == kEmissiveMaterial) {
        return scaleOutput(sceneOutput(draw.color), alpha);
    }
    return displayOutput(draw.color * alpha);
}

fn median(r : f32, g : f32, b : f32) -> f32 {
    return max(min(r, g), min(max(r, g), b));
}

// Coverage of a pixel by text, from a multi-channel signed distance field
// (Chlumsky, 2015): the median of the channels is the distance to the glyph's
// edge, 0.5 on it, spanning `distanceRange` texels of the atlas from 0 to 1.
// The atlas is bound as the normal map, which is otherwise unused for text,
// and is in texture slot 0.
fn glyphAlpha(uv : vec2f) -> f32 {
    let field = textureSample(slot0Texture, slot0Sampler, uv);
    let unitRange = vec2f(draw.textureParams.z) / vec2f(textureDimensions(slot0Texture, 0));
    let screenTextureSize = vec2f(1.0) / fwidth(uv);
    let screenRange = max(0.5 * dot(unitRange, screenTextureSize), 1.0);
    let signedDistance = median(field.r, field.g, field.b) - 0.5;
    return clamp(screenRange * signedDistance + 0.5, 0.0, 1.0);
}

@fragment
fn fsGlyph(input : VertexOutput, @builtin(front_facing) frontFacing : bool) -> FragmentOutput {
    if (clipped(input.worldPosition)) {
        discard;
    }
    let alpha = glyphAlpha(input.uv);
    return scaleOutput(shade(input, frontFacing, false), alpha);
}

@fragment
fn fsPoint(input : PointOutput) -> FragmentOutput {
    if (clipped(input.worldPosition)) {
        discard;
    }
    let supersampling = scene.sceneProperties[3][0];
    let alpha = pointAlpha(draw.textureParams.y * supersampling, input.pointCoord);
    if (draw.params.w == kEmissiveMaterial) {
        return scaleOutput(sceneOutput(draw.color), alpha);
    }
    return displayOutput(draw.color * alpha);
}

// Textures

fn inverseGamma(u : f32) -> f32 {
    if (u <= 0.04045) {
        return clamp(u / 12.92, 0.0, 1.0);
    }
    return clamp(pow((u + 0.055) / 1.055, 2.4), 0.0, 1.0);
}

fn fromSrgb(srgbColor : vec4f) -> vec4f {
    let invAlpha = inverseAlpha(srgbColor.a);
    return vec4f(
        inverseGamma(srgbColor.r * invAlpha) * srgbColor.a,
        inverseGamma(srgbColor.g * invAlpha) * srgbColor.a,
        inverseGamma(srgbColor.b * invAlpha) * srgbColor.a,
        srgbColor.a
    );
}

// Material properties, see `Draw.textureFlags`
const kNormalMapTexture = 4u;
const kEmissionTexture = 5u;
const kClearcoatTexture = 6u;
const kClearcoatRoughnessTexture = 7u;
const kClearcoatNormalTexture = 8u;
const kSheenColorTexture = 9u;
const kSheenRoughnessTexture = 10u;
const kSpecularTexture = 11u;
const kSpecularColorTexture = 12u;
const kTransmissionTexture = 13u;
const kThicknessTexture = 14u;
const kAnisotropyTexture = 15u;
const kIridescenceTexture = 16u;
const kIridescenceThicknessTexture = 17u;
const kDiffuseTransmissionTexture = 18u;
const kDiffuseTransmissionColorTexture = 19u;

// What every texture slot holds at this fragment, see `sampleSlots`
var<private> slotSamples : array<vec4f, 8>;

// A row of a slot's texture coordinate transformation (see `slotUv`).
// Selected with a switch rather than indexed into `draw.slotTransforms`:
// a dynamic index into a uniform array makes Safari's shader compiler emit
// hundreds of nested bounds clamps, exceeding Metal's 256 nesting limit.
fn slotTransformRow(row : u32) -> vec4f {
    let t = draw.slotTransforms;
    switch row {
        case 0u:  { return t[0]; }
        case 1u:  { return t[1]; }
        case 2u:  { return t[2]; }
        case 3u:  { return t[3]; }
        case 4u:  { return t[4]; }
        case 5u:  { return t[5]; }
        case 6u:  { return t[6]; }
        case 7u:  { return t[7]; }
        case 8u:  { return t[8]; }
        case 9u:  { return t[9]; }
        case 10u: { return t[10]; }
        case 11u: { return t[11]; }
        case 12u: { return t[12]; }
        case 13u: { return t[13]; }
        case 14u: { return t[14]; }
        default:  { return t[15]; }
    }
}

// The texture coordinates of a slot: the first or second set of the mesh, or
// the position on the screen (0 to 1, for the views of mirrors and portals,
// see `kScreenMaterial`), after the slot's transformation
fn slotUv(slot : u32, uv : vec2f, uv1 : vec2f, screen : vec2f) -> vec2f {
    let row1 = slotTransformRow(2u * slot);
    let row2 = slotTransformRow(2u * slot + 1u);
    let meshUv = select(select(uv, uv1, row1.w == 1.0), screen, row1.w == 2.0);
    return vec2f(dot(row1.xy, meshUv) + row1.z, dot(row2.xy, meshUv) + row2.z);
}

// Texture coordinates of a slot for pixel art (see `Material.pixelArt`): within
// a texel the coordinates are snapped to its center, and only within a screen
// pixel of the edge between two texels do they move across it, so that linear
// filtering blends neighbouring texels over one screen pixel (where texels are
// smaller than screen pixels, the coordinates stay as they are)
fn pixelArtUv(slot : u32, st : vec2f, size : vec2u) -> vec2f {
    let texelSize = vec2f(max(size, vec2u(1u)));
    let texel = st * texelSize;
    let seam = floor(texel + 0.5);
    let width = clamp(fwidth(texel), vec2f(1.0e-5), vec2f(1.0));
    let snapped = (seam + clamp((texel - seam) / width, vec2f(-0.5), vec2f(0.5))) / texelSize;
    return select(st, snapped, slotTransformRow(2u * slot + 1u).w == 1.0);
}

// Sampling has to happen in uniform control flow, so every slot is sampled up
// front (unused slots sample a 1x1 placeholder). The gradients are those of
// the unsnapped coordinates, so that pixel art still uses mipmaps.
fn sampleSlots(uv : vec2f, uv1 : vec2f, screen : vec2f) {
    let st0 = slotUv(0u, uv, uv1, screen);
    let st1 = slotUv(1u, uv, uv1, screen);
    let st2 = slotUv(2u, uv, uv1, screen);
    let st3 = slotUv(3u, uv, uv1, screen);
    let st4 = slotUv(4u, uv, uv1, screen);
    let st5 = slotUv(5u, uv, uv1, screen);
    let st6 = slotUv(6u, uv, uv1, screen);
    let st7 = slotUv(7u, uv, uv1, screen);
    slotSamples[0] = textureSampleGrad(slot0Texture, slot0Sampler, pixelArtUv(0u, st0, textureDimensions(slot0Texture)), dpdx(st0), dpdy(st0));
    slotSamples[1] = textureSampleGrad(slot1Texture, slot1Sampler, pixelArtUv(1u, st1, textureDimensions(slot1Texture)), dpdx(st1), dpdy(st1));
    slotSamples[2] = textureSampleGrad(slot2Texture, slot2Sampler, pixelArtUv(2u, st2, textureDimensions(slot2Texture)), dpdx(st2), dpdy(st2));
    slotSamples[3] = textureSampleGrad(slot3Texture, slot3Sampler, pixelArtUv(3u, st3, textureDimensions(slot3Texture)), dpdx(st3), dpdy(st3));
    slotSamples[4] = textureSampleGrad(slot4Texture, slot4Sampler, pixelArtUv(4u, st4, textureDimensions(slot4Texture)), dpdx(st4), dpdy(st4));
    slotSamples[5] = textureSampleGrad(slot5Texture, slot5Sampler, pixelArtUv(5u, st5, textureDimensions(slot5Texture)), dpdx(st5), dpdy(st5));
    slotSamples[6] = textureSampleGrad(slot6Texture, slot6Sampler, pixelArtUv(6u, st6, textureDimensions(slot6Texture)), dpdx(st6), dpdy(st6));
    slotSamples[7] = textureSampleGrad(slot7Texture, slot7Sampler, pixelArtUv(7u, st7, textureDimensions(slot7Texture)), dpdx(st7), dpdy(st7));
}

// The texture flag for a property. Written as a switch over constant indices:
// a dynamic index into a uniform array makes Safari's shader compiler emit
// hundreds of nested bounds clamps, exceeding Metal's 256 bracket-nesting limit.
fn textureFlag(property : u32) -> f32 {
    switch property {
        case 0u:  { return draw.textureFlags.x; }
        case 1u:  { return draw.textureFlags.y; }
        case 2u:  { return draw.textureFlags.z; }
        case 3u:  { return draw.textureFlags.w; }
        case 4u:  { return draw.moreTextureFlags[0].x; }
        case 5u:  { return draw.moreTextureFlags[0].y; }
        case 6u:  { return draw.moreTextureFlags[0].z; }
        case 7u:  { return draw.moreTextureFlags[0].w; }
        case 8u:  { return draw.moreTextureFlags[1].x; }
        case 9u:  { return draw.moreTextureFlags[1].y; }
        case 10u: { return draw.moreTextureFlags[1].z; }
        case 11u: { return draw.moreTextureFlags[1].w; }
        case 12u: { return draw.moreTextureFlags[2].x; }
        case 13u: { return draw.moreTextureFlags[2].y; }
        case 14u: { return draw.moreTextureFlags[2].z; }
        case 15u: { return draw.moreTextureFlags[2].w; }
        case 16u: { return draw.extraTextureFlags.x; }
        case 17u: { return draw.extraTextureFlags.y; }
        case 18u: { return draw.extraTextureFlags.z; }
        default:  { return draw.extraTextureFlags.w; }
    }
}


// slotSamples[index] with a constant index (see `textureFlag` for why).
fn slotSampleAt(index : i32) -> vec4f {
    switch index {
        case 0: { return slotSamples[0]; }
        case 1: { return slotSamples[1]; }
        case 2: { return slotSamples[2]; }
        case 3: { return slotSamples[3]; }
        case 4: { return slotSamples[4]; }
        case 5: { return slotSamples[5]; }
        case 6: { return slotSamples[6]; }
        default: { return slotSamples[7]; }
    }
}

// The texture sample for a (nonzero) texture flag
fn flaggedSample(flag : f32) -> vec4f {
    return slotSampleAt(clamp((i32(flag) - 1) / 8, 0, 7));
}

// A float property: `value`, times the flagged channel of its texture if it
// has one
fn floatProperty(value : f32, flag : f32) -> f32 {
    if (flag == 0.0) {
        return value;
    }
    let textureColor = flaggedSample(flag);
    let channel = (i32(flag) - 1) % 8;
    if (channel == 0) {
        return value * dot(textureColor, vec4f(0.2126, 0.7152, 0.0722, 0.0));
    }
    return value * textureColor[clamp(channel - 1, 0, 3)];
}

// A linear color property: `value`, times the color of its texture if it has
// one (stored gamma-encoded)
fn colorProperty(value : vec3f, flag : f32) -> vec3f {
    if (flag == 0.0) {
        return value;
    }
    return value * fromSrgb(vec4f(flaggedSample(flag).rgb, 1.0)).rgb;
}

// The normal from a normal map in tangent space; `normalMapType` is 1 for
// OpenGL format, -1 for DirectX format (0 for none), times the strength
fn getLocalNormal(normalMapColor : vec4f, normalMapType : f32) -> vec3f {
    if (normalMapType == 0.0) {
        return vec3f(0.0, 0.0, 1.0);
    }
    let rgb = normalMapColor.rgb;
    let x = 2.0 * (rgb.r - 0.5) * abs(normalMapType);
    let y = 2.0 * (rgb.g - 0.5) * normalMapType;
    let z = 2.0 * (rgb.b - 0.5);
    return normalize(vec3f(x, y, z));
}

fn getMappedNormal(normal : vec3f, tangent : vec4f, localNormal : vec3f) -> vec3f {
    let bitangent = cross(normal, tangent.xyz) * tangent.w;
    return normalize(localNormal.x * tangent.xyz + localNormal.y * bitangent + localNormal.z * normal);
}

// `normal` bent by the normal map of a property, if it has one
fn normalMapped(normal : vec3f, tangent : vec4f, property : u32, normalMapType : f32) -> vec3f {
    let flag = textureFlag(property);
    if (flag == 0.0 || normalMapType == 0.0 || capping) {
        return normal;
    }
    return getMappedNormal(normal, tangent, getLocalNormal(flaggedSample(flag), normalMapType));
}

// TRIPLANAR MATERIALS
//
// A triplanar material (see `Material.triplanar`) projects three materials
// along the world axes: the top one onto surfaces facing up, the sides one
// onto surfaces facing along X or Y, the bottom one onto surfaces facing down.
// Their color and normal map textures are the properties from the normal map
// on (top, then sides, then bottom), and their constants are in place of the
// Enterprise PBR properties of `Draw` (see `DrawMaterial.encodeTriplanar`).

// A texture slot sampled at the given (projected) texture coordinates, after
// the slot's texture coordinate transformation
fn sampleSlotAt(slot : u32, uv : vec2f) -> vec4f {
    let row1 = slotTransformRow(2u * slot);
    let row2 = slotTransformRow(2u * slot + 1u);
    let st = vec2f(dot(row1.xy, uv) + row1.z, dot(row2.xy, uv) + row2.z);
    switch (slot) {
        case 0u: { return textureSample(slot0Texture, slot0Sampler, st); }
        case 1u: { return textureSample(slot1Texture, slot1Sampler, st); }
        case 2u: { return textureSample(slot2Texture, slot2Sampler, st); }
        case 3u: { return textureSample(slot3Texture, slot3Sampler, st); }
        case 4u: { return textureSample(slot4Texture, slot4Sampler, st); }
        case 5u: { return textureSample(slot5Texture, slot5Sampler, st); }
        case 6u: { return textureSample(slot6Texture, slot6Sampler, st); }
        default: { return textureSample(slot7Texture, slot7Sampler, st); }
    }
}

struct TriplanarSample {
    color : vec3f,
    normal : vec3f,
    roughness : f32,
    metallic : f32,
}

// The triplanar attenuation for a layer, selected with constant component
// accesses (see `textureFlag` for why a dynamic index is avoided).
fn attenuationAt(layer : u32) -> f32 {
    switch layer {
        case 0u: { return draw.attenuation.x; }
        case 1u: { return draw.attenuation.y; }
        default: { return draw.attenuation.z; }
    }
}

fn triplanarEmissionAt(layer : u32) -> f32 {
    switch layer {
        case 0u: { return draw.emission.x; }
        case 1u: { return draw.emission.y; }
        default: { return draw.emission.z; }
    }
}

// One projection of one of the materials (0 top, 1 sides, 2 bottom): along
// `axis`, with the texture's u and v directions `tangent` and `bitangent`
// (so that it isn't mirrored when looking at the surface). The normal map is
// combined with the surface normal by whiteout blending (Golus, 2017).
fn triplanarProjection(position : vec3f, normal : vec3f, tangent : vec3f, bitangent : vec3f, axis : vec3f, layer : u32) -> TriplanarSample {
    let uv = vec2f(dot(position, tangent), dot(position, bitangent)) * draw.attenuation.w;
    var constants = draw.specular;
    if (layer == 1u) {
        constants = draw.sheen;
    } else if (layer == 2u) {
        constants = draw.layers;
    }
    let colorFlag = textureFlag(kNormalMapTexture + 2u * layer);
    let normalFlag = textureFlag(kNormalMapTexture + 2u * layer + 1u);
    let normalMapType = attenuationAt(layer);
    var result : TriplanarSample;
    result.color = constants.rgb;
    if (colorFlag != 0.0) {
        let colorSample = sampleSlotAt(u32(clamp((i32(colorFlag) - 1) / 8, 0, 7)), uv);
        result.color *= fromSrgb(vec4f(colorSample.rgb, 1.0)).rgb;
    }
    var localNormal = vec3f(0.0, 0.0, 1.0);
    if (normalFlag != 0.0 && normalMapType != 0.0) {
        localNormal = getLocalNormal(sampleSlotAt(u32(clamp((i32(normalFlag) - 1) / 8, 0, 7)), uv), normalMapType);
    }
    let blended = vec3f(
        localNormal.xy + vec2f(dot(normal, tangent), dot(normal, bitangent)),
        abs(localNormal.z) * dot(normal, axis)
    );
    result.normal = blended.x * tangent + blended.y * bitangent + blended.z * axis;
    result.roughness = constants.w;
    result.metallic = triplanarEmissionAt(layer);
    return result;
}

// Physically based lighting of a triplanar material, blending the projections
// by how much the surface faces along each axis
fn triplanarLighting(position : vec3f, normal : vec3f, tint : vec4f, ambientOcclusion : f32) -> vec3f {
    let sideX = select(-1.0, 1.0, normal.x >= 0.0);
    let sideY = select(-1.0, 1.0, normal.y >= 0.0);
    let x = triplanarProjection(position, normal, vec3f(0.0, sideX, 0.0), vec3f(0.0, 0.0, 1.0), vec3f(sideX, 0.0, 0.0), 1u);
    let y = triplanarProjection(position, normal, vec3f(-sideY, 0.0, 0.0), vec3f(0.0, 0.0, 1.0), vec3f(0.0, sideY, 0.0), 1u);
    let top = triplanarProjection(position, normal, vec3f(1.0, 0.0, 0.0), vec3f(0.0, 1.0, 0.0), vec3f(0.0, 0.0, 1.0), 0u);
    let bottom = triplanarProjection(position, normal, vec3f(-1.0, 0.0, 0.0), vec3f(0.0, 1.0, 0.0), vec3f(0.0, 0.0, -1.0), 2u);
    var weights = pow(abs(normal), vec3f(4.0));
    weights /= max(weights.x + weights.y + weights.z, 1.0e-6);
    let up = select(0.0, 1.0, normal.z >= 0.0);
    let w = vec4f(weights.x, weights.y, weights.z * up, weights.z * (1.0 - up));
    let color = w.x * x.color + w.y * y.color + w.z * top.color + w.w * bottom.color;
    let blendedNormal = w.x * x.normal + w.y * y.normal + w.z * top.normal + w.w * bottom.normal;
    let roughness = w.x * x.roughness + w.y * y.roughness + w.z * top.roughness + w.w * bottom.roughness;
    let metallic = w.x * x.metallic + w.y * y.metallic + w.z * top.metallic + w.w * bottom.metallic;
    let surfaceNormal = select(normal, normalize(blendedNormal), dot(blendedNormal, blendedNormal) > 1.0e-12);
    return physicalLighting(position, surfaceNormal, color * tint.rgb, getDirectionToCamera(position), roughness, metallic, ambientOcclusion);
}

// The alpha of the material (before lighting): from the color, times the
// color texture's (which is in slot 0)
fn materialAlpha(uv : vec2f, uv1 : vec2f) -> f32 {
    let st = slotUv(0u, uv, uv1, uv);
    let colorSample = textureSampleGrad(slot0Texture, slot0Sampler, pixelArtUv(0u, st, textureDimensions(slot0Texture)), dpdx(st), dpdy(st));
    return select(draw.color.a, draw.color.a * colorSample.a, draw.textureFlags.x != 0.0);
}

// The material's alpha cutoff, or `fallback` without one
fn alphaCutoff(fallback : f32) -> f32 {
    return select(fallback, draw.textureParams.w, draw.textureParams.w > 0.0);
}

// Materials with an alpha cutoff (see `Material.withAlphaCutoff`) are opaque
// where their alpha is at least the cutoff, and see-through elsewhere. With
// multisampling, alpha is sharpened to a pixel wide ramp around the cutoff
// instead, so that alpha to coverage antialiases the edge (Golus, 2017).
fn cutoutCoverage(alpha : f32, alphaWidth : f32) -> f32 {
    let cutoff = draw.textureParams.w;
    if (scene.sceneProperties[0][0] == 1.0) {
        return clamp((alpha - cutoff) / max(alphaWidth, 1.0e-4) + 0.5, 0.0, 1.0);
    }
    return select(0.0, 1.0, alpha >= cutoff);
}

@fragment
fn fsMain(input : VertexOutput, @builtin(front_facing) frontFacing : bool) -> FragmentOutput {
    if (clipped(input.worldPosition)) {
        discard;
    }
    screenReflectionsAllowed = screenReflectionsInPass();
    return mainOutput(input, frontFacing);
}

// Whether the opaque pass has screen space reflections for this draw (see
// `withScreenReflections`): in scenes with them (not views), for draws that
// aren't transmissive (whose pass has their back faces in bind group 0
// instead). Points, sprites and the like have a texture of nothing there.
fn screenReflectionsInPass() -> bool {
    return scene.viewport.z == 1.0 && draw.transmission.x == 0.0;
}

struct CappedOutput {
    @location(0) color : vec4f,
    @location(1) toneMapWeight : vec4f,
    @builtin(frag_depth) depth : f32,
}

// Back faces only (see `SLICING`)
@fragment
fn fsMainClipped(input : VertexOutput) -> CappedOutput {
    let slope = fwidth(input.position.z);
    let cap = findCap(input.worldPosition);
    if (clipped(input.worldPosition) || !cap.found) {
        discard;
    }
    screenReflectionsAllowed = screenReflectionsInPass();
    let shaded = mainOutput(capSurface(input, cap), true);
    return CappedOutput(shaded.color, shaded.toneMapWeight, capDepth(input.position, slope));
}

// DECALS
//
// A decal is drawn as the back faces of its box (a unit block mesh, so that
// it still covers the screen with the camera inside it), during the opaque
// pass between the opaque meshes and the points, with the view space normal
// and depth of the depth prepass in place of `transmissiveBackFaces` (see
// `decalCommands` in Scene3d.elm). Each pixel finds the opaque surface there
// in world coordinates, and if it's inside the box, shades it with the
// decal's material, projected along the box's Z axis (the box's X and Y map
// to texture coordinates 0 to 1), fading out on surfaces that don't face +Z,
// blended over what's there. The surface keeps its own normal (bent by the
// decal's normal map, with the box's X axis as the tangent), position and
// ambient occlusion.

@fragment
fn fsDecal(input : VertexOutput) -> FragmentOutput {
    let pixel = vec2i(input.position.xy);
    let geometry = textureLoad(transmissiveBackFaces, pixel, 0);
    let viewDepth = geometry.w;
    // the point in view space, from the pixel and its depth (undoing the
    // jitter of temporal antialiasing, see `project`)
    let p = scene.projectionMatrix;
    let ndc = vec2f(2.0 * input.position.x / scene.viewport.x - 1.0, 1.0 - 2.0 * input.position.y / scene.viewport.y) - scene.temporal.xy;
    let w = -p[2][3] * viewDepth + p[3][3];
    let viewPoint = vec3f(
        (ndc.x * w + p[2][0] * viewDepth - p[3][0]) / p[0][0],
        (ndc.y * w + p[2][1] * viewDepth - p[3][1]) / p[1][1],
        -viewDepth
    );
    let view = scene.viewMatrix;
    let viewRotation = transpose(mat3x3f(view[0].xyz, view[1].xyz, view[2].xyz));
    let worldPosition = viewRotation * (viewPoint - view[3].xyz);
    let worldNormal = safeNormalize(viewRotation * geometry.xyz);
    // into the box's coordinates (-0.5 to 0.5 along each axis)
    let m = draw.modelMatrix;
    let c0 = m[0].xyz * draw.modelScale.x;
    let c1 = m[1].xyz * draw.modelScale.y;
    let c2 = m[2].xyz * draw.modelScale.z;
    let offset = worldPosition - m[3].xyz;
    let determinant = dot(c0, cross(c1, c2));
    let local = vec3f(dot(cross(c1, c2), offset), dot(cross(c2, c0), offset), dot(cross(c0, c1), offset)) / determinant;
    let zAxis = safeNormalize(c2);
    let facing = smoothstep(0.1, 0.4, dot(worldNormal, zAxis));
    var surface = input;
    surface.worldPosition = worldPosition;
    surface.worldNormal = worldNormal;
    surface.uv = local.xy + 0.5;
    surface.uv1 = surface.uv;
    // the tangent along the box's X axis, perpendicular to the normal
    let xAxis = safeNormalize(c0);
    surface.worldTangent = vec4f(safeNormalize(xAxis - worldNormal * dot(xAxis, worldNormal)), 1.0);
    surface.color = vec4f(1.0);
    // (shaded before discarding, since texture sampling needs derivatives)
    decalShading = true;
    let shaded = shade(surface, true, true);
    if (viewDepth <= 0.0 || any(abs(local) > vec3f(0.5)) || facing <= 0.0) {
        discard;
    }
    return scaleOutput(shaded, facing * decalAlpha);
}

fn mainOutput(input : VertexOutput, frontFacing : bool) -> FragmentOutput {
    let alpha = materialAlpha(input.uv, input.uv1);
    let alphaWidth = fwidth(alpha);
    // Transmissive objects aren't in the depth prepass, so the screen space
    // ambient occlusion there belongs to whatever is behind them
    let shaded = shade(input, frontFacing, draw.transmission.x == 0.0);
    if (draw.textureParams.w == 0.0) {
        return shaded;
    }
    let coverage = cutoutCoverage(alpha, alphaWidth);
    if (coverage <= 0.0) {
        discard;
    }
    // from the material's alpha (premultiplied) to the coverage
    return scaleOutput(shaded, coverage / max(alpha, 1.0e-4));
}

// Picking (see `Scene3d.pick`) renders the single pixel under the cursor: what
// was hit, as the draw's pick id and the instance (or point) index, and where
struct PickOutput {
    @location(0) position : vec4f,
    @location(1) ids : vec4u,
}

@fragment
fn fsPick(input : VertexOutput) -> PickOutput {
    // see-through parts of textures (like sprites) can't be picked
    let alpha = materialAlpha(input.uv, input.uv1);
    if (((draw.textureFlags.x != 0.0 || draw.textureParams.w > 0.0) && alpha < alphaCutoff(0.5)) || clipped(input.worldPosition)) {
        discard;
    }
    return PickOutput(vec4f(input.worldPosition, 1.0), vec4u(draw.instancing.w, input.instance, 0u, 0u));
}

@fragment
fn fsPickClipped(input : VertexOutput) -> CappedPickOutput {
    let slope = fwidth(input.position.z);
    let cap = findCap(input.worldPosition);
    if (clipped(input.worldPosition) || !cap.found) {
        discard;
    }
    return CappedPickOutput(vec4f(cap.position, 1.0), vec4u(draw.instancing.w, input.instance, 0u, 0u), capDepth(input.position, slope));
}

struct CappedPickOutput {
    @location(0) position : vec4f,
    @location(1) ids : vec4u,
    @builtin(frag_depth) depth : f32,
}

// OUTLINES
//
// Outlined meshes are drawn into the outline mask, where the blend constant
// turns these 1s into their outline's style and whether it's visible (see
// `outlineCommands` in Scene3d.elm), leaving out see-through parts of textures
// and what's clipped, like picking.

@fragment
fn fsOutline(input : VertexOutput) -> @location(0) vec4f {
    let alpha = materialAlpha(input.uv, input.uv1);
    if (((draw.textureFlags.x != 0.0 || draw.textureParams.w > 0.0) && alpha < alphaCutoff(0.5)) || clipped(input.worldPosition)) {
        discard;
    }
    return vec4f(1.0);
}

struct CappedOutlineOutput {
    @location(0) mask : vec4f,
    @builtin(frag_depth) depth : f32,
}

// The cut surface of a clipped closed mesh
@fragment
fn fsOutlineClipped(input : VertexOutput) -> CappedOutlineOutput {
    let slope = fwidth(input.position.z);
    let cap = findCap(input.worldPosition);
    if (clipped(input.worldPosition) || !cap.found) {
        discard;
    }
    return CappedOutlineOutput(vec4f(1.0), capDepth(input.position, slope));
}

@fragment
fn fsPickGlyph(input : VertexOutput) -> PickOutput {
    if (glyphAlpha(input.uv) < 0.5 || clipped(input.worldPosition)) {
        discard;
    }
    return PickOutput(vec4f(input.worldPosition, 1.0), vec4u(draw.instancing.w, input.instance, 0u, 0u));
}

@fragment
fn fsPickLine(input : LineOutput) -> PickOutput {
    if (lineAlpha(input) < 0.5 || clipped(input.worldPosition)) {
        discard;
    }
    return PickOutput(vec4f(input.worldPosition, 1.0), vec4u(draw.instancing.w, input.index, 0u, 0u));
}

@fragment
fn fsPickPoint(input : PointOutput) -> PickOutput {
    let alpha = pointAlpha(draw.textureParams.y * scene.sceneProperties[3][0], input.pointCoord);
    if (alpha < 0.5 || clipped(input.worldPosition)) {
        discard;
    }
    return PickOutput(vec4f(input.worldPosition, 1.0), vec4u(draw.instancing.w, input.index, 0u, 0u));
}

// The depth prepass for screen space ambient occlusion: view space normal and
// depth
@fragment
fn fsGeometry(input : VertexOutput, @builtin(front_facing) frontFacing : bool) -> @location(0) vec4f {
    if ((draw.textureParams.w > 0.0 && materialAlpha(input.uv, input.uv1) < draw.textureParams.w) || clipped(input.worldPosition)) {
        discard;
    }
    return geometryOutput(input.worldPosition, input.worldNormal, frontFacing);
}

fn geometryOutput(worldPosition : vec3f, normal : vec3f, frontFacing : bool) -> vec4f {
    let normalSign = select(-1.0, 1.0, frontFacing);
    let worldNormal = safeNormalize(normal) * normalSign;
    let viewNormal = (scene.viewMatrix * vec4f(worldNormal, 0.0)).xyz;
    let viewDepth = -(scene.viewMatrix * vec4f(worldPosition, 1.0)).z;
    return vec4f(viewNormal, viewDepth);
}

@fragment
fn fsGeometryClipped(input : VertexOutput) -> CappedGeometryOutput {
    let slope = fwidth(input.position.z);
    let cap = findCap(input.worldPosition);
    if (clipped(input.worldPosition) || !cap.found) {
        discard;
    }
    return CappedGeometryOutput(geometryOutput(cap.position, cap.normal, true), capDepth(input.position, slope));
}

struct CappedGeometryOutput {
    @location(0) geometry : vec4f,
    @builtin(frag_depth) depth : f32,
}

fn screenAmbientOcclusion(position : vec2f) -> f32 {
    if (scene.shadowParameters.z == 0.0) {
        return 1.0;
    }
    return textureLoad(screenAmbientOcclusionMap, vec2i(position), 0).r;
}

// Weighted blended order-independent transparency (McGuire and Bavoil, 2013):
// transparent surfaces add their color, weighted by alpha and distance, to
// `accumulated`, and multiply `revealage` by how much of what's behind them
// they let through; `fsComposite` in `postSource` divides out the weights and
// blends the result over the opaque scene. The tone map weight is accumulated the same way.

struct AccumulateOutput {
    @location(0) accumulated : vec4f,
    @location(1) revealage : vec4f,
    @location(2) toneMapWeight : vec4f,
}

@fragment
fn fsAccumulate(input : VertexOutput, @builtin(front_facing) frontFacing : bool) -> AccumulateOutput {
    if (clipped(input.worldPosition)) {
        discard;
    }
    let shaded = foggedOutput(shade(input, frontFacing, false), input.worldPosition);
    let alpha = shaded.color.a;
    let viewDepth = abs((scene.viewMatrix * vec4f(input.worldPosition, 1.0)).z);
    let distanceWeight = clamp(0.003 / (1.0e-5 + pow(viewDepth / 5.0, 2.0) + pow(viewDepth / 200.0, 6.0)), 1.0e-4, 1.0);
    let weight = pow(min(1.0, alpha * 10.0) + 0.01, 3.0) * distanceWeight;
    var out : AccumulateOutput;
    // stay well within the range of 16 bit floats when adding up
    out.accumulated = vec4f(min(shaded.color.rgb, vec3f(4096.0)), alpha) * weight;
    out.revealage = vec4f(alpha);
    out.toneMapWeight = vec4f(shaded.toneMapWeight.r * weight);
    return out;
}

// Debug views of the surface instead of its shading (see `Scene3d.debugNormals`
// and the like, `draw.extra.w`), as display colors
fn debugColor(input : VertexOutput, frontFacing : bool) -> vec3f {
    let view = draw.extra.w;
    let normalSign = select(-1.0, 1.0, frontFacing);
    let geometricNormal = safeNormalize(input.worldNormal) * normalSign;
    if (view == 1.0) {
        let normal = normalMapped(geometricNormal, input.worldTangent, kNormalMapTexture, draw.textureParams.x);
        return normal * 0.5 + 0.5;
    }
    if (view == 2.0) {
        let tangent = input.worldTangent;
        if (dot(tangent.xyz, tangent.xyz) < 1.0e-8) {
            return vec3f(1.0, 0.0, 1.0);
        }
        let color = normalize(tangent.xyz) * 0.5 + 0.5;
        return select(color, color * 0.5, tangent.w < 0.0);
    }
    if (view == 3.0) {
        let cell = vec2i(floor(input.uv * 8.0));
        let checker = select(0.0, 0.15, ((cell.x + cell.y) & 1) == 0);
        return vec3f(fract(input.uv), 0.0) * 0.85 + checker;
    }
    // shadows: how much of the shadow casting lights reach, tinted by the
    // cascade of the first directional light
    let casters = u32(scene.shadowParameters.x);
    var lit = 0.0;
    var tint = vec3f(1.0);
    var tinted = false;
    for (var i = 0u; i < casters; i++) {
        lit += shadowFactor(i, input.worldPosition, geometricNormal);
        let info = shadowCasterAt(i);
        if (!tinted && info.z == u32(kDirectionalLight) && info.y > 0u) {
            tint = cascadeTint(info, input.worldPosition);
            tinted = true;
        }
    }
    let reached = select(1.0, lit / f32(casters), casters > 0u);
    return tint * (0.15 + 0.85 * reached);
}

fn cascadeColor(index : u32) -> vec3f {
    switch index {
        case 0u: { return vec3f(1.0, 0.4, 0.4); }
        case 1u: { return vec3f(0.4, 1.0, 0.4); }
        case 2u: { return vec3f(0.45, 0.55, 1.0); }
        default: { return vec3f(1.0, 1.0, 0.35); }
    }
}

fn cascadeTint(info : vec4u, position : vec3f) -> vec3f {
    let viewDepth = -(scene.viewMatrix * vec4f(position, 1.0)).z;
    for (var c = 0u; c < info.y; c++) {
        if (viewDepth <= shadowViews[info.x + c].parameters.x) {
            return cascadeColor(c);            // was: return colors[min(c, 3u)];
        }
    }
    return vec3f(1.0);
}

fn shade(input : VertexOutput, frontFacing : bool, useScreenAmbientOcclusion : bool) -> FragmentOutput {
    fragmentPixel = input.position.xy;
    sampleSlots(input.uv, input.uv1, input.position.xy / scene.viewport.xy);
    if (capping) {
        slotSamples[0] = vec4f(1.0); slotSamples[1] = vec4f(1.0);
        slotSamples[2] = vec4f(1.0); slotSamples[3] = vec4f(1.0);
        slotSamples[4] = vec4f(1.0); slotSamples[5] = vec4f(1.0);
        slotSamples[6] = vec4f(1.0); slotSamples[7] = vec4f(1.0);
    }

    if (draw.params.w == kScreenMaterial) {
        // a mirror or portal: its view's color and tone map weight, already
        // in the units of the high dynamic range target
        let alpha = draw.color.a;
        return FragmentOutput(
            vec4f(slotSamples[0].rgb * draw.color.rgb, alpha),
            vec4f(slotSamples[1].r * alpha, 0.0, 0.0, alpha)
        );
    }
    let colorSample = slotSamples[0];
    if (draw.extra.w != 0.0) {
        return displayOutput(vec4f(debugColor(input, frontFacing), 1.0));
    }

    let materialType = draw.params.w;
    let flags = draw.textureFlags;
    let color = draw.color;
    // vertex colors multiply premultiplied colors
    let hasVertexColor = draw.extra.y == 1.0;
    let vertexColor = vec4f(input.color.rgb * input.color.a, input.color.a);
    if (materialType == kConstantMaterial) {
        var displayColor = color;
        if (flags.x != 0.0) {
            displayColor = colorSample;
            if (any(color != vec4f(1.0))) {
                // a tinted texture (`color` is linear)
                let tinted = fromSrgb(colorSample) * color;
                return FragmentOutput(select(tinted, tinted * vertexColor, hasVertexColor), vec4f(0.0, 0.0, 0.0, select(tinted.a, tinted.a * vertexColor.a, hasVertexColor)));
            }
        }
        if (hasVertexColor) {
            let colored = fromSrgb(displayColor) * vertexColor;
            return FragmentOutput(colored, vec4f(0.0, 0.0, 0.0, colored.a));
        }
        return displayOutput(displayColor);
    } else if (materialType == kEmissiveMaterial) {
        var emitted = color;
        if (flags.x != 0.0) {
            // `color` holds the backlight
            let linearTextureColor = fromSrgb(colorSample);
            emitted = vec4f(linearTextureColor.rgb * color.x, linearTextureColor.a);
        }
        if (hasVertexColor) {
            emitted *= vertexColor;
        }
        return sceneOutput(emitted);
    }

    var materialColor = color;
    if (flags.x != 0.0) {
        materialColor = color * fromSrgb(colorSample);
    }
    if (hasVertexColor) {
        materialColor *= vertexColor;
    }
    if (decalShading) {
        decalAlpha = materialColor.a;
        materialColor = vec4f(materialColor.rgb * inverseAlpha(materialColor.a), 1.0);
    }
    let roughness = floatProperty(draw.params.x, flags.y);
    let metallic = floatProperty(draw.params.y, flags.z);
    var ambientOcclusion = floatProperty(draw.params.z, flags.w);
    if (draw.extra.y == 2.0) {
        ambientOcclusion *= input.uv1.x;
    }
    if (useScreenAmbientOcclusion) {
        ambientOcclusion *= screenAmbientOcclusion(input.position.xy);
    }

    let normalSign = select(-1.0, 1.0, frontFacing);
    let originalNormal = normalize(input.worldNormal) * normalSign;
    let normalDirection = normalMapped(originalNormal, input.worldTangent, kNormalMapTexture, draw.textureParams.x);
    let surfacePosition = input.worldPosition;

    if (materialType == kTriplanarMaterial) {
        return sceneOutput(vec4f(triplanarLighting(surfacePosition, originalNormal, materialColor, ambientOcclusion), 1.0));
    }
    if (materialType == kLambertianMaterial) {
        let linearColor = lambertianLighting(surfacePosition, normalDirection, materialColor.rgb, ambientOcclusion);
        return sceneOutput(vec4f(linearColor, materialColor.a));
    }

    let directionToCamera = getDirectionToCamera(surfacePosition);
    if (draw.emission.w == 1.0) {
        let surface = makeSurface(surfacePosition, normalDirection, originalNormal, input.worldTangent, directionToCamera, materialColor.rgb, roughness, metallic, ambientOcclusion);
        return sceneOutput(vec4f(enterpriseLighting(surface), materialColor.a));
    }
    let linearColor = physicalLighting(surfacePosition, normalDirection, materialColor.rgb, directionToCamera, roughness, metallic, ambientOcclusion);
    return sceneOutput(vec4f(linearColor, materialColor.a));
}
"""


{-| The waves of water surfaces (see `Types.WaterResources`), made every frame.
-}
waterWaveSource : String
waterWaveSource =
    """
// Ocean waves for water surfaces (see `WATER` in `source`), made each frame
// in three cascades of 256 x 256 tiling textures of different sizes, each
// with its own band of wavelengths (Tessendorf, "Simulating Ocean Water"):
//
// 1. `csWaterSpectrum`: the waves' amplitudes at the current time, from a
//    JONSWAP spectrum for the wind speed and how far it blows over the water
//    (the fetch), spread around the wind direction (Horvath, "Empirical
//    directional wave spectra for computer graphics"), with random phases.
//    Eight real fields go into four complex ones: sideways and vertical
//    displacement and their derivatives.
// 2. `csWaterFft` (twice): inverse fast Fourier transforms of the rows, then of
//    the columns (Stockham, in workgroup memory).
// 3. `csWaterAssemble`: displacements, how much they squeeze the surface (for
//    foam where it folds over, see `fsWater`), and slopes with their squares
//    (whose mip levels give the variance of the slopes, for roughness).
//
// The spectrum and its transform are two layers per cascade of complex
// numbers, two to a texel.

struct Water {
    center_time : vec4f,
    xAxis_half : vec4f,
    yAxis_half : vec4f,
    // the wind along the axes (in meters per second), how far it blows over
    // the water (in meters), 1 if there is water
    wind : vec4f,
    color_clarity : vec4f,
    unused : vec4f,
}

@group(0) @binding(0) var<uniform> water : Water;
@group(0) @binding(1) var waveInput : texture_2d_array<f32>;
@group(0) @binding(2) var waveOutput : texture_storage_2d_array<rgba32float, write>;
@group(0) @binding(3) var displacementOutput : texture_storage_2d_array<rgba16float, write>;
@group(0) @binding(4) var slopeOutput : texture_storage_2d_array<rgba16float, write>;

const kN = 256u;
const kPi = 3.14159265359;
const kGravity = 9.81;
// surface tension over density, for capillary waves
const kSurfaceTension = 0.000074;
// how far the waves move sideways (towards their crests)
const kChoppiness = 0.9;

override fftColumns : bool = false;

fn cascadeSize(cascade : u32) -> f32 {
    return select(select(7.3, 61.0, cascade == 1u), 500.0, cascade == 0u);
}

// The wavenumbers (2 pi / wavelength) each cascade has: waves too short for
// the next cascade's tile, about six of them per tile
fn cascadeBand(cascade : u32) -> vec2f {
    let cut0 = 2.0 * kPi / 61.0 * 6.0;
    let cut1 = 2.0 * kPi / 7.3 * 6.0;
    return select(select(vec2f(cut1, 1.0e9), vec2f(cut0, cut1), cascade == 1u), vec2f(0.0, cut0), cascade == 0u);
}

// A random point in the unit cube for each integer point (PCG3D)
fn waveHash(p : vec3u) -> vec3f {
    var v = p * 1664525u + 1013904223u;
    v.x += v.y * v.z;
    v.y += v.z * v.x;
    v.z += v.x * v.y;
    v = v ^ (v >> vec3u(16u));
    v.x += v.y * v.z;
    v.y += v.z * v.x;
    v.z += v.x * v.y;
    return vec3f(v) * (1.0 / 4294967296.0);
}

// Two independent normally distributed numbers (Box-Muller)
fn gaussianPair(cell : vec2u, cascade : u32) -> vec2f {
    let random = waveHash(vec3u(cell, cascade));
    let radius = sqrt(-2.0 * log(max(random.x, 1.0e-7)));
    let angle = 2.0 * kPi * random.y;
    return radius * vec2f(cos(angle), sin(angle));
}

fn angularFrequency(k : f32) -> f32 {
    return sqrt(kGravity * k + kSurfaceTension * k * k * k);
}

fn jonswap(omega : f32, peak : f32, alpha : f32) -> f32 {
    let sigma = select(0.09, 0.07, omega <= peak);
    let r = exp(-(omega - peak) * (omega - peak) / (2.0 * sigma * sigma * peak * peak));
    return alpha * kGravity * kGravity / pow(omega, 5.0) * exp(-1.25 * pow(peak / omega, 4.0)) * pow(3.3, r);
}

// How waves spread around the wind direction (`theta` away from it): longer
// waves than the peak spread more, shorter ones less
fn spreading(theta : f32, omega : f32, peak : f32, windSpeed : f32) -> f32 {
    let ratio = omega / peak;
    var s = 0.0;
    if (ratio <= 1.0) {
        s = 6.97 * pow(ratio, 4.06);
    } else {
        s = 9.77 * pow(ratio, -2.33 - 1.45 * (windSpeed * peak / kGravity - 1.17));
    }
    s = clamp(s, 0.3, 40.0);
    // normalized: the integral of cos(theta / 2)^(2 s) is about
    // 2 sqrt(pi / (s + 1/4))
    return pow(abs(cos(0.5 * theta)), 2.0 * s) * 0.5 * sqrt((s + 0.25) / kPi);
}

// The amplitude of the wave with wave vector k (in a tile of the given size)
// at time 0
fn amplitude(k : vec2f, cell : vec2u, cascade : u32, size : f32) -> vec2f {
    let kLength = length(k);
    let band = cascadeBand(cascade);
    if (kLength < 1.0e-6 || kLength < band.x || kLength >= band.y) {
        return vec2f(0.0);
    }
    let windSpeed = max(length(water.wind.xy), 0.1);
    let fetch = water.wind.z;
    let alpha = max(0.076 * pow(windSpeed * windSpeed / (fetch * kGravity), 0.22), 0.0081);
    // (no further below the peak of a fully developed sea)
    let peak = max(22.0 * pow(kGravity * kGravity / (windSpeed * fetch), 1.0 / 3.0), 0.855 * kGravity / windSpeed);
    let omega = angularFrequency(kLength);
    let dOmegaDk = (kGravity + 3.0 * kSurfaceTension * kLength * kLength) / (2.0 * omega);
    let theta = atan2(k.y, k.x) - atan2(water.wind.y, water.wind.x);
    let spectrum = jonswap(omega, peak, alpha) * spreading(theta, omega, peak, windSpeed) * dOmegaDk / kLength;
    let dk = 2.0 * kPi / size;
    // (with the wave of the opposite wave vector, part the variance of the
    // waves in this cell of the spectrum)
    return gaussianPair(cell, cascade) * sqrt(0.25 * spectrum * dk * dk);
}

fn complexMultiply(a : vec2f, b : vec2f) -> vec2f {
    return vec2f(a.x * b.x - a.y * b.y, a.x * b.y + a.y * b.x);
}

// a + i b
fn packComplex(a : vec2f, b : vec2f) -> vec2f {
    return vec2f(a.x - b.y, a.y + b.x);
}

@compute @workgroup_size(8, 8, 1)
fn csWaterSpectrum(@builtin(global_invocation_id) id : vec3u) {
    if (id.x >= kN || id.y >= kN) {
        return;
    }
    let cascade = id.z;
    let size = cascadeSize(cascade);
    let n = vec2i(id.xy);
    let wrapped = select(n, n - i32(kN), n >= vec2i(i32(kN / 2u)));
    let k = vec2f(wrapped) * (2.0 * kPi / size);
    let kLength = length(k);
    var first = vec4f(0.0);
    var second = vec4f(0.0);
    if (kLength > 1.0e-6) {
        let opposite = (vec2u(kN) - id.xy) % vec2u(kN);
        let h0 = amplitude(k, id.xy, cascade, size);
        let h0Opposite = amplitude(-k, opposite, cascade, size);
        let phase = angularFrequency(kLength) * water.center_time.w;
        let rotation = vec2f(cos(phase), sin(phase));
        // h0(k) e^(i omega t) + conj(h0(-k)) e^(-i omega t)
        let h = complexMultiply(h0, rotation) + complexMultiply(vec2f(h0Opposite.x, -h0Opposite.y), vec2f(rotation.x, -rotation.y));
        let ih = vec2f(-h.y, h.x);
        let unit = k / kLength;
        // sideways displacement (towards crests, which sharpens them, as for
        // Gerstner waves), height and their derivatives
        let dx = unit.x * ih;
        let dy = unit.y * ih;
        let dxdy = -(k.x * k.y / kLength) * h;
        let dhdx = k.x * ih;
        let dhdy = k.y * ih;
        let dxdx = -(k.x * k.x / kLength) * h;
        let dydy = -(k.y * k.y / kLength) * h;
        first = vec4f(packComplex(dx, dy), packComplex(h, dxdy));
        second = vec4f(packComplex(dhdx, dhdy), packComplex(dxdx, dydy));
    }
    textureStore(waveOutput, id.xy, 2u * cascade, first);
    textureStore(waveOutput, id.xy, 2u * cascade + 1u, second);
}

// a line of the transform: the two texels of each of its points
var<workgroup> fftLine : array<vec4f, 512>;

fn rotateBoth(v : vec4f, w : vec2f) -> vec4f {
    return vec4f(complexMultiply(v.xy, w), complexMultiply(v.zw, w));
}

@compute @workgroup_size(128, 1, 1)
fn csWaterFft(@builtin(local_invocation_id) local : vec3u, @builtin(workgroup_id) groupId : vec3u) {
    let j = local.x;
    let cascade = groupId.z;
    for (var part = 0u; part < 2u; part++) {
        let index = j + part * 128u;
        let texel = select(vec2u(index, groupId.y), vec2u(groupId.y, index), fftColumns);
        fftLine[2u * index] = textureLoad(waveInput, texel, 2u * cascade, 0);
        fftLine[2u * index + 1u] = textureLoad(waveInput, texel, 2u * cascade + 1u, 0);
    }
    workgroupBarrier();
    for (var span = 1u; span < kN; span *= 2u) {
        let k = j % span;
        let angle = kPi * f32(k) / f32(span);
        let w = vec2f(cos(angle), sin(angle));
        let a0 = fftLine[2u * j];
        let a1 = fftLine[2u * j + 1u];
        let b0 = rotateBoth(fftLine[2u * (j + 128u)], w);
        let b1 = rotateBoth(fftLine[2u * (j + 128u) + 1u], w);
        workgroupBarrier();
        let outIndex = (j - k) * 2u + k;
        fftLine[2u * outIndex] = a0 + b0;
        fftLine[2u * outIndex + 1u] = a1 + b1;
        fftLine[2u * (outIndex + span)] = a0 - b0;
        fftLine[2u * (outIndex + span) + 1u] = a1 - b1;
        workgroupBarrier();
    }
    for (var part = 0u; part < 2u; part++) {
        let index = j + part * 128u;
        let texel = select(vec2u(index, groupId.y), vec2u(groupId.y, index), fftColumns);
        textureStore(waveOutput, texel, 2u * cascade, fftLine[2u * index]);
        textureStore(waveOutput, texel, 2u * cascade + 1u, fftLine[2u * index + 1u]);
    }
}

@compute @workgroup_size(8, 8, 1)
fn csWaterAssemble(@builtin(global_invocation_id) id : vec3u) {
    if (id.x >= kN || id.y >= kN) {
        return;
    }
    let cascade = id.z;
    let first = textureLoad(waveInput, id.xy, 2u * cascade, 0);
    let second = textureLoad(waveInput, id.xy, 2u * cascade + 1u, 0);
    let dxdx = 1.0 + kChoppiness * second.z;
    let dydy = 1.0 + kChoppiness * second.w;
    // how much the sideways displacement squeezes the surface (adding up the
    // cascades' gives about the Jacobian minus 1, see `fsWater`)
    let squeeze = kChoppiness * (second.z + second.w);
    let slope = vec2f(second.x / max(dxdx, 0.25), second.y / max(dydy, 0.25));
    textureStore(displacementOutput, id.xy, cascade, vec4f(kChoppiness * first.xy, first.z, squeeze));
    textureStore(slopeOutput, id.xy, cascade, vec4f(slope, slope * slope));
}
"""


{-| The noise textures of clouds (see `Types.CloudResources`), each generated
once by a compute shader the first time clouds are drawn.
-}
cloudNoiseSource : String
cloudNoiseSource =
    """
// Tiling noise for clouds (see `CLOUDS` in `source`), generated once: the
// shape noise (red: Perlin-Worley; green, blue, alpha: Worley at 4, 8 and 16
// cells per tile), the detail noise (Worley at 2, 4 and 8 cells per tile) and
// the weather map (red: where there are clouds; green: how tall they get).
// Worley noise here is 1 minus the distance to the nearest of one random
// point per cell, so cells are bright blobs.

@group(0) @binding(0) var noiseOutput : texture_storage_3d<rgba8unorm, write>;
@group(0) @binding(1) var weatherOutput : texture_storage_2d<rgba8unorm, write>;

// A random point in the unit cube for each integer point (PCG3D)
fn hash3(p : vec3u) -> vec3f {
    var v = p * 1664525u + 1013904223u;
    v.x += v.y * v.z;
    v.y += v.z * v.x;
    v.z += v.x * v.y;
    v = v ^ (v >> vec3u(16u));
    v.x += v.y * v.z;
    v.y += v.z * v.x;
    v.z += v.x * v.y;
    return vec3f(v) * (1.0 / 4294967296.0);
}

fn wrap(c : vec3i, period : i32) -> vec3u {
    return vec3u(((c % vec3i(period)) + vec3i(period)) % vec3i(period));
}

// Worley noise at a point of the tile (0 to 1), with `period` cells along it
fn worley(p : vec3f, period : i32, seed : u32) -> f32 {
    let scaled = p * f32(period);
    let cell = vec3i(floor(scaled));
    let local = scaled - vec3f(cell);
    var nearest = 1.0e9;
    for (var z = -1; z <= 1; z++) {
        for (var y = -1; y <= 1; y++) {
            for (var x = -1; x <= 1; x++) {
                let offset = vec3i(x, y, z);
                let feature = vec3f(offset) + hash3(wrap(cell + offset, period) + vec3u(seed * 7919u)) - local;
                nearest = min(nearest, dot(feature, feature));
            }
        }
    }
    return 1.0 - min(sqrt(nearest), 1.0);
}

// Three octaves of Worley noise, stretched to cover about 0 to 1 (they
// would mostly be between 0.3 and 0.7)
fn worleyOctaves(p : vec3f, period : i32, seed : u32) -> f32 {
    let sum = worley(p, period, seed) * 0.625 + worley(p, period * 2, seed + 1u) * 0.25 + worley(p, period * 4, seed + 2u) * 0.125;
    return saturate((sum - 0.25) / 0.47);
}

fn gradientAt(c : vec3i, period : i32, seed : u32) -> vec3f {
    return normalize(hash3(wrap(c, period) + vec3u(seed * 104729u)) * 2.0 - 1.0 + vec3f(1.0e-5));
}

fn corner(cell : vec3i, offset : vec3i, local : vec3f, period : i32, seed : u32) -> f32 {
    return dot(gradientAt(cell + offset, period, seed), local - vec3f(offset));
}

// Perlin noise (about -1 to 1), with `period` cells along the tile
fn perlin(p : vec3f, period : i32, seed : u32) -> f32 {
    let scaled = p * f32(period);
    let cell = vec3i(floor(scaled));
    let f = scaled - vec3f(cell);
    let u = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
    let x00 = mix(corner(cell, vec3i(0, 0, 0), f, period, seed), corner(cell, vec3i(1, 0, 0), f, period, seed), u.x);
    let x10 = mix(corner(cell, vec3i(0, 1, 0), f, period, seed), corner(cell, vec3i(1, 1, 0), f, period, seed), u.x);
    let x01 = mix(corner(cell, vec3i(0, 0, 1), f, period, seed), corner(cell, vec3i(1, 0, 1), f, period, seed), u.x);
    let x11 = mix(corner(cell, vec3i(0, 1, 1), f, period, seed), corner(cell, vec3i(1, 1, 1), f, period, seed), u.x);
    return mix(mix(x00, x10, u.y), mix(x01, x11, u.y), u.z);
}

// Octaves of Perlin noise, from 0 to 1
fn perlinOctaves(p : vec3f, period : i32, octaves : i32, seed : u32) -> f32 {
    var sum = 0.0;
    var amplitude = 1.0;
    var total = 0.0;
    var frequency = period;
    for (var i = 0; i < octaves; i++) {
        sum += perlin(p, frequency, seed + u32(i)) * amplitude;
        total += amplitude;
        amplitude *= 0.5;
        frequency *= 2;
    }
    return saturate(sum / total * 0.9 + 0.5);
}

@compute @workgroup_size(4, 4, 4)
fn csCloudShapeNoise(@builtin(global_invocation_id) id : vec3u) {
    let size = textureDimensions(noiseOutput);
    if (any(id >= size)) {
        return;
    }
    let p = (vec3f(id) + 0.5) / vec3f(size);
    let perlinValue = perlinOctaves(p, 4, 4, 1u);
    let cells = worleyOctaves(p, 4, 10u);
    // Perlin noise dilated by Worley noise: billowy blobs that still connect
    // (stretched to about 0 to 1 as well)
    let perlinWorley = saturate((cells + perlinValue * (1.0 - cells) - 0.55) / 0.35);
    textureStore(noiseOutput, id, vec4f(perlinWorley, cells, worleyOctaves(p, 8, 20u), worleyOctaves(p, 16, 30u)));
}

@compute @workgroup_size(4, 4, 4)
fn csCloudDetailNoise(@builtin(global_invocation_id) id : vec3u) {
    let size = textureDimensions(noiseOutput);
    if (any(id >= size)) {
        return;
    }
    let p = (vec3f(id) + 0.5) / vec3f(size);
    textureStore(noiseOutput, id, vec4f(worleyOctaves(p, 2, 40u), worleyOctaves(p, 4, 50u), worleyOctaves(p, 8, 60u), 1.0));
}

@compute @workgroup_size(8, 8, 1)
fn csCloudWeather(@builtin(global_invocation_id) id : vec3u) {
    let size = textureDimensions(weatherOutput);
    if (any(id.xy >= size)) {
        return;
    }
    let p = vec3f((vec2f(id.xy) + 0.5) / vec2f(size), 0.0);
    let cells = worleyOctaves(p, 6, 70u);
    // patches of cloud, clumped into cells
    let coverage = saturate((perlinOctaves(p, 4, 5, 80u) - 0.5) * 2.2 + 0.5 + (cells - 0.5) * 0.6);
    let height = saturate((perlinOctaves(p, 3, 3, 90u) - 0.33) / 0.32);
    textureStore(weatherOutput, id.xy, vec4f(coverage, height, 0.0, 1.0));
}
"""


{-| Tone mapping and gamma correction, shared by both shader modules.
-}
toneMappingSource : String
toneMappingSource =
    """
fn gammaCorrect(u : f32) -> f32 {
    if (u <= 0.0031308) {
        return 12.92 * u;
    }
    return 1.055 * pow(u, 1.0 / 2.4) - 0.055;
}

fn gammaCorrectedColor(color : vec3f) -> vec3f {
    return vec3f(gammaCorrect(color.r), gammaCorrect(color.g), gammaCorrect(color.b));
}

fn reinhardLuminanceToneMap(color : vec3f) -> vec3f {
    let luminance = 0.2126 * color.r + 0.7152 * color.g + 0.0722 * color.b;
    let scale = 1.0 / (1.0 + luminance);
    return gammaCorrectedColor(color * scale);
}

fn reinhardPerChannelToneMap(color : vec3f) -> vec3f {
    return gammaCorrectedColor(color / (color + 1.0));
}

fn extendedReinhardToneMap(x : f32, xMax : f32) -> f32 {
    return x * (1.0 + (x / (xMax * xMax))) / (1.0 + x);
}

fn extendedReinhardLuminanceToneMap(color : vec3f, overexposureLimit : f32) -> vec3f {
    let luminance = 0.2126 * color.r + 0.7152 * color.g + 0.0722 * color.b;
    let scaledLuminance = extendedReinhardToneMap(luminance, overexposureLimit);
    let scale = scaledLuminance / luminance;
    return gammaCorrectedColor(color * scale);
}

fn extendedReinhardPerChannelToneMap(color : vec3f, overexposureLimit : f32) -> vec3f {
    return gammaCorrectedColor(vec3f(
        extendedReinhardToneMap(color.r, overexposureLimit),
        extendedReinhardToneMap(color.g, overexposureLimit),
        extendedReinhardToneMap(color.b, overexposureLimit)
    ));
}

fn hableFilmicHelper(color : vec3f) -> vec3f {
    let a = 0.15;
    let b = 0.5;
    let c = 0.1;
    let d = 0.2;
    let e = 0.02;
    let f = 0.3;
    return (color * (a * color + c * b) + d * e) / (color * (a * color + b) + d * f) - e / f;
}

fn hableFilmicToneMap(color : vec3f) -> vec3f {
    let exposureBias = 2.0;
    let unscaled = hableFilmicHelper(exposureBias * color);
    let scale = 1.0 / hableFilmicHelper(vec3f(11.2));
    return gammaCorrectedColor(scale * unscaled);
}

fn toneMap(color : vec3f, toneMapType : f32, toneMapParam : f32) -> vec3f {
    if (toneMapType == 0.0) {
        return gammaCorrectedColor(color);
    } else if (toneMapType == 1.0) {
        return reinhardLuminanceToneMap(color);
    } else if (toneMapType == 2.0) {
        return reinhardPerChannelToneMap(color);
    } else if (toneMapType == 3.0) {
        return extendedReinhardLuminanceToneMap(color, toneMapParam);
    } else if (toneMapType == 4.0) {
        return extendedReinhardPerChannelToneMap(color, toneMapParam);
    } else if (toneMapType == 5.0) {
        return hableFilmicToneMap(color);
    }
    return vec3f(0.0);
}

"""


{-| Full screen passes and compute shaders that work on the rendered image,
in one shader module (every resource has its own binding number, so that each
pipeline only binds what its entry points use):

  - `fsPost`: the final pass, which applies bloom and automatic exposure, then
    tone maps and gamma corrects the high dynamic range render target into the
    canvas, as much as the tone map weight says (constant colors are only gamma
    corrected, which turns them back into their exact display colors).
  - `fsComposite`: blends the order-independent transparency targets (see
    `fsAccumulate`) over the opaque scene.
  - `fsAmbientOcclusion`, `fsBlurHorizontal` and `fsBlurVertical`: screen space
    ambient occlusion from the view space normals and depths that `fsGeometry`
    renders in a depth prepass, then a depth-aware blur.
  - `fsBloomDownsample(First)` and `fsBloomUpsample`: physically based bloom
    (as in Jimenez' "Next Generation Post Processing in Call of Duty: Advanced
    Warfare"): a mip chain of ever blurrier copies of the image, added back
    together from the smallest up.
  - `csCull`: frustum culling of instances, for indirect draws.
  - `csHistogram` and `csAverage`: automatic exposure from a histogram of the
    log luminance of the image, averaging the middle 80% of it.

-}
postSource : String
postSource =
    toneMappingSource
        ++ """
struct Effects {
    // toneMapType, toneMapParam, bloom strength (0 for no bloom), number of
    // bloom mip levels
    toneMapping : vec4f,
    // 1 for automatic exposure, reference luminance of the given exposure
    // (which the image is relative to), minimum and maximum reference
    // luminance
    exposure : vec4f,
    // exposure compensation in stops, unused, unused, unused
    exposureCompensation : vec4f,
    // ambient occlusion radius in meters, strength, projection matrix x and y
    // scale
    ambientOcclusion : vec4f,
    // 0 for perspective projection, 1 for orthographic, unused, unused,
    // unused
    projection : vec4f,
    // depth of field (see `fsDepthOfField`): focus distance and focus range
    // in meters, largest blur radius in pixels, 1 if enabled
    depthOfField : vec4f,
    // motion blur strength (see `fsMotionBlur`), unused, unused, unused
    motion : vec4f,
}

struct Exposure {
    // what to multiply the image by
    scale : f32,
}

@group(0) @binding(0) var<uniform> effects : Effects;
@group(0) @binding(1) var hdrTexture : texture_2d<f32>;
@group(0) @binding(2) var toneMapWeightTexture : texture_2d<f32>;
// what bloom passes read from, and the finished bloom for `fsPost`
@group(0) @binding(3) var sourceTexture : texture_2d<f32>;
@group(0) @binding(4) var linearSampler : sampler;
@group(0) @binding(5) var<storage, read> exposure : Exposure;
@group(0) @binding(6) var<storage, read_write> exposureResult : Exposure;
@group(0) @binding(7) var<storage, read_write> histogram : array<atomic<u32>, 256>;
// view space normal and depth (0 where there's nothing), see `fsGeometry`
@group(0) @binding(8) var geometryTexture : texture_2d<f32>;
@group(0) @binding(9) var ambientOcclusionTexture : texture_2d<f32>;
// transparent surfaces, see `fsAccumulate`
@group(0) @binding(10) var accumulatedTexture : texture_2d<f32>;
@group(0) @binding(11) var revealageTexture : texture_2d<f32>;
@group(0) @binding(12) var accumulatedToneMapWeightTexture : texture_2d<f32>;
// GPU culling, see `csCull`
@group(0) @binding(13) var<storage, read> cullInstances : array<mat4x4f>;
@group(0) @binding(14) var<storage, read_write> cullVisibleInstances : array<u32>;
@group(0) @binding(15) var<storage, read_write> indirectArguments : array<atomic<u32>>;
@group(0) @binding(16) var<storage, read> cullJobs : array<CullJob>;
// the shadow views (six vectors each, see `ShadowView` in `source`), and the
// draws to cull that aren't instanced, see `csCullDraws`
@group(0) @binding(19) var<storage, read> cullShadowViews : array<vec4f>;
@group(0) @binding(20) var<storage, read> drawCullJobs : array<DrawCullJob>;
// occlusion culling, see `OCCLUSION CULLING`: the depth pyramids of this frame
// and the last, their cameras, which phase of culling this is, and the level
// of the pyramid being made
@group(0) @binding(50) var hiZ : texture_2d<f32>;
@group(0) @binding(51) var hiZPrevious : texture_2d<f32>;
@group(0) @binding(52) var<storage, read> hiZView : HiZView;
@group(0) @binding(53) var<storage, read> hiZPreviousView : HiZView;
@group(0) @binding(54) var<uniform> cullPhase : vec4u;
@group(0) @binding(55) var hiZOutput : texture_storage_2d<r32float, read_write>;
@group(0) @binding(56) var<uniform> hiZLevel : vec4u;
// screen space reflections, see `fsScreenReflections`
@group(0) @binding(57) var<uniform> screenReflections : ScreenReflections;
@group(0) @binding(58) var reflectionHistory : texture_2d<f32>;
@group(0) @binding(59) var reflectionCamera : texture_2d<f32>;
// the depth buffer of the opaque objects, see `fsTransmissionCopy`
@group(0) @binding(17) var opaqueDepth : texture_depth_2d;
@group(0) @binding(18) var opaqueDepthMultisampled : texture_depth_multisampled_2d;
// temporal antialiasing, see `fsTemporalResolve`
@group(0) @binding(24) var historyTexture : texture_2d<f32>;
@group(0) @binding(25) var historyToneMapWeightTexture : texture_2d<f32>;
@group(0) @binding(26) var motionTexture : texture_2d<f32>;
@group(0) @binding(27) var previousViewsTexture : texture_2d<f32>;
@group(0) @binding(28) var<storage, read_write> temporalFrame : array<u32>;
@group(0) @binding(29) var<storage, read_write> sceneSlots : array<vec4f>;

// An instanced draw to cull
struct CullJob {
    // the transformation of the instanced entity
    parent : mat4x4f,
    // bounding sphere of the draw, relative to the instanced entity
    sphere : vec4f,
    // first instance, number of instances, first entry in the list of visible
    // instances, index of the instance count in the indirect draw arguments
    range : vec4u,
    // the views to cull for (see `cullView`), each with its own list of
    // visible instances and indirect draw arguments following the first
    views : vec4u,
    // the view frustum of the main view: a point is inside if
    // dot(xyz, point) + w >= 0 for every plane
    planes : array<vec4f, 6>,
}

// A draw to cull that isn't instanced: it's drawn in each of its views where
// its bounding sphere is inside the view frustum
struct DrawCullJob {
    // world coordinates
    sphere : vec4f,
    // index of the instance count in the first view's indirect draw arguments
    // (the other views' follow it), then the views (see `cullView`), then
    // how it's occlusion culled (see `kOcclusionEarlyAndLate`)
    range : vec4u,
    planes : array<vec4f, 6>,
}

// Screen space reflections (see `fsScreenReflections`)
struct ScreenReflections {
    // the camera's view matrix
    view : mat4x4f,
    // farthest distance a ray goes in meters (it stops at the edge of the
    // screen anyway), unused, unused, unused
    settings : vec4f,
}

// The camera a depth pyramid was made with (see `OCCLUSION CULLING`)
struct HiZView {
    // (with OpenGL style depth, see `project` in `source`)
    viewProjection : mat4x4f,
    // width and height of its first level, number of levels, 1 if it was made
    size : vec4u,
    // width and height of the depth buffer it was made from, in pixels
    screen : vec4f,
}

@vertex
fn vsPost(@builtin(vertex_index) vertexIndex : u32) -> @builtin(position) vec4f {
    // a triangle covering the whole render target
    let corner = vec2f(f32((vertexIndex << 1u) & 2u), f32(vertexIndex & 2u));
    return vec4f(corner * 2.0 - 1.0, 0.0, 1.0);
}

// TEMPORAL ANTIALIASING
//
// Every frame is rendered from a slightly different position within each
// pixel (the jitter in `Scene.temporal`, from a Halton sequence), and blended
// with the frames before (the history), found where each pixel was in the last
// frame by its motion vector (see `fsMotion`). Where the history doesn't look
// like the neighbourhood of the pixel in this frame (something moved in or out
// of view), it's clamped to it (in YCoCg, to the mean and spread of the
// neighbourhood's colors, as in Salvi's variance clipping). Clamping each
// channel rather than clipping towards the middle (as Playdead do) keeps
// greys steady, whose chroma hardly varies.

const kTemporalSamples = 16u;
// how much of each new frame goes into the image
const kTemporalBlend = 0.1;
// see `Scene` in `source`
const kSceneSlotVectors = 64u;
const kSceneViewportVector = 13u;
const kSceneTemporalVector = 43u;

@compute @workgroup_size(1)
fn csTemporalFrame() {
    temporalFrame[0] = temporalFrame[0] + 1u;
}

fn halton(index : u32, base : u32) -> f32 {
    var result = 0.0;
    var fraction = 1.0;
    var i = index;
    while (i > 0u) {
        fraction /= f32(base);
        result += fraction * f32(i % base);
        i /= base;
    }
    return result;
}

// The jitter of every scene slot that asks for it, in normalized device
// coordinates
@compute @workgroup_size(64)
fn csTemporalJitter(@builtin(global_invocation_id) id : vec3u) {
    let base = id.x * kSceneSlotVectors;
    if (base + kSceneSlotVectors > arrayLength(&sceneSlots)) {
        return;
    }
    let temporal = sceneSlots[base + kSceneTemporalVector];
    if (temporal.w != 1.0) {
        return;
    }
    let viewport = sceneSlots[base + kSceneViewportVector].xy;
    let index = temporalFrame[0] % kTemporalSamples + 1u;
    let offset = vec2f(halton(index, 2u), halton(index, 3u)) - 0.5;
    sceneSlots[base + kSceneTemporalVector] = vec4f(2.0 * offset / max(viewport, vec2f(1.0)), temporal.zw);
}

fn temporalLuminance(c : vec3f) -> f32 {
    return dot(c, vec3f(0.2126, 0.7152, 0.0722));
}

fn toYCoCg(c : vec3f) -> vec3f {
    return vec3f(0.25 * c.r + 0.5 * c.g + 0.25 * c.b, 0.5 * c.r - 0.5 * c.b, -0.25 * c.r + 0.5 * c.g - 0.25 * c.b);
}

fn fromYCoCg(c : vec3f) -> vec3f {
    return vec3f(c.x + c.y - c.z, c.x + c.z, c.x - c.y - c.z);
}

// The history between two texels, with a Catmull-Rom filter (sharper than
// bilinear, which would blur it a little more every frame), in five bilinear
// samples
fn sampleHistory(uv : vec2f) -> vec4f {
    let size = vec2f(textureDimensions(historyTexture));
    let position = uv * size;
    let center = floor(position - 0.5) + 0.5;
    let f = position - center;
    let w0 = f * (-0.5 + f * (1.0 - 0.5 * f));
    let w1 = 1.0 + f * f * (-2.5 + 1.5 * f);
    let w2 = f * (0.5 + f * (2.0 - 1.5 * f));
    let w3 = f * f * (-0.5 + 0.5 * f);
    let w12 = w1 + w2;
    let t0 = (center - 1.0) / size;
    let t3 = (center + 2.0) / size;
    let t12 = (center + w2 / w12) / size;
    let a = w12.x * w0.y;
    let b = w0.x * w12.y;
    let c = w12.x * w12.y;
    let d = w3.x * w12.y;
    let e = w12.x * w3.y;
    let sum = textureSampleLevel(historyTexture, linearSampler, vec2f(t12.x, t0.y), 0.0) * a
        + textureSampleLevel(historyTexture, linearSampler, vec2f(t0.x, t12.y), 0.0) * b
        + textureSampleLevel(historyTexture, linearSampler, t12, 0.0) * c
        + textureSampleLevel(historyTexture, linearSampler, vec2f(t3.x, t12.y), 0.0) * d
        + textureSampleLevel(historyTexture, linearSampler, vec2f(t12.x, t3.y), 0.0) * e;
    return max(sum / (a + b + c + d + e), vec4f(0.0));
}

struct TemporalOutput {
    @location(0) color : vec4f,
    @location(1) toneMapWeight : vec4f,
}

@fragment
fn fsTemporalResolve(@builtin(position) position : vec4f) -> TemporalOutput {
    let pixel = vec2i(position.xy);
    let last = vec2i(textureDimensions(hdrTexture)) - 1;
    let current = textureLoad(hdrTexture, pixel, 0);
    let currentWeight = textureLoad(toneMapWeightTexture, pixel, 0).r;
    // the mean and spread of the neighbourhood, and the nearest surface in
    // it, whose motion is used (so that edges of moving objects move with
    // them)
    var sum = vec4f(0.0);
    var sumSquares = vec4f(0.0);
    var lowest = vec4f(1.0e9);
    var highest = vec4f(-1.0e9);
    var lowestWeight = currentWeight;
    var highestWeight = currentWeight;
    var nearest = -1.0;
    var nearestPixel = pixel;
    for (var y = -1; y <= 1; y++) {
        for (var x = -1; x <= 1; x++) {
            let p = clamp(pixel + vec2i(x, y), vec2i(0), last);
            let c = textureLoad(hdrTexture, p, 0);
            let v = vec4f(toYCoCg(c.rgb), c.a);
            sum += v;
            sumSquares += v * v;
            lowest = min(lowest, v);
            highest = max(highest, v);
            let w = textureLoad(toneMapWeightTexture, p, 0).r;
            lowestWeight = min(lowestWeight, w);
            highestWeight = max(highestWeight, w);
            let depth = textureLoad(opaqueDepth, p, 0);
            if (depth > nearest) {
                nearest = depth;
                nearestPixel = p;
            }
        }
    }
    let currentOutput = TemporalOutput(current, vec4f(currentWeight, 0.0, 0.0, 0.0));
    // nothing to blend with in the first frame (see `previousViews` in
    // `source`)
    if (textureLoad(previousViewsTexture, vec2i(3, 0), 0).w != 1.0) {
        return currentOutput;
    }
    let size = vec2f(last + 1);
    let motion = textureLoad(motionTexture, nearestPixel, 0).xy;
    let previousUv = position.xy / size - motion;
    if (any(previousUv < vec2f(0.0)) || any(previousUv > vec2f(1.0))) {
        return currentOutput;
    }
    // Where nothing moves, the history is only kept within the colors of the
    // neighbourhood, which keeps lines thinner than a pixel; the more it moves,
    // the closer to the mean it has to be (which leaves less of a trail)
    let mean = sum / 9.0;
    let spread = sqrt(max(sumSquares / 9.0 - mean * mean, vec4f(0.0)));
    let gamma = mix(3.0, 1.0, clamp(length(motion * size), 0.0, 1.0));
    let sampled = sampleHistory(previousUv);
    let clipped = clamp(vec4f(toYCoCg(sampled.rgb), sampled.a), max(lowest, mean - gamma * spread), min(highest, mean + gamma * spread));
    let history = vec4f(max(fromYCoCg(clipped.xyz), vec3f(0.0)), clamp(clipped.w, 0.0, 1.0));
    // weighted by how bright they are, so that a few bright pixels don't
    // flicker (Karis 2014)
    let currentShare = kTemporalBlend / (1.0 + temporalLuminance(current.rgb));
    let historyShare = (1.0 - kTemporalBlend) / (1.0 + temporalLuminance(history.rgb));
    let color = (current * currentShare + history * historyShare) / (currentShare + historyShare);
    let historyWeight = clamp(textureSampleLevel(historyToneMapWeightTexture, linearSampler, previousUv, 0.0).r, lowestWeight, highestWeight);
    return TemporalOutput(color, vec4f(mix(historyWeight, currentWeight, kTemporalBlend), 0.0, 0.0, 0.0));
}

// MOTION BLUR
//
// Blurs each pixel along its own motion vector, over the given fraction of a
// frame (like a camera shutter that is open for that long); the edges of
// moving objects don't smear over what's behind them.

const kMotionBlurSamples = 12;
const kMotionBlurMaxPixels = 48.0;

@fragment
fn fsMotionBlur(@builtin(position) position : vec4f) -> @location(0) vec4f {
    let pixel = vec2i(position.xy);
    let size = vec2f(textureDimensions(sourceTexture));
    var motion = textureLoad(motionTexture, pixel, 0).xy * effects.motion.x;
    let pixels = length(motion * size);
    if (pixels < 0.5) {
        return textureLoad(sourceTexture, pixel, 0);
    }
    if (pixels > kMotionBlurMaxPixels) {
        motion *= kMotionBlurMaxPixels / pixels;
    }
    let uv = position.xy / size;
    let noise = fract(52.9829189 * fract(dot(position.xy, vec2f(0.06711056, 0.00583715))));
    var sum = vec4f(0.0);
    for (var i = 0; i < kMotionBlurSamples; i++) {
        let t = (f32(i) + noise) / f32(kMotionBlurSamples) - 0.5;
        sum += textureSampleLevel(sourceTexture, linearSampler, uv - motion * t, 0.0);
    }
    return sum / f32(kMotionBlurSamples);
}

// FINAL PASS

@fragment
fn fsPost(@builtin(position) position : vec4f) -> @location(0) vec4f {
    let pixel = vec2i(position.xy);
    var color = textureLoad(hdrTexture, pixel, 0);
    var weight = textureLoad(toneMapWeightTexture, pixel, 0).r;
    let bloomStrength = effects.toneMapping.z;
    if (bloomStrength > 0.0) {
        let uv = position.xy / vec2f(textureDimensions(hdrTexture));
        let bloom = textureSampleLevel(sourceTexture, linearSampler, uv, 0.0) / effects.toneMapping.w;
        // the spread out light is tone mapped
        weight = mix(weight, bloom.a, bloomStrength);
        color = mix(color, bloom, bloomStrength);
    }
    let alpha = color.a;
    if (alpha <= 0.0) {
        return vec4f(0.0);
    }
    let t = clamp(weight / alpha, 0.0, 1.0);
    var scale = 1.0;
    if (effects.exposure.x == 1.0) {
        scale = mix(1.0, exposure.scale, t);
    }
    // tone mapping works on colors without premultiplied alpha
    let unit = color.rgb / alpha * scale;
    let toneMapped = toneMap(unit, effects.toneMapping.x, effects.toneMapping.y);
    let display = gammaCorrectedColor(unit);
    return vec4f(clamp(mix(display, toneMapped, t), vec3f(0.0), vec3f(1.0)) * alpha, alpha);
}

// OUTLINES
//
// The outline mask (see `fsOutline`) has, times how much of each pixel
// outlined meshes cover: which outline style covers it (plus one), whether
// it's visible, and the coverage. Outlines are found in two passes, like a
// separable distance transform: `fsOutlineSpread` finds the nearest covered
// pixel along each row, then `fsOutlineComposite` the nearest one along each
// column of those, and blends the outline of its style over the scene where
// it's within the outline's width, antialiased by distance, as an exact
// display color (not tone mapped).

struct OutlineStyle {
    // sRGB with alpha
    color : vec4f,
    hiddenColor : vec4f,
    // width in pixels
    params : vec4f,
}

struct Outlines {
    // how far to look, in pixels
    radius : vec4f,
    styles : array<OutlineStyle, 16>,
}

@group(0) @binding(40) var<uniform> outlines : Outlines;
@group(0) @binding(41) var outlineMask : texture_2d<f32>;
@group(0) @binding(42) var outlineSpread : texture_2d<f32>;

// The distance to the nearest covered pixel in the same row (or 10000), its
// style plus one and visibility, and this pixel's coverage
@fragment
fn fsOutlineSpread(@builtin(position) position : vec4f) -> @location(0) vec4f {
    let pixel = vec2i(position.xy);
    let width = i32(textureDimensions(outlineMask).x);
    let radius = i32(outlines.radius.x);
    let own = textureLoad(outlineMask, pixel, 0);
    var nearest = vec4f(10000.0, 0.0, 0.0, own.b);
    for (var offset = -radius; offset <= radius; offset++) {
        let x = pixel.x + offset;
        if (x < 0 || x >= width) {
            continue;
        }
        let mask = textureLoad(outlineMask, vec2i(x, pixel.y), 0);
        let distance = f32(abs(offset));
        if (mask.b >= 0.5 && distance < nearest.x) {
            nearest = vec4f(distance, round(mask.r / mask.b), mask.g / mask.b, own.b);
        }
    }
    return nearest;
}

struct OutlineOutput {
    @location(0) color : vec4f,
    @location(1) toneMapWeight : vec4f,
}

@fragment
fn fsOutlineComposite(@builtin(position) position : vec4f) -> OutlineOutput {
    let pixel = vec2i(position.xy);
    let height = i32(textureDimensions(outlineSpread).y);
    let radius = i32(outlines.radius.x);
    let own = textureLoad(outlineSpread, pixel, 0);
    var bestAlpha = 0.0;
    var bestColor = vec3f(0.0);
    for (var offset = -radius; offset <= radius; offset++) {
        let y = pixel.y + offset;
        if (y < 0 || y >= height) {
            continue;
        }
        let row = textureLoad(outlineSpread, vec2i(pixel.x, y), 0);
        if (row.x > 1000.0 || row.y < 0.5) {
            continue;
        }
        let style = outlines.styles[min(u32(row.y) - 1u, 15u)];
        let distance = sqrt(row.x * row.x + f32(offset * offset));
        let color = mix(style.hiddenColor, style.color, row.z);
        let alpha = clamp(style.params.x + 1.0 - distance, 0.0, 1.0) * color.a;
        if (alpha > bestAlpha) {
            bestAlpha = alpha;
            bestColor = color.rgb;
        }
    }
    // not over the outlined meshes themselves
    let alpha = bestAlpha * (1.0 - clamp(own.w, 0.0, 1.0));
    if (alpha <= 0.0) {
        discard;
    }
    let linear = select(pow((bestColor + 0.055) / 1.055, vec3f(2.4)), bestColor / 12.92, bestColor <= vec3f(0.04045));
    return OutlineOutput(vec4f(linear * alpha, alpha), vec4f(0.0, 0.0, 0.0, alpha));
}

// ORDER-INDEPENDENT TRANSPARENCY

struct CompositeOutput {
    @location(0) color : vec4f,
    @location(1) toneMapWeight : vec4f,
}

// Blended over the opaque scene with premultiplied alpha
@fragment
fn fsComposite(@builtin(position) position : vec4f) -> CompositeOutput {
    let pixel = vec2i(position.xy);
    let revealage = textureLoad(revealageTexture, pixel, 0).r;
    let accumulated = textureLoad(accumulatedTexture, pixel, 0);
    if (revealage >= 1.0 || accumulated.a <= 0.0) {
        discard;
    }
    let coverage = 1.0 - revealage;
    let average = accumulated.rgb / accumulated.a;
    let averageWeight = textureLoad(accumulatedToneMapWeightTexture, pixel, 0).r / accumulated.a;
    return CompositeOutput(vec4f(average * coverage, coverage), vec4f(averageWeight * coverage, 0.0, 0.0, coverage));
}

// TRANSMISSION

// The background that transmissive objects see: the opaque objects in color,
// with their depth in alpha (0 where there's nothing), which tells how far
// behind a transmissive surface they are
@fragment
fn fsTransmissionCopy(@builtin(position) position : vec4f) -> @location(0) vec4f {
    let pixel = vec2i(position.xy);
    return vec4f(textureLoad(hdrTexture, pixel, 0).rgb, textureLoad(opaqueDepth, pixel, 0));
}

// The same with multisampling, using the farthest sample of each pixel
@fragment
fn fsTransmissionCopyMultisampled(@builtin(position) position : vec4f) -> @location(0) vec4f {
    let pixel = vec2i(position.xy);
    var depth = 1.0;
    for (var i = 0; i < 4; i++) {
        depth = min(depth, textureLoad(opaqueDepthMultisampled, pixel, i));
    }
    return vec4f(textureLoad(hdrTexture, pixel, 0).rgb, depth);
}

// SCREEN SPACE AMBIENT OCCLUSION

fn viewPosition(pixel : vec2f, depth : f32, size : vec2f) -> vec3f {
    let ndc = vec2f(pixel.x / size.x * 2.0 - 1.0, 1.0 - pixel.y / size.y * 2.0);
    let scale = effects.ambientOcclusion.zw;
    if (effects.projection.x == 0.0) {
        return vec3f(ndc * depth / scale, -depth);
    }
    return vec3f(ndc / scale, -depth);
}

fn viewToPixel(position : vec3f, size : vec2f) -> vec2f {
    var ndc = position.xy * effects.ambientOcclusion.zw;
    if (effects.projection.x == 0.0) {
        ndc = ndc / -position.z;
    }
    return vec2f((ndc.x * 0.5 + 0.5) * size.x, (0.5 - ndc.y * 0.5) * size.y);
}

// SCREEN SPACE REFLECTIONS
//
// For each pixel of the depth prepass, a ray along the mirror reflection of
// the view direction (about the prepass's normal) is marched across the
// screen, in steps of equal length on the screen with perspective correct
// depth, until it goes behind the prepass's depth (by less than a thickness
// that grows with distance), then refined by bisection. Where it hits a
// surface facing it, the last frame's image (`reflectionHistory`, copied after
// transparent objects) is read where that point was, as seen by the last
// frame's camera (`reflectionCamera`). The result is the reflected light (in
// the units of the high dynamic range target) and how much to trust it (0 for
// misses, fading out towards the edges of the screen, for rays coming back
// towards the camera and near the end of the ray), which the opaque pass
// blends into the reflections of rough enough surfaces in place of the
// environment's and soft lights' (see `withScreenReflections` in `source`).

const kReflectionSteps = 48.0;

// The last frame's camera: its view projection matrix (with OpenGL style
// depth) in the first four texels, and 1 in the fifth if there was one
fn previousReflectionCamera() -> mat4x4f {
    return mat4x4f(
        textureLoad(reflectionCamera, vec2i(0, 0), 0),
        textureLoad(reflectionCamera, vec2i(1, 0), 0),
        textureLoad(reflectionCamera, vec2i(2, 0), 0),
        textureLoad(reflectionCamera, vec2i(3, 0), 0)
    );
}

// How far behind the depth a ray can be and still hit it
fn reflectionThickness(depth : f32) -> f32 {
    return 0.15 + 0.03 * depth;
}

// The depth of a ray's point at a fraction of the way across the screen:
// perspective correct (1 / depth is linear on the screen), or linear for
// orthographic projection
fn reflectionRayDepth(startDepth : f32, endDepth : f32, t : f32) -> f32 {
    if (effects.projection.x == 0.0) {
        return 1.0 / mix(1.0 / startDepth, 1.0 / endDepth, t);
    }
    return mix(startDepth, endDepth, t);
}

fn screenEdgeFade(uv : vec2f) -> f32 {
    let edge = min(uv, vec2f(1.0) - uv);
    return smoothstep(0.0, 0.06, min(edge.x, edge.y));
}

@fragment
fn fsScreenReflections(@builtin(position) position : vec4f) -> @location(0) vec4f {
    let size = vec2f(textureDimensions(geometryTexture));
    let geometry = textureLoad(geometryTexture, vec2i(position.xy), 0);
    let depth = geometry.w;
    if (depth <= 0.0 || dot(geometry.xyz, geometry.xyz) < 0.01 || textureLoad(reflectionCamera, vec2i(4, 0), 0).x != 1.0) {
        return vec4f(0.0);
    }
    let origin = viewPosition(position.xy, depth, size);
    let normal = normalize(geometry.xyz);
    var toPoint = vec3f(0.0, 0.0, -1.0);
    if (effects.projection.x == 0.0) {
        toPoint = normalize(origin);
    }
    let direction = reflect(toPoint, normal);
    // rays coming back towards the camera soon leave what the screen shows
    let facing = 1.0 - smoothstep(0.1, 0.6, direction.z);
    if (facing <= 0.0) {
        return vec4f(0.0);
    }
    var distance = screenReflections.settings.x;
    if (effects.projection.x == 0.0 && direction.z > 0.0) {
        // stay in front of the camera
        distance = min(distance, 0.9 * depth / direction.z);
    }
    let start = origin + normal * (0.002 * depth + 0.002);
    let end = start + direction * distance;
    let startPixel = viewToPixel(start, size);
    let farPixel = viewToPixel(end, size);
    let startDepth = -start.z;
    // the part of the ray on the screen (the depth along it is still
    // perspective correct, see `reflectionRayDepth`)
    let delta = farPixel - startPixel;
    var visible = 1.0;
    for (var axis = 0; axis < 2; axis++) {
        if (farPixel[axis] > size[axis] - 1.0 && delta[axis] > 0.0) {
            visible = min(visible, (size[axis] - 1.0 - startPixel[axis]) / delta[axis]);
        } else if (farPixel[axis] < 0.0 && delta[axis] < 0.0) {
            visible = min(visible, -startPixel[axis] / delta[axis]);
        }
    }
    let endPixel = mix(startPixel, farPixel, max(visible, 0.0));
    let endDepth = reflectionRayDepth(startDepth, -end.z, max(visible, 0.0));
    // a different offset along the ray for each pixel (interleaved gradient
    // noise), which temporal antialiasing smooths out
    let noise = fract(52.9829189 * fract(dot(position.xy, vec2f(0.06711056, 0.00583715))));
    var previousT = 0.0;
    var hitT = -1.0;
    for (var i = 0.0; i < kReflectionSteps; i += 1.0) {
        let t = (i + noise) / kReflectionSteps;
        let pixel = mix(startPixel, endPixel, t);
        if (any(pixel < vec2f(0.0)) || any(pixel >= size)) {
            break;
        }
        let rayDepth = reflectionRayDepth(startDepth, endDepth, t);
        let sceneDepth = textureLoad(geometryTexture, vec2i(pixel), 0).w;
        // (a ray further behind than the thickness goes on, behind what's
        // in front of it)
        if (sceneDepth > 0.0 && rayDepth > sceneDepth && rayDepth - sceneDepth < reflectionThickness(sceneDepth)) {
            hitT = t;
            break;
        }
        previousT = t;
    }
    if (hitT < 0.0) {
        return vec4f(0.0);
    }
    var low = previousT;
    var high = hitT;
    for (var i = 0; i < 6; i++) {
        let middle = 0.5 * (low + high);
        let sceneDepth = textureLoad(geometryTexture, vec2i(mix(startPixel, endPixel, middle)), 0).w;
        if (sceneDepth > 0.0 && reflectionRayDepth(startDepth, endDepth, middle) > sceneDepth) {
            high = middle;
        } else {
            low = middle;
        }
    }
    let hitPixel = mix(startPixel, endPixel, high);
    let hit = textureLoad(geometryTexture, vec2i(hitPixel), 0);
    // only surfaces facing the ray reflect (not the backs of thin things)
    if (hit.w <= 0.0 || dot(hit.xyz, direction) > 0.0) {
        return vec4f(0.0);
    }
    // where the hit point was in the last frame
    let view = screenReflections.view;
    let hitView = viewPosition(hitPixel, hit.w, size);
    let world = transpose(mat3x3f(view[0].xyz, view[1].xyz, view[2].xyz)) * (hitView - view[3].xyz);
    let clip = previousReflectionCamera() * vec4f(world, 1.0);
    if (clip.w <= 1.0e-6) {
        return vec4f(0.0);
    }
    let ndc = clip.xy / clip.w;
    let uv = vec2f(ndc.x * 0.5 + 0.5, 0.5 - ndc.y * 0.5);
    if (any(uv < vec2f(0.0)) || any(uv > vec2f(1.0))) {
        return vec4f(0.0);
    }
    let color = textureSampleLevel(reflectionHistory, linearSampler, uv, 0.0).rgb;
    let confidence = facing * screenEdgeFade(hitPixel / size) * screenEdgeFade(uv) * (1.0 - smoothstep(0.75, 1.0, high));
    return vec4f(color, confidence);
}

const kAmbientOcclusionSamples = 16u;

// How much of the hemisphere above each point is open (1) or blocked by
// nearby geometry (0): samples in the hemisphere around the normal, rotated by
// a different random angle per pixel (interleaved gradient noise, which the
// blur then averages out), are occluded if the visible surface at their pixel
// is in front of them and within range.
@fragment
fn fsAmbientOcclusion(@builtin(position) position : vec4f) -> @location(0) vec4f {
    let size = vec2f(textureDimensions(geometryTexture));
    let geometry = textureLoad(geometryTexture, vec2i(position.xy), 0);
    let depth = geometry.w;
    if (depth <= 0.0) {
        return vec4f(1.0);
    }
    let center = viewPosition(position.xy, depth, size);
    var normal = vec3f(0.0, 0.0, 1.0);
    if (dot(geometry.xyz, geometry.xyz) > 0.01) {
        normal = normalize(geometry.xyz);
    }
    let radius = effects.ambientOcclusion.x;
    let noise = fract(52.9829189 * fract(dot(position.xy, vec2f(0.06711056, 0.00583715))));
    let angle = noise * 6.28318531;
    var tangent = vec3f(cos(angle), sin(angle), 0.0);
    tangent = tangent - normal * dot(tangent, normal);
    if (dot(tangent, tangent) < 1.0e-4) {
        tangent = vec3f(0.0, cos(angle), sin(angle)) - normal * dot(vec3f(0.0, cos(angle), sin(angle)), normal);
    }
    tangent = normalize(tangent);
    let bitangent = cross(normal, tangent);
    let bias = 0.03 * radius;
    var occlusion = 0.0;
    for (var i = 0u; i < kAmbientOcclusionSamples; i++) {
        // spiral over a disc, lifted onto the hemisphere (cosine weighted),
        // with more samples close to the center
        let fi = f32(i) + 0.5;
        let r = sqrt(fi / f32(kAmbientOcclusionSamples));
        let phi = fi * 2.39996323;
        let disc = vec2f(cos(phi), sin(phi)) * r;
        let lift = sqrt(max(0.0, 1.0 - r * r));
        let fraction = f32(i + 1u) / f32(kAmbientOcclusionSamples);
        let distance = radius * mix(0.1, 1.0, fraction * fraction);
        let samplePosition = center + (tangent * disc.x + bitangent * disc.y + normal * lift) * distance;
        if (effects.projection.x == 0.0 && samplePosition.z >= 0.0) {
            continue;
        }
        let samplePixel = viewToPixel(samplePosition, size);
        if (any(samplePixel < vec2f(0.0)) || any(samplePixel >= size)) {
            continue;
        }
        let sampleDepth = textureLoad(geometryTexture, vec2i(samplePixel), 0).w;
        if (sampleDepth <= 0.0) {
            continue;
        }
        if (sampleDepth < -samplePosition.z - bias) {
            occlusion += smoothstep(0.0, 1.0, radius / abs(depth - sampleDepth));
        }
    }
    let open = 1.0 - occlusion / f32(kAmbientOcclusionSamples);
    return vec4f(pow(open, effects.ambientOcclusion.y));
}

// A gaussian blur that only averages pixels at a similar depth
fn blurAmbientOcclusion(position : vec2f, direction : vec2i) -> f32 {
    let pixel = vec2i(position);
    let maxPixel = vec2i(textureDimensions(ambientOcclusionTexture)) - 1;
    let depth = textureLoad(geometryTexture, pixel, 0).w;
    if (depth <= 0.0) {
        return 1.0;
    }
    var sum = 0.0;
    var weights = 0.0;
    for (var i = -4; i <= 4; i++) {
        let neighbor = clamp(pixel + direction * i, vec2i(0), maxPixel);
        let neighborDepth = textureLoad(geometryTexture, neighbor, 0).w;
        let depthWeight = max(0.0, 1.0 - abs(neighborDepth - depth) / (0.03 * depth));
        let weight = exp(-f32(i * i) / 18.0) * depthWeight;
        sum += textureLoad(ambientOcclusionTexture, neighbor, 0).r * weight;
        weights += weight;
    }
    return sum / max(weights, 1.0e-4);
}

@fragment
fn fsBlurHorizontal(@builtin(position) position : vec4f) -> @location(0) vec4f {
    return vec4f(blurAmbientOcclusion(position.xy, vec2i(1, 0)));
}

@fragment
fn fsBlurVertical(@builtin(position) position : vec4f) -> @location(0) vec4f {
    return vec4f(blurAmbientOcclusion(position.xy, vec2i(0, 1)));
}

// DEPTH OF FIELD
//
// The blur radius in pixels at a view depth (0 where there's nothing, which
// counts as infinitely far away): none within half the focus range of the
// focus distance, growing to the largest radius another focus range away
fn depthOfFieldRadius(depth : f32) -> f32 {
    let settings = effects.depthOfField;
    let distance = select(depth, 1.0e9, depth <= 0.0);
    return settings.z * clamp((abs(distance - settings.x) - 0.5 * settings.y) / settings.y, 0.0, 1.0);
}

// A single pass gather (Gustafsson, 2018): samples on a golden angle spiral
// out to the largest blur radius, each counting where its own blur reaches
// this pixel. Samples behind this pixel can't blur over it by more than twice
// its own blur, so that sharp things in front stay sharp. The image is read
// through the blur layout's source (`ambientOcclusionTexture`, binding 9).
@fragment
fn fsDepthOfField(@builtin(position) position : vec4f) -> @location(0) vec4f {
    let size = vec2i(textureDimensions(ambientOcclusionTexture));
    let pixel = vec2i(position.xy);
    let centerDepth = textureLoad(geometryTexture, pixel, 0).w;
    let centerRadius = depthOfFieldRadius(centerDepth);
    let center = textureLoad(ambientOcclusionTexture, pixel, 0);
    var color = center.rgb;
    var total = 1.0;
    let maxRadius = effects.depthOfField.z;
    var radius = 0.5;
    var angle = 0.0;
    for (var i = 0; i < 256 && radius < maxRadius; i++) {
        let offset = vec2f(cos(angle), sin(angle)) * radius;
        let samplePixel = clamp(pixel + vec2i(round(offset)), vec2i(0), size - 1);
        let sampleColor = textureLoad(ambientOcclusionTexture, samplePixel, 0).rgb;
        let sampleDepth = textureLoad(geometryTexture, samplePixel, 0).w;
        var sampleRadius = depthOfFieldRadius(sampleDepth);
        let sampleDistance = select(sampleDepth, 1.0e9, sampleDepth <= 0.0);
        let centerDistance = select(centerDepth, 1.0e9, centerDepth <= 0.0);
        if (sampleDistance > centerDistance) {
            sampleRadius = min(sampleRadius, 2.0 * centerRadius);
        }
        let weight = smoothstep(radius - 0.5, radius + 0.5, sampleRadius);
        color += mix(color / total, sampleColor, weight);
        total += 1.0;
        angle += 2.39996323;
        radius += 0.75 / radius;
    }
    return vec4f(color / total, center.a);
}

// BLOOM

fn bloomSample(uv : vec2f, texel : vec2f, x : f32, y : f32) -> vec4f {
    return textureSampleLevel(sourceTexture, linearSampler, uv + vec2f(x, y) * texel, 0.0);
}

fn luma(color : vec4f) -> f32 {
    return dot(color.rgb, vec3f(0.2126, 0.7152, 0.0722));
}

// The weight of a group of samples in the first downsample, which keeps
// single very bright pixels from turning into flickering blobs (Karis)
fn karisWeight(color : vec4f) -> f32 {
    return 1.0 / (1.0 + luma(color));
}

fn downsample(position : vec2f, first : bool) -> vec4f {
    let sourceSize = vec2f(textureDimensions(sourceTexture));
    let texel = 1.0 / sourceSize;
    let uv = position / max(floor(sourceSize / 2.0), vec2f(1.0));
    // 13 bilinear samples, as five overlapping 2x2 boxes
    let a = bloomSample(uv, texel, -2.0, 2.0);
    let b = bloomSample(uv, texel, 0.0, 2.0);
    let c = bloomSample(uv, texel, 2.0, 2.0);
    let d = bloomSample(uv, texel, -2.0, 0.0);
    let e = bloomSample(uv, texel, 0.0, 0.0);
    let f = bloomSample(uv, texel, 2.0, 0.0);
    let g = bloomSample(uv, texel, -2.0, -2.0);
    let h = bloomSample(uv, texel, 0.0, -2.0);
    let i = bloomSample(uv, texel, 2.0, -2.0);
    let j = bloomSample(uv, texel, -1.0, 1.0);
    let k = bloomSample(uv, texel, 1.0, 1.0);
    let l = bloomSample(uv, texel, -1.0, -1.0);
    let m = bloomSample(uv, texel, 1.0, -1.0);
    let center = (j + k + l + m) * 0.25;
    let topLeft = (a + b + d + e) * 0.25;
    let topRight = (b + c + e + f) * 0.25;
    let bottomLeft = (d + e + g + h) * 0.25;
    let bottomRight = (e + f + h + i) * 0.25;
    if (first) {
        let wc = 0.5 * karisWeight(center);
        let wtl = 0.125 * karisWeight(topLeft);
        let wtr = 0.125 * karisWeight(topRight);
        let wbl = 0.125 * karisWeight(bottomLeft);
        let wbr = 0.125 * karisWeight(bottomRight);
        return (center * wc + topLeft * wtl + topRight * wtr + bottomLeft * wbl + bottomRight * wbr) / (wc + wtl + wtr + wbl + wbr);
    }
    return center * 0.5 + (topLeft + topRight + bottomLeft + bottomRight) * 0.125;
}

@fragment
fn fsBloomDownsampleFirst(@builtin(position) position : vec4f) -> @location(0) vec4f {
    return downsample(position.xy, true);
}

@fragment
fn fsBloomDownsample(@builtin(position) position : vec4f) -> @location(0) vec4f {
    return downsample(position.xy, false);
}

// A 3x3 tent filter of the next smaller mip level, added to this one
@fragment
fn fsBloomUpsample(@builtin(position) position : vec4f) -> @location(0) vec4f {
    let sourceSize = vec2f(textureDimensions(sourceTexture));
    let texel = 1.0 / sourceSize;
    let uv = position.xy / (sourceSize * 2.0);
    return (bloomSample(uv, texel, 0.0, 0.0) * 4.0
        + (bloomSample(uv, texel, 0.0, 1.0) + bloomSample(uv, texel, -1.0, 0.0) + bloomSample(uv, texel, 1.0, 0.0) + bloomSample(uv, texel, 0.0, -1.0)) * 2.0
        + bloomSample(uv, texel, -1.0, 1.0) + bloomSample(uv, texel, 1.0, 1.0) + bloomSample(uv, texel, -1.0, -1.0) + bloomSample(uv, texel, 1.0, -1.0)) / 16.0;
}

// GPU CULLING

// Every job culls for some views, given as the first shadow view and how many
// there are (`views.xy`, the shadow views of the draw's scene), or no shadow
// views for the main view, whose frustum planes are in the job.
//
// Whether a sphere is inside the frustum of the given view (of the job's
// views): for shadow views, the planes come from its view projection matrix
// (Gribb and Hartmann, with OpenGL style depth, see `shadowMapPosition`).
fn outsideMainPlane(plane : vec4f, center : vec3f, radius : f32) -> bool {
    return dot(plane.xyz, center) + plane.w < -radius;
}

fn outsideShadowPlane(plane : vec4f, center : vec3f, radius : f32) -> bool {
    let size = length(plane.xyz);
    return size > 0.0 && dot(plane.xyz, center) + plane.w < -radius * size;
}

fn cullView(views : vec2u, view : u32, planes : array<vec4f, 6>, center : vec3f, radius : f32) -> bool {
    if (views.y == 0u) {
        if (outsideMainPlane(planes[0], center, radius)) { return false; }
        if (outsideMainPlane(planes[1], center, radius)) { return false; }
        if (outsideMainPlane(planes[2], center, radius)) { return false; }
        if (outsideMainPlane(planes[3], center, radius)) { return false; }
        if (outsideMainPlane(planes[4], center, radius)) { return false; }
        if (outsideMainPlane(planes[5], center, radius)) { return false; }
        return true;
    }
    let base = (views.x + view) * 6u;
    let m = mat4x4f(cullShadowViews[base], cullShadowViews[base + 1u], cullShadowViews[base + 2u], cullShadowViews[base + 3u]);
    let x = vec4f(m[0].x, m[1].x, m[2].x, m[3].x);
    let y = vec4f(m[0].y, m[1].y, m[2].y, m[3].y);
    let z = vec4f(m[0].z, m[1].z, m[2].z, m[3].z);
    let w = vec4f(m[0].w, m[1].w, m[2].w, m[3].w);
    if (outsideShadowPlane(w + x, center, radius)) { return false; }
    if (outsideShadowPlane(w - x, center, radius)) { return false; }
    if (outsideShadowPlane(w + y, center, radius)) { return false; }
    if (outsideShadowPlane(w - y, center, radius)) { return false; }
    if (outsideShadowPlane(w + z, center, radius)) { return false; }
    if (outsideShadowPlane(w - z, center, radius)) { return false; }
    return true;
}

// The number of views of a job (see `cullView`)
fn cullViewCount(views : vec2u) -> u32 {
    return max(views.y, 1u);
}

// One invocation per instance (x), instanced draw (y) and view (z): instances
// whose bounding sphere is in the view's frustum add themselves to the draw's
// list of visible instances for the view, and to its instance count. With
// occlusion culling, the view is the phase's (see `occlusionView`).
@compute @workgroup_size(64)
fn csCull(@builtin(global_invocation_id) id : vec3u) {
    let job = cullJobs[id.y];
    if (id.x >= job.range.y || id.z >= cullViewCount(job.views.xy)) {
        return;
    }
    let instance = job.range.x + id.x;
    let transformation = job.parent * cullInstances[instance];
    let center = (transformation * vec4f(job.sphere.xyz, 1.0)).xyz;
    let radius = job.sphere.w * length(transformation[0].xyz);
    let view = occlusionView(job.views.z, id.z, cullView(job.views.xy, id.z, job.planes, center, radius), center, radius);
    if (view < 0) {
        return;
    }
    let slot = atomicAdd(&indirectArguments[job.range.w + u32(view) * 5u], 1u);
    cullVisibleInstances[job.range.z + u32(view) * job.range.y + slot] = instance;
}

// One invocation per draw (x) and view (y): draws in the view's frustum get an
// instance count of 1 in their indirect draw arguments for the view (which
// start at 0). The jobs are padded to a multiple of 64 with jobs whose first
// view is 0xffffffff.
@compute @workgroup_size(64)
fn csCullDraws(@builtin(global_invocation_id) id : vec3u) {
    let job = drawCullJobs[id.x];
    if (job.range.y == 0xffffffffu || id.y >= cullViewCount(job.range.yz)) {
        return;
    }
    let view = occlusionView(job.range.w, id.y, cullView(job.range.yz, id.y, job.planes, job.sphere.xyz, job.sphere.w), job.sphere.xyz, job.sphere.w);
    if (view >= 0) {
        atomicStore(&indirectArguments[job.range.x + u32(view) * 5u], 1u);
    }
}

// OCCLUSION CULLING
//
// Two phase occlusion culling against depth pyramids (hierarchical Z), for the
// meshes of a scene with `Scene3d.occlusionCulling`. Each level of a pyramid
// keeps the farthest depth (the smallest, with reversed depth) of 2x2 texels
// of the level below, the first level of 2x2 pixels of the depth buffer, so
// a sphere is hidden if its nearest depth is farther than the farthest depth
// of the texels its rectangle on the screen covers (at most 2x2, at the level
// where it covers at most one texel).
//
// The first phase (before anything is drawn) culls against the last frame's
// pyramid, as seen by the last frame's camera, and the opaque meshes found
// visible are drawn (the early draws). A pyramid is made from their depth,
// then the second phase culls against that what the first phase found hidden,
// and those found visible after all are drawn too (the late draws). So nothing
// visible is ever left out, even when the last frame's pyramid is out of date
// or missing: the late draws catch it. Transparent and transmissive meshes,
// drawn after the opaque ones, are only culled in the second phase.
//
// Each job says which kind of culling it gets: frustum culling only, early
// and late (two views: the early draws' and the late draws'), or only late.
const kOcclusionNone = 0u;
const kOcclusionEarlyAndLate = 1u;
const kOcclusionLate = 2u;

// Which view of a job an invocation for the given view (or phase) adds a
// visible draw or instance to, or -1 for none. The first phase (`cullPhase.x`
// 1, or 0) does frustum culling and the early draws, the second (2) the late
// draws.
fn occlusionView(mode : u32, view : u32, inFrustum : bool, center : vec3f, radius : f32) -> i32 {
    // (the same in both phases, so that the second phase knows exactly what
    // the first drew)
    var early = false;
    if (mode != kOcclusionNone && inFrustum) {
        early = hiZVisible(hiZPreviousView, hiZPrevious, center, radius);
    }
    // (without occlusion culling, nothing writes the phase, which is 0)
    if (cullPhase.x != 2u) {
        if (mode == kOcclusionNone) {
            return select(-1, i32(view), inFrustum);
        }
        return select(-1, 0, mode == kOcclusionEarlyAndLate && view == 0u && early);
    }
    if (mode == kOcclusionNone || view != 0u || !inFrustum) {
        return -1;
    }
    if (mode == kOcclusionEarlyAndLate) {
        return select(-1, 1, !early && hiZVisible(hiZView, hiZ, center, radius));
    }
    return select(-1, 0, hiZVisible(hiZView, hiZ, center, radius));
}

// The size of a level of a depth pyramid: half the one below, rounded up
fn hiZLevelSize(size : vec2u, level : u32) -> vec2u {
    var levelSize = size;
    for (var i = 0u; i < level; i++) {
        levelSize = (levelSize + 1u) / 2u;
    }
    return levelSize;
}

// Where a level is in the pyramid's texture: the first at the top left, the
// second below it, and the rest to the right of the second
fn hiZLevelOrigin(size : vec2u, level : u32) -> vec2u {
    if (level == 0u) {
        return vec2u(0u);
    }
    var x = 0u;
    var levelSize = (size + 1u) / 2u;
    for (var i = 1u; i < level; i++) {
        x += levelSize.x;
        levelSize = (levelSize + 1u) / 2u;
    }
    return vec2u(x, size.y);
}

// Whether a sphere might be visible: not hidden behind the depth in a
// pyramid (always, without a pyramid, or when the sphere reaches past the
// near plane)
fn hiZVisible(view : HiZView, pyramid : texture_2d<f32>, center : vec3f, radius : f32) -> bool {
    if (view.size.w == 0u) {
        return true;
    }
    var low = vec2f(1.0e9);
    var high = vec2f(-1.0e9);
    var nearest = 0.0;
    for (var i = 0u; i < 8u; i++) {
        let corner = center + radius * vec3f(
            select(-1.0, 1.0, (i & 1u) != 0u),
            select(-1.0, 1.0, (i & 2u) != 0u),
            select(-1.0, 1.0, (i & 4u) != 0u)
        );
        let clip = view.viewProjection * vec4f(corner, 1.0);
        if (clip.w <= 1.0e-6) {
            return true;
        }
        let ndc = clip.xyz / clip.w;
        low = min(low, ndc.xy);
        high = max(high, ndc.xy);
        // reversed depth, as in `project` in `source`
        nearest = max(nearest, 0.5 * (1.0 - ndc.z));
    }
    if (nearest >= 1.0) {
        return true;
    }
    // in pixels from the top left, a pixel bigger on each side for the
    // jitter of temporal antialiasing
    let screen = view.screen.xy;
    let topLeft = clamp(vec2f(low.x * 0.5 + 0.5, 0.5 - high.y * 0.5) * screen - 1.0, vec2f(0.0), screen - 1.0);
    let bottomRight = clamp(vec2f(high.x * 0.5 + 0.5, 0.5 - low.y * 0.5) * screen + 1.0, vec2f(0.0), screen - 1.0);
    // the level where the rectangle is at most a texel across (the first
    // level's texels are two pixels across)
    let extent = max(bottomRight.x - topLeft.x, bottomRight.y - topLeft.y) * 0.5;
    let level = min(u32(max(ceil(log2(max(extent, 1.0))), 0.0)), view.size.z - 1u);
    let levelSize = hiZLevelSize(view.size.xy, level);
    let origin = hiZLevelOrigin(view.size.xy, level);
    let texelSize = 2.0 * exp2(f32(level));
    let first = min(vec2u(topLeft / texelSize), levelSize - 1u);
    let last = min(vec2u(bottomRight / texelSize), levelSize - 1u);
    var farthest = 1.0;
    for (var y = first.y; y <= last.y; y++) {
        for (var x = first.x; x <= last.x; x++) {
            farthest = min(farthest, textureLoad(pyramid, vec2i(origin + vec2u(x, y)), 0).r);
        }
    }
    return nearest >= farthest;
}

// The first level of the pyramid, from the depth buffer (one invocation per
// texel)
@compute @workgroup_size(8, 8)
fn csHiZFirst(@builtin(global_invocation_id) id : vec3u) {
    let size = hiZView.size.xy;
    if (any(id.xy >= size)) {
        return;
    }
    let screen = vec2u(hiZView.screen.xy);
    var farthest = 1.0;
    for (var i = 0u; i < 4u; i++) {
        let pixel = min(id.xy * 2u + vec2u(i & 1u, i >> 1u), screen - 1u);
        farthest = min(farthest, textureLoad(opaqueDepth, vec2i(pixel), 0));
    }
    textureStore(hiZOutput, vec2i(id.xy), vec4f(farthest, 0.0, 0.0, 0.0));
}

// The same from a multisampled depth buffer, over every sample
@compute @workgroup_size(8, 8)
fn csHiZFirstMultisampled(@builtin(global_invocation_id) id : vec3u) {
    let size = hiZView.size.xy;
    if (any(id.xy >= size)) {
        return;
    }
    let screen = vec2u(hiZView.screen.xy);
    var farthest = 1.0;
    for (var i = 0u; i < 4u; i++) {
        let pixel = vec2i(min(id.xy * 2u + vec2u(i & 1u, i >> 1u), screen - 1u));
        for (var sample = 0; sample < 4; sample++) {
            farthest = min(farthest, textureLoad(opaqueDepthMultisampled, pixel, sample));
        }
    }
    textureStore(hiZOutput, vec2i(id.xy), vec4f(farthest, 0.0, 0.0, 0.0));
}

// A level of the pyramid (`hiZLevel.x`, after the first) from the one below
@compute @workgroup_size(8, 8)
fn csHiZLevel(@builtin(global_invocation_id) id : vec3u) {
    let level = hiZLevel.x;
    let size = hiZLevelSize(hiZView.size.xy, level);
    if (any(id.xy >= size)) {
        return;
    }
    let belowSize = hiZLevelSize(hiZView.size.xy, level - 1u);
    let belowOrigin = hiZLevelOrigin(hiZView.size.xy, level - 1u);
    var farthest = 1.0;
    for (var i = 0u; i < 4u; i++) {
        let texel = min(id.xy * 2u + vec2u(i & 1u, i >> 1u), belowSize - 1u);
        farthest = min(farthest, textureLoad(hiZOutput, vec2i(belowOrigin + texel)).r);
    }
    textureStore(hiZOutput, vec2i(hiZLevelOrigin(hiZView.size.xy, level) + id.xy), vec4f(farthest, 0.0, 0.0, 0.0));
}

// AUTOMATIC EXPOSURE

// Bins 1 to 255 cover log2 luminances (relative to the given exposure) from
// -16 to 16; bin 0 is for black.
const kMinLogLuminance = -16.0;
const kLogLuminanceRange = 32.0;

var<workgroup> localHistogram : array<atomic<u32>, 256>;

fn histogramBin(luminance : f32) -> u32 {
    if (luminance < exp2(kMinLogLuminance)) {
        return 0u;
    }
    let t = (log2(luminance) - kMinLogLuminance) / kLogLuminanceRange;
    return u32(clamp(t * 254.0 + 1.0, 1.0, 255.0));
}

fn binLogLuminance(bin : u32) -> f32 {
    return (f32(bin) - 0.5) / 254.0 * kLogLuminanceRange + kMinLogLuminance;
}

// Counts lit pixels (not constant colors or the background color)
@compute @workgroup_size(16, 16)
fn csHistogram(@builtin(global_invocation_id) id : vec3u, @builtin(local_invocation_index) index : u32) {
    atomicStore(&localHistogram[index], 0u);
    workgroupBarrier();
    let size = textureDimensions(hdrTexture);
    if (all(id.xy < size)) {
        let color = textureLoad(hdrTexture, vec2i(id.xy), 0);
        let weight = textureLoad(toneMapWeightTexture, vec2i(id.xy), 0).r;
        if (color.a > 0.01 && weight > 0.5 * color.a) {
            atomicAdd(&localHistogram[histogramBin(luma(color) / color.a)], 1u);
        }
    }
    workgroupBarrier();
    let count = atomicLoad(&localHistogram[index]);
    if (count > 0u) {
        atomicAdd(&histogram[index], count);
    }
}

// The exposure that makes the average luminance (of the middle 80% of lit
// pixels) middle grey, as a light meter would: an exposure value of
// log2(luminance * 100 / 12.5), whose reference luminance is 1.2 * 2^EV.
@compute @workgroup_size(1)
fn csAverage() {
    var total = 0u;
    for (var bin = 1u; bin < 256u; bin++) {
        total += atomicLoad(&histogram[bin]);
    }
    let given = effects.exposure.y;
    var reference = given;
    if (total > 0u) {
        let low = f32(total) * 0.1;
        let high = f32(total) * 0.9;
        var seen = 0.0;
        var sum = 0.0;
        var count = 0.0;
        for (var bin = 1u; bin < 256u; bin++) {
            let n = f32(atomicLoad(&histogram[bin]));
            let inside = max(min(seen + n, high) - max(seen, low), 0.0);
            sum += inside * binLogLuminance(bin);
            count += inside;
            seen += n;
        }
        if (count > 0.0) {
            let averageLuminance = exp2(sum / count) * given;
            reference = 9.6 * averageLuminance * exp2(-effects.exposureCompensation.x);
        }
    }
    exposureResult.scale = given / clamp(reference, effects.exposure.z, effects.exposure.w);
}
"""


{-| Compute shaders for environment maps. Cube maps are in "cube space", where
+Y is up; each is written one mip level at a time through a 2D array view (one
layer per face).

  - `csSky`: a procedural sky (single scattering in an Earth-like atmosphere,
    after Nishita et al.), in nits.
  - `csConvert`: an sRGB cube map loaded from images to linear color.
  - `csConvertRgbe` / `csConvertRgbePlanar`: an equirectangular Radiance HDR
    image (see `Scene3d.Hdr`) to a cube map.
  - `csDownsample`: the next mip level of a cube map.
  - `csPrefilter`: a cube map convolved with the GGX distribution for one
    roughness, using filtered importance sampling, for specular reflections.
  - `csIrradiance`: the cosine-weighted average of the environment around each
    direction divided by pi, for diffuse lighting.
  - `csBrdfLookup`: the split-sum scale and bias of the specular BRDF for each
    (n dot v, roughness), as in Karis' "Real Shading in Unreal Engine 4".

-}
environmentSource : String
environmentSource =
    """
const kPi = 3.14159265359;

// The direction through the center of a texel, for the standard cube map face
// orientation.
fn cubeDirection(face : u32, texel : vec2u, size : u32) -> vec3f {
    return cubeFaceDirection(face, (vec2f(texel) + 0.5) / f32(size) * 2.0 - 1.0);
}

// The direction through a point on a cube map face, from -1 to 1
fn cubeFaceDirection(face : u32, uv : vec2f) -> vec3f {
    let u = uv.x;
    let v = uv.y;
    switch (face) {
        case 0u: { return normalize(vec3f(1.0, -v, -u)); }
        case 1u: { return normalize(vec3f(-1.0, -v, u)); }
        case 2u: { return normalize(vec3f(u, 1.0, v)); }
        case 3u: { return normalize(vec3f(u, -1.0, -v)); }
        case 4u: { return normalize(vec3f(u, -v, 1.0)); }
        default: { return normalize(vec3f(-u, -v, -1.0)); }
    }
}

// SKY

struct SkyParameters {
    // direction towards the sun, mie scattering scale
    sun : vec4f,
    // sun illuminance at the top of the atmosphere (lux), unused
    illuminance : vec4f,
}

@group(0) @binding(0) var skyOutput : texture_storage_2d_array<rgba16float, write>;
@group(0) @binding(1) var<uniform> sky : SkyParameters;

const kEarthRadius = 6360.0e3;
const kAtmosphereRadius = 6420.0e3;
const kRayleighHeight = 7994.0;
const kMieHeight = 1200.0;
const kRayleighScattering = vec3f(5.802e-6, 13.558e-6, 33.1e-6);
const kMieScattering = 3.996e-6;
const kMieExtinction = 4.44e-6;
const kMieG = 0.8;
const kGroundAlbedo = 0.3;
const kMultipleScattering = 1.5;

fn sphereExit(origin : vec3f, direction : vec3f, radius : f32) -> f32 {
    let b = dot(origin, direction);
    let c = dot(origin, origin) - radius * radius;
    return -b + sqrt(max(b * b - c, 0.0));
}

// The distance to the ground along a ray, or -1 if it doesn't hit it
fn groundDistance(origin : vec3f, direction : vec3f) -> f32 {
    let b = dot(origin, direction);
    let c = dot(origin, origin) - kEarthRadius * kEarthRadius;
    let discriminant = b * b - c;
    if (discriminant < 0.0) {
        return -1.0;
    }
    let t = -b - sqrt(discriminant);
    if (t < 0.0) {
        return -1.0;
    }
    return t;
}

fn extinction(depth : vec2f) -> vec3f {
    return exp(-(kRayleighScattering * depth.x + kMieExtinction * sky.sun.w * depth.y));
}

// Rayleigh and Mie optical depth from a point to the top of the atmosphere
// towards the sun
fn opticalDepthToSun(position : vec3f) -> vec2f {
    let direction = sky.sun.xyz;
    let distance = sphereExit(position, direction, kAtmosphereRadius);
    let steps = 8;
    let stepLength = distance / f32(steps);
    var depth = vec2f(0.0);
    for (var i = 0; i < steps; i++) {
        let p = position + direction * ((f32(i) + 0.5) * stepLength);
        let height = length(p) - kEarthRadius;
        depth += vec2f(exp(-height / kRayleighHeight), exp(-height / kMieHeight)) * stepLength;
    }
    return depth;
}

fn skyRadiance(direction : vec3f) -> vec3f {
    let origin = vec3f(0.0, kEarthRadius + 2.0, 0.0);
    let sunDirection = sky.sun.xyz;
    let ground = groundDistance(origin, direction);
    var distance = sphereExit(origin, direction, kAtmosphereRadius);
    if (ground > 0.0) {
        distance = ground;
    }
    let steps = 24;
    let stepLength = distance / f32(steps);
    var depth = vec2f(0.0);
    var rayleigh = vec3f(0.0);
    var mie = vec3f(0.0);
    for (var i = 0; i < steps; i++) {
        let p = origin + direction * ((f32(i) + 0.5) * stepLength);
        let height = length(p) - kEarthRadius;
        let density = vec2f(exp(-height / kRayleighHeight), exp(-height / kMieHeight)) * stepLength;
        depth += density;
        if (groundDistance(p, sunDirection) < 0.0) {
            let transmittance = extinction(depth + opticalDepthToSun(p));
            rayleigh += transmittance * density.x;
            mie += transmittance * density.y;
        }
    }
    let mu = dot(direction, sunDirection);
    let rayleighPhase = 3.0 / (16.0 * kPi) * (1.0 + mu * mu);
    let g2 = kMieG * kMieG;
    let miePhase = 3.0 / (8.0 * kPi) * ((1.0 - g2) * (1.0 + mu * mu)) / ((2.0 + g2) * pow(1.0 + g2 - 2.0 * kMieG * mu, 1.5));
    // Single scattering, plus a rough approximation of multiple scattering
    // (light scattered more than once, mostly evenly in all directions), which
    // makes the sky about twice as bright
    let scattered = rayleigh * kRayleighScattering;
    let mieScattered = mie * kMieScattering * sky.sun.w;
    let multiple = (scattered + mieScattered) * (kMultipleScattering / (4.0 * kPi));
    var radiance = sky.illuminance.x * (scattered * rayleighPhase + mieScattered * miePhase + multiple);
    if (ground > 0.0) {
        // sunlight reflected off the (Lambertian) ground, seen through the
        // atmosphere
        let groundPoint = origin + direction * ground;
        let normal = normalize(groundPoint);
        let sunTransmittance = extinction(opticalDepthToSun(groundPoint));
        let irradiance = sky.illuminance.x * sunTransmittance * max(dot(normal, sunDirection), 0.0);
        radiance += extinction(depth) * irradiance * (kGroundAlbedo / kPi);
    }
    return radiance;
}

@compute @workgroup_size(8, 8, 1)
fn csSky(@builtin(global_invocation_id) id : vec3u) {
    let size = textureDimensions(skyOutput).x;
    if (id.x >= size || id.y >= size) {
        return;
    }
    let direction = cubeDirection(id.z, id.xy, size);
    textureStore(skyOutput, id.xy, id.z, vec4f(min(skyRadiance(direction), vec3f(60000.0)), 1.0));
}

// CONVERSION FROM sRGB

@group(0) @binding(0) var convertInput : texture_2d_array<f32>;
@group(0) @binding(1) var convertOutput : texture_storage_2d_array<rgba16float, write>;

fn inverseGamma(u : f32) -> f32 {
    if (u <= 0.04045) {
        return u / 12.92;
    }
    return pow((u + 0.055) / 1.055, 2.4);
}

@compute @workgroup_size(8, 8, 1)
fn csConvert(@builtin(global_invocation_id) id : vec3u) {
    let size = textureDimensions(convertOutput).x;
    if (id.x >= size || id.y >= size) {
        return;
    }
    let srgb = textureLoad(convertInput, id.xy, id.z, 0);
    let linear = vec3f(inverseGamma(srgb.r), inverseGamma(srgb.g), inverseGamma(srgb.b));
    textureStore(convertOutput, id.xy, id.z, vec4f(linear, 1.0));
}

// The six views of a reflection probe (see `Scene3d.reflectionProbe`), one
// per layer in cube map face order, into the first level of a cube map. The
// views' cameras are right-handed, so each one sees its face mirrored left to
// right.
@compute @workgroup_size(8, 8, 1)
fn csProbeFaces(@builtin(global_invocation_id) id : vec3u) {
    let size = textureDimensions(convertOutput).x;
    if (id.x >= size || id.y >= size) {
        return;
    }
    let color = textureLoad(convertInput, vec2u(size - 1u - id.x, id.y), id.z, 0);
    textureStore(convertOutput, id.xy, id.z, vec4f(color.rgb, 1.0));
}

// CONVERSION FROM EQUIRECTANGULAR RGBE
//
// The image holds RGBE pixels: one per texel, or (`planar`, for run-length
// encoded files) each scanline as four rows of red, green, blue and exponent
// bytes. Each cube map texel averages 2x2 bilinear samples of the image.

@group(0) @binding(0) var rgbeInput : texture_2d<u32>;

fn rgbeTexel(texel : vec2i, planar : bool) -> vec3f {
    var rgbe : vec4u;
    if (planar) {
        let row = 4 * texel.y;
        rgbe = vec4u(
            textureLoad(rgbeInput, vec2i(texel.x, row), 0).r,
            textureLoad(rgbeInput, vec2i(texel.x, row + 1), 0).r,
            textureLoad(rgbeInput, vec2i(texel.x, row + 2), 0).r,
            textureLoad(rgbeInput, vec2i(texel.x, row + 3), 0).r
        );
    } else {
        rgbe = textureLoad(rgbeInput, texel, 0);
    }
    if (rgbe.w == 0u) {
        return vec3f(0.0);
    }
    return (vec3f(rgbe.rgb) + 0.5) * exp2(f32(rgbe.w) - 136.0);
}

// +Y at the top of the image, +Z at its center and +X a quarter of the way
// in from the left (which, with the rotation of `EnvironmentMap.rotationFor`,
// puts -X at the center for Y-up and Z-up scenes, matching the Enterprise PBR
// validation suite's renderer)
fn equirectangularSample(direction : vec3f, planar : bool) -> vec3f {
    let dimensions = vec2i(textureDimensions(rgbeInput));
    let size = vec2i(dimensions.x, select(dimensions.y, dimensions.y / 4, planar));
    let u = 0.5 + atan2(-direction.x, direction.z) / (2.0 * kPi);
    let v = 0.5 - asin(clamp(direction.y, -1.0, 1.0)) / kPi;
    let position = vec2f(u, v) * vec2f(size) - 0.5;
    let base = floor(position);
    let f = position - base;
    let x0 = (i32(base.x) % size.x + size.x) % size.x;
    let x1 = (x0 + 1) % size.x;
    let y0 = clamp(i32(base.y), 0, size.y - 1);
    let y1 = clamp(i32(base.y) + 1, 0, size.y - 1);
    let top = mix(rgbeTexel(vec2i(x0, y0), planar), rgbeTexel(vec2i(x1, y0), planar), f.x);
    let bottom = mix(rgbeTexel(vec2i(x0, y1), planar), rgbeTexel(vec2i(x1, y1), planar), f.x);
    return mix(top, bottom, f.y);
}

fn convertRgbe(id : vec3u, planar : bool) {
    let size = textureDimensions(convertOutput).x;
    if (id.x >= size || id.y >= size) {
        return;
    }
    var sum = vec3f(0.0);
    for (var i = 0u; i < 4u; i++) {
        let offset = vec2f(f32(i % 2u), f32(i / 2u)) * 0.5 - 0.25;
        let uv = (vec2f(id.xy) + 0.5 + offset) / f32(size) * 2.0 - 1.0;
        sum += equirectangularSample(cubeFaceDirection(id.z, uv), planar);
    }
    // stay within the range of 16 bit floats
    textureStore(convertOutput, id.xy, id.z, vec4f(min(0.25 * sum, vec3f(60000.0)), 1.0));
}

@compute @workgroup_size(8, 8, 1)
fn csConvertRgbe(@builtin(global_invocation_id) id : vec3u) {
    convertRgbe(id, false);
}

@compute @workgroup_size(8, 8, 1)
fn csConvertRgbePlanar(@builtin(global_invocation_id) id : vec3u) {
    convertRgbe(id, true);
}

// DOWNSAMPLING

@group(0) @binding(0) var downsampleInput : texture_2d_array<f32>;
@group(0) @binding(1) var downsampleOutput : texture_storage_2d_array<rgba16float, write>;

@compute @workgroup_size(8, 8, 1)
fn csDownsample(@builtin(global_invocation_id) id : vec3u) {
    let size = textureDimensions(downsampleOutput).x;
    if (id.x >= size || id.y >= size) {
        return;
    }
    let base = id.xy * 2u;
    let sum =
        textureLoad(downsampleInput, base, id.z, 0)
            + textureLoad(downsampleInput, base + vec2u(1u, 0u), id.z, 0)
            + textureLoad(downsampleInput, base + vec2u(0u, 1u), id.z, 0)
            + textureLoad(downsampleInput, base + vec2u(1u, 1u), id.z, 0);
    textureStore(downsampleOutput, id.xy, id.z, sum * 0.25);
}

// SPECULAR PREFILTERING

struct FilterParameters {
    // roughness, unused, number of samples, unused
    values : vec4f,
}

@group(0) @binding(0) var filterInput : texture_cube<f32>;
@group(0) @binding(1) var filterSampler : sampler;
@group(0) @binding(2) var filterOutput : texture_storage_2d_array<rgba16float, write>;
@group(0) @binding(3) var<uniform> filterParameters : FilterParameters;

fn hammersley(i : u32, count : u32) -> vec2f {
    var bits = i;
    bits = (bits << 16u) | (bits >> 16u);
    bits = ((bits & 0x55555555u) << 1u) | ((bits & 0xAAAAAAAAu) >> 1u);
    bits = ((bits & 0x33333333u) << 2u) | ((bits & 0xCCCCCCCCu) >> 2u);
    bits = ((bits & 0x0F0F0F0Fu) << 4u) | ((bits & 0xF0F0F0F0u) >> 4u);
    bits = ((bits & 0x00FF00FFu) << 8u) | ((bits & 0xFF00FF00u) >> 8u);
    return vec2f(f32(i) / f32(count), f32(bits) * 2.3283064365386963e-10);
}

fn tangentFrame(normal : vec3f) -> mat3x3f {
    var up = vec3f(0.0, 1.0, 0.0);
    if (abs(normal.y) > 0.999) {
        up = vec3f(1.0, 0.0, 0.0);
    }
    let tangent = normalize(cross(up, normal));
    let bitangent = cross(normal, tangent);
    return mat3x3f(tangent, bitangent, normal);
}

// A half vector distributed according to GGX with alpha = roughness^2, in
// tangent space
fn sampleGgx(xi : vec2f, alpha : f32) -> vec3f {
    let phi = 2.0 * kPi * xi.x;
    let cosTheta = sqrt((1.0 - xi.y) / (1.0 + (alpha * alpha - 1.0) * xi.y));
    let sinTheta = sqrt(1.0 - cosTheta * cosTheta);
    return vec3f(cos(phi) * sinTheta, sin(phi) * sinTheta, cosTheta);
}

fn ggx(dotNH : f32, alpha : f32) -> f32 {
    let a2 = alpha * alpha;
    let d = dotNH * dotNH * (a2 - 1.0) + 1.0;
    return a2 / (kPi * d * d);
}

@compute @workgroup_size(8, 8, 1)
fn csPrefilter(@builtin(global_invocation_id) id : vec3u) {
    let size = textureDimensions(filterOutput).x;
    if (id.x >= size || id.y >= size) {
        return;
    }
    let normal = cubeDirection(id.z, id.xy, size);
    let roughness = filterParameters.values.x;
    let sourceSize = f32(textureDimensions(filterInput).x);
    if (roughness == 0.0) {
        // a mirror: just resample
        let lod = log2(sourceSize / f32(size));
        textureStore(filterOutput, id.xy, id.z, textureSampleLevel(filterInput, filterSampler, normal, lod));
        return;
    }
    let alpha = roughness * roughness;
    let frame = tangentFrame(normal);
    let sampleCount = u32(filterParameters.values.z);
    let texelSolidAngle = 4.0 * kPi / (6.0 * sourceSize * sourceSize);
    var sum = vec3f(0.0);
    var weight = 0.0;
    for (var i = 0u; i < sampleCount; i++) {
        let halfVector = frame * sampleGgx(hammersley(i, sampleCount), alpha);
        // assume view direction = normal = reflection direction
        let light = 2.0 * dot(normal, halfVector) * halfVector - normal;
        let dotNL = dot(normal, light);
        if (dotNL > 0.0) {
            let dotNH = max(dot(normal, halfVector), 0.0);
            // with n = v, the pdf of the light direction is D / 4
            let pdf = ggx(dotNH, alpha) / 4.0 + 0.0001;
            let sampleSolidAngle = 1.0 / (f32(sampleCount) * pdf);
            let lod = max(0.5 * log2(sampleSolidAngle / texelSolidAngle) + 1.0, 0.0);
            sum += textureSampleLevel(filterInput, filterSampler, light, lod).rgb * dotNL;
            weight += dotNL;
        }
    }
    textureStore(filterOutput, id.xy, id.z, vec4f(sum / max(weight, 0.0001), 1.0));
}

// DIFFUSE IRRADIANCE

@compute @workgroup_size(8, 8, 1)
fn csIrradiance(@builtin(global_invocation_id) id : vec3u) {
    let size = textureDimensions(filterOutput).x;
    if (id.x >= size || id.y >= size) {
        return;
    }
    let normal = cubeDirection(id.z, id.xy, size);
    let frame = tangentFrame(normal);
    let sourceSize = f32(textureDimensions(filterInput).x);
    // sample a mip level of about 16 by 16 texels per face
    let lod = max(log2(sourceSize / 16.0), 0.0);
    let phiSteps = 48;
    let thetaSteps = 16;
    var sum = vec3f(0.0);
    for (var i = 0; i < phiSteps; i++) {
        let phi = 2.0 * kPi * (f32(i) + 0.5) / f32(phiSteps);
        for (var j = 0; j < thetaSteps; j++) {
            let theta = 0.5 * kPi * (f32(j) + 0.5) / f32(thetaSteps);
            let local = vec3f(sin(theta) * cos(phi), sin(theta) * sin(phi), cos(theta));
            let radiance = textureSampleLevel(filterInput, filterSampler, frame * local, lod).rgb;
            sum += radiance * cos(theta) * sin(theta);
        }
    }
    // the irradiance divided by pi, so that diffuse light is this times the
    // diffuse color
    textureStore(filterOutput, id.xy, id.z, vec4f(kPi * sum / f32(phiSteps * thetaSteps), 1.0));
}

// BRDF LOOKUP TABLE

@group(0) @binding(0) var lookupOutput : texture_storage_2d<rgba16float, write>;

fn g1(dotNV : f32, alphaSquared : f32) -> f32 {
    return 2.0 * dotNV / (dotNV + sqrt(alphaSquared + (1.0 - alphaSquared) * dotNV * dotNV));
}

@compute @workgroup_size(8, 8, 1)
fn csBrdfLookup(@builtin(global_invocation_id) id : vec3u) {
    let size = textureDimensions(lookupOutput);
    if (id.x >= size.x || id.y >= size.y) {
        return;
    }
    let dotNV = (f32(id.x) + 0.5) / f32(size.x);
    let roughness = (f32(id.y) + 0.5) / f32(size.y);
    let alpha = roughness * roughness;
    let view = vec3f(sqrt(1.0 - dotNV * dotNV), 0.0, dotNV);
    let sampleCount = 512u;
    var scale = 0.0;
    var bias = 0.0;
    for (var i = 0u; i < sampleCount; i++) {
        let halfVector = sampleGgx(hammersley(i, sampleCount), alpha);
        let light = 2.0 * dot(view, halfVector) * halfVector - view;
        let dotNL = clamp(light.z, 0.0, 1.0);
        let dotNH = clamp(halfVector.z, 0.0, 1.0);
        let dotVH = clamp(dot(view, halfVector), 0.0, 1.0);
        if (dotNL > 0.0) {
            let g = g1(dotNV, alpha * alpha) * g1(dotNL, alpha * alpha);
            let visibility = g * dotVH / (dotNH * dotNV);
            let fresnel = pow(1.0 - dotVH, 5.0);
            scale += (1.0 - fresnel) * visibility;
            bias += fresnel * visibility;
        }
    }
    // Directional albedo of the sheen lobe (Charlie distribution, Neubelt
    // visibility) with roughness as the sheen roughness, by uniform sampling
    // of the hemisphere
    let sheenAlpha = max(roughness * roughness, 1.0e-3);
    var sheen = 0.0;
    for (var i = 0u; i < sampleCount; i++) {
        let xi = hammersley(i, sampleCount);
        let cosTheta = xi.x;
        let sinTheta = sqrt(1.0 - cosTheta * cosTheta);
        let phi = 2.0 * kPi * xi.y;
        let light = vec3f(sinTheta * cos(phi), sinTheta * sin(phi), cosTheta);
        let halfVector = normalize(view + light);
        let dotNL = light.z;
        let dotNH = clamp(halfVector.z, 0.0, 1.0);
        let inverseAlpha = 1.0 / sheenAlpha;
        let sinSquared = max(1.0 - dotNH * dotNH, 0.0078125);
        let d = (2.0 + inverseAlpha) * pow(sinSquared, inverseAlpha * 0.5) / (2.0 * kPi);
        let v = 1.0 / (4.0 * (dotNL + dotNV - dotNL * dotNV));
        sheen += d * v * dotNL;
    }
    textureStore(lookupOutput, id.xy, vec4f(scale / f32(sampleCount), bias / f32(sampleCount), 2.0 * kPi * sheen / f32(sampleCount), 1.0));
}
"""


{-| The morphing and skinning functions, with `suffix` on their names, reading
the morph target weights and joint matrices with the function `matrix` (this
frame's `instances`, or the last frame's for motion vectors). Kept apart so
that the main entry points don't use the bindings of the motion vector pass.
-}
skinningSource : String -> String -> String
skinningSource suffix matrix =
    String.replace "@SUFFIX@" suffix (String.replace "@MATRIX@" matrix skinningTemplate)


skinningTemplate : String
skinningTemplate =
    """
fn morphWeight@SUFFIX@(first : u32, targetIndex : u32) -> f32 {
    let weights = @MATRIX@(first + targetIndex / 16u);
    let index = targetIndex % 16u;
    return weights[index / 4u][index % 4u];
}

// `params` are `draw.clearcoatNormalParams` (of this frame or the last)
fn morphWith@SUFFIX@(vertexIndex : u32, input : VertexInput, params : vec4f) -> VertexInput {
    let targets = u32(params.z);
    let first = u32(params.y);
    var morphed = input;
    for (var targetIndex = 0u; targetIndex < targets; targetIndex++) {
        let weight = morphWeight@SUFFIX@(first, targetIndex);
        if (weight != 0.0) {
            let delta = 3u * (vertexIndex * targets + targetIndex);
            morphed.position += weight * morphDeltas[delta].xyz;
            morphed.normal += weight * morphDeltas[delta + 1u].xyz;
            morphed.tangent = vec4f(morphed.tangent.xyz + weight * morphDeltas[delta + 2u].xyz, morphed.tangent.w);
        }
    }
    return morphed;
}

// `joint` is `draw.clearcoatNormalParams.w` (of this frame or the last)
fn skinWith@SUFFIX@(vertexIndex : u32, input : VertexInput, joint : f32, dualQuaternion : bool) -> VertexInput {
    if (joint == 0.0) {
        return input;
    }
    let first = u32(joint) - 1u;
    let groups = select(1u, 2u, skinVertices[0].x > 4.0);
    let base = 1u + vertexIndex * 2u * groups;
    if (dualQuaternion) {
        return dualQuaternionSkin@SUFFIX@(first, base, groups, input);
    }
    var matrix = mat4x4f(vec4f(0.0), vec4f(0.0), vec4f(0.0), vec4f(0.0));
    for (var group = 0u; group < groups; group++) {
        let joints = vec4u(skinVertices[base + 2u * group]);
        let weights = skinVertices[base + 2u * group + 1u];
        matrix += weights.x * @MATRIX@(first + joints.x)
            + weights.y * @MATRIX@(first + joints.y)
            + weights.z * @MATRIX@(first + joints.z)
            + weights.w * @MATRIX@(first + joints.w);
    }
    let linear = mat3x3f(matrix[0].xyz, matrix[1].xyz, matrix[2].xyz);
    var skinned = input;
    skinned.position = (matrix * vec4f(input.position, 1.0)).xyz;
    skinned.normal = linear * input.normal;
    skinned.tangent = vec4f(linear * input.tangent.xyz, input.tangent.w);
    return skinned;
}

// Each joint's matrix splits into a rotation and translation (blended as dual
// quaternions, with the signs of the rotations lined up so they blend the short
// way round) and what's left (scaling, blended as matrices and applied first)
fn dualQuaternionSkin@SUFFIX@(first : u32, base : u32, groups : u32, input : VertexInput) -> VertexInput {
    var real = vec4f(0.0);
    var dual = vec4f(0.0);
    var stretch = mat3x3f(vec3f(0.0), vec3f(0.0), vec3f(0.0));
    var reference = vec4f(0.0);
    for (var group = 0u; group < groups; group++) {
        let joints = vec4u(skinVertices[base + 2u * group]);
        let weights = skinVertices[base + 2u * group + 1u];
        for (var i = 0u; i < 4u; i++) {
            let weight = vec4fAt(weights, i);
            if (weight <= 0.0) {
                continue;
            }
            let matrix = @MATRIX@(first + vec4uAt(joints, i));
            let linear = mat3x3f(matrix[0].xyz, matrix[1].xyz, matrix[2].xyz);
            let rotation = mat3x3f(safeNormalize(linear[0]), safeNormalize(linear[1]), safeNormalize(linear[2]));
            var q = quaternionFromMatrix(rotation);
            if (dot(reference, reference) == 0.0) {
                reference = q;
            } else if (dot(q, reference) < 0.0) {
                q = -q;
            }
            let d = 0.5 * quaternionProduct(vec4f(matrix[3].xyz, 0.0), q);
            real += weight * q;
            dual += weight * d;
            stretch += weight * (transpose(rotation) * linear);
        }
    }
    let size = length(real);
    if (size < 1.0e-6) {
        return input;
    }
    real /= size;
    dual /= size;
    let translation = 2.0 * quaternionProduct(dual, vec4f(-real.xyz, real.w)).xyz;
    // normals transform by the inverse transpose of the stretch, which is its
    // cofactor matrix scaled (and normals are normalized later)
    let cofactor = mat3x3f(cross(stretch[1], stretch[2]), cross(stretch[2], stretch[0]), cross(stretch[0], stretch[1]));
    var skinned = input;
    skinned.position = quaternionRotate(real, stretch * input.position) + translation;
    skinned.normal = quaternionRotate(real, cofactor * input.normal);
    skinned.tangent = vec4f(quaternionRotate(real, stretch * input.tangent.xyz), input.tangent.w);
    return skinned;
}"""
