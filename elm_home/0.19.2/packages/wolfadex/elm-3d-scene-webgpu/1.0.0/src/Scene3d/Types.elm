module Scene3d.Types exposing (..)

import Array exposing (Array)
import BoundingBox3d exposing (BoundingBox3d)
import Bytes exposing (Bytes)
import Bytes.Encode
import Color exposing (Color)
import Dict exposing (Dict)
import Length exposing (Meters)
import LineSegment3d exposing (LineSegment3d)
import Luminance exposing (Luminance)
import Math.Matrix4 exposing (Mat4)
import Math.Vector4 exposing (Vec4)
import Point3d exposing (Point3d)
import Polyline3d exposing (Polyline3d)
import Quantity exposing (Unitless)
import Task exposing (Task)
import Triangle3d exposing (Triangle3d)
import TriangularMesh exposing (TriangularMesh)
import Vector3d exposing (Vector3d)
import WebGPU
import WebGPU.BindGroup as BindGroup exposing (BindGroup)
import WebGPU.BindGroupLayout exposing (BindGroupLayout)
import WebGPU.Buffer as Buffer exposing (Buffer)
import WebGPU.Command
import WebGPU.ComputePass
import WebGPU.ComputePipeline exposing (ComputePipeline)
import WebGPU.RenderPipeline exposing (RenderPipeline)
import WebGPU.Sampler exposing (Sampler)
import WebGPU.Texture



-- CONTEXT


{-| Everything created up front by `Scene3d.init`: the device, the pipelines
for every combination of render state, the uniform buffers that per-frame data
is written into, and the meshes used by the built-in shapes.
-}
type Context
    = Context ContextData


type alias ContextData =
    { device : WebGPU.Device
    , format : WebGPU.Texture.Format
    , depthFormat : WebGPU.Texture.Format
    , pipelines : Dict Int RenderPipeline
    , sceneBuffer : Buffer
    , lightBuffer : Buffer
    , sceneLayout : BindGroupLayout
    , transmissionSampler : Sampler
    , shadows : ShadowResources
    , postPipeline : RenderPipeline
    , postLayout : BindGroupLayout
    , postBuffer : Buffer
    , effects : EffectResources
    , environment : EnvironmentResources
    , drawBuffer : Buffer
    , drawBindGroup : BindGroup
    , textureLayout : BindGroupLayout
    , noTextures : BindGroup
    , placeholderTexture : TextureData

    -- the bind group 2 entries filling the unused texture slots after the
    -- first n, at index n
    , placeholderEntries : Array (List BindGroup.Entry)

    -- bound as the morph targets of draws without them
    , placeholderMorph : Buffer
    , builtIn : BuiltInGeometry
    , instancing : InstancingResources

    -- for `Scene3d.particles`, created last (see `Scene3d.initWith`)
    , particles : Maybe ParticleResources
    , fog : FogResources
    , temporal : TemporalResources
    , clouds : CloudResources
    , water : WaterResources
    , globalIllumination : Maybe GlobalIlluminationResources

    -- for `Scene3d.reflectionProbe`, on devices that can bind an 18th
    -- texture in fragment shaders
    , reflectionProbes : Maybe ReflectionProbeResources
    }


{-| For reflection probes (see `Scene3d.reflectionProbe`): the uniform buffer
with the probes of the frame (`ReflectionProbes` in the shaders), and a black
cube map array bound when there are none.
-}
type alias ReflectionProbeResources =
    { buffer : Buffer
    , placeholder : WebGPU.Texture.View
    }


{-| The most reflection probes a canvas renders.
-}
maxReflectionProbes : Int
maxReflectionProbes =
    4


{-| The size of the faces of reflection probes' cube maps.
-}
reflectionProbeSize : Int
reflectionProbeSize =
    128


{-| Bytes per probe in the reflection probe buffer.
-}
reflectionProbeUniformSize : Int
reflectionProbeUniformSize =
    48


{-| For fog (see `Scene3d.fog`): the full screen pass that fogs what's been
drawn (with and without multisampling), and for volumetric light the compute
pipelines that light the froxels and add them up, with their bind group
layouts (group 1; group 2 is empty).
-}
type alias FogResources =
    { layout : BindGroupLayout
    , multisampledLayout : BindGroupLayout
    , scatterLayout : BindGroupLayout
    , integrateLayout : BindGroupLayout
    , empty : BindGroup
    , pipeline : RenderPipeline
    , multisampledPipeline : RenderPipeline
    , scatterPipeline : ComputePipeline
    , scatterWithoutHistoryPipeline : ComputePipeline
    , rememberPipeline : ComputePipeline
    , integratePipeline : ComputePipeline
    , sampler : Sampler

    -- the previous frame's view and projection and the frame count, for
    -- temporal smoothing
    , history : Buffer
    }


{-| Temporal antialiasing and motion vectors (see `MOTION VECTORS` in
`Scene3d.Shaders.source` and `TEMPORAL ANTIALIASING` in `postSource`): bind
group 1 of the motion vector pass (`motionLayout`, whose draw slot uniform
comes from `slotBuffer`, which holds each slot's number at a stride of 256
bytes), the pipeline drawing the background's motion, the compute pipelines
counting frames (in `frameBuffer`) and jittering the scenes, and the full
screen passes resolving temporal antialiasing and blurring by motion. The
motion vector pipelines of meshes are in `pipelines`.
-}
type alias TemporalResources =
    { motionLayout : BindGroupLayout
    , slotBuffer : Buffer
    , backgroundPipeline : RenderPipeline
    , framePipeline : ComputePipeline
    , jitterPipeline : ComputePipeline
    , frameBuffer : Buffer
    , resolvePipeline : RenderPipeline
    , motionBlurPipeline : RenderPipeline
    }


{-| Volumetric clouds (see `Scene3d.clouds` and `CLOUDS` in
`Scene3d.Shaders.source`): the noise textures their shapes come from (lazy,
generated by `Shaders.cloudNoiseSource` the first time clouds are drawn), the
compute pipelines marching rays through them at half resolution (with and
without blending in the previous frame, kept in the canvas's history
textures, with the previous view and projection and the frame count in
`history`), and the full screen passes drawing them over the scene (without
and with multisampling), with their bind group layouts (group 1; group 2 is
empty).
-}
type alias CloudResources =
    { marchLayout : BindGroupLayout
    , layout : BindGroupLayout
    , multisampledLayout : BindGroupLayout
    , marchPipeline : ComputePipeline
    , marchWithoutHistoryPipeline : ComputePipeline
    , rememberPipeline : ComputePipeline
    , pipeline : RenderPipeline
    , multisampledPipeline : RenderPipeline
    , shapeNoise : WebGPU.Texture.Texture
    , detailNoise : WebGPU.Texture.Texture
    , weather : WebGPU.Texture.Texture
    , noiseSampler : Sampler
    , history : Buffer

    -- the shadows of clouds (see `csCloudShadows`), written through group 1
    -- with only the scene uniforms and lights in group 0
    , shadowSceneLayout : BindGroupLayout
    , shadowLayout : BindGroupLayout
    , shadowPipeline : ComputePipeline
    , shadowBuffer : Buffer

    -- the clouds seen in reflections on water (see `csWaterSky`), marched
    -- through the march layout
    , waterSkyPipeline : ComputePipeline
    }


{-| Water surfaces (see `Scene3d.water` and `WATER` in `Scene3d.Shaders.source`):
the compute pipelines making the waves (see `Shaders.waterWaveSource`: the
wave spectrum at the current time, the two halves of an inverse fast Fourier
transform, and turning the result into displacements and slopes), with their
bind group layout (group 0); the textures they work in (lazy: the spectrum and
its transform, ping-ponged, and the displacements and slopes, three cascades
of 256 x 256 in the layers, with mip levels); the render pipelines drawing the
surface (without and with multisampling, and into the motion vectors), with
the layout of their group 2; and the sampler of the displacements and slopes.
The clouds seen in reflections are in `CloudResources`.
-}
type alias WaterResources =
    { waveLayout : BindGroupLayout
    , spectrumPipeline : ComputePipeline
    , rowsPipeline : ComputePipeline
    , columnsPipeline : ComputePipeline
    , assemblePipeline : ComputePipeline
    , spectrum : WebGPU.Texture.Texture
    , transformed : WebGPU.Texture.Texture
    , displacement : WebGPU.Texture.Texture
    , slopes : WebGPU.Texture.Texture
    , layout : BindGroupLayout
    , pipeline : RenderPipeline
    , multisampledPipeline : RenderPipeline
    , motionPipeline : RenderPipeline
    , sampler : Sampler
    }


{-| For global illumination (see `Scene3d.globalIllumination` and `GLOBAL
ILLUMINATION` in the shaders), on devices that can bind the probes in the
main passes (a 17th sampled texture in fragment shaders): the layouts of the
voxels for the voxel passes (bind group 3) and of each compute pass (bind
group 1), the compute pipelines, and the state (the frame number since the
probes started over, which turns the rays each frame and decides how much of
the probes' history to keep, and a hash of the settings).
-}
type alias GlobalIlluminationResources =
    { voxelLayout : BindGroupLayout
    , injectLayout : BindGroupLayout
    , traceLayout : BindGroupLayout
    , updateLayout : BindGroupLayout
    , empty : BindGroup
    , clearPipeline : ComputePipeline
    , advancePipeline : ComputePipeline
    , injectPipeline : ComputePipeline
    , tracePipeline : ComputePipeline
    , updatePipeline : ComputePipeline
    , state : Buffer
    }


{-| The most scene slots whose camera motion vectors know from the last frame
(rows of the canvas's previous views texture); further scenes only get the
motion of their objects.
-}
maxPreviousViews : Int
maxPreviousViews =
    16


{-| Matrices per row of the canvas's previous instances texture (4 texels
each); a draw's uniforms take one row of the previous draws texture.
-}
previousInstancesPerRow : Int
previousInstancesPerRow =
    256


{-| What every particle system shares: the render pipelines (without and with
multisampling, which also differ in the depth texture they read for soft
particles), the layout of their bind group 1, and the bitonic sort (see
`Scene3d.BitonicSort`) with the uniforms of its steps.
-}
type alias ParticleResources =
    { renderPipeline : RenderPipeline
    , multisampledRenderPipeline : RenderPipeline
    , renderLayout : BindGroupLayout
    , multisampledRenderLayout : BindGroupLayout

    -- bind group 2 (nothing)
    , emptyBindGroup : BindGroup
    , sortPipeline : ComputePipeline
    , sortSteps : Buffer
    }


{-| Buffers for instancing and GPU culling (see `csCull` in
`Scene3d.Shaders.postSource`), and the render targets that picking renders its
single pixel into (plus a placeholder for the shadow maps, which picking
doesn't use).
-}
type alias InstancingResources =
    { instanceBuffer : Buffer
    , visibleBuffer : Buffer
    , indirectBuffer : Buffer
    , cullJobBuffer : Buffer
    , drawCullJobBuffer : Buffer
    , cullPipeline : ComputePipeline
    , drawCullPipeline : ComputePipeline
    , occlusion : OcclusionResources
    , pickPosition : WebGPU.Texture.Texture
    , pickIds : WebGPU.Texture.Texture
    , pickDepth : WebGPU.Texture.Texture
    , pickShadowMap : WebGPU.Texture.Texture
    }


{-| For occlusion culling (see `OCCLUSION CULLING` in
`Scene3d.Shaders.postSource`): the cameras of this frame's and the last frame's
depth pyramids (`HiZView` in the shaders), the buffer written every frame with
the next camera, the phases of culling and the levels of the pyramid (see
`hiZNextSize`), and the pipelines that make the pyramid. The pyramids
themselves are canvas render targets.
-}
type alias OcclusionResources =
    { viewBuffer : Buffer

    -- (also here: this frame's camera, which screen space reflections copy
    -- into a canvas texture at the end of the frame, for the next, see
    -- `reflectionCamera` in the shaders)
    , reflectionCameraBuffer : Buffer
    , previousViewBuffer : Buffer
    , nextBuffer : Buffer
    , firstPipeline : ComputePipeline
    , firstMultisampledPipeline : ComputePipeline
    , levelPipeline : ComputePipeline
    }


{-| The size of `HiZView` in the shaders.
-}
hiZViewSize : Int
hiZViewSize =
    96


{-| The layout of `OcclusionResources.nextBuffer`: the next `HiZView` at 0,
the phases of culling (uniforms at 256 and 512), then the levels of the pyramid
(a uniform every 256 bytes from 768).
-}
hiZPhaseOffset : Int -> Int
hiZPhaseOffset phase =
    256 * phase


hiZLevelOffset : Int -> Int
hiZLevelOffset level =
    768 + 256 * level


maxHiZLevels : Int
maxHiZLevels =
    16


hiZNextSize : Int
hiZNextSize =
    hiZLevelOffset maxHiZLevels


{-| Everything for shadow maps: the buffer of shadow views (a view and
projection for each shadow map layer), the bind group that shadow map passes
use as bind group 0, and the comparison sampler for reading shadow maps. The
shadow maps themselves are a canvas render target.
-}
type alias ShadowResources =
    { viewBuffer : Buffer

    -- each shadow view's number, and its number within its scene, at a
    -- dynamic offset (see `shadowPass` in the shaders)
    , passBuffer : Buffer
    , passBindGroup : BindGroup
    , sampler : Sampler
    }


{-| Pipelines and buffers for the effects that work on the rendered image (see
`postSource` in `Scene3d.Shaders`): screen space ambient occlusion and its
blur (with explicit layouts, since the view space geometry texture they read
can't be filtered), order-independent transparency compositing, bloom, and
automatic exposure (a luminance histogram, and the resulting exposure scale
that the final pass reads), and depth of field (with the blur layout).
-}
type alias EffectResources =
    { ambientOcclusionPipeline : RenderPipeline
    , ambientOcclusionLayout : BindGroupLayout
    , blurHorizontalPipeline : RenderPipeline
    , blurVerticalPipeline : RenderPipeline
    , blurLayout : BindGroupLayout
    , compositePipeline : RenderPipeline
    , transmissionCopyPipeline : RenderPipeline
    , transmissionCopyMultisampledPipeline : RenderPipeline
    , bloomDownsampleFirstPipeline : RenderPipeline
    , bloomDownsamplePipeline : RenderPipeline
    , bloomUpsamplePipeline : RenderPipeline
    , histogramPipeline : ComputePipeline
    , averagePipeline : ComputePipeline
    , depthOfFieldPipeline : RenderPipeline

    -- see `OUTLINES` in the post-processing shaders
    , outlineSpreadPipeline : RenderPipeline
    , outlineCompositePipeline : RenderPipeline
    , outlineCompositeTemporalPipeline : RenderPipeline

    -- see `fsScreenReflections` in the post-processing shaders
    , screenReflectionsPipeline : RenderPipeline
    , histogramBuffer : Buffer
    , exposureBuffer : Buffer
    , linearSampler : Sampler
    }


{-| Everything for environment maps: the layout of bind group 3, compute
pipelines for creating and filtering environment maps, the bind group used when
a scene has no environment, and buffers for filtering and sky parameters.
-}
type alias EnvironmentResources =
    { device : WebGPU.Device
    , layout : BindGroupLayout
    , sampler : Sampler

    -- a 2D array: the split-sum BRDF table, then the two LTC tables for
    -- rectangle lights
    , brdfLookup : WebGPU.Texture.View
    , none : BindGroup
    , pipelines : EnvironmentPipelines

    -- roughness and sample count for each prefiltered mip level
    , filterParameters : Buffer

    -- scratch space for the parameters of the sky being rendered
    , skyParameters : Buffer
    }


type alias EnvironmentPipelines =
    { sky : ComputePipeline
    , convert : ComputePipeline
    , convertRgbe : ComputePipeline
    , convertRgbePlanar : ComputePipeline
    , downsample : ComputePipeline
    , prefilter : ComputePipeline
    , irradiance : ComputePipeline

    -- copies the faces of a reflection probe into a cube map (see
    -- `csProbeFaces`)
    , probeFaces : ComputePipeline
    }


{-| An environment: a procedural sky (rendered into lazy cube maps keyed by its
parameters the first time it is used) or a loaded, already filtered cube map. `rotation` turns world
directions into cube map directions (in which +Y is up), and `scale` is the
luminance of a cube map value of 1.
-}
type Environment coordinates
    = Environment EnvironmentData


type alias EnvironmentData =
    { source : EnvironmentSource
    , rotation : Mat4
    , scale : Float
    }


type EnvironmentSource
    = ProceduralSky SkyParameters
    | LoadedCubeMap { bindGroup : BindGroup, levels : Int, textures : List WebGPU.Texture.Texture }


{-| In cube map coordinates: the direction towards the sun, the scattering
coefficient multiplier for haze, the sun's illuminance at the top of the
atmosphere and its radiance as seen from the ground.
-}
type alias SkyParameters =
    { sunDirection : { x : Float, y : Float, z : Float }
    , mieScale : Float
    , sunIlluminance : Float
    , sunRadiance : { r : Float, g : Float, b : Float }
    }


type alias BuiltInGeometry =
    { sphere : Geometry
    , block : Geometry
    , cylinder : Geometry
    , cone : Geometry
    , quad : Geometry
    , triangle : Geometry
    , lineSegment : Geometry
    , point : Geometry
    , sphereShadow : Geometry
    , blockShadow : Geometry
    , cylinderShadow : Geometry
    , coneShadow : Geometry
    , triangleShadow : Geometry
    , quadShadow : Geometry
    }


{-| Size of the per-draw uniform slots; WebGPU requires dynamic offsets to be
multiples of `minUniformBufferOffsetAlignment`, which is at most 256. `Draw`
in the shaders is 848 bytes.
-}
drawSlotSize : Int
drawSlotSize =
    1024


maxDraws : Int
maxDraws =
    8192


{-| The most instances all scenes rendered by one canvas can have together
(and so the most one instanced entity can have).
-}
maxInstances : Int
maxInstances =
    65536


{-| A glyph or line segment of a `Batch`, which takes up one instance in the
instance buffer.
-}
batchItemSize : Int
batchItemSize =
    64


{-| An instance's transformation matrix.
-}
instanceSize : Int
instanceSize =
    64


{-| The most instanced draws one canvas can cull on the GPU per frame (each
in the main view, or in every shadow view of its scene).
-}
maxCullJobs : Int
maxCullJobs =
    4096


{-| See `CullJob` in the shaders.
-}
cullJobSize : Int
cullJobSize =
    208


{-| The most draws that aren't instanced one canvas can cull on the GPU per
frame (see `DrawCullJob` in the shaders): shadow geometry, and the meshes of
scenes with global illumination (whose draws aren't culled on the CPU).
-}
maxDrawCullJobs : Int
maxDrawCullJobs =
    maxDraws


{-| See `DrawCullJob` in the shaders.
-}
drawCullJobSize : Int
drawCullJobSize =
    128


{-| The most indirect draws GPU culling can make per frame: one per cull job
and view.
-}
maxIndirectDraws : Int
maxIndirectDraws =
    65536


{-| The size of the list of visible instances GPU culling makes: each culled
instanced draw has room for all its instances in each of its views.
-}
maxVisibleInstances : Int
maxVisibleInstances =
    8 * maxInstances


{-| The stride of the shadow view numbers that shadow map passes bind with a
dynamic offset (see `shadowPass` in the shaders), the smallest dynamic offset
alignment WebGPU allows everywhere.
-}
shadowPassSlotSize : Int
shadowPassSlotSize =
    256


{-| Indirect draw arguments: five 32 bit values (for `drawIndexedIndirect`, or
four plus padding for `drawIndirect`).
-}
indirectArgumentsSize : Int
indirectArgumentsSize =
    20


sceneSlotSize : Int
sceneSlotSize =
    1024


{-| The most scenes one canvas can render (plus one slot for the skybox).
-}
maxSceneSlots : Int
maxSceneSlots =
    256


{-| Size of a light in the light storage buffer: position or direction and
type, color and a type-specific parameter, a direction (or axis) and the
cosine of a spot light's cone, and a second axis and a size.
-}
lightSize : Int
lightSize =
    64


{-| The most lights all scenes rendered by one canvas can have together.
-}
maxLights : Int
maxLights =
    4096


{-| Bytes per shadow view in the shadow view buffer, see `ShadowView` in the
shaders.
-}
shadowViewSize : Int
shadowViewSize =
    96


{-| Shadow map layers per canvas: up to eight shadow casting lights, each with
up to six layers (four cascades for directional lights, six cube faces for
point lights, one for spot lights).
-}
maxShadowViews : Int
maxShadowViews =
    48


maxShadowCasters : Int
maxShadowCasters =
    8


{-| Width and height of each shadow map layer.
-}
shadowMapSize : Int
shadowMapSize =
    1024



-- GEOMETRY


type Topology
    = TriangleTopology
    | LineListTopology
    | LineStripTopology
      -- one instance per vertex, each drawn as a screen-space square
    | PointTopology


{-| Vertex data ready to be uploaded. Every mesh uses the same interleaved
vertex layout (position, normal, uv, tangent; 48 bytes) so that one set of
pipelines can draw all of them.
-}
type alias MeshData =
    { vertices : Bytes
    , indices : Maybe Bytes
    , count : Int
    , topology : Topology
    , morph : Maybe MorphData

    -- for skinned meshes (see `Mesh.withSkin`): the number of joints per
    -- vertex, then each vertex's joints and their weights, read by `skin` in
    -- the vertex shaders
    , skin : Maybe Bytes

    -- for meshes with vertex colors (see `Mesh.withVertexColors`): a linear
    -- RGBA `vec4f` per vertex, read by `vsMesh`
    , colors : Maybe Bytes
    , extras : MeshExtras
    }


{-| What a mesh was given beyond its `TriangularMesh`, kept (also after
uploading) so that `Mesh.Encode` can write it out again.
-}
type alias MeshExtras =
    { morphTargets : List (Array { position : Xyz, normal : Xyz, tangent : Xyz })
    , skin : Maybe (Array (List { joint : Int, weight : Float }))
    , colors : Maybe (Array Color)
    , secondUvs : Maybe (Array ( Float, Float ))

    -- whether the first of the second texture coordinates is ambient
    -- occlusion that darkens ambient light (see `Scene3d.Voxels.mesh`),
    -- rather than texture coordinates
    , occlusionInSecondUvs : Bool
    }


type alias Xyz =
    { x : Float, y : Float, z : Float }


noExtras : MeshExtras
noExtras =
    { morphTargets = [], skin = Nothing, colors = Nothing, secondUvs = Nothing, occlusionInSecondUvs = False }


{-| A shadow from its shadow mesh: every face of the original mesh, with its
face normal, joined along every edge by degenerate quads (see
`Mesh.shadowImpl`), in the shared vertex layout (see `Mesh.encodeVertex`).
-}
shadowFromMesh : BoundingBox3d Meters coordinates -> TriangularMesh { position : Xyz, normal : Xyz } -> Shadow coordinates
shadowFromMesh bounds shadowMesh =
    let
        f value =
            Bytes.Encode.float32 Bytes.LE value

        vertex { position, normal } =
            Bytes.Encode.sequence
                (List.map f [ position.x, position.y, position.z, normal.x, normal.y, normal.z ]
                    ++ List.repeat 8 (f 0)
                )

        faces =
            TriangularMesh.faceIndices shadowMesh

        index i =
            Bytes.Encode.unsignedInt32 Bytes.LE i
    in
    Shadow bounds
        (Just shadowMesh)
        (NotUploaded
            { vertices = Bytes.Encode.encode (Bytes.Encode.sequence (List.map vertex (Array.toList (TriangularMesh.vertices shadowMesh))))
            , indices = Just (Bytes.Encode.encode (Bytes.Encode.sequence (List.concatMap (\( a, b, c ) -> [ index a, index b, index c ]) faces)))
            , count = 3 * List.length faces
            , topology = TriangleTopology
            , morph = Nothing
            , skin = Nothing
            , colors = Nothing
            , extras = noExtras
            }
        )


{-| Morph targets (see `Mesh.withMorphTargets`): for each vertex, for each
target, the position, normal and tangent deltas as three `vec4f`s, read by
`morph` in the vertex shaders.
-}
type alias MorphData =
    { targets : Int
    , deltas : Bytes
    }


type alias Geometry =
    { vertexBuffer : Buffer
    , indexBuffer : Maybe Buffer
    , count : Int
    , topology : Topology
    , morph : Maybe { targets : Int, buffer : Buffer }
    , skin : Maybe Buffer
    , colors : Maybe Buffer
    , extras : MeshExtras

    -- for geometry made on the GPU (see `Scene3d.Isosurface`): a buffer of
    -- `drawIndexedIndirect` arguments to draw it with instead of `count`, at
    -- `indirectArgumentsOffset` (every pass uses the same)
    , indirect : Maybe Buffer
    }


uploadMeshData : WebGPU.Device -> MeshData -> Task WebGPU.Error Geometry
uploadMeshData device data =
    let
        vertexTask =
            Buffer.createWithData device { label = "elm-3d-scene vertices", usage = [ Buffer.Vertex ] } data.vertices

        indexTask =
            case data.indices of
                Just indexBytes ->
                    Buffer.createWithData device { label = "elm-3d-scene indices", usage = [ Buffer.Index ] } indexBytes
                        |> Task.map Just

                Nothing ->
                    Task.succeed Nothing

        morphTask =
            case data.morph of
                Just morph ->
                    Buffer.createWithData device { label = "elm-3d-scene morph targets", usage = [ Buffer.Storage ] } morph.deltas
                        |> Task.map (\buffer -> Just { targets = morph.targets, buffer = buffer })

                Nothing ->
                    Task.succeed Nothing

        storageTask label maybeBytes =
            case maybeBytes of
                Just bytes ->
                    Buffer.createWithData device { label = label, usage = [ Buffer.Storage ] } bytes
                        |> Task.map Just

                Nothing ->
                    Task.succeed Nothing
    in
    Task.map5
        (\vertexBuffer indexBuffer morph skin colors ->
            { vertexBuffer = vertexBuffer
            , indexBuffer = indexBuffer
            , count = data.count
            , topology = data.topology
            , morph = morph
            , skin = skin
            , colors = colors
            , extras = data.extras
            , indirect = Nothing
            }
        )
        vertexTask
        indexTask
        morphTask
        (storageTask "elm-3d-scene skin" data.skin)
        (storageTask "elm-3d-scene vertex colors" data.colors)


{-| Destroy the buffers of an uploaded mesh (see `Mesh.destroy`).
-}
destroyMeshBuffers : MeshBuffers -> Task Never ()
destroyMeshBuffers buffers =
    case buffers of
        NotUploaded _ ->
            Task.succeed ()

        Uploaded geometry ->
            [ Just geometry.vertexBuffer
            , geometry.indexBuffer
            , Maybe.map .buffer geometry.morph
            , geometry.skin
            , geometry.colors
            , geometry.indirect
            ]
                |> List.filterMap identity
                |> List.map Buffer.destroy
                |> Task.sequence
                |> Task.map (\_ -> ())


type MeshBuffers
    = NotUploaded MeshData
    | Uploaded Geometry


type GeometryRef
    = MeshGeometry MeshBuffers
    | BuiltInSphere
    | BuiltInBlock
    | BuiltInCylinder
    | BuiltInCone
    | BuiltInQuad
    | BuiltInTriangle
    | BuiltInLineSegment
    | BuiltInPoint
    | BuiltInSphereShadow
    | BuiltInBlockShadow
    | BuiltInCylinderShadow
    | BuiltInConeShadow
    | BuiltInTriangleShadow
    | BuiltInQuadShadow


resolveGeometry : BuiltInGeometry -> GeometryRef -> Maybe Geometry
resolveGeometry builtIn ref =
    case ref of
        MeshGeometry (Uploaded geometry) ->
            Just geometry

        MeshGeometry (NotUploaded _) ->
            Nothing

        BuiltInSphere ->
            Just builtIn.sphere

        BuiltInBlock ->
            Just builtIn.block

        BuiltInCylinder ->
            Just builtIn.cylinder

        BuiltInCone ->
            Just builtIn.cone

        BuiltInQuad ->
            Just builtIn.quad

        BuiltInTriangle ->
            Just builtIn.triangle

        BuiltInLineSegment ->
            Just builtIn.lineSegment

        BuiltInPoint ->
            Just builtIn.point

        BuiltInSphereShadow ->
            Just builtIn.sphereShadow

        BuiltInBlockShadow ->
            Just builtIn.blockShadow

        BuiltInCylinderShadow ->
            Just builtIn.cylinderShadow

        BuiltInConeShadow ->
            Just builtIn.coneShadow

        BuiltInTriangleShadow ->
            Just builtIn.triangleShadow

        BuiltInQuadShadow ->
            Just builtIn.quadShadow



-- TRANSFORMATIONS


type alias Transformation =
    { ix : Float
    , iy : Float
    , iz : Float
    , jx : Float
    , jy : Float
    , jz : Float
    , kx : Float
    , ky : Float
    , kz : Float
    , px : Float
    , py : Float
    , pz : Float
    , scale : Float
    , isRightHanded : Bool
    }


type alias Bounds =
    { centerPoint : { x : Float, y : Float, z : Float }
    , halfX : Float
    , halfY : Float
    , halfZ : Float
    }



-- MATERIALS


type Material coordinates attributes
    = UnlitMaterial TextureMap (Texture Vec4)
    | EmissiveMaterial TextureMap (Texture (LinearRgb Unitless)) Luminance
    | LambertianMaterial TextureMap (Texture (LinearRgb Unitless)) (Texture Float) NormalMap
    | PbrMaterial TextureMap (Texture (LinearRgb Unitless)) (Texture Float) (Texture Float) (Texture Float) NormalMap Layers
      -- see `Material.withAlphaCutoff`
    | CutoutMaterial Float (Material coordinates attributes)
      -- see `Material.triplanar`
    | TriplanarMaterial Triplanar


{-| A material whose textures are projected along the world axes instead of
using texture coordinates (see `Material.triplanar`): `top` on surfaces facing
up, `sides` on surfaces facing sideways, `bottom` on surfaces facing down,
blended where the surface is in between. `scale` is the size in meters of one
repeat of the textures.
-}
type alias Triplanar =
    { scale : Float
    , top : TriplanarLayer
    , sides : TriplanarLayer
    , bottom : TriplanarLayer
    }


{-| One of the materials of a triplanar material: only its base color (which
may be a texture), roughness and metallic values and normal map are used.
-}
type alias TriplanarLayer =
    { color : Texture (LinearRgb Unitless)
    , roughness : Float
    , metallic : Float
    , normalMap : NormalMap
    }


{-| The extra properties of the Enterprise PBR shading model, on top of base
color, roughness and metallic. Colors are linear RGB; `emission` is in nits.
Materials only use the Enterprise PBR shading (which also compensates for
energy lost to multiple scattering on rough surfaces) when `enabled`, so plain
physically based materials look exactly like in the original.
-}
type alias Layers =
    { enabled : Bool
    , specular : Float
    , specularColor : { r : Float, g : Float, b : Float }
    , indexOfRefraction : Float
    , clearcoat : Float
    , clearcoatRoughness : Float
    , sheenColor : { r : Float, g : Float, b : Float }
    , sheenRoughness : Float
    , anisotropy : Float
    , anisotropyRotation : Float
    , emission : { r : Float, g : Float, b : Float }

    -- how much light passes through (0 to 1), how thick the volume behind
    -- the surface is in meters (0 for a thin surface), and the fraction of
    -- light (per color channel) that remains after travelling
    -- `attenuationDistance` meters through it (0 for no absorption)
    , transmission : Float
    , thickness : Float
    , attenuationColor : { r : Float, g : Float, b : Float }
    , attenuationDistance : Float

    -- thin film interference (strength, the film's index of refraction, and
    -- its thickness in meters, between the minimum and maximum as given by
    -- the thickness texture), how much the index of refraction varies with
    -- the wavelength (as in glTF's `KHR_materials_dispersion`), and how much
    -- light is diffusely transmitted through the surface (and its color)
    , iridescence : Float
    , iridescenceIndexOfRefraction : Float
    , iridescenceThicknessMinimum : Float
    , iridescenceThicknessMaximum : Float
    , dispersion : Float
    , diffuseTransmission : Float
    , diffuseTransmissionColor : { r : Float, g : Float, b : Float }

    -- textures that the values above are multiplied by
    , textures : LayerTextures
    }


{-| Textures for the Enterprise PBR properties: the property's value in
`Layers` is multiplied by the texture's (see `TextureData`). Colors (emission,
sheen color, specular color) use the texture's color, the anisotropy texture
holds the brushing direction (red and green, from -1 to 1, in tangent space)
and the strength (blue), as in glTF's `KHR_materials_anisotropy`.
-}
type alias LayerTextures =
    { emission : Maybe TextureData
    , clearcoat : Maybe TextureData
    , clearcoatRoughness : Maybe TextureData
    , clearcoatNormal : NormalMap
    , sheenColor : Maybe TextureData
    , sheenRoughness : Maybe TextureData
    , specular : Maybe TextureData
    , specularColor : Maybe TextureData
    , transmission : Maybe TextureData
    , thickness : Maybe TextureData
    , anisotropy : Maybe TextureData
    , iridescence : Maybe TextureData
    , iridescenceThickness : Maybe TextureData
    , diffuseTransmission : Maybe TextureData
    , diffuseTransmissionColor : Maybe TextureData
    }


noLayerTextures : LayerTextures
noLayerTextures =
    { emission = Nothing
    , clearcoat = Nothing
    , clearcoatRoughness = Nothing
    , clearcoatNormal = NoNormalMap
    , sheenColor = Nothing
    , sheenRoughness = Nothing
    , specular = Nothing
    , specularColor = Nothing
    , transmission = Nothing
    , thickness = Nothing
    , anisotropy = Nothing
    , iridescence = Nothing
    , iridescenceThickness = Nothing
    , diffuseTransmission = Nothing
    , diffuseTransmissionColor = Nothing
    }


noLayers : Layers
noLayers =
    { enabled = False
    , specular = 1
    , specularColor = { r = 1, g = 1, b = 1 }
    , indexOfRefraction = 1.5
    , clearcoat = 0
    , clearcoatRoughness = 0
    , sheenColor = { r = 0, g = 0, b = 0 }
    , sheenRoughness = 0.5
    , anisotropy = 0
    , anisotropyRotation = 0
    , emission = { r = 0, g = 0, b = 0 }
    , transmission = 0
    , thickness = 0
    , attenuationColor = { r = 1, g = 1, b = 1 }
    , attenuationDistance = 0
    , iridescence = 0
    , iridescenceIndexOfRefraction = 1.3
    , iridescenceThicknessMinimum = 1.0e-7
    , iridescenceThicknessMaximum = 4.0e-7
    , dispersion = 0
    , diffuseTransmission = 0
    , diffuseTransmissionColor = { r = 1, g = 1, b = 1 }
    , textures = noLayerTextures
    }


type NormalMap
    = NoNormalMap
    | NormalMap
        { url : String
        , data : TextureData
        , format : NormalMapFormat
        }


type NormalMapFormat
    = OpenglFormat
    | DirectxFormat


type Texture value
    = Constant value
    | Texture
        { url : String
        , data : TextureData
        }


{-| A loaded image: a view of the whole texture, created once so that bind
groups referring to it can be cached, and the sampler for its filtering
options. `channel` is which channel a `Texture Float` uses: 0 for the
luminance, 1 to 4 for red, green, blue or alpha (see `Material.redChannel`).
`factor` multiplies the texture's value (linear RGBA for colors, `x` for
floats and as the strength of normal maps, see `Material.scaleTexture`), and
`uvTransform` and `uvSet` say where on the image each point of a mesh is
(see `Material.transformTexture` and `Material.useSecondUvs`).

Views and samplers are equal (`==`) only if they're the same GPU object, so
draws can share one texture slot between properties that use the same image
the same way (see `Scene3d.textureSlots`).

-}
type alias TextureData =
    { texture : WebGPU.Texture.Texture
    , view : WebGPU.Texture.View
    , sampler : Sampler
    , channel : Int
    , factor : Vec4
    , uvTransform : UvTransform
    , uvSet : Int

    -- see `Material.pixelArt`
    , pixelArt : Bool

    -- a stand-in for the image of a mirror or portal's view (see
    -- `Scene3d.mirror`), the index of the view among its scene's views, put in
    -- when rendering
    , screenView : Maybe Int
    }


textureData : WebGPU.Texture.Texture -> Sampler -> TextureData
textureData texture sampler =
    { texture = texture
    , view = WebGPU.Texture.defaultView texture
    , sampler = sampler
    , channel = 0
    , factor = Vec4 1 1 1 1
    , uvTransform = identityUvTransform
    , uvSet = 0
    , pixelArt = False
    , screenView = Nothing
    }


{-| An affine transformation of texture coordinates:
`u' = m11 * u + m12 * v + m13` and `v' = m21 * u + m22 * v + m23`.
-}
type alias UvTransform =
    { m11 : Float
    , m12 : Float
    , m13 : Float
    , m21 : Float
    , m22 : Float
    , m23 : Float
    }


identityUvTransform : UvTransform
identityUvTransform =
    { m11 = 1, m12 = 0, m13 = 0, m21 = 0, m22 = 1, m23 = 0 }


type TextureMap
    = UseMeshUvs


type BackFaceSetting
    = KeepBackFaces
    | CullBackFaces



-- MESHES


type Mesh coordinates attributes
    = EmptyMesh
    | Triangles (BoundingBox3d Meters coordinates) (List (Triangle3d Meters coordinates)) MeshBuffers BackFaceSetting
    | Facets (BoundingBox3d Meters coordinates) (List (Triangle3d Meters coordinates)) MeshBuffers BackFaceSetting
    | Indexed (BoundingBox3d Meters coordinates) (TriangularMesh (Point3d Meters coordinates)) MeshBuffers BackFaceSetting
    | MeshWithNormals (BoundingBox3d Meters coordinates) (TriangularMesh { position : Point3d Meters coordinates, normal : Vector3d Unitless coordinates }) MeshBuffers BackFaceSetting
    | MeshWithUvs (BoundingBox3d Meters coordinates) (TriangularMesh { position : Point3d Meters coordinates, uv : ( Float, Float ) }) MeshBuffers BackFaceSetting
    | MeshWithNormalsAndUvs (BoundingBox3d Meters coordinates) (TriangularMesh { position : Point3d Meters coordinates, normal : Vector3d Unitless coordinates, uv : ( Float, Float ) }) MeshBuffers BackFaceSetting
    | MeshWithTangents (BoundingBox3d Meters coordinates) (TriangularMesh { position : Point3d Meters coordinates, normal : Vector3d Unitless coordinates, uv : ( Float, Float ), tangent : Vector3d Unitless coordinates, tangentBasisIsRightHanded : Bool }) MeshBuffers BackFaceSetting
    | LineSegments (BoundingBox3d Meters coordinates) (List (LineSegment3d Meters coordinates)) MeshBuffers
    | Polyline (BoundingBox3d Meters coordinates) (Polyline3d Meters coordinates) MeshBuffers
    | Points (BoundingBox3d Meters coordinates) Float (List (Point3d Meters coordinates)) MeshBuffers


{-| A shadow mesh, rendered into shadow maps: every face of the original mesh
(with its face normal), joined along every edge by degenerate quads (which the
original's shadow volumes stretched away from the light, and which have no area
in shadow maps).
-}
type Shadow coordinates
    = EmptyShadow
      -- the shadow mesh (`Nothing` for the shadow of a morphing or skinned
      -- mesh, which is the mesh itself), kept for `Mesh.Encode.shadow`
    | Shadow (BoundingBox3d Meters coordinates) (Maybe (TriangularMesh { position : Xyz, normal : Xyz })) MeshBuffers



-- DRAWING


{-| Which vertex shader entry point a draw uses.

  - `MeshVertex`: positions (and normals etc.) come from the vertex buffer.
  - `QuadVertex` / `TriangleVertex` / `LineSegmentVertex`: the vertex buffer
    only holds vertex indices, positions come from `vertexPositions` in the
    draw uniforms.
  - `PointVertex`: each vertex in the buffer is a point, drawn as an instanced
    square of `pointRadius`.
  - `GlyphVertex` / `ThickLineVertex`: one instanced quad per item of a
    `Batch` (a glyph of text, or a line segment `pointRadius` pixels wide).

-}
type VertexKind
    = MeshVertex
    | QuadVertex
    | TriangleVertex
    | LineSegmentVertex
    | PointVertex
    | GlyphVertex
    | ThickLineVertex
      -- shadow geometry, drawn into shadow maps
    | ShadowMeshVertex
    | TriangleShadowVertex
    | QuadShadowVertex
    | SphereShadowVertex
      -- a quad (with texture coordinates, from the regular quad mesh) whose
      -- material's see-through parts don't cast shadows
    | CutoutQuadShadowVertex


{-| Matches the `materialType` switch in the fragment shader.
-}
type MaterialType
    = ConstantMaterial
    | EmissiveMaterialType
    | LambertianMaterialType
    | PhysicalMaterialType
    | TriplanarMaterialType
      -- the surface of a mirror or portal (see `Scene3d.mirror`): the colors
      -- of its view as they are (in the units of the high dynamic range
      -- target), times `color`, sampled at screen positions; texture slot 0 is
      -- the color, slot 1 the tone map weight
    | ScreenMaterialType


{-| Everything needed to draw one object, independent of where it is placed;
the scene renderer combines it with the accumulated transformation.
-}
type alias Draw =
    { geometry : GeometryRef
    , vertexKind : VertexKind
    , backFaces : BackFaceSetting
    , materialType : MaterialType

    -- premultiplied constant / emissive / material / base color
    , color : Vec4

    -- roughness, metallic, ambient occlusion
    , roughness : Float
    , metallic : Float
    , ambientOcclusion : Float

    -- textures in bind group 2, `Nothing` for constant values
    , textures : DrawTextures

    -- 0 for no normal mapping, 1 for OpenGL format, -1 for DirectX format
    , normalMapType : Float

    -- material alpha below which surfaces are see-through, or 0 (see
    -- `Material.withAlphaCutoff`)
    , alphaCutoff : Float

    -- radius in pixels, for points (half the width, for thick lines)
    , pointRadius : Float

    -- for text: the distance range of the multi-channel signed distance field
    -- font (in texels of its atlas, which is bound as the normal map)
    , distanceRange : Float

    -- Enterprise PBR properties
    , layers : Layers

    -- the projected materials of a `TriplanarMaterialType` draw (which uses
    -- the Enterprise PBR fields of the shaders' `Draw` for them instead, see
    -- `DrawMaterial.encodeTriplanar`)
    , triplanar : Maybe Triplanar

    -- quad or triangle corner positions, one per column
    , vertexPositions : Mat4

    -- weights of the mesh's morph targets (see `Scene3d.morph`)
    , morphWeights : List Float

    -- joint matrices of a skinned mesh (see `Scene3d.skin`), and whether
    -- they're blended as dual quaternions (`Scene3d.dualQuaternionSkin`)
    , joints : List Mat4
    , dualQuaternionSkinning : Bool

    -- for `Scene3d.debugSkeleton`: where each joint is, if known
    , skeleton : List (Maybe SkeletonJoint)

    -- a debug view of the surface instead of its shading (see
    -- `Scene3d.debugNormals` and the like): 0 for none, see `debugColor` in
    -- the shaders
    , debugView : Int

    -- drawn over everything else, ignoring depth (debug lines and points)
    , overlay : Bool

    -- computed from the material fields above (see `DrawMaterial.withMaterial`)
    , material : DrawMaterial
    }


{-| The parts of a draw that only depend on its material, computed once when
the draw is made: its texture slots (see `DrawMaterial.textureSlots`), and its
material's parts of the `Draw` uniforms in the shaders, already encoded.
-}
type alias DrawMaterial =
    { slots : List TextureSlot

    -- the bind group 2 entries of `slots` (bindings 0 to 2 * length slots - 1)
    , slotEntries : List BindGroup.Entry
    , front : Bytes
    , middle : Bytes
    , textured : Bytes
    , back : Bytes
    }


{-| An image in one of the texture slots of bind group 2, used the same way
by every material property assigned to it.
-}
type alias TextureSlot =
    { view : WebGPU.Texture.View
    , sampler : Sampler
    , uvTransform : UvTransform
    , uvSet : Int
    , pixelArt : Bool

    -- see `TextureData`
    , screenView : Maybe Int
    }


{-| A joint of a skinned mesh for `Scene3d.debugSkeleton`: its frame (in the
coordinates of the mesh's entity, where the joint matrices take the mesh's
vertices) and the index of its parent joint, if any.
-}
type alias SkeletonJoint =
    { frame : Mat4
    , parent : Maybe Int
    }


type alias DrawTextures =
    { color : Maybe TextureData
    , roughness : Maybe TextureData
    , metallic : Maybe TextureData
    , ambientOcclusion : Maybe TextureData
    , normalMap : Maybe TextureData
    }


noDrawTextures : DrawTextures
noDrawTextures =
    { color = Nothing
    , roughness = Nothing
    , metallic = Nothing
    , ambientOcclusion = Nothing
    , normalMap = Nothing
    }


type Node id
    = EmptyNode
    | OpaqueMeshNode Bounds Draw
    | TransparentMeshNode Bounds Draw
    | PointNode Bounds Draw
    | LateNode Bounds Draw (Maybe Batch)
    | FacingCamera Billboard (Node id)
    | ShadowNode Bounds Draw
    | Group (List (Node id))
    | Transformed Transformation (Node id)
      -- scaled along each axis in the coordinates of the meshes inside (see
      -- `Entity.preScale`), applied to their bounds and draws as they're
      -- collected
    | PreScaled ( Float, Float, Float ) (Node id)
    | Instanced Instances (Node id)
    | Pickable id (Node id)
      -- work for the GPU to do before the frame's render passes (see
      -- `Scene3d.isosurface`)
    | Computed ComputeJob (Node id)
      -- see `Scene3d.particles`; drawn in world coordinates, so not
      -- transformed
    | ParticleNode ParticleNodeData
      -- shows the statistics panel (see `Scene3d.debugStatistics`)
    | StatisticsNode
      -- fog (see `Scene3d.fog`), in the coordinates of the node
    | FogNode Fog
      -- clouds (see `Scene3d.clouds`), in the coordinates of the node
    | CloudsNode Clouds
      -- a water surface (see `Scene3d.water`), in the coordinates of the node
    | WaterNode Water
      -- global illumination (see `Scene3d.globalIllumination`), in the
      -- coordinates of the node
    | GlobalIlluminationNode GlobalIllumination
      -- everything inside is cut by a plane, keeping the side its normal
      -- points to (see `Scene3d.clip`), in the coordinates of the node
    | Clipped ClipPlane (Node id)
      -- a mirror or portal: its surface shows a view of the rest of the scene
      -- (see `Scene3d.mirror`), in the coordinates of the node
    | ScreenSurface Surface (Node id)
      -- a view rendered into a texture (see `Scene3d.renderToTexture`), which
      -- draws nothing itself
    | RenderToTexture (RenderView id)
      -- an outline around everything in the node (see `Scene3d.outline`)
    | Outlined OutlineStyle (Node id)
      -- a box (a block mesh) whose material is projected onto the opaque
      -- surfaces inside it (see `Scene3d.decal`)
    | Decal (Node id)
      -- a reflection probe (see `Scene3d.reflectionProbe`), in the
      -- coordinates of the node
    | ReflectionProbeNode ReflectionProbe


{-| A reflection probe (see `Scene3d.reflectionProbe`): where it sees the
scene from, and the box it gives reflections to (whose walls its reflections
are projected onto), in meters.
-}
type alias ReflectionProbe =
    { position : { x : Float, y : Float, z : Float }
    , min : { x : Float, y : Float, z : Float }
    , max : { x : Float, y : Float, z : Float }
    }


{-| What a mirror or portal shows (see `ScreenSurface`):

  - a mirror: what's on the side of `plane` its normal points to, reflected
    across it, times `tint` (linear RGB)
  - a portal: what's behind `to` (on its negative Z side), seen as if `from`
    were at `to`

-}
type Surface
    = MirrorSurface { plane : ClipPlane, tint : { x : Float, y : Float, z : Float } }
    | PortalSurface { from : FrameData, to : FrameData }


{-| A frame's origin and (unit, right-handed) axes.
-}
type alias FrameData =
    { origin : { x : Float, y : Float, z : Float }
    , xDirection : { x : Float, y : Float, z : Float }
    , yDirection : { x : Float, y : Float, z : Float }
    , zDirection : { x : Float, y : Float, z : Float }
    }


{-| How an entity is outlined (see `Scene3d.outline`): colors in sRGB with
alpha (not premultiplied), for where the entity is visible and where it's
behind something (only drawn with `throughWalls`), and the width in pixels.
-}
type alias OutlineStyle =
    { color : { r : Float, g : Float, b : Float, a : Float }
    , hiddenColor : { r : Float, g : Float, b : Float, a : Float }
    , width : Float
    , throughWalls : Bool
    }


{-| See `Scene3d.RenderTarget`.
-}
type RenderTarget
    = RenderTarget RenderTargetData


{-| A texture to render views into (see `Scene3d.RenderTarget`), in the
canvas's format with mip levels.
-}
type alias RenderTargetData =
    { texture : WebGPU.Texture.Texture
    , view : WebGPU.Texture.View
    , sampler : Sampler
    , width : Int
    , height : Int
    }


{-| A camera without its coordinate system: its frame (the eye point and the
camera's axes, as in `Camera3d.viewPlane`), focal distance in meters, whether
it's orthographic, and its vertical field of view (in radians) or height (in
meters, for orthographic cameras).
-}
type alias ViewCamera =
    { origin : { x : Float, y : Float, z : Float }
    , xDirection : { x : Float, y : Float, z : Float }
    , yDirection : { x : Float, y : Float, z : Float }
    , focalDistance : Float
    , orthographic : Bool
    , fov : Float
    }


{-| A scene rendered into a texture every frame (see `Scene3d.renderToTexture`):
like the arguments of `Scene3d.custom`, without their coordinate systems.
-}
type alias RenderView id =
    { target : RenderTargetData
    , camera : ViewCamera
    , clipDepth : Float
    , lights : List (Light () ())
    , numShadowCasters : Int
    , environment : Maybe EnvironmentData
    , exposure : Float
    , toneMapping : ( Float, Float )
    , whiteBalance : Chromaticity
    , background : ViewBackground
    , entities : Node id
    }


type ViewBackground
    = ViewBackgroundColor Color
    | ViewSkybox EnvironmentData


{-| A plane through a point, with a unit normal pointing to the side that's
kept (see `Scene3d.clip`).
-}
type alias ClipPlane =
    { px : Float
    , py : Float
    , pz : Float
    , nx : Float
    , ny : Float
    , nz : Float
    }


{-| A fog medium (see `Scene3d.fog` and `Scene3d.heightFog`): its extinction
coefficient (per meter) at `origin`, its single scattering albedo in linear
RGB, and for height fog the `up` direction it thins out along and how quickly
(1 / the height over which it thins out by a factor of e; 0 for uniform fog).
-}
type alias Fog =
    { density : Float
    , albedo : { x : Float, y : Float, z : Float }
    , origin : { x : Float, y : Float, z : Float }
    , up : { x : Float, y : Float, z : Float }
    , falloff : Float
    }


{-| A layer of clouds (see `Scene3d.clouds`): how much of the sky they cover
(0 to 1), a point on the ground and the up direction, the altitude of their
base and their thickness (in meters), how far the wind has moved them (in
meters) and the time (in seconds), which changes their shapes.
-}
type alias Clouds =
    { coverage : Float
    , origin : { x : Float, y : Float, z : Float }
    , up : { x : Float, y : Float, z : Float }
    , altitude : Float
    , thickness : Float
    , wind : { x : Float, y : Float, z : Float }
    , time : Float
    }


{-| A water surface (see `Scene3d.water`): the center of the still surface,
its two axes (unit vectors; the surface faces their cross product) and half
its size along each (in meters), the wind (in meters per second), the time (in
seconds), the color of deep water in linear RGB, and how far one can see into
it (in meters).
-}
type alias Water =
    { center : { x : Float, y : Float, z : Float }
    , xAxis : { x : Float, y : Float, z : Float }
    , yAxis : { x : Float, y : Float, z : Float }
    , halfWidth : Float
    , halfHeight : Float
    , wind : { x : Float, y : Float, z : Float }
    , time : Float
    , color : { x : Float, y : Float, z : Float }
    , clarity : Float
    }


{-| Global illumination (see `Scene3d.globalIllumination`), in world
coordinates once collected: the box it covers (the box around it, if it was
rotated), the distance between probes and the size of voxels in meters, the
rays each probe traces each frame, and whether it's updated.
-}
type alias GlobalIllumination =
    { center : { x : Float, y : Float, z : Float }
    , halfSize : { x : Float, y : Float, z : Float }
    , probeSpacing : Float
    , voxelSize : Float
    , raysPerProbe : Int
    , updating : Bool
    }


{-| The most fog entities a scene can have; any more are ignored.
-}
maxFogs : Int
maxFogs =
    4


{-| Sprites, text and thick lines: drawn after the opaque meshes, in back to
front order, with alpha blending (like points, but culled by their bounds,
except for thick lines). Text and thick lines are drawn from a batch of quads.
-}
type alias Batch =
    { count : Int

    -- `batchItemSize` bytes per item, see `vsGlyph` and `vsThickLine`
    , data : Bytes
    }


{-| A node turned to face the camera (see `Scene3d.billboard`): its origin goes
to `anchor`, and its X and Y axes become the camera's (or with an `up`
direction, its Y axis becomes that and it only turns around it). With `inPixels`, one
unit of it is one pixel on screen.
-}
type alias Billboard =
    { anchor : { x : Float, y : Float, z : Float }
    , inPixels : Bool
    , up : Maybe { x : Float, y : Float, z : Float }
    }


{-| A multi-channel signed distance field font (see `Scene3d.Font`), with
metrics in pixels of its atlas.
-}
type Font
    = Font FontData


{-| A font of solid glyphs (see `Scene3d.ExtrudedFont`): a mesh per glyph
(in ems, the front at z = 0, facing +Z) and how far it advances, by
character code, and the font's kerning pairs (by glyph index, in ems).
-}
type ExtrudedFont
    = ExtrudedFont
        { glyphs : Dict Int ExtrudedGlyph
        , kerning : Dict Int Float
        , lineHeight : Float
        }


type alias ExtrudedGlyph =
    { index : Int
    , advance : Float

    -- the glyph's mesh and its shadow (which shares the mesh's buffers), for
    -- glyphs with an outline
    , shape : Maybe { mesh : Mesh GlyphCoordinates { normals : () }, shadow : Shadow GlyphCoordinates }
    }


type GlyphCoordinates
    = GlyphCoordinates


{-| Materials don't depend on their coordinates (they're only there to keep
them with matching meshes), so they can be used with meshes in other ones,
like extruded glyphs.
-}
retypeMaterial : Material a attributes -> Material b attributes
retypeMaterial material =
    case material of
        UnlitMaterial map texture ->
            UnlitMaterial map texture

        EmissiveMaterial map texture luminance ->
            EmissiveMaterial map texture luminance

        LambertianMaterial map texture roughness normalMap ->
            LambertianMaterial map texture roughness normalMap

        PbrMaterial map color roughness metallic occlusion normalMap layers ->
            PbrMaterial map color roughness metallic occlusion normalMap layers

        CutoutMaterial cutoff underlying ->
            CutoutMaterial cutoff (retypeMaterial underlying)

        TriplanarMaterial triplanar ->
            TriplanarMaterial triplanar


type alias FontData =
    { atlas : TextureData
    , atlasWidth : Float
    , atlasHeight : Float
    , size : Float
    , lineHeight : Float
    , base : Float
    , distanceRange : Float
    , glyphs : Dict Int Glyph
    , kernings : Dict ( Int, Int ) Float
    }


type alias Glyph =
    { x : Float
    , y : Float
    , width : Float
    , height : Float
    , xOffset : Float
    , yOffset : Float
    , xAdvance : Float
    }


{-| Copies of a node, drawn with instancing (see `Scene3d.instances`): the
transformation of each copy, those transformations encoded as `instances` in
the shaders expect them (a matrix each), and bounds enclosing every copy.
-}
type alias Instances =
    { count : Int
    , transformations : List Transformation
    , data : Bytes
    , bounds : Bounds
    }


type Entity id coordinates
    = Entity (Node id)


{-| Compute work that makes geometry for a frame (see `Scene3d.isosurface`):
the commands, done once per frame for each `key` however often the node
appears.
-}
type alias ComputeJob =
    { key : Buffer
    , commands : List WebGPU.Command.Command
    }



-- PARTICLES


{-| See `Scene3d.Particles`: the particles and the buffers and pipelines
that simulate and sort them.
-}
type Particles coordinates
    = Particles ParticlesData


type alias ParticlesData =
    { device : WebGPU.Device
    , maxParticles : Int

    -- the number of keys sorted: a power of two, at least 256 and
    -- `maxParticles`
    , sortSize : Int

    -- the structure of the effect it was created with (see `particleShape`):
    -- drawing it with an effect of another structure draws nothing
    , shape : String

    -- 80 bytes per particle, see `particleStructs`
    , particles : Buffer

    -- the frame's settings, then the effect's numbers
    , frame : Buffer

    -- spawning, time and catching up, kept on the GPU
    , state : Buffer

    -- the sort keys (negated view distances) and the order to draw in
    , keys : Buffer
    , order : Buffer

    -- working out how long to simulate and how many particles to spawn
    , preparePipeline : ComputePipeline

    -- reading a depth texture without and with multisampling
    , simulatePipeline : ComputePipeline
    , multisampledSimulatePipeline : ComputePipeline
    , sortBindGroup : BindGroup
    }


{-| A part of a particle effect (see `Scene3d.Particles.Emit` and the like):
the WGSL it compiles to, given the index of its first number in the frame's
values, and its numbers. `kind` identifies the WGSL, so effects with the same
kinds in the same order share a structure and can be drawn with the same
particle system.
-}
type alias ParticleModule =
    { kind : String
    , code : Int -> String
    , values : List Float
    }


type ParticleEmitter coordinates
    = ParticleEmitter ParticleModule


type ParticleStart coordinates
    = ParticleStart ParticleModule


type ParticleForce coordinates
    = ParticleForce ParticleModule


type ParticleLife
    = ParticleLife ParticleModule


{-| A range of numbers to pick from at random, in base units.
-}
type ParticleValue units
    = ParticleValue Float Float


type ParticleEffect coordinates
    = ParticleEffect ParticleEffectData


type alias ParticleEffectData =
    { rate : Float
    , emitter : ParticleModule
    , start : List ParticleModule
    , forces : List ParticleModule
    , overLifetime : List ParticleModule
    , collisions : Maybe { bounciness : Float, friction : Float }

    -- seconds
    , prewarm : Float
    , pauseOffScreen : Maybe { minX : Float, minY : Float, minZ : Float, maxX : Float, maxY : Float, maxZ : Float, catchUp : Float }

    -- simulated in the effect's coordinates, instead of in world coordinates
    , local : Bool
    }


{-| The structure of a particle effect: which modules, in which order.
-}
particleShape : ParticleEffectData -> String
particleShape effect =
    String.join ","
        (effect.emitter.kind
            :: "|"
            :: List.map .kind effect.start
            ++ ("|" :: List.map .kind effect.forces)
            ++ ("|" :: List.map .kind effect.overLifetime)
        )


{-| The modules of an effect in the order their numbers are in the frame's
values.
-}
particleModules : ParticleEffectData -> List ParticleModule
particleModules effect =
    effect.emitter :: effect.start ++ effect.forces ++ effect.overLifetime


{-| A particle system to simulate and draw this frame: its settings (see
`Scene3d.particles`) encoded as its frame buffer expects them.
-}
type alias ParticleDraw =
    { system : ParticlesData
    , frame : Bytes
    , sorted : Bool
    }


{-| A particle system to simulate and draw, before its frame is encoded with
where the entity is (see `ParticlePlacement` in `particleStructs`).
-}
type alias ParticleNodeData =
    { system : ParticlesData
    , frame : Transformation -> Bytes
    , sorted : Bool
    }


{-| How particles look (see `Scene3d.Particles.glowing` and the like): 0 for
glowing, 1 for blended, 2 for lit; luminance for glowing particles; the
distance over which they fade near surfaces.
-}
type ParticleStyle
    = ParticleStyle
        { kind : Int
        , luminance : Float
        , softness : Float
        }


{-| The structs shared with the shaders that draw particles (see `Scene3d.Particles`
and `Scene3d.Shaders.particleSource`).
-}
particleStructs : String
particleStructs =
    """
struct Particle {
  position : vec3f,
  age : f32,
  velocity : vec3f,
  lifetime : f32,
  color : vec4f,
  baseColor : vec4f,
  size : f32,
  baseSize : f32,
  random : f32,
  data : f32,
}

struct ParticleFrame {
  deltaTime : f32,
  spawnRate : f32,
  collide : u32,
  bounciness : f32,
  friction : f32,
  valueCount : u32,
  kind : u32,
  softness : f32,
  maxParticles : u32,
  sorted : u32,
  luminance : f32,
  prewarm : f32,
  boundsMin : vec3f,
  catchUp : f32,
  boundsMax : vec3f,
  pauseOffScreen : u32,
  placement : ParticlePlacement,
  values : array<f32>,
}

// Where the entity drawing the particles is: a rotation (or mirroring) and a
// uniform scale, then a translation. `local` is 1 when particles are simulated
// in the effect's coordinates and 0 when they're simulated in world
// coordinates.
struct ParticlePlacement {
  axisX : vec3f,
  scale : f32,
  axisY : vec3f,
  local : u32,
  axisZ : vec3f,
  unused0 : f32,
  origin : vec3f,
  unused1 : f32,
}

fn placePoint(t : ParticlePlacement, x : vec3f) -> vec3f {
  return t.origin + t.scale * (t.axisX * x.x + t.axisY * x.y + t.axisZ * x.z);
}

fn placeVector(t : ParticlePlacement, v : vec3f) -> vec3f {
  return t.scale * (t.axisX * v.x + t.axisY * v.y + t.axisZ * v.z);
}

fn safeScale(t : ParticlePlacement) -> f32 {
  return select(t.scale, 1.0e-12, abs(t.scale) < 1.0e-12);
}

fn unplaceVector(t : ParticlePlacement, v : vec3f) -> vec3f {
  let u = v / safeScale(t);
  return vec3f(dot(u, t.axisX), dot(u, t.axisY), dot(u, t.axisZ));
}

fn unplacePoint(t : ParticlePlacement, x : vec3f) -> vec3f {
  return unplaceVector(t, x - t.origin);
}

// A particle from the effect's coordinates to world coordinates
fn placeParticle(t : ParticlePlacement, particle : Particle) -> Particle {
  var p = particle;
  let s = abs(t.scale);
  p.position = placePoint(t, p.position);
  p.velocity = placeVector(t, p.velocity);
  p.size *= s;
  p.baseSize *= s;
  return p;
}

// A particle from world coordinates to the effect's coordinates
fn unplaceParticle(t : ParticlePlacement, particle : Particle) -> Particle {
  var p = particle;
  let s = abs(safeScale(t));
  p.position = unplacePoint(t, p.position);
  p.velocity = unplaceVector(t, p.velocity);
  p.size /= s;
  p.baseSize /= s;
  return p;
}
"""



-- ISOSURFACES


{-| See `Scene3d.Isosurface`: the compute pipelines and buffers that sample a
field on a grid and triangulate where it crosses a threshold, and the
geometry they make.
-}
type Isosurface coordinates
    = Isosurface IsosurfaceData


{-| See `Scene3d.Isosurface.Field`: a field's structure (fields with the same
structure compile to the same WGSL), its numbers, and its WGSL expression (of
`position`) given where its numbers start, with the definitions it needs.
-}
type IsosurfaceField coordinates
    = IsosurfaceField IsosurfaceFieldData


type alias IsosurfaceFieldData =
    { shape : String
    , values : List Float
    , compile : Int -> { expression : String, definitions : List String }
    }


type alias IsosurfaceData =
    { geometry : Geometry
    , bounds : Bounds
    , grid : { width : Int, depth : Int, height : Int }

    -- the structure of the field it was created with (see `IsosurfaceField`)
    , shape : String

    -- the threshold, then the field's numbers
    , parameters : Buffer

    -- the counters of the chunk being made (see `Scene3d.Isosurface`), reset
    -- every frame
    , counters : Buffer

    -- vertex and index counters, then the indirect arguments
    , indirect : Buffer

    -- the other buffers, only used by the compute passes
    , scratch : List Buffer

    -- the compute pass that makes the surface, chunk by chunk, the same every
    -- frame
    , commands : List WebGPU.ComputePass.Command
    }


{-| See `Scene3d.SoftBody`: particles held together by distance constraints,
simulated on the GPU, and the triangles between them drawn as a mesh.
-}
type SoftBody coordinates
    = SoftBody SoftBodyData


{-| See `Scene3d.SoftBody.sphere` and friends: the 16 floats of a
`SoftBodyCollider` (in `Scene3d.SoftBody`).
-}
type SoftBodyCollider coordinates
    = SoftBodyCollider (List Float)


type alias SoftBodyData =
    { device : WebGPU.Device
    , geometry : Geometry
    , bounds : Bounds
    , particleCount : Int
    , triangleCount : Int

    -- the frame's settings and colliders (see `SoftBodyParameters` in
    -- `Scene3d.SoftBody`)
    , parameters : Buffer
    , maxColliders : Int

    -- positions to restore, with their copies (see `Scene3d.SoftBody.restart`)
    , resets : List { source : Buffer, destination : Buffer }

    -- every buffer, to destroy
    , buffers : List Buffer

    -- the compute pass that simulates a frame, the same every frame
    , commands : List WebGPU.ComputePass.Command
    }


{-| See `Scene3d.Liquid`: particles simulated as a liquid on the GPU, and
the surface around them, made like an isosurface every frame.
-}
type Liquid coordinates
    = Liquid LiquidData


type alias LiquidData =
    { device : WebGPU.Device
    , surface : IsosurfaceData
    , particleCount : Int

    -- the distance between particles, and the steps each frame is simulated
    -- in
    , spacing : Float
    , substeps : Int

    -- the frame's settings and colliders (see `LiquidParameters` in
    -- `Scene3d.Liquid`)
    , parameters : Buffer
    , maxColliders : Int

    -- positions to restore, with their copies, and buffers to clear (see
    -- `Scene3d.Liquid.restart`)
    , resets : List { source : Buffer, destination : Buffer }
    , clears : List Buffer

    -- every buffer, besides those of the surface, to destroy
    , buffers : List Buffer

    -- the compute passes that simulate a frame, and that make the field the
    -- surface is made from, the same every frame
    , simulate : List WebGPU.ComputePass.Command
    , splat : List WebGPU.ComputePass.Command
    }


{-| Where the indirect arguments of an isosurface start in its indirect
buffer, after the vertex and index counters.
-}
indirectArgumentsOffset : Int
indirectArgumentsOffset =
    16



-- COLOR AND LIGHT


type Chromaticity
    = Chromaticity { x : Float, y : Float }


type CieXyz units
    = CieXyz Float Float Float Float


type LinearRgb units
    = LinearRgb Vec4


type Light coordinates castsShadows
    = Light
        { type_ : Float
        , castsShadows : Bool
        , parameter : Float
        , x : Float
        , y : Float
        , z : Float
        , r : Float
        , g : Float
        , b : Float

        -- spot lights: the direction they point in and the cosine of the cone
        -- angle (`parameter` is the cosine of the angle where light starts to
        -- fall off)
        , dx : Float
        , dy : Float
        , dz : Float
        , cosCone : Float

        -- the shape of the light (see `Scene3d.Light`): a second axis
        -- (rectangle lights) and a size (the radius of point, spot, tube
        -- and disc lights, the tangent of the angular radius of
        -- directional lights)
        , ex : Float
        , ey : Float
        , ez : Float
        , size : Float
        }
