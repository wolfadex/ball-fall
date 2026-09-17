module Scene3d exposing
    ( Context, init, initWith, device
    , unlit, cloudy, sunny, custom
    , customWithEffects, Effect, ambientOcclusion, bloom, automaticExposure, depthOfField, volumetricLight, motionBlur, occlusionCulling, screenSpaceReflections
    , Entity
    , point, lineSegment, triangle, facet, quad, block, sphere, bumpySphere, cylinder, cone
    , triangleWithShadow, facetWithShadow, quadWithShadow, blockWithShadow, sphereWithShadow, bumpySphereWithShadow, cylinderWithShadow, coneWithShadow
    , mesh, meshWithShadow
    , isosurface, isosurfaceWithShadow
    , softBody, softBodyWithShadow
    , liquid, liquidWithShadow
    , particles
    , fog, heightFog
    , clouds
    , water
    , globalIllumination
    , group, nothing
    , instances, scaledInstances
    , withId, mapId, pick, Pick
    , sprite, spriteWithShadow, text, thickLineSegments, thickPolyline
    , extrudedText, extrudedTextWithShadow
    , billboard, pixelSizedBillboard, uprightBillboard
    , rotateAround, translateBy, translateIn, scaleAbout, mirrorAcross
    , clip, slice
    , decal
    , outline, outlineThroughWalls
    , mirror, portal, renderToTexture
    , reflectionProbe
    , morph
    , Joint, joint, jointFromMatrix, skin, dualQuaternionSkin
    , Background, transparentBackground, backgroundColor, skybox
    , Antialiasing
    , noAntialiasing, multisampling, supersampling, temporalAntialiasing
    , Lights
    , noLights, oneLight, twoLights, threeLights, fourLights, fiveLights, sixLights, sevenLights, eightLights
    , lights
    , withEnvironment
    , Exposure
    , exposureValue, maxLuminance, photographicExposure
    , ToneMapping
    , noToneMapping, reinhardToneMapping, reinhardPerChannelToneMapping, hableFilmicToneMapping
    , placeIn, relativeTo
    , triangleShadow, quadShadow, blockShadow, sphereShadow, cylinderShadow, coneShadow, meshShadow
    , composite, compositeWithEffects
    , Todo, debugBoundingBoxes, debugSkeleton, debugLight
    , debugNormals, debugTangents, debugTextureCoordinates, debugShadows
    , debugStatistics
    )

{-| Top-level functionality for rendering a 3D scene with WebGPU.

GPU resources are created with `Task`s. [`init`](#init) creates a
[`Context`](#Context), which every scene is rendered with:

    type Model
        = Loading
        | Loaded Scene3d.Context

    init : () -> ( Model, Cmd Msg )
    init () =
        ( Loading, Task.attempt GotContext Scene3d.init )

    view : Model -> Html Msg
    view model =
        case model of
            Loading ->
                Html.text "Loading..."

            Loaded context ->
                Scene3d.unlit context
                    { entities = [ Scene3d.quad (Material.color Color.blue) p1 p2 p3 p4 ]
                    , camera = camera
                    , clipDepth = Length.meters 1
                    , background = Scene3d.transparentBackground
                    , dimensions = ( Pixels.int 400, Pixels.int 300 )
                    }

The basic shapes (quads, spheres, blocks...) can be drawn right away. Your own
meshes have to be uploaded first with [`Mesh.upload`](Scene3d-Mesh#upload).

Functions in this module are 'cheap' and can safely be used in your `view`
function directly.

@docs Context, init, initWith, device

@docs unlit, cloudy, sunny, custom


# Effects

Effects that work on the rendered image (these are additions in the WebGPU
version).

@docs customWithEffects, Effect, ambientOcclusion, bloom, automaticExposure, depthOfField, volumetricLight, motionBlur, occlusionCulling, screenSpaceReflections


# Entities

@docs Entity


## Basic shapes

`elm-3d-scene` includes a handful of basic shapes which you can draw directly
without having to create and store a separate [`Mesh`](Scene3d-Mesh).

  - `quad`s and `sphere`s support all materials.
  - `block`s, `cylinder`s, `cone`s and `facet`s only support uniform
    (non-textured) materials.
  - `triangle`s only support plain materials (solid colors or emissive
    materials).

@docs point, lineSegment, triangle, facet, quad, block, sphere, bumpySphere, cylinder, cone


## Shadows

These functions behave just like their corresponding non-`WithShadow`
versions but make the given object cast a shadow (or perhaps more accurately,
render the object and its shadow). Shadows are only visible when lit by lights
that [cast shadows](Scene3d-Light#castsShadows).

@docs triangleWithShadow, facetWithShadow, quadWithShadow, blockWithShadow, sphereWithShadow, bumpySphereWithShadow, cylinderWithShadow, coneWithShadow


## Meshes

@docs mesh, meshWithShadow


## Isosurfaces

Surfaces made on the GPU every frame (see [`Scene3d.Isosurface`](Scene3d-Isosurface)).

@docs isosurface, isosurfaceWithShadow


## Soft bodies

Cloth and blobs simulated on the GPU (see [`Scene3d.SoftBody`](Scene3d-SoftBody)).

@docs softBody, softBodyWithShadow


## Liquids

Liquid made of particles simulated on the GPU (see [`Scene3d.Liquid`](Scene3d-Liquid)).

@docs liquid, liquidWithShadow


## Particles

Particle systems simulated on the GPU (see [`Scene3d.Particles`](Scene3d-Particles)).

@docs particles


## Fog

Fog between the camera and what it sees: things fade into it with distance,
and it glows with the light of the scene (these are additions in the WebGPU
version).

@docs fog, heightFog


## Clouds

Volumetric clouds in the sky, lit by the scene's lights (an addition in the
WebGPU version).

@docs clouds


## Water

Water surfaces with waves, from ponds to the open sea (an addition in the
WebGPU version).

@docs water


## Global illumination

Light bouncing off surfaces onto others (an addition in the WebGPU version).

@docs globalIllumination


## Grouping and toggling

@docs group, nothing


## Instancing

Drawing one entity in many places at once, with a single draw call.

@docs instances, scaledInstances


## Picking

Entities have an `id` type for
what [`pick`](#pick) reports when it hits them, the way `Html msg` has a type
for its messages: anything you like, such as a custom type. Scenes that don't
use picking can use `Entity () coordinates`, and functions that make entities
can leave it open (`Entity id coordinates`) so they work in either.

    type Thing
        = Ground
        | Tree
        | Rock

    entities : List (Entity Thing WorldCoordinates)
    entities =
        [ ground |> Scene3d.withId Ground
        , trees |> Scene3d.withId Tree
        , rocks |> Scene3d.withId Rock
        ]

@docs withId, mapId, pick, Pick


## Sprites, text and thick lines

Sprites, text and thick lines are
drawn after other opaque objects, back to front, so that their edges and
see-through parts blend with what's behind them, without hiding what's drawn
after them (or casting shadows). Sprites with an [alpha cutoff](Scene3d-Material#withAlphaCutoff)
are drawn as opaque objects instead, so they hide things correctly, and can
cast shadows.

@docs sprite, spriteWithShadow, text, thickLineSegments, thickPolyline


## 3D text

Text made of solid letters, which are ordinary meshes: lit, shadowed and
sorted like any other.

@docs extrudedText, extrudedTextWithShadow


## Billboards

Billboards turn an entity to face the camera, which is useful for labels and
sprites.

@docs billboard, pixelSizedBillboard, uprightBillboard


## Transformations

These transformations are 'cheap' in that they don't actually transform the
underlying mesh; under the hood they use a [transformation matrix](https://learnopengl.com/Getting-started/Transformations)
to change where that mesh gets rendered.

@docs rotateAround, translateBy, translateIn, scaleAbout, mirrorAcross


## Slicing

Cut entities along planes into pieces, without changing their meshes: the
cuts happen per pixel on the GPU, so planes can move every frame.

@docs clip, slice


## Decals

Images projected onto whatever is under them: posters, stickers, signs, road
markings, footprints, scorch marks, puddles, dirt.

@docs decal


## Outlines

Lines around entities in the image, for showing what's selected or under the
mouse (see [`pick`](#pick)).

@docs outline, outlineThroughWalls


## Mirrors, portals and screens

Surfaces showing another view of the scene: [`mirror`](#mirror)s reflect it,
[`portal`](#portal)s show it from somewhere else, and
[`renderToTexture`](#renderToTexture) renders a scene into a
[`RenderTarget`](Scene3d-RenderTarget) whose texture can be used in any
material, for screens.

Each view is a whole extra scene to render (with its own shadow maps), so
they're best kept few and small. Views show opaque and transparent objects,
points, text and the background, without transmission, water, fog, clouds,
particles or effects, and the mirrors and portals seen in a view show their own
materials instead of another view.

@docs mirror, portal, renderToTexture


## Reflection probes

@docs reflectionProbe


## Morphing and skinning

@docs morph
@docs Joint, joint, jointFromMatrix, skin, dualQuaternionSkin


# Background

@docs Background, transparentBackground, backgroundColor, skybox


# Antialiasing

@docs Antialiasing

@docs noAntialiasing, multisampling, supersampling, temporalAntialiasing


# Lights

@docs Lights

The following functions let you set up lighting using up to eight total lights.

@docs noLights, oneLight, twoLights, threeLights, fourLights, fiveLights, sixLights, sevenLights, eightLights

For more lights, use a list:

@docs lights


## Environment lighting

@docs withEnvironment


## Exposure

@docs Exposure

@docs exposureValue, maxLuminance, photographicExposure


## Tone mapping

@docs ToneMapping

@docs noToneMapping, reinhardToneMapping, reinhardPerChannelToneMapping, hableFilmicToneMapping


# Advanced


## Coordinate conversions

@docs placeIn, relativeTo


## Shadows only

These functions render only the shadow of a given object, not the object
itself, for example to use a simplified shape as a stand-in shadow.

@docs triangleShadow, quadShadow, blockShadow, sphereShadow, cylinderShadow, coneShadow, meshShadow


## Customized rendering

@docs composite, compositeWithEffects


# Debugging

Views that help find out why a scene looks the way it does. Like
[`elm-ui`'s `explain`](https://package.elm-lang.org/packages/mdgriffith/elm-ui/latest/Element#explain),
each one takes `Debug.todo`, so that they can't be left in a build made with
`elm make --optimize`:

    Scene3d.debugBoundingBoxes Debug.todo model

@docs Todo, debugBoundingBoxes, debugSkeleton, debugLight


## Surfaces

These replace the shading of an entity's meshes with colors that show
something about the surface. The colors are exact (exposure and tone mapping
don't change them).

@docs debugNormals, debugTangents, debugTextureCoordinates, debugShadows


## Performance

@docs debugStatistics

-}

import Acceleration exposing (MetersPerSecondSquared)
import Angle exposing (Angle)
import Array
import Axis3d exposing (Axis3d)
import Block3d exposing (Block3d)
import BoundingBox3d exposing (BoundingBox3d)
import Bytes exposing (Endianness(..))
import Bytes.Decode as Decode
import Bytes.Encode as Encode
import Camera3d exposing (Camera3d)
import Color exposing (Color)
import Cone3d exposing (Cone3d)
import Cylinder3d exposing (Cylinder3d)
import Dict
import Direction3d exposing (Direction3d)
import Duration exposing (Duration)
import Frame3d exposing (Frame3d)
import Html exposing (Html)
import Html.Attributes
import Illuminance
import Length exposing (Length, Meters)
import LineSegment3d exposing (LineSegment3d)
import Luminance exposing (Luminance)
import Math.Matrix4 exposing (Mat4)
import Math.Vector4 exposing (Vec4)
import Pixels exposing (Pixels)
import Plane3d exposing (Plane3d)
import Point2d exposing (Point2d)
import Point3d exposing (Point3d)
import Polyline3d exposing (Polyline3d)
import Quantity exposing (Quantity(..), Rate)
import Rectangle3d exposing (Rectangle3d)
import Scene3d.BitonicSort as BitonicSort
import Scene3d.ColorConversions as ColorConversions
import Scene3d.DrawMaterial as DrawMaterial
import Scene3d.Entity as Entity
import Scene3d.Environment exposing (Environment)
import Scene3d.EnvironmentMap as EnvironmentMap
import Scene3d.ExtrudedFont exposing (ExtrudedFont)
import Scene3d.Font exposing (Font)
import Scene3d.Isosurface exposing (Isosurface)
import Scene3d.Isosurface.Field exposing (Field)
import Scene3d.Light as Light exposing (Chromaticity, Light)
import Scene3d.Liquid as Liquid exposing (Liquid)
import Scene3d.Material as Material exposing (Material)
import Scene3d.Mesh as Mesh exposing (Mesh)
import Scene3d.Particles as Particles exposing (Particles)
import Scene3d.Primitives as Primitives
import Scene3d.RenderTarget exposing (RenderTarget)
import Scene3d.Shaders as Shaders
import Scene3d.Shadows as Shadows
import Scene3d.SoftBody as SoftBody exposing (Collider, SoftBody)
import Scene3d.Transformation as Transformation exposing (Transformation)
import Scene3d.Types as Types
    exposing
        ( BackFaceSetting(..)
        , Bounds
        , Draw
        , Geometry
        , LinearRgb(..)
        , MaterialType(..)
        , Node(..)
        , Topology(..)
        , VertexKind(..)
        )
import SketchPlane3d
import Speed exposing (MetersPerSecond)
import Sphere3d exposing (Sphere3d)
import Task exposing (Task)
import Triangle3d exposing (Triangle3d)
import Vector3d exposing (Vector3d)
import WebGL.Matrices
import WebGPU
import WebGPU.BindGroup as BindGroup
import WebGPU.BindGroupLayout as BindGroupLayout
import WebGPU.Buffer as Buffer
import WebGPU.Canvas as Canvas
import WebGPU.Command as Command exposing (Command)
import WebGPU.ComputePass as ComputePass
import WebGPU.ComputePipeline as ComputePipeline
import WebGPU.Layout as Layout exposing (Layout)
import WebGPU.PipelineLayout as PipelineLayout
import WebGPU.RenderPass as RenderPass
import WebGPU.RenderPipeline as RenderPipeline exposing (RenderPipeline)
import WebGPU.Sampler as Sampler
import WebGPU.Shader as Shader
import WebGPU.Texture as Texture



----- CONTEXT -----


{-| The GPU resources shared by every scene: the device, compiled pipelines,
uniform buffers, and the meshes used by the basic shapes. Create one with
[`init`](#init) when your program starts and keep it in your model.
-}
type alias Context =
    Types.Context


{-| Request a WebGPU device and create a [`Context`](#Context) with it.
-}
init : Task WebGPU.Error Context
init =
    WebGPU.requestAdapter WebGPU.defaultAdapterOptions
        |> Task.andThen
            (\adapter ->
                WebGPU.requestDevice
                    { label = "elm-3d-scene"
                    , requiredFeatures = []
                    , requiredLimits =
                        let
                            defaults =
                                WebGPU.defaultLimits
                        in
                        -- extra textures in fragment shaders for the
                        -- probes of global illumination (see
                        -- `createGlobalIlluminationResources`) and
                        -- reflection probes (see `reflectionProbe`)
                        { defaults
                            | maxSampledTexturesPerShaderStage =
                                max defaults.maxSampledTexturesPerShaderStage
                                    (min 24 (WebGPU.adapterLimits adapter).maxSampledTexturesPerShaderStage)
                        }
                    }
                    adapter
            )
        |> Task.andThen initWith


{-| Create a [`Context`](#Context) for a device you have already requested,
for example to also use it for your own WebGPU rendering.
-}
initWith : WebGPU.Device -> Task WebGPU.Error Context
initWith givenDevice =
    initBase givenDevice
        |> Task.andThen
            (\(Types.Context context) ->
                createParticleResources context
                    |> Task.map (\resources -> Types.Context { context | particles = Just resources })
            )
        |> Task.andThen
            (\(Types.Context context) ->
                if supportsReflectionProbes givenDevice then
                    createReflectionProbeResources givenDevice
                        |> Task.map (\resources -> Types.Context { context | reflectionProbes = Just resources })

                else
                    Task.succeed (Types.Context context)
            )


{-| Reflection probes need an 18th texture in fragment shaders (see
`reflectionProbe`).
-}
supportsReflectionProbes : WebGPU.Device -> Bool
supportsReflectionProbes givenDevice =
    (WebGPU.deviceLimits givenDevice).maxSampledTexturesPerShaderStage >= 18


{-| See `Types.ReflectionProbeResources`.
-}
createReflectionProbeResources : WebGPU.Device -> Task WebGPU.Error Types.ReflectionProbeResources
createReflectionProbeResources givenDevice =
    Task.map2 (\probeBuffer placeholder -> { buffer = probeBuffer, placeholder = placeholder })
        (Buffer.create givenDevice
            { label = "elm-3d-scene reflection probes"
            , size = Types.maxReflectionProbes * Types.reflectionProbeUniformSize
            , usage = [ Buffer.Uniform, Buffer.CopyDestination ]
            }
        )
        (Texture.createWithData givenDevice
            { label = "elm-3d-scene no reflection probes"
            , size = { width = 1, height = 1, depthOrArrayLayers = 6 }
            , format = Texture.Rgba8Unorm
            , dimension = Texture.D2
            , mipLevelCount = 1
            , sampleCount = Texture.Samples1
            , usage = [ Texture.TextureBinding ]
            , viewFormats = []
            }
            (Encode.encode (Encode.sequence (List.repeat 24 (Encode.unsignedInt8 0))))
            |> Task.map
                (\texture ->
                    let
                        info =
                            Texture.defaultViewInfo
                    in
                    Texture.view { info | dimension = Just Texture.ViewCubeArray } texture
                )
        )


initBase : WebGPU.Device -> Task WebGPU.Error Context
initBase givenDevice =
    let
        format =
            Canvas.preferredFormat givenDevice

        -- 32 bit float depth, for precision with reversed depth
        depthFormat =
            Texture.Depth32Float

        -- global illumination needs a 17th texture in fragment shaders, for
        -- its probes
        supportsGlobalIllumination =
            (WebGPU.deviceLimits givenDevice).maxSampledTexturesPerShaderStage >= 17

        withReflectionProbes =
            supportsReflectionProbes givenDevice

        -- also for compute shaders, for volumetric light (see
        -- `createFogResources`)
        bothStages =
            [ BindGroupLayout.Vertex, BindGroupLayout.Fragment, BindGroupLayout.Compute ]

        uniformEntry binding hasDynamicOffset =
            { binding = binding
            , visibility = bothStages
            , resource = BindGroupLayout.Buffer { bufferType = BindGroupLayout.Uniform, hasDynamicOffset = hasDynamicOffset, minBindingSize = 0 }
            }

        storageEntry binding visibility =
            { binding = binding
            , visibility = visibility
            , resource = BindGroupLayout.Buffer { bufferType = BindGroupLayout.ReadOnlyStorage, hasDynamicOffset = False, minBindingSize = 0 }
            }

        sceneLayout =
            BindGroupLayout.create givenDevice
                { label = "elm-3d-scene scene uniforms, lights and shadows"
                , entries =
                    [ uniformEntry 0 True
                    , storageEntry 1 bothStages
                    , storageEntry 2 bothStages
                    , -- also for vertex shaders, for lit particles (see
                      -- `Shaders.particleSource`)
                      { binding = 3
                      , visibility = bothStages
                      , resource = BindGroupLayout.Texture { sampleType = BindGroupLayout.DepthSample, viewDimension = Texture.View2DArray, multisampled = False }
                      }
                    , { binding = 4
                      , visibility = bothStages
                      , resource = BindGroupLayout.Sampler BindGroupLayout.Comparison
                      }
                    , { binding = 5
                      , visibility = [ BindGroupLayout.Fragment ]
                      , resource = BindGroupLayout.Texture { sampleType = BindGroupLayout.FloatSample, viewDimension = Texture.View2D, multisampled = False }
                      }
                    , -- also for the probes of global illumination, which
                      -- lit particles and compute shaders sample
                      { binding = 6
                      , visibility = bothStages
                      , resource = BindGroupLayout.Sampler BindGroupLayout.Filtering
                      }
                    , postTexture 7
                    , storageEntry 8 [ BindGroupLayout.Vertex ]
                    , storageEntry 9 [ BindGroupLayout.Vertex ]
                    , { binding = 10
                      , visibility = [ BindGroupLayout.Fragment ]
                      , resource = BindGroupLayout.Texture { sampleType = BindGroupLayout.UnfilterableFloatSample, viewDimension = Texture.View2D, multisampled = False }
                      }
                    , -- the shadows of clouds (see `Shaders.csCloudShadows`)
                      storageEntry 11 bothStages
                    ]
                        ++ (if supportsGlobalIllumination then
                                [ -- the probes of global illumination
                                  { binding = 12
                                  , visibility = bothStages
                                  , resource = BindGroupLayout.Texture { sampleType = BindGroupLayout.FloatSample, viewDimension = Texture.View2DArray, multisampled = False }
                                  }
                                ]

                            else
                                []
                           )
                        ++ (if withReflectionProbes then
                                [ -- reflection probes (see `reflectionProbe`)
                                  { binding = 14
                                  , visibility = bothStages
                                  , resource = BindGroupLayout.Texture { sampleType = BindGroupLayout.FloatSample, viewDimension = Texture.ViewCubeArray, multisampled = False }
                                  }
                                , uniformEntry 15 False
                                ]

                            else
                                []
                           )
                }

        -- Shadow map passes only need the shadow views, instances and what GPU
        -- culling found visible (and can't bind the shadow map they render
        -- into)
        shadowPassLayout =
            BindGroupLayout.create givenDevice
                { label = "elm-3d-scene shadow views"
                , entries =
                    [ storageEntry 2 [ BindGroupLayout.Vertex ]
                    , storageEntry 8 [ BindGroupLayout.Vertex ]
                    , storageEntry 9 [ BindGroupLayout.Vertex ]
                    , { binding = 13
                      , visibility = [ BindGroupLayout.Vertex ]
                      , resource = BindGroupLayout.Buffer { bufferType = BindGroupLayout.Uniform, hasDynamicOffset = True, minBindingSize = 0 }
                      }
                    ]
                }

        drawLayout =
            BindGroupLayout.create givenDevice
                { label = "elm-3d-scene draw uniforms"
                , entries = [ uniformEntry 0 True ]
                }

        -- Bindings are numbered as in `Shaders.postSource`
        effectsUniformEntry =
            { binding = 0
            , visibility = [ BindGroupLayout.Fragment ]
            , resource = BindGroupLayout.Buffer { bufferType = BindGroupLayout.Uniform, hasDynamicOffset = False, minBindingSize = 0 }
            }

        geometryEntry =
            { binding = 8
            , visibility = [ BindGroupLayout.Fragment ]
            , resource = BindGroupLayout.Texture { sampleType = BindGroupLayout.UnfilterableFloatSample, viewDimension = Texture.View2D, multisampled = False }
            }

        postLayout =
            BindGroupLayout.create givenDevice
                { label = "elm-3d-scene post-processing"
                , entries =
                    [ effectsUniformEntry
                    , postTexture 1
                    , postTexture 2
                    , postTexture 3
                    , { binding = 4
                      , visibility = [ BindGroupLayout.Fragment ]
                      , resource = BindGroupLayout.Sampler BindGroupLayout.Filtering
                      }
                    , storageEntry 5 [ BindGroupLayout.Fragment ]
                    ]
                }

        effectLayouts =
            Task.map2 Tuple.pair
                (BindGroupLayout.create givenDevice
                    { label = "elm-3d-scene ambient occlusion"
                    , entries = [ effectsUniformEntry, geometryEntry ]
                    }
                )
                (BindGroupLayout.create givenDevice
                    { label = "elm-3d-scene ambient occlusion blur"
                    , entries = [ effectsUniformEntry, geometryEntry, postTexture 9 ]
                    }
                )

        postTexture binding =
            { binding = binding
            , visibility = [ BindGroupLayout.Fragment ]
            , resource = BindGroupLayout.Texture { sampleType = BindGroupLayout.FloatSample, viewDimension = Texture.View2D, multisampled = False }
            }

        transmissionSampler =
            Sampler.create givenDevice
                { label = "elm-3d-scene transmission"
                , addressModeU = Sampler.ClampToEdge
                , addressModeV = Sampler.ClampToEdge
                , addressModeW = Sampler.ClampToEdge
                , magFilter = Sampler.Linear
                , minFilter = Sampler.Linear
                , mipmapFilter = Sampler.Linear
                , lodMinClamp = 0
                , lodMaxClamp = 32
                , compare = Nothing
                , maxAnisotropy = 1
                }

        buffer label size usage =
            Buffer.create givenDevice
                { label = label
                , size = size
                , usage = usage ++ [ Buffer.CopyDestination ]
                }

        buffers =
            Task.map5
                (\sceneBuffer drawBuffer lightBuffer postBuffer ( shadowViewBuffer, shadowPassBuffer ) ->
                    { scene = sceneBuffer, draw = drawBuffer, light = lightBuffer, post = postBuffer, shadowViews = shadowViewBuffer, shadowPasses = shadowPassBuffer }
                )
                -- also written by `csTemporalJitter`, and copied into the
                -- canvas's previous views and draws for motion vectors
                (buffer "elm-3d-scene scene uniforms" (Types.maxSceneSlots * Types.sceneSlotSize) [ Buffer.Uniform, Buffer.Storage, Buffer.CopySource ])
                (buffer "elm-3d-scene draw uniforms" (Types.maxDraws * Types.drawSlotSize) [ Buffer.Uniform, Buffer.CopySource ])
                (buffer "elm-3d-scene lights" (Types.maxLights * Types.lightSize) [ Buffer.Storage ])
                (buffer "elm-3d-scene post-processing uniforms" (reflectionUniformOffset + reflectionUniformSize) [ Buffer.Uniform ])
                (Task.map2 Tuple.pair
                    (buffer "elm-3d-scene shadow views" (Types.maxShadowViews * Types.shadowViewSize) [ Buffer.Storage ])
                    (buffer "elm-3d-scene shadow passes" (Types.maxShadowViews * Types.shadowPassSlotSize) [ Buffer.Uniform ])
                )

        layouts =
            Task.map5
                (\scene draw post shadowPass shadowSampler -> { scene = scene, draw = draw, post = post, shadowPass = shadowPass, shadowSampler = shadowSampler })
                sceneLayout
                drawLayout
                postLayout
                shadowPassLayout
                (Sampler.create givenDevice
                    { label = "elm-3d-scene shadow maps"
                    , addressModeU = Sampler.ClampToEdge
                    , addressModeV = Sampler.ClampToEdge
                    , addressModeW = Sampler.ClampToEdge
                    , magFilter = Sampler.Linear
                    , minFilter = Sampler.Linear
                    , mipmapFilter = Sampler.Nearest
                    , lodMinClamp = 0
                    , lodMaxClamp = 32
                    , compare = Just WebGPU.Less
                    , maxAnisotropy = 1
                    }
                )

        effectBuffers =
            Task.map4 (\histogram exposure linearSampler instancing -> { histogram = histogram, exposure = exposure, linearSampler = linearSampler, instancing = instancing })
                (buffer "elm-3d-scene luminance histogram" (256 * 4) [ Buffer.Storage ])
                (buffer "elm-3d-scene automatic exposure" 16 [ Buffer.Storage ])
                (Sampler.create givenDevice
                    { label = "elm-3d-scene post-processing"
                    , addressModeU = Sampler.ClampToEdge
                    , addressModeV = Sampler.ClampToEdge
                    , addressModeW = Sampler.ClampToEdge
                    , magFilter = Sampler.Linear
                    , minFilter = Sampler.Linear
                    , mipmapFilter = Sampler.Nearest
                    , lodMinClamp = 0
                    , lodMaxClamp = 32
                    , compare = Nothing
                    , maxAnisotropy = 1
                    }
                )
                instancingBuffers

        instancingBuffers =
            Task.map5
                (\instanceBuffer visibleBuffer indirectBuffer cullJobBuffer drawCullJobBuffer ->
                    { instances = instanceBuffer, visible = visibleBuffer, indirect = indirectBuffer, cullJobs = cullJobBuffer, drawCullJobs = drawCullJobBuffer }
                )
                (buffer "elm-3d-scene instances" (Types.maxInstances * Types.instanceSize) [ Buffer.Storage, Buffer.CopySource ])
                (buffer "elm-3d-scene visible instances" (Types.maxVisibleInstances * 4) [ Buffer.Storage ])
                (buffer "elm-3d-scene indirect draws" (Types.maxIndirectDraws * Types.indirectArgumentsSize) [ Buffer.Storage, Buffer.Indirect ])
                (buffer "elm-3d-scene cull jobs" (Types.maxCullJobs * Types.cullJobSize) [ Buffer.Storage ])
                -- (with room for the padding, see `assignSlots`)
                (buffer "elm-3d-scene draw cull jobs" ((Types.maxDrawCullJobs + 64) * Types.drawCullJobSize) [ Buffer.Storage ])

        pickTexture label textureFormat usage =
            Texture.create givenDevice
                { label = label
                , size = { width = 1, height = 1, depthOrArrayLayers = 1 }
                , format = textureFormat
                , dimension = Texture.D2
                , mipLevelCount = 1
                , sampleCount = Texture.Samples1
                , usage = usage
                , viewFormats = []
                }

        pickTextures =
            Task.map4 (\position ids depth shadowMap -> { position = position, ids = ids, depth = depth, shadowMap = shadowMap })
                (pickTexture "elm-3d-scene pick position" pickPositionFormat [ Texture.RenderAttachment, Texture.CopySource ])
                (pickTexture "elm-3d-scene pick ids" pickIdsFormat [ Texture.RenderAttachment, Texture.CopySource ])
                (pickTexture "elm-3d-scene pick depth" depthFormat [ Texture.RenderAttachment ])
                (pickTexture "elm-3d-scene pick shadow map placeholder" shadowMapFormat [ Texture.TextureBinding ])

        shaders =
            Task.map2 Tuple.pair
                (Shader.create givenDevice { label = "elm-3d-scene", code = Shaders.sourceWith supportsGlobalIllumination withReflectionProbes })
                (Shader.create givenDevice { label = "elm-3d-scene post-processing", code = Shaders.postSource })
    in
    Task.map5
        (\( shader, postShader ) givenLayouts givenBuffers ( textures, givenTransmissionSampler ) ( environment, ( ambientOcclusionLayout, blurLayout ), givenEffectBuffers ) ->
            { shader = shader
            , postShader = postShader
            , layouts = givenLayouts
            , buffers = givenBuffers
            , textures = textures
            , transmissionSampler = givenTransmissionSampler
            , environment = environment
            , ambientOcclusionLayout = ambientOcclusionLayout
            , blurLayout = blurLayout
            , effectBuffers = givenEffectBuffers
            }
        )
        shaders
        layouts
        buffers
        (Task.map2 Tuple.pair (createTextureResources givenDevice) transmissionSampler)
        (Task.map3 (\a b c -> ( a, b, c )) (EnvironmentMap.createResources givenDevice) effectLayouts effectBuffers)
        |> Task.andThen
            (\resources ->
                let
                    shadowPassBindGroup =
                        BindGroup.create givenDevice
                            { label = "elm-3d-scene shadow views"
                            , layout = resources.layouts.shadowPass
                            , entries =
                                [ { binding = 2, resource = BindGroup.bufferRange { buffer = resources.buffers.shadowViews, offset = 0, size = Nothing } }
                                , { binding = 8, resource = BindGroup.bufferRange { buffer = resources.effectBuffers.instancing.instances, offset = 0, size = Nothing } }
                                , { binding = 9, resource = BindGroup.bufferRange { buffer = resources.effectBuffers.instancing.visible, offset = 0, size = Nothing } }
                                , { binding = 13, resource = BindGroup.bufferRange { buffer = resources.buffers.shadowPasses, offset = 0, size = Just 16 } }
                                ]
                            }

                    drawBindGroup =
                        BindGroup.create givenDevice
                            { label = "elm-3d-scene draw uniforms"
                            , layout = resources.layouts.draw
                            , entries = [ { binding = 0, resource = BindGroup.bufferRange { buffer = resources.buffers.draw, offset = 0, size = Just drawUniformSize } } ]
                            }

                    -- the motion vector pass has its own bind group 1 (see
                    -- `MOTION VECTORS` in the shaders)
                    pipelinesAndTemporal =
                        createMotionLayout givenDevice
                            |> Task.andThen
                                (\motionLayout ->
                                    Task.map2 Tuple.pair
                                        (Task.map2 Tuple.pair
                                            (PipelineLayout.create givenDevice
                                                { label = "elm-3d-scene"
                                                , bindGroupLayouts = [ resources.layouts.scene, resources.layouts.draw, resources.textures.layout, resources.environment.layout ]
                                                }
                                            )
                                            (PipelineLayout.create givenDevice
                                                { label = "elm-3d-scene motion vectors"
                                                , bindGroupLayouts = [ resources.layouts.scene, motionLayout, resources.textures.layout, resources.environment.layout ]
                                                }
                                            )
                                            |> Task.andThen
                                                (\( layout, motionPipelineLayout ) ->
                                                    allPipelineKeys
                                                        |> List.map
                                                            (\key ->
                                                                createPipeline givenDevice
                                                                    depthFormat
                                                                    resources.shader
                                                                    (if isMotionKey key then
                                                                        motionPipelineLayout

                                                                     else
                                                                        layout
                                                                    )
                                                                    key
                                                            )
                                                        |> Task.sequence
                                                )
                                        )
                                        (createTemporalResources givenDevice
                                            { shader = resources.shader
                                            , postShader = resources.postShader
                                            , sceneLayout = resources.layouts.scene
                                            , motionLayout = motionLayout
                                            , depthFormat = depthFormat
                                            }
                                        )
                                )

                    shadowMapPipelines =
                        PipelineLayout.create givenDevice
                            { label = "elm-3d-scene shadow maps"
                            , bindGroupLayouts = [ resources.layouts.shadowPass, resources.layouts.draw ]
                            }
                            |> Task.andThen
                                (\layout ->
                                    [ TriangleShadowShape, QuadShadowShape, SphereShadowShape, ClippedTriangleShadowShape, ClippedQuadShadowShape ]
                                        |> List.map (createShadowMapPipeline givenDevice resources.shader layout)
                                        |> Task.sequence
                                )
                            |> Task.map2 (++)
                                -- cut out quads also need their textures, and
                                -- meshes their morph targets
                                (PipelineLayout.create givenDevice
                                    { label = "elm-3d-scene textured shadow maps"
                                    , bindGroupLayouts = [ resources.layouts.shadowPass, resources.layouts.draw, resources.textures.layout ]
                                    }
                                    |> Task.andThen
                                        (\layout ->
                                            [ MeshShadowShape, CutoutQuadShadowShape, ClippedMeshShadowShape ]
                                                |> List.map (createShadowMapPipeline givenDevice resources.shader layout)
                                                |> Task.sequence
                                        )
                                )

                    postPipeline =
                        PipelineLayout.create givenDevice
                            { label = "elm-3d-scene post-processing"
                            , bindGroupLayouts = [ resources.layouts.post ]
                            }
                            |> Task.andThen
                                (\layout ->
                                    fullScreenPipeline givenDevice resources.postShader (PipelineLayout.Explicit layout) "fsPost" [ { format = format, blend = Nothing, writeMask = RenderPipeline.allChannels } ]
                                )

                    computePipeline entryPoint =
                        ComputePipeline.create givenDevice
                            { label = "elm-3d-scene " ++ entryPoint
                            , layout = PipelineLayout.Auto
                            , compute = { shader = resources.postShader, entryPoint = entryPoint, constants = [] }
                            }

                    -- see `Types.OcclusionResources`
                    occlusionResources =
                        Task.map2
                            (\( viewBuffer, previousViewBuffer, nextBuffer ) ( ( firstPipeline, firstMultisampledPipeline ), levelPipeline, reflectionCameraBuffer ) ->
                                { viewBuffer = viewBuffer
                                , reflectionCameraBuffer = reflectionCameraBuffer
                                , previousViewBuffer = previousViewBuffer
                                , nextBuffer = nextBuffer
                                , firstPipeline = firstPipeline
                                , firstMultisampledPipeline = firstMultisampledPipeline
                                , levelPipeline = levelPipeline
                                }
                            )
                            (Task.map3 (\a b c -> ( a, b, c ))
                                (buffer "elm-3d-scene depth pyramid camera" Types.hiZViewSize [ Buffer.Storage, Buffer.CopySource ])
                                (buffer "elm-3d-scene previous depth pyramid camera" Types.hiZViewSize [ Buffer.Storage ])
                                (buffer "elm-3d-scene next depth pyramid camera" Types.hiZNextSize [ Buffer.Uniform, Buffer.CopySource ])
                            )
                            (Task.map3 (\a b c -> ( a, b, c ))
                                (Task.map2 Tuple.pair (computePipeline "csHiZFirst") (computePipeline "csHiZFirstMultisampled"))
                                (computePipeline "csHiZLevel")
                                (buffer "elm-3d-scene camera for screen space reflections" 256 [ Buffer.CopySource ])
                            )

                    effects =
                        createEffectResources givenDevice
                            resources.postShader
                            { ambientOcclusionLayout = resources.ambientOcclusionLayout
                            , blurLayout = resources.blurLayout
                            , histogramBuffer = resources.effectBuffers.histogram
                            , exposureBuffer = resources.effectBuffers.exposure
                            , linearSampler = resources.effectBuffers.linearSampler
                            }
                in
                Task.map5
                    (\givenShadowPassBindGroup givenDrawBindGroup ( ( givenPipelines, givenTemporal ), givenShadowMapPipelines ) ( givenPostPipeline, givenEffects, ( cullPipelines, givenPickTextures, givenOcclusion ) ) ( builtIn, givenFog, ( givenClouds, givenWater, givenGlobalIllumination ) ) ->
                        Types.Context
                            { device = givenDevice
                            , format = format
                            , depthFormat = depthFormat
                            , pipelines = Dict.fromList (givenPipelines ++ givenShadowMapPipelines ++ Maybe.withDefault [] (Maybe.map Tuple.second givenGlobalIllumination))
                            , sceneBuffer = resources.buffers.scene
                            , lightBuffer = resources.buffers.light
                            , sceneLayout = resources.layouts.scene
                            , transmissionSampler = resources.transmissionSampler
                            , shadows =
                                { viewBuffer = resources.buffers.shadowViews
                                , passBuffer = resources.buffers.shadowPasses
                                , passBindGroup = givenShadowPassBindGroup
                                , sampler = resources.layouts.shadowSampler
                                }
                            , drawBuffer = resources.buffers.draw
                            , drawBindGroup = givenDrawBindGroup
                            , postPipeline = givenPostPipeline
                            , postLayout = resources.layouts.post
                            , postBuffer = resources.buffers.post
                            , effects = givenEffects
                            , textureLayout = resources.textures.layout
                            , noTextures = resources.textures.noTextures
                            , placeholderTexture = resources.textures.placeholder
                            , placeholderEntries = placeholderEntriesFor resources.textures.placeholder
                            , placeholderMorph = resources.textures.placeholderMorph
                            , environment = resources.environment
                            , builtIn = builtIn
                            , instancing =
                                { instanceBuffer = resources.effectBuffers.instancing.instances
                                , visibleBuffer = resources.effectBuffers.instancing.visible
                                , indirectBuffer = resources.effectBuffers.instancing.indirect
                                , cullJobBuffer = resources.effectBuffers.instancing.cullJobs
                                , drawCullJobBuffer = resources.effectBuffers.instancing.drawCullJobs
                                , cullPipeline = Tuple.first cullPipelines
                                , drawCullPipeline = Tuple.second cullPipelines
                                , occlusion = givenOcclusion
                                , pickPosition = givenPickTextures.position
                                , pickIds = givenPickTextures.ids
                                , pickDepth = givenPickTextures.depth
                                , pickShadowMap = givenPickTextures.shadowMap
                                }
                            , particles = Nothing
                            , fog = givenFog
                            , temporal = givenTemporal
                            , clouds = givenClouds
                            , water = givenWater
                            , globalIllumination = Maybe.map Tuple.first givenGlobalIllumination
                            , reflectionProbes = Nothing
                            }
                    )
                    shadowPassBindGroup
                    drawBindGroup
                    (Task.map2 Tuple.pair pipelinesAndTemporal shadowMapPipelines)
                    (Task.map3 (\a b c -> ( a, b, c ))
                        postPipeline
                        effects
                        (Task.map3 (\a b c -> ( a, b, c ))
                            (Task.map2 Tuple.pair
                                (computePipeline "csCull")
                                (computePipeline "csCullDraws")
                            )
                            pickTextures
                            occlusionResources
                        )
                    )
                    (Task.map3 (\a b c -> ( a, b, c ))
                        (uploadBuiltInGeometry givenDevice)
                        (createFogResources givenDevice resources.shader resources.layouts.scene resources.environment.layout)
                        (Task.map3 (\a b c -> ( a, b, c ))
                            (createCloudResources givenDevice resources.shader resources.layouts.scene resources.environment.layout)
                            (createWaterResources givenDevice
                                { shader = resources.shader
                                , sceneLayout = resources.layouts.scene
                                , drawLayout = resources.layouts.draw
                                , environmentLayout = resources.environment.layout
                                , depthFormat = depthFormat
                                }
                            )
                            (if supportsGlobalIllumination then
                                createGlobalIlluminationResources givenDevice
                                    { shader = resources.shader
                                    , sceneLayout = resources.layouts.scene
                                    , drawLayout = resources.layouts.draw
                                    , textureLayout = resources.textures.layout
                                    , environmentLayout = resources.environment.layout
                                    , depthFormat = depthFormat
                                    }
                                    |> Task.map Just

                             else
                                Task.succeed Nothing
                            )
                        )
                    )
            )


isMotionKey : PipelineKey -> Bool
isMotionKey key =
    case key.kind of
        MeshPipeline { passMode } ->
            passMode == MotionPass

        _ ->
            False


{-| Bind group 1 of the motion vector pass: the draw uniforms, the canvas's
textures with the last frame's draw uniforms, instance buffer and cameras,
and the draw's slot (see `MOTION VECTORS` in the shaders).
-}
createMotionLayout : WebGPU.Device -> Task WebGPU.Error BindGroupLayout.BindGroupLayout
createMotionLayout givenDevice =
    let
        texture binding sampleType visibility =
            { binding = binding
            , visibility = visibility
            , resource = BindGroupLayout.Texture { sampleType = sampleType, viewDimension = Texture.View2D, multisampled = False }
            }
    in
    BindGroupLayout.create givenDevice
        { label = "elm-3d-scene motion vectors"
        , entries =
            [ { binding = 0
              , visibility = [ BindGroupLayout.Vertex, BindGroupLayout.Fragment ]
              , resource = BindGroupLayout.Buffer { bufferType = BindGroupLayout.Uniform, hasDynamicOffset = True, minBindingSize = 0 }
              }
            , texture 1 BindGroupLayout.UintSample [ BindGroupLayout.Vertex ]
            , texture 2 BindGroupLayout.UnfilterableFloatSample [ BindGroupLayout.Vertex ]
            , texture 3 BindGroupLayout.UnfilterableFloatSample [ BindGroupLayout.Vertex ]
            , { binding = 4
              , visibility = [ BindGroupLayout.Vertex ]
              , resource = BindGroupLayout.Buffer { bufferType = BindGroupLayout.Uniform, hasDynamicOffset = True, minBindingSize = 16 }
              }
            ]
        }


{-| See `Types.TemporalResources`.
-}
createTemporalResources :
    WebGPU.Device
    ->
        { shader : Shader.Shader
        , postShader : Shader.Shader
        , sceneLayout : BindGroupLayout.BindGroupLayout
        , motionLayout : BindGroupLayout.BindGroupLayout
        , depthFormat : Texture.Format
        }
    -> Task WebGPU.Error Types.TemporalResources
createTemporalResources givenDevice given =
    let
        slotBytes =
            List.range 0 (Types.maxDraws - 1)
                |> List.map (\slot -> Encode.sequence [ u32 slot, padding 252 ])
                |> Encode.sequence
                |> Encode.encode

        backgroundPipeline =
            PipelineLayout.create givenDevice
                { label = "elm-3d-scene motion vectors of the background"
                , bindGroupLayouts = [ given.sceneLayout, given.motionLayout ]
                }
                |> Task.andThen
                    (\layout ->
                        let
                            depthTest =
                                RenderPipeline.depthTest given.depthFormat
                        in
                        RenderPipeline.create givenDevice
                            { label = "elm-3d-scene fsMotionBackground"
                            , layout = PipelineLayout.Explicit layout
                            , vertex = { shader = given.shader, entryPoint = "vsMotionBackground", constants = [], buffers = [] }
                            , primitive =
                                { topology = RenderPipeline.TriangleList
                                , stripIndexFormat = Nothing
                                , frontFace = RenderPipeline.Ccw
                                , cullMode = RenderPipeline.CullNone
                                , unclippedDepth = False
                                }
                            , depthStencil = Just { depthTest | depthCompare = WebGPU.Always, depthWriteEnabled = False }
                            , multisample = { sampleCount = Texture.Samples1, mask = 0xFFFFFFFF, alphaToCoverageEnabled = False }
                            , fragment =
                                Just
                                    { shader = given.shader
                                    , entryPoint = "fsMotionBackground"
                                    , constants = []
                                    , targets = [ { format = motionFormat, blend = Nothing, writeMask = RenderPipeline.allChannels } ]
                                    }
                            }
                    )

        computePipeline entryPoint =
            ComputePipeline.create givenDevice
                { label = "elm-3d-scene " ++ entryPoint
                , layout = PipelineLayout.Auto
                , compute = { shader = given.postShader, entryPoint = entryPoint, constants = [] }
                }

        target format =
            { format = format, blend = Nothing, writeMask = RenderPipeline.allChannels }
    in
    Task.map5
        (\( slotBuffer, frameBuffer ) givenBackgroundPipeline ( framePipeline, jitterPipeline ) resolvePipeline motionBlurPipeline ->
            { motionLayout = given.motionLayout
            , slotBuffer = slotBuffer
            , backgroundPipeline = givenBackgroundPipeline
            , framePipeline = framePipeline
            , jitterPipeline = jitterPipeline
            , frameBuffer = frameBuffer
            , resolvePipeline = resolvePipeline
            , motionBlurPipeline = motionBlurPipeline
            }
        )
        (Task.map2 Tuple.pair
            (Buffer.createWithData givenDevice { label = "elm-3d-scene draw slots", usage = [ Buffer.Uniform ] } slotBytes)
            (Buffer.create givenDevice { label = "elm-3d-scene frame count", size = 16, usage = [ Buffer.Storage ] })
        )
        backgroundPipeline
        (Task.map2 Tuple.pair (computePipeline "csTemporalFrame") (computePipeline "csTemporalJitter"))
        (fullScreenPipeline givenDevice given.postShader PipelineLayout.Auto "fsTemporalResolve" [ target hdrFormat, target temporalToneMapWeightFormat ])
        (fullScreenPipeline givenDevice given.postShader PipelineLayout.Auto "fsMotionBlur" [ target hdrFormat ])


{-| The tone map weight after temporal antialiasing, with more precision than
`toneMapWeightFormat` since the history blends a little of each frame into
it.
-}
temporalToneMapWeightFormat : Texture.Format
temporalToneMapWeightFormat =
    Texture.R16Float


{-| The pipelines for fog (see `Types.FogResources`), using the main shader
module, so that they can light fog with the scene's lights and environment:
bind groups 0 and 3 are the scene's, as for drawing.
-}
createFogResources : WebGPU.Device -> Shader.Shader -> BindGroupLayout.BindGroupLayout -> BindGroupLayout.BindGroupLayout -> Task WebGPU.Error Types.FogResources
createFogResources givenDevice shader sceneLayout environmentLayout =
    let
        layout label entries =
            BindGroupLayout.create givenDevice { label = "elm-3d-scene " ++ label, entries = entries }

        depthEntry binding multisampled =
            { binding = binding
            , visibility = [ BindGroupLayout.Fragment ]
            , resource = BindGroupLayout.Texture { sampleType = BindGroupLayout.DepthSample, viewDimension = Texture.View2D, multisampled = multisampled }
            }

        froxelEntries =
            [ { binding = 42
              , visibility = [ BindGroupLayout.Fragment ]
              , resource = BindGroupLayout.Texture { sampleType = BindGroupLayout.FloatSample, viewDimension = Texture.View2DArray, multisampled = False }
              }
            , { binding = 43
              , visibility = [ BindGroupLayout.Fragment ]
              , resource = BindGroupLayout.Sampler BindGroupLayout.Filtering
              }
            ]

        storageEntry binding =
            { binding = binding
            , visibility = [ BindGroupLayout.Compute ]
            , resource = BindGroupLayout.StorageTexture { access = BindGroupLayout.WriteOnly, format = froxelFormat, viewDimension = Texture.View2DArray }
            }

        -- color * transmittance (in alpha) + in-scattered light, keeping
        -- alpha
        fogBlend =
            Just
                { color = { operation = RenderPipeline.Add, srcFactor = RenderPipeline.FactorOne, dstFactor = RenderPipeline.SrcAlpha }
                , alpha = { operation = RenderPipeline.Add, srcFactor = RenderPipeline.FactorZero, dstFactor = RenderPipeline.FactorOne }
                }

        fogPipeline groupLayouts entryPoint sampleCount =
            PipelineLayout.create givenDevice { label = "elm-3d-scene " ++ entryPoint, bindGroupLayouts = groupLayouts }
                |> Task.andThen
                    (\pipelineLayout ->
                        RenderPipeline.create givenDevice
                            { label = "elm-3d-scene " ++ entryPoint
                            , layout = PipelineLayout.Explicit pipelineLayout
                            , vertex = { shader = shader, entryPoint = "vsFog", constants = [], buffers = [] }
                            , primitive =
                                { topology = RenderPipeline.TriangleList
                                , stripIndexFormat = Nothing
                                , frontFace = RenderPipeline.Ccw
                                , cullMode = RenderPipeline.CullNone
                                , unclippedDepth = False
                                }
                            , depthStencil = Nothing
                            , multisample = { sampleCount = sampleCount, mask = 0xFFFFFFFF, alphaToCoverageEnabled = False }
                            , fragment =
                                Just
                                    { shader = shader
                                    , entryPoint = entryPoint
                                    , constants = []
                                    , targets =
                                        [ { format = hdrFormat, blend = fogBlend, writeMask = RenderPipeline.allChannels }
                                        , { format = toneMapWeightFormat, blend = fogBlend, writeMask = RenderPipeline.allChannels }
                                        ]
                                    }
                            }
                    )

        computePipeline groupLayouts entryPoint constants =
            PipelineLayout.create givenDevice { label = "elm-3d-scene " ++ entryPoint, bindGroupLayouts = groupLayouts }
                |> Task.andThen
                    (\pipelineLayout ->
                        ComputePipeline.create givenDevice
                            { label = "elm-3d-scene " ++ entryPoint
                            , layout = PipelineLayout.Explicit pipelineLayout
                            , compute = { shader = shader, entryPoint = entryPoint, constants = constants }
                            }
                    )

        computeEntry binding resource =
            { binding = binding, visibility = [ BindGroupLayout.Compute ], resource = resource }
    in
    Task.map5
        (\( single, multisampled ) ( scatter, integrate ) empty emptyGroup sampler ->
            { single = single, multisampled = multisampled, scatter = scatter, integrate = integrate, empty = empty, emptyGroup = emptyGroup, sampler = sampler }
        )
        (Task.map2 Tuple.pair
            (layout "fog" (depthEntry 40 False :: froxelEntries))
            (layout "fog (multisampled)" (depthEntry 41 True :: froxelEntries))
        )
        (Task.map2 Tuple.pair
            (layout "froxel scattering"
                [ computeEntry 43 (BindGroupLayout.Sampler BindGroupLayout.Filtering)
                , storageEntry 44
                , computeEntry 47 (BindGroupLayout.Buffer { bufferType = BindGroupLayout.Storage, hasDynamicOffset = False, minBindingSize = 0 })
                , computeEntry 48 (BindGroupLayout.Texture { sampleType = BindGroupLayout.FloatSample, viewDimension = Texture.View2DArray, multisampled = False })
                ]
            )
            (layout "froxel integration"
                [ { binding = 45
                  , visibility = [ BindGroupLayout.Compute ]
                  , resource = BindGroupLayout.Texture { sampleType = BindGroupLayout.FloatSample, viewDimension = Texture.View2DArray, multisampled = False }
                  }
                , storageEntry 46
                ]
            )
        )
        (layout "nothing" [])
        (layout "nothing" [] |> Task.andThen (\emptyLayout -> BindGroup.create givenDevice { label = "elm-3d-scene nothing", layout = emptyLayout, entries = [] }))
        (Sampler.create givenDevice
            { label = "elm-3d-scene froxels"
            , addressModeU = Sampler.ClampToEdge
            , addressModeV = Sampler.ClampToEdge
            , addressModeW = Sampler.ClampToEdge
            , magFilter = Sampler.Linear
            , minFilter = Sampler.Linear
            , mipmapFilter = Sampler.Nearest
            , lodMinClamp = 0
            , lodMaxClamp = 32
            , compare = Nothing
            , maxAnisotropy = 1
            }
        )
        |> Task.andThen
            (\layouts ->
                Task.map5
                    (\pipeline multisampledPipeline ( scatterPipeline, scatterWithoutHistoryPipeline, rememberPipeline ) integratePipeline history ->
                        { layout = layouts.single
                        , multisampledLayout = layouts.multisampled
                        , scatterLayout = layouts.scatter
                        , integrateLayout = layouts.integrate
                        , empty = layouts.emptyGroup
                        , pipeline = pipeline
                        , multisampledPipeline = multisampledPipeline
                        , scatterPipeline = scatterPipeline
                        , scatterWithoutHistoryPipeline = scatterWithoutHistoryPipeline
                        , rememberPipeline = rememberPipeline
                        , integratePipeline = integratePipeline
                        , sampler = layouts.sampler
                        , history = history
                        }
                    )
                    (fogPipeline [ sceneLayout, layouts.single, layouts.empty, environmentLayout ] "fsFog" Texture.Samples1)
                    (fogPipeline [ sceneLayout, layouts.multisampled, layouts.empty, environmentLayout ] "fsFogMultisampled" Texture.Samples4)
                    (Task.map3 (\a b c -> ( a, b, c ))
                        (computePipeline [ sceneLayout, layouts.scatter, layouts.empty, environmentLayout ] "csFroxelScatter" [])
                        (computePipeline [ sceneLayout, layouts.scatter, layouts.empty, environmentLayout ] "csFroxelScatter" [ ( "froxelTemporal", 0 ) ])
                        (computePipeline [ sceneLayout, layouts.scatter ] "csFroxelRemember" [])
                    )
                    (computePipeline [ sceneLayout, layouts.integrate ] "csFroxelIntegrate" [])
                    (Buffer.create givenDevice { label = "elm-3d-scene fog history", size = 144, usage = [ Buffer.Storage ] })
            )


{-| The pipelines for clouds (see `Types.CloudResources`), using the main
shader module, so that they can light clouds with the scene's lights and
environment, and the noise textures, which are lazy: generated (by
`Shaders.cloudNoiseSource`) the first time clouds are drawn.
-}
createCloudResources : WebGPU.Device -> Shader.Shader -> BindGroupLayout.BindGroupLayout -> BindGroupLayout.BindGroupLayout -> Task WebGPU.Error Types.CloudResources
createCloudResources givenDevice shader sceneLayout environmentLayout =
    let
        layout label entries =
            BindGroupLayout.create givenDevice { label = "elm-3d-scene " ++ label, entries = entries }

        entry visibility binding resource =
            { binding = binding, visibility = [ visibility ], resource = resource }

        texture sampleType dimension =
            BindGroupLayout.Texture { sampleType = sampleType, viewDimension = dimension, multisampled = False }

        filtering =
            BindGroupLayout.Sampler BindGroupLayout.Filtering

        storageTexture format =
            BindGroupLayout.StorageTexture { access = BindGroupLayout.WriteOnly, format = format, viewDimension = Texture.View2D }

        compute =
            entry BindGroupLayout.Compute

        fragment =
            entry BindGroupLayout.Fragment

        marchEntries =
            [ compute 50 (texture BindGroupLayout.FloatSample Texture.View3D)
            , compute 51 (texture BindGroupLayout.FloatSample Texture.View3D)
            , compute 52 (texture BindGroupLayout.FloatSample Texture.View2D)
            , compute 53 filtering
            , compute 54 (storageTexture cloudFormat)
            , compute 55 (storageTexture cloudDistanceFormat)
            , compute 56 (texture BindGroupLayout.FloatSample Texture.View2D)
            , compute 57 (texture BindGroupLayout.UnfilterableFloatSample Texture.View2D)
            , compute 58 (BindGroupLayout.Buffer { bufferType = BindGroupLayout.Storage, hasDynamicOffset = False, minBindingSize = 0 })
            , compute 59 filtering
            ]

        -- the cloud shadows are written through group 1, so group 0 only
        -- has the scene uniforms and lights (and not the cloud shadows to
        -- read)
        shadowSceneEntries =
            [ compute 0 (BindGroupLayout.Buffer { bufferType = BindGroupLayout.Uniform, hasDynamicOffset = True, minBindingSize = 0 })
            , compute 1 (BindGroupLayout.Buffer { bufferType = BindGroupLayout.ReadOnlyStorage, hasDynamicOffset = False, minBindingSize = 0 })
            ]

        shadowEntries =
            [ compute 50 (texture BindGroupLayout.FloatSample Texture.View3D)
            , compute 51 (texture BindGroupLayout.FloatSample Texture.View3D)
            , compute 52 (texture BindGroupLayout.FloatSample Texture.View2D)
            , compute 53 filtering
            , compute 64 (BindGroupLayout.Buffer { bufferType = BindGroupLayout.Storage, hasDynamicOffset = False, minBindingSize = 0 })
            ]

        compositeEntries depthBinding multisampled =
            [ fragment depthBinding (BindGroupLayout.Texture { sampleType = BindGroupLayout.DepthSample, viewDimension = Texture.View2D, multisampled = multisampled })
            , fragment 59 filtering
            , fragment 62 (texture BindGroupLayout.FloatSample Texture.View2D)
            , fragment 63 (texture BindGroupLayout.UnfilterableFloatSample Texture.View2D)

            -- for the fog in front of the clouds
            , fragment 42 (texture BindGroupLayout.FloatSample Texture.View2DArray)
            , fragment 43 filtering
            ]

        -- color * transmittance (in alpha) + in-scattered light, keeping
        -- alpha, as for fog
        cloudBlend =
            Just
                { color = { operation = RenderPipeline.Add, srcFactor = RenderPipeline.FactorOne, dstFactor = RenderPipeline.SrcAlpha }
                , alpha = { operation = RenderPipeline.Add, srcFactor = RenderPipeline.FactorZero, dstFactor = RenderPipeline.FactorOne }
                }

        compositePipeline groupLayouts entryPoint sampleCount =
            PipelineLayout.create givenDevice { label = "elm-3d-scene " ++ entryPoint, bindGroupLayouts = groupLayouts }
                |> Task.andThen
                    (\pipelineLayout ->
                        RenderPipeline.create givenDevice
                            { label = "elm-3d-scene " ++ entryPoint
                            , layout = PipelineLayout.Explicit pipelineLayout
                            , vertex = { shader = shader, entryPoint = "vsFog", constants = [], buffers = [] }
                            , primitive =
                                { topology = RenderPipeline.TriangleList
                                , stripIndexFormat = Nothing
                                , frontFace = RenderPipeline.Ccw
                                , cullMode = RenderPipeline.CullNone
                                , unclippedDepth = False
                                }
                            , depthStencil = Nothing
                            , multisample = { sampleCount = sampleCount, mask = 0xFFFFFFFF, alphaToCoverageEnabled = False }
                            , fragment =
                                Just
                                    { shader = shader
                                    , entryPoint = entryPoint
                                    , constants = []
                                    , targets =
                                        [ { format = hdrFormat, blend = cloudBlend, writeMask = RenderPipeline.allChannels }
                                        , { format = toneMapWeightFormat, blend = cloudBlend, writeMask = RenderPipeline.allChannels }
                                        ]
                                    }
                            }
                    )

        computePipeline groupLayouts entryPoint constants =
            PipelineLayout.create givenDevice { label = "elm-3d-scene " ++ entryPoint, bindGroupLayouts = groupLayouts }
                |> Task.andThen
                    (\pipelineLayout ->
                        ComputePipeline.create givenDevice
                            { label = "elm-3d-scene " ++ entryPoint
                            , layout = PipelineLayout.Explicit pipelineLayout
                            , compute = { shader = shader, entryPoint = entryPoint, constants = constants }
                            }
                    )

        noisePipelines =
            Shader.create givenDevice { label = "elm-3d-scene cloud noise", code = Shaders.cloudNoiseSource }
                |> Task.andThen
                    (\noiseShader ->
                        let
                            noisePipeline entryPoint =
                                ComputePipeline.create givenDevice
                                    { label = "elm-3d-scene " ++ entryPoint
                                    , layout = PipelineLayout.Auto
                                    , compute = { shader = noiseShader, entryPoint = entryPoint, constants = [] }
                                    }
                        in
                        Task.map3 (\a b c -> { shape = a, detail = b, weather = c })
                            (noisePipeline "csCloudShapeNoise")
                            (noisePipeline "csCloudDetailNoise")
                            (noisePipeline "csCloudWeather")
                    )

        -- a noise texture, filled in by a compute shader the first time it's
        -- used
        noiseTexture name pipeline binding size dimension workgroup =
            Command.lazyTexture givenDevice
                { key = "elm-3d-scene cloud " ++ name
                , texture =
                    { label = "elm-3d-scene cloud " ++ name
                    , size = size
                    , format = Texture.Rgba8Unorm
                    , dimension = dimension
                    , mipLevelCount = 1
                    , sampleCount = Texture.Samples1
                    , usage = [ Texture.TextureBinding, Texture.StorageBinding ]
                    , viewFormats = []
                    }
                , initialize =
                    \noise ->
                        [ Command.computePass { label = "elm-3d-scene cloud " ++ name, timestampWrites = Nothing }
                            [ ComputePass.setPipeline pipeline
                            , ComputePass.setBindGroup 0
                                (BindGroup.lazy givenDevice
                                    { label = "elm-3d-scene cloud " ++ name
                                    , layout = ComputePipeline.bindGroupLayout 0 pipeline
                                    , entries = [ { binding = binding, resource = BindGroup.textureView (Texture.defaultView noise) } ]
                                    }
                                )
                            , ComputePass.dispatch
                                { x = (size.width + workgroup.x - 1) // workgroup.x
                                , y = (size.height + workgroup.y - 1) // workgroup.y
                                , z = (size.depthOrArrayLayers + workgroup.z - 1) // workgroup.z
                                }
                            ]
                        ]
                }
    in
    Task.map5
        (\( marchLayout, single, multisampled ) empty pipelines noiseSampler ( shadowSceneLayout, shadowLayout ) ->
            { marchLayout = marchLayout
            , single = single
            , multisampled = multisampled
            , empty = empty
            , noise = pipelines
            , noiseSampler = noiseSampler
            , shadowSceneLayout = shadowSceneLayout
            , shadowLayout = shadowLayout
            }
        )
        (Task.map3 (\a b c -> ( a, b, c ))
            (layout "clouds" marchEntries)
            (layout "clouds over the scene" (compositeEntries 60 False))
            (layout "clouds over the scene (multisampled)" (compositeEntries 61 True))
        )
        (layout "nothing" [])
        noisePipelines
        (Sampler.create givenDevice
            { label = "elm-3d-scene cloud noise"
            , addressModeU = Sampler.Repeat
            , addressModeV = Sampler.Repeat
            , addressModeW = Sampler.Repeat
            , magFilter = Sampler.Linear
            , minFilter = Sampler.Linear
            , mipmapFilter = Sampler.Nearest
            , lodMinClamp = 0
            , lodMaxClamp = 32
            , compare = Nothing
            , maxAnisotropy = 1
            }
        )
        (Task.map2 Tuple.pair
            (layout "cloud shadow scene uniforms" shadowSceneEntries)
            (layout "cloud shadows" shadowEntries)
        )
        |> Task.andThen
            (\created ->
                Task.map5
                    (\( pipeline, multisampledPipeline ) ( marchPipeline, marchWithoutHistoryPipeline, shadowPipeline ) ( rememberPipeline, waterSkyPipeline ) history shadowBuffer ->
                        { marchLayout = created.marchLayout
                        , layout = created.single
                        , multisampledLayout = created.multisampled
                        , marchPipeline = marchPipeline
                        , marchWithoutHistoryPipeline = marchWithoutHistoryPipeline
                        , rememberPipeline = rememberPipeline
                        , pipeline = pipeline
                        , multisampledPipeline = multisampledPipeline
                        , shapeNoise = noiseTexture "shape noise" created.noise.shape 0 { width = 128, height = 128, depthOrArrayLayers = 128 } Texture.D3 { x = 4, y = 4, z = 4 }
                        , detailNoise = noiseTexture "detail noise" created.noise.detail 0 { width = 32, height = 32, depthOrArrayLayers = 32 } Texture.D3 { x = 4, y = 4, z = 4 }
                        , weather = noiseTexture "weather" created.noise.weather 1 { width = 512, height = 512, depthOrArrayLayers = 1 } Texture.D2 { x = 8, y = 8, z = 1 }
                        , noiseSampler = created.noiseSampler
                        , history = history
                        , shadowSceneLayout = created.shadowSceneLayout
                        , shadowLayout = created.shadowLayout
                        , shadowPipeline = shadowPipeline
                        , shadowBuffer = shadowBuffer
                        , waterSkyPipeline = waterSkyPipeline
                        }
                    )
                    (Task.map2 Tuple.pair
                        (compositePipeline [ sceneLayout, created.single, created.empty, environmentLayout ] "fsClouds" Texture.Samples1)
                        (compositePipeline [ sceneLayout, created.multisampled, created.empty, environmentLayout ] "fsCloudsMultisampled" Texture.Samples4)
                    )
                    (Task.map3 (\a b c -> ( a, b, c ))
                        (computePipeline [ sceneLayout, created.marchLayout, created.empty, environmentLayout ] "csCloudMarch" [])
                        (computePipeline [ sceneLayout, created.marchLayout, created.empty, environmentLayout ] "csCloudMarch" [ ( "cloudTemporal", 0 ) ])
                        (computePipeline [ created.shadowSceneLayout, created.shadowLayout ] "csCloudShadows" [])
                    )
                    (Task.map2 Tuple.pair
                        (computePipeline [ sceneLayout, created.marchLayout ] "csCloudRemember" [])
                        (computePipeline [ sceneLayout, created.marchLayout, created.empty, environmentLayout ] "csWaterSky" [])
                    )
                    (Buffer.create givenDevice { label = "elm-3d-scene cloud history", size = 144, usage = [ Buffer.Storage ] })
                    -- the header (three vectors) and 512 x 512 values
                    (Buffer.create givenDevice { label = "elm-3d-scene cloud shadows", size = 48 + 4 * 512 * 512, usage = [ Buffer.Storage ] })
            )


{-| The pipelines and layouts of global illumination (see
`Types.GlobalIlluminationResources`), and the pipelines of the voxel passes,
to go with the others.
-}
createGlobalIlluminationResources :
    WebGPU.Device
    ->
        { shader : Shader.Shader
        , sceneLayout : BindGroupLayout.BindGroupLayout
        , drawLayout : BindGroupLayout.BindGroupLayout
        , textureLayout : BindGroupLayout.BindGroupLayout
        , environmentLayout : BindGroupLayout.BindGroupLayout
        , depthFormat : Texture.Format
        }
    -> Task WebGPU.Error ( Types.GlobalIlluminationResources, List ( Int, RenderPipeline ) )
createGlobalIlluminationResources givenDevice given =
    let
        layout label entries =
            BindGroupLayout.create givenDevice { label = "elm-3d-scene global illumination " ++ label, entries = entries }

        compute binding resource =
            { binding = binding, visibility = [ BindGroupLayout.Compute ], resource = resource }

        texture viewDimension =
            BindGroupLayout.Texture { sampleType = BindGroupLayout.FloatSample, viewDimension = viewDimension, multisampled = False }

        storageTexture format viewDimension =
            BindGroupLayout.StorageTexture { access = BindGroupLayout.WriteOnly, format = format, viewDimension = viewDimension }

        state =
            compute 88 (BindGroupLayout.Buffer { bufferType = BindGroupLayout.Storage, hasDynamicOffset = False, minBindingSize = 0 })

        voxelEntry binding resource =
            { binding = binding, visibility = [ BindGroupLayout.Fragment, BindGroupLayout.Compute ], resource = resource }

        layouts =
            Task.map5
                (\voxel inject trace update empty -> { voxel = voxel, inject = inject, trace = trace, update = update, empty = empty })
                (layout "voxels"
                    [ voxelEntry 90 (storageTexture Texture.Rgba8Unorm Texture.View2DArray)
                    , voxelEntry 91 (storageTexture Texture.Rgba8Unorm Texture.View2DArray)
                    , voxelEntry 92 (storageTexture Texture.Rgba16Float Texture.View2DArray)
                    , voxelEntry 93 (BindGroupLayout.Buffer { bufferType = BindGroupLayout.ReadOnlyStorage, hasDynamicOffset = False, minBindingSize = 0 })
                    ]
                )
                (layout "lighting voxels"
                    [ compute 80 (texture Texture.View2DArray)
                    , compute 81 (texture Texture.View2DArray)
                    , compute 82 (texture Texture.View2DArray)
                    , compute 83 (storageTexture Texture.Rgba16Float Texture.View2DArray)
                    , state
                    ]
                )
                (layout "tracing"
                    [ compute 81 (texture Texture.View2DArray)
                    , compute 84 (texture Texture.View2DArray)
                    , compute 85 (storageTexture Texture.Rgba16Float Texture.View2D)
                    , state
                    ]
                )
                (layout "probes"
                    [ compute 86 (texture Texture.View2D)
                    , compute 87 (storageTexture Texture.Rgba16Float Texture.View2DArray)
                    , state
                    ]
                )
                (layout "nothing" [])

        computePipeline groupLayouts entryPoint =
            PipelineLayout.create givenDevice { label = "elm-3d-scene " ++ entryPoint, bindGroupLayouts = groupLayouts }
                |> Task.andThen
                    (\pipelineLayout ->
                        ComputePipeline.create givenDevice
                            { label = "elm-3d-scene " ++ entryPoint
                            , layout = PipelineLayout.Explicit pipelineLayout
                            , compute = { shader = given.shader, entryPoint = entryPoint, constants = [] }
                            }
                    )
    in
    layouts
        |> Task.andThen
            (\created ->
                let
                    computeLayouts groupLayout =
                        [ given.sceneLayout, groupLayout, created.empty, given.environmentLayout ]

                    voxelPipelines =
                        PipelineLayout.create givenDevice
                            { label = "elm-3d-scene voxels"
                            , bindGroupLayouts = [ given.sceneLayout, given.drawLayout, given.textureLayout, created.voxel ]
                            }
                            |> Task.andThen
                                (\pipelineLayout ->
                                    voxelPipelineKeys
                                        |> List.map (createPipeline givenDevice given.depthFormat given.shader pipelineLayout)
                                        |> Task.sequence
                                )

                    computePipelines =
                        Task.map5 (\a b c d e -> { clear = a, advance = b, inject = c, trace = d, update = e })
                            (computePipeline [ given.sceneLayout, created.empty, created.empty, created.voxel ] "csGiClear")
                            (computePipeline (computeLayouts created.inject) "csGiAdvance")
                            (computePipeline (computeLayouts created.inject) "csGiInject")
                            (computePipeline (computeLayouts created.trace) "csGiTrace")
                            (computePipeline (computeLayouts created.update) "csGiUpdate")
                in
                Task.map4
                    (\pipelines givenVoxelPipelines stateBuffer empty ->
                        ( { voxelLayout = created.voxel
                          , injectLayout = created.inject
                          , traceLayout = created.trace
                          , updateLayout = created.update
                          , empty = empty
                          , clearPipeline = pipelines.clear
                          , advancePipeline = pipelines.advance
                          , injectPipeline = pipelines.inject
                          , tracePipeline = pipelines.trace
                          , updatePipeline = pipelines.update
                          , state = stateBuffer
                          }
                        , givenVoxelPipelines
                        )
                    )
                    computePipelines
                    voxelPipelines
                    (Buffer.create givenDevice
                        { label = "elm-3d-scene global illumination state"
                        , size = 16
                        , usage = [ Buffer.Storage ]
                        }
                    )
                    (BindGroup.create givenDevice { label = "elm-3d-scene nothing", layout = created.empty, entries = [] })
            )


{-| The pipelines, layouts and textures of water surfaces (see
`Types.WaterResources`).
-}
createWaterResources :
    WebGPU.Device
    ->
        { shader : Shader.Shader
        , sceneLayout : BindGroupLayout.BindGroupLayout
        , drawLayout : BindGroupLayout.BindGroupLayout
        , environmentLayout : BindGroupLayout.BindGroupLayout
        , depthFormat : Texture.Format
        }
    -> Task WebGPU.Error Types.WaterResources
createWaterResources givenDevice given =
    let
        layout label entries =
            BindGroupLayout.create givenDevice { label = "elm-3d-scene " ++ label, entries = entries }

        entry visibility binding resource =
            { binding = binding, visibility = visibility, resource = resource }

        compute =
            entry [ BindGroupLayout.Compute ]

        vertexAndFragment =
            entry [ BindGroupLayout.Vertex, BindGroupLayout.Fragment ]

        fragment =
            entry [ BindGroupLayout.Fragment ]

        arrayTexture sampleType =
            BindGroupLayout.Texture { sampleType = sampleType, viewDimension = Texture.View2DArray, multisampled = False }

        storageTexture format =
            BindGroupLayout.StorageTexture { access = BindGroupLayout.WriteOnly, format = format, viewDimension = Texture.View2DArray }

        waveEntries =
            [ compute 0 (BindGroupLayout.Buffer { bufferType = BindGroupLayout.Uniform, hasDynamicOffset = True, minBindingSize = 0 })
            , compute 1 (arrayTexture BindGroupLayout.UnfilterableFloatSample)
            , compute 2 (storageTexture Texture.Rgba32Float)
            , compute 3 (storageTexture Texture.Rgba16Float)
            , compute 4 (storageTexture Texture.Rgba16Float)
            ]

        drawEntries =
            [ vertexAndFragment 74 (arrayTexture BindGroupLayout.FloatSample)
            , fragment 75 (arrayTexture BindGroupLayout.FloatSample)
            , vertexAndFragment 76 (BindGroupLayout.Sampler BindGroupLayout.Filtering)
            , fragment 77 (BindGroupLayout.Texture { sampleType = BindGroupLayout.FloatSample, viewDimension = Texture.View2D, multisampled = False })
            ]

        -- made every frame, so nothing to start with
        waveTexture name format layers mipLevels usage =
            Command.lazyTexture givenDevice
                { key = "elm-3d-scene water " ++ name
                , texture =
                    { label = "elm-3d-scene water " ++ name
                    , size = { width = 256, height = 256, depthOrArrayLayers = layers }
                    , format = format
                    , dimension = Texture.D2
                    , mipLevelCount = mipLevels
                    , sampleCount = Texture.Samples1
                    , usage = usage
                    , viewFormats = []
                    }
                , initialize = \_ -> []
                }

        depthTest =
            RenderPipeline.depthTest given.depthFormat

        renderPipeline groupLayouts vertexEntryPoint fragmentEntryPoint sampleCount targets =
            PipelineLayout.create givenDevice { label = "elm-3d-scene " ++ fragmentEntryPoint, bindGroupLayouts = groupLayouts }
                |> Task.andThen
                    (\pipelineLayout ->
                        RenderPipeline.create givenDevice
                            { label = "elm-3d-scene " ++ fragmentEntryPoint
                            , layout = PipelineLayout.Explicit pipelineLayout
                            , vertex = { shader = given.shader, entryPoint = vertexEntryPoint, constants = [], buffers = [] }
                            , primitive =
                                { topology = RenderPipeline.TriangleList
                                , stripIndexFormat = Nothing
                                , frontFace = RenderPipeline.Ccw
                                , cullMode = RenderPipeline.CullNone
                                , unclippedDepth = False
                                }
                            , depthStencil = Just { depthTest | depthCompare = WebGPU.Greater }
                            , multisample = { sampleCount = sampleCount, mask = 0xFFFFFFFF, alphaToCoverageEnabled = False }
                            , fragment =
                                Just
                                    { shader = given.shader
                                    , entryPoint = fragmentEntryPoint
                                    , constants = []
                                    , targets = List.map (\format -> { format = format, blend = Nothing, writeMask = RenderPipeline.allChannels }) targets
                                    }
                            }
                    )

        waveShader =
            Shader.create givenDevice { label = "elm-3d-scene water waves", code = Shaders.waterWaveSource }
    in
    Task.map4
        (\waveLayout drawLayout motionLayout shader ->
            { waveLayout = waveLayout, drawLayout = drawLayout, motionLayout = motionLayout, waveShader = shader }
        )
        (layout "water waves" waveEntries)
        (layout "water" drawEntries)
        (createMotionLayout givenDevice)
        waveShader
        |> Task.andThen
            (\created ->
                let
                    wavePipeline entryPoint constants =
                        PipelineLayout.create givenDevice { label = "elm-3d-scene " ++ entryPoint, bindGroupLayouts = [ created.waveLayout ] }
                            |> Task.andThen
                                (\pipelineLayout ->
                                    ComputePipeline.create givenDevice
                                        { label = "elm-3d-scene " ++ entryPoint
                                        , layout = PipelineLayout.Explicit pipelineLayout
                                        , compute = { shader = created.waveShader, entryPoint = entryPoint, constants = constants }
                                        }
                                )

                    sceneTargets =
                        [ hdrFormat, toneMapWeightFormat ]

                    drawGroups =
                        [ given.sceneLayout, given.drawLayout, created.drawLayout, given.environmentLayout ]
                in
                Task.map5
                    (\( spectrumPipeline, rowsPipeline ) ( columnsPipeline, assemblePipeline ) ( pipeline, multisampledPipeline ) motionPipeline sampler ->
                        { waveLayout = created.waveLayout
                        , spectrumPipeline = spectrumPipeline
                        , rowsPipeline = rowsPipeline
                        , columnsPipeline = columnsPipeline
                        , assemblePipeline = assemblePipeline
                        , spectrum = waveTexture "spectrum" Texture.Rgba32Float 6 1 [ Texture.TextureBinding, Texture.StorageBinding ]
                        , transformed = waveTexture "transformed spectrum" Texture.Rgba32Float 6 1 [ Texture.TextureBinding, Texture.StorageBinding ]
                        , displacement = waveTexture "displacement" Texture.Rgba16Float 3 9 [ Texture.TextureBinding, Texture.StorageBinding, Texture.RenderAttachment ]
                        , slopes = waveTexture "slopes" Texture.Rgba16Float 3 9 [ Texture.TextureBinding, Texture.StorageBinding, Texture.RenderAttachment ]
                        , layout = created.drawLayout
                        , pipeline = pipeline
                        , multisampledPipeline = multisampledPipeline
                        , motionPipeline = motionPipeline
                        , sampler = sampler
                        }
                    )
                    (Task.map2 Tuple.pair (wavePipeline "csWaterSpectrum" []) (wavePipeline "csWaterFft" []))
                    (Task.map2 Tuple.pair (wavePipeline "csWaterFft" [ ( "fftColumns", 1 ) ]) (wavePipeline "csWaterAssemble" []))
                    (Task.map2 Tuple.pair
                        (renderPipeline drawGroups "vsWater" "fsWater" Texture.Samples1 sceneTargets)
                        (renderPipeline drawGroups "vsWater" "fsWater" Texture.Samples4 sceneTargets)
                    )
                    (renderPipeline [ given.sceneLayout, created.motionLayout, created.drawLayout ] "vsWaterMotion" "fsWaterMotion" Texture.Samples1 [ motionFormat ])
                    (Sampler.create givenDevice
                        { label = "elm-3d-scene water waves"
                        , addressModeU = Sampler.Repeat
                        , addressModeV = Sampler.Repeat
                        , addressModeW = Sampler.Repeat
                        , magFilter = Sampler.Linear
                        , minFilter = Sampler.Linear
                        , mipmapFilter = Sampler.Linear
                        , lodMinClamp = 0
                        , lodMaxClamp = 32
                        , compare = Nothing
                        , maxAnisotropy = 8
                        }
                    )
            )


{-| The clouds (see `clouds`), at half resolution: in-scattered light and
transmittance, and how far away they are.
-}
cloudFormat : Texture.Format
cloudFormat =
    Texture.Rgba16Float


cloudDistanceFormat : Texture.Format
cloudDistanceFormat =
    Texture.R32Float


{-| The froxels for volumetric light: in-scattered light and extinction, then
in-scattered light and transmittance.
-}
froxelFormat : Texture.Format
froxelFormat =
    Texture.Rgba16Float


{-| The layout of bind group 2 (a texture and sampler for each of the
`maxTextureSlots` slots, see `textureSlots`), a 1x1 white placeholder texture
bound for unused slots, and a bind group with only the placeholder for
untextured materials.
-}
createTextureResources :
    WebGPU.Device
    -> Task WebGPU.Error { layout : BindGroupLayout.BindGroupLayout, placeholder : Types.TextureData, placeholderMorph : Buffer.Buffer, noTextures : BindGroup.BindGroup }
createTextureResources givenDevice =
    let
        layoutEntries =
            List.range 0 (DrawMaterial.maxTextureSlots - 1)
                |> List.concatMap
                    (\index ->
                        [ { binding = 2 * index
                          , visibility = [ BindGroupLayout.Fragment ]
                          , resource =
                                BindGroupLayout.Texture
                                    { sampleType = BindGroupLayout.FloatSample
                                    , viewDimension = Texture.View2D
                                    , multisampled = False
                                    }
                          }
                        , { binding = 2 * index + 1
                          , visibility = [ BindGroupLayout.Fragment ]
                          , resource = BindGroupLayout.Sampler BindGroupLayout.Filtering
                          }
                        ]
                    )
                |> (\entries ->
                        entries
                            ++ List.map
                                (\binding ->
                                    { binding = binding
                                    , visibility = [ BindGroupLayout.Vertex ]
                                    , resource = BindGroupLayout.Buffer { bufferType = BindGroupLayout.ReadOnlyStorage, hasDynamicOffset = False, minBindingSize = 0 }
                                    }
                                )
                                [ morphBinding, skinBinding, colorsBinding ]
                   )

        size =
            { width = 1, height = 1, depthOrArrayLayers = 1 }
    in
    Task.map4
        (\layout texture sampler morphBuffer -> ( layout, texture, ( sampler, morphBuffer ) ))
        (BindGroupLayout.create givenDevice { label = "elm-3d-scene textures", entries = layoutEntries })
        (Texture.createWithData givenDevice
            { label = "elm-3d-scene placeholder texture"
            , size = size
            , format = Texture.Rgba8Unorm
            , dimension = Texture.D2
            , mipLevelCount = 1
            , sampleCount = Texture.Samples1
            , usage = [ Texture.TextureBinding ]
            , viewFormats = []
            }
            (Encode.encode (Encode.sequence (List.repeat 4 (Encode.unsignedInt8 255))))
        )
        (Sampler.create givenDevice Sampler.defaultInfo)
        (Buffer.createWithData givenDevice
            { label = "elm-3d-scene no morph targets", usage = [ Buffer.Storage ] }
            (Encode.encode (Encode.sequence (List.repeat 12 (Encode.float32 LE 0))))
        )
        |> Task.andThen
            (\( layout, texture, ( sampler, morphBuffer ) ) ->
                let
                    placeholder =
                        Types.textureData texture sampler
                in
                BindGroup.create givenDevice
                    { label = "elm-3d-scene no textures"
                    , layout = layout
                    , entries = textureEntries (placeholderEntriesFor placeholder) { morph = morphBuffer, skin = morphBuffer, colors = morphBuffer } DrawMaterial.empty
                    }
                    |> Task.map
                        (\noTextures ->
                            { layout = layout, placeholder = placeholder, placeholderMorph = morphBuffer, noTextures = noTextures }
                        )
            )


{-| Where morph targets are bound in bind group 2 (see `morphDeltas` in the
shaders).
-}
morphBinding : Int
morphBinding =
    16


{-| Where the joints and weights of skinned meshes are bound in bind group 2
(see `skinVertices` in the shaders).
-}
skinBinding : Int
skinBinding =
    17


{-| Where the colors of meshes with vertex colors are bound in bind group 2
(see `vertexColors` in the shaders).
-}
colorsBinding : Int
colorsBinding =
    18


{-| The entries of bind group 2: a draw's texture slots, the placeholder
texture in the unused ones, and the morph target, skin and vertex color
buffers.
-}
textureEntries : Array.Array (List BindGroup.Entry) -> { morph : Buffer.Buffer, skin : Buffer.Buffer, colors : Buffer.Buffer } -> Types.DrawMaterial -> List BindGroup.Entry
textureEntries placeholderEntries buffers material =
    { binding = morphBinding, resource = BindGroup.bufferRange { buffer = buffers.morph, offset = 0, size = Nothing } }
        :: { binding = skinBinding, resource = BindGroup.bufferRange { buffer = buffers.skin, offset = 0, size = Nothing } }
        :: { binding = colorsBinding, resource = BindGroup.bufferRange { buffer = buffers.colors, offset = 0, size = Nothing } }
        :: (Array.get (List.length material.slots) placeholderEntries |> Maybe.withDefault [])
        ++ material.slotEntries


{-| The entries filling the unused texture slots of bind group 2, after the
first n at index n.
-}
placeholderEntriesFor : Types.TextureData -> Array.Array (List BindGroup.Entry)
placeholderEntriesFor placeholder =
    Array.initialize (DrawMaterial.maxTextureSlots + 1)
        (\used ->
            DrawMaterial.slotEntries used
                (List.repeat (DrawMaterial.maxTextureSlots - used) (DrawMaterial.slotOf placeholder))
        )


{-| Bind group 2 for a draw: the shared placeholder-only bind group for
untextured draws without morph targets, or a lazily created (and cached) one
with the draw's textures and morph targets.
-}
textureBindGroup : Types.ContextData -> Draw -> BindGroup.BindGroup
textureBindGroup context draw =
    let
        geometry =
            Types.resolveGeometry context.builtIn draw.geometry

        morphBuffer =
            geometry |> Maybe.andThen .morph |> Maybe.map .buffer

        skinBuffer =
            geometry |> Maybe.andThen .skin

        colorsBuffer =
            geometry |> Maybe.andThen .colors
    in
    case ( draw.material.slots, ( morphBuffer, skinBuffer, colorsBuffer ) ) of
        ( [], ( Nothing, Nothing, Nothing ) ) ->
            context.noTextures

        _ ->
            BindGroup.lazy context.device
                { label = "elm-3d-scene textures"
                , layout = context.textureLayout
                , entries =
                    textureEntries context.placeholderEntries
                        { morph = Maybe.withDefault context.placeholderMorph morphBuffer
                        , skin = Maybe.withDefault context.placeholderMorph skinBuffer
                        , colors = Maybe.withDefault context.placeholderMorph colorsBuffer
                        }
                        draw.material
                }


{-| The device a [`Context`](#Context) was created with.
-}
device : Context -> WebGPU.Device
device (Types.Context context) =
    context.device


{-| Bytes of `Scene` in the shader that are actually read.
-}
sceneUniformSize : Int
sceneUniformSize =
    960


{-| Bytes of `Draw` in the shader that are actually read.
-}
drawUniformSize : Int
drawUniformSize =
    848


{-| Bytes of `Effects` in `Shaders.postSource`.
-}
postUniformSize : Int
postUniformSize =
    112


{-| Where the post-processing uniforms of `renderToTexture` views are, after
the scene's (at the minimum uniform buffer offset alignment): all zeros, for
no bloom or automatic exposure.
-}
viewPostOffset : Int
viewPostOffset =
    256


{-| Where the uniforms of the outlines are in the post-processing uniform
buffer (see `OUTLINES` in the post-processing shaders): how far to look for
outlined pixels, then each outline style's colors and width.
-}
outlineUniformOffset : Int
outlineUniformOffset =
    512


outlineUniformSize : Int
outlineUniformSize =
    16 + maxOutlineStyles * 48


{-| Different outlines in one frame (any more aren't drawn).
-}
maxOutlineStyles : Int
maxOutlineStyles =
    16


{-| How far around an outlined pixel outlines reach, in render target pixels.
-}
maxOutlineRadius : Int
maxOutlineRadius =
    32



-- PIPELINES


{-| What a draw call's vertices look like, which determines the vertex entry
point and primitive topology.
-}
type Shape
    = MeshTriangles
    | MeshLines
    | MeshLineStrip
    | QuadShape
    | TriangleShape
    | LineSegmentShape
    | PointShape
    | GlyphShape
    | ThickLineShape
      -- the back faces of clipped closed meshes, drawn again to fill in the
      -- cut surface (see `isCapped`)
    | ClippedMeshShape


allShapes : List Shape
allShapes =
    [ MeshTriangles, MeshLines, MeshLineStrip, QuadShape, TriangleShape, LineSegmentShape, PointShape, GlyphShape, ThickLineShape, ClippedMeshShape ]


shapeIndex : Shape -> Int
shapeIndex shape =
    case shape of
        MeshTriangles ->
            0

        MeshLines ->
            1

        MeshLineStrip ->
            2

        QuadShape ->
            3

        TriangleShape ->
            4

        LineSegmentShape ->
            5

        PointShape ->
            6

        GlyphShape ->
            7

        ThickLineShape ->
            8

        ClippedMeshShape ->
            9


isTriangleShape : Shape -> Bool
isTriangleShape shape =
    case shape of
        MeshTriangles ->
            True

        QuadShape ->
            True

        TriangleShape ->
            True

        ClippedMeshShape ->
            True

        _ ->
            False


{-| How a draw is rendered: normally (opaque and transmissive objects and
points, writing depth), late (sprites, text and thick lines, drawn back to
front after the opaque objects: blended, without alpha to coverage, which
would dither their edges, and without writing depth), accumulated into the order-independent transparency
targets (transparent objects, see `fsAccumulate` in the shaders), or into the
view space geometry texture in the depth prepass for screen space ambient
occlusion (opaque objects, see `fsGeometry`), or into the single pixel that
picking renders (every object, see `fsPick`), or into the motion vectors
(opaque and transmissive meshes, see `fsMotion`), or into the voxels of
global illumination (opaque meshes, see `fsVoxelize`), or into the outline
mask (outlined meshes, see `fsOutline`: where they're in front of the scene's
depth, or with `XRayOutlinePass` anywhere), or as decals (the back faces of
decal boxes, see `fsDecal`). Debug lines and points are drawn
on top of everything, ignoring depth (see `Draw.overlay`).
-}
type PassMode
    = DrawNormally
    | DrawLate
    | DrawOnTop
    | Accumulate
    | Prepass
    | PickPass
    | MotionPass
    | VoxelPass
    | OutlinePass
    | XRayOutlinePass
    | DecalPass


{-| Every pass mode but `VoxelPass`, whose pipelines are created with global
illumination (see `voxelPipelineKeys`).
-}
allPassModes : List PassMode
allPassModes =
    [ DrawNormally, DrawLate, DrawOnTop, Accumulate, Prepass, PickPass, MotionPass, OutlinePass, XRayOutlinePass, DecalPass ]


passModeIndex : PassMode -> Int
passModeIndex passMode =
    case passMode of
        DrawNormally ->
            0

        Accumulate ->
            1

        Prepass ->
            2

        PickPass ->
            3

        DrawLate ->
            4

        DrawOnTop ->
            5

        MotionPass ->
            6

        VoxelPass ->
            7

        OutlinePass ->
            8

        XRayOutlinePass ->
            9

        DecalPass ->
            10


allCullModes : List RenderPipeline.CullMode
allCullModes =
    [ RenderPipeline.CullNone, RenderPipeline.CullBack, RenderPipeline.CullFront ]


cullModeIndex : RenderPipeline.CullMode -> Int
cullModeIndex cullMode =
    case cullMode of
        RenderPipeline.CullNone ->
            0

        RenderPipeline.CullBack ->
            1

        RenderPipeline.CullFront ->
            2


{-| Which shadow map vertex shader to use.
-}
type ShadowShape
    = MeshShadowShape
    | TriangleShadowShape
    | QuadShadowShape
    | SphereShadowShape
    | CutoutQuadShadowShape
      -- sliced shadow geometry, leaving out what's clipped (see
      -- `fsShadowMapClipped`); cut out quads always check, and clipped spheres
      -- cast a mesh shadow instead
    | ClippedMeshShadowShape
    | ClippedTriangleShadowShape
    | ClippedQuadShadowShape


shadowShapeIndex : ShadowShape -> Int
shadowShapeIndex shadowShape =
    case shadowShape of
        MeshShadowShape ->
            0

        TriangleShadowShape ->
            1

        QuadShadowShape ->
            2

        SphereShadowShape ->
            3

        CutoutQuadShadowShape ->
            4

        ClippedMeshShadowShape ->
            5

        ClippedTriangleShadowShape ->
            6

        ClippedQuadShadowShape ->
            7


type PipelineKind
    = MeshPipeline { shape : Shape, passMode : PassMode, cullMode : RenderPipeline.CullMode }
    | ShadowMapPipeline ShadowShape
    | SkyboxPipeline


type alias PipelineKey =
    { kind : PipelineKind
    , multisampled : Bool
    }


{-| Every pipeline that can be used. Culling doesn't apply to lines and points,
and points, text and thick lines are only drawn in a single pass (and picked).
-}
allPipelineKeys : List PipelineKey
allPipelineKeys =
    let
        meshKinds =
            allShapes
                |> List.concatMap
                    (\shape ->
                        allPassModes
                            |> List.concatMap
                                (\passMode ->
                                    allCullModes
                                        |> List.map (\cullMode -> MeshPipeline { shape = shape, passMode = passMode, cullMode = cullMode })
                                )
                    )
                |> List.filter
                    (\kind ->
                        case kind of
                            MeshPipeline { shape, passMode, cullMode } ->
                                if shape == ClippedMeshShape then
                                    -- transparent and voxelized meshes are
                                    -- clipped without caps
                                    cullMode /= RenderPipeline.CullNone && List.member passMode cappedPassModes

                                else if shape == PointShape then
                                    (passMode == DrawNormally || passMode == DrawOnTop || passMode == PickPass) && cullMode == RenderPipeline.CullNone

                                else if shape == ThickLineShape then
                                    (passMode == DrawLate || passMode == DrawOnTop || passMode == PickPass) && cullMode == RenderPipeline.CullNone

                                else if shape == GlyphShape then
                                    (passMode == DrawLate || passMode == PickPass) && cullMode == RenderPipeline.CullNone

                                else if passMode == DrawOnTop then
                                    False

                                else if passMode == DecalPass then
                                    -- only the back faces of decal boxes
                                    shape == MeshTriangles && cullMode /= RenderPipeline.CullNone

                                else if passMode == DrawLate then
                                    -- sprites
                                    shape == QuadShape && cullMode == RenderPipeline.CullNone

                                else if passMode == PickPass || passMode == OutlinePass || passMode == XRayOutlinePass then
                                    isTriangleShape shape

                                else if passMode == Accumulate then
                                    -- both sides of transparent surfaces show
                                    cullMode == RenderPipeline.CullNone

                                else if passMode == Prepass then
                                    isTriangleShape shape

                                else if passMode == MotionPass then
                                    -- see `vsMotionMesh` and friends
                                    shape == MeshTriangles || shape == QuadShape || shape == TriangleShape

                                else
                                    isTriangleShape shape || cullMode == RenderPipeline.CullNone

                            _ ->
                                True
                    )
    in
    (meshKinds ++ [ SkyboxPipeline ])
        |> List.concatMap (\kind -> [ { kind = kind, multisampled = False }, { kind = kind, multisampled = True } ])
        -- the depth prepass and picking are never multisampled
        |> List.filter (\key -> not (key.multisampled && isSingleSampled key.kind))


{-| The passes in which clipped closed meshes are capped (see `isCapped`).
-}
cappedPassModes : List PassMode
cappedPassModes =
    [ DrawNormally, Prepass, PickPass, MotionPass, OutlinePass, XRayOutlinePass ]


{-| The pipelines of the voxel passes of global illumination (see
`createGlobalIlluminationResources`).
-}
voxelPipelineKeys : List PipelineKey
voxelPipelineKeys =
    [ MeshTriangles, QuadShape, TriangleShape ]
        |> List.map (\shape -> { kind = MeshPipeline { shape = shape, passMode = VoxelPass, cullMode = RenderPipeline.CullNone }, multisampled = False })


isBatchOrPointShape : Shape -> Bool
isBatchOrPointShape shape =
    shape == PointShape || shape == GlyphShape || shape == ThickLineShape


isSingleSampled : PipelineKind -> Bool
isSingleSampled kind =
    case kind of
        MeshPipeline { passMode } ->
            passMode == Prepass || passMode == PickPass || passMode == MotionPass || passMode == VoxelPass

        _ ->
            False


pipelineIndex : PipelineKey -> Int
pipelineIndex key =
    let
        multisampledIndex =
            if key.multisampled then
                1

            else
                0

        kindIndex =
            case key.kind of
                MeshPipeline { shape, passMode, cullMode } ->
                    (shapeIndex shape * 12 + passModeIndex passMode) * 3 + cullModeIndex cullMode

                ShadowMapPipeline shadowShape ->
                    1000 + shadowShapeIndex shadowShape

                SkyboxPipeline ->
                    3000
    in
    kindIndex * 2 + multisampledIndex


{-| Look up the pipeline for a mesh draw, ignoring culling for lines and points.
-}
meshPipeline : Types.ContextData -> Bool -> Shape -> PassMode -> RenderPipeline.CullMode -> Maybe RenderPipeline
meshPipeline context multisampled shape passMode cullMode =
    Dict.get
        (pipelineIndex
            { kind =
                MeshPipeline
                    { shape = shape
                    , passMode = passMode
                    , cullMode =
                        if isTriangleShape shape && passMode /= Accumulate then
                            cullMode

                        else
                            RenderPipeline.CullNone
                    }
            , multisampled = multisampled
            }
        )
        context.pipelines


lookupPipeline : Types.ContextData -> Bool -> PipelineKind -> Maybe RenderPipeline
lookupPipeline context multisampled kind =
    Dict.get (pipelineIndex { kind = kind, multisampled = multisampled }) context.pipelines


{-| Scenes render into a 16 bit float texture in linear color, which the post
-processing pass then tone maps into the canvas.
-}
hdrFormat : Texture.Format
hdrFormat =
    Texture.Rgba16Float


{-| How much each pixel should be tone mapped, see `Shaders`.
-}
toneMapWeightFormat : Texture.Format
toneMapWeightFormat =
    Texture.R8Unorm


{-| Order-independent transparency targets, see `fsAccumulate` in the shaders.
-}
accumulatedFormat : Texture.Format
accumulatedFormat =
    Texture.Rgba16Float


revealageFormat : Texture.Format
revealageFormat =
    Texture.R8Unorm


accumulatedToneMapWeightFormat : Texture.Format
accumulatedToneMapWeightFormat =
    Texture.R16Float


{-| Which outline style covers each pixel, whether it's visible there, and
how much of the pixel it covers, all times the coverage (see `outlineCommands`).
-}
outlineMaskFormat : Texture.Format
outlineMaskFormat =
    Texture.Rgba16Float


{-| Screen space reflections, see `fsScreenReflections`: reflected light and
how much to trust it.
-}
reflectionFormat : Texture.Format
reflectionFormat =
    Texture.Rgba16Float


{-| Where the uniforms of screen space reflections (`ScreenReflections` in the
post-processing shaders) are in the post-processing uniform buffer.
-}
reflectionUniformOffset : Int
reflectionUniformOffset =
    1536


reflectionUniformSize : Int
reflectionUniformSize =
    80


{-| View space normal and depth from the depth prepass, see `fsGeometry`: 32
bit floats, for depth precision.
-}
geometryFormat : Texture.Format
geometryFormat =
    Texture.Rgba32Float


ambientOcclusionFormat : Texture.Format
ambientOcclusionFormat =
    Texture.R8Unorm


{-| Motion vectors, see `fsMotion`: how far each pixel moved since the last
frame, in texture coordinates.
-}
motionFormat : Texture.Format
motionFormat =
    Texture.Rg16Float


{-| What picking renders, see `fsPick`: the world position that was hit, and
the pick id and instance index of what was hit.
-}
pickPositionFormat : Texture.Format
pickPositionFormat =
    Texture.Rgba32Float


pickIdsFormat : Texture.Format
pickIdsFormat =
    Texture.Rg32Uint


vertexLayout : RenderPipeline.VertexBufferLayout
vertexLayout =
    { arrayStride = 56
    , stepMode = RenderPipeline.PerVertex
    , attributes =
        [ { format = RenderPipeline.Float32x3, offset = 0, shaderLocation = 0 }
        , { format = RenderPipeline.Float32x3, offset = 12, shaderLocation = 1 }
        , { format = RenderPipeline.Float32x2, offset = 24, shaderLocation = 2 }
        , { format = RenderPipeline.Float32x4, offset = 32, shaderLocation = 3 }
        , { format = RenderPipeline.Float32x2, offset = 48, shaderLocation = 4 }
        ]
    }


{-| Pipelines shared by every particle system (see `Shaders.particleSource`
and `Scene3d.BitonicSort`).
-}
createParticleResources : Types.ContextData -> Task WebGPU.Error Types.ParticleResources
createParticleResources context =
    let
        givenDevice =
            context.device

        storageEntry binding visibility =
            { binding = binding
            , visibility = visibility
            , resource = BindGroupLayout.Buffer { bufferType = BindGroupLayout.ReadOnlyStorage, hasDynamicOffset = False, minBindingSize = 0 }
            }

        renderLayout multisampled =
            BindGroupLayout.create givenDevice
                { label = "elm-3d-scene particles"
                , entries =
                    [ storageEntry 20 [ BindGroupLayout.Vertex ]
                    , storageEntry 21 [ BindGroupLayout.Vertex ]
                    , storageEntry 22 [ BindGroupLayout.Vertex, BindGroupLayout.Fragment ]
                    , { binding = 23
                      , visibility = [ BindGroupLayout.Fragment ]
                      , resource = BindGroupLayout.Texture { sampleType = BindGroupLayout.DepthSample, viewDimension = Texture.View2D, multisampled = multisampled }
                      }
                    ]
                }

        renderPipeline multisampled layout empty =
            Task.map2 Tuple.pair
                (PipelineLayout.create givenDevice
                    { label = "elm-3d-scene particles"
                    , bindGroupLayouts = [ context.sceneLayout, layout, empty, context.environment.layout ]
                    }
                )
                (Shader.create givenDevice
                    { label = "elm-3d-scene particles"
                    , code =
                        Shaders.particleSource (context.globalIllumination /= Nothing)
                            (supportsReflectionProbes context.device)
                            (if multisampled then
                                "texture_depth_multisampled_2d"

                             else
                                "texture_depth_2d"
                            )
                    }
                )
                |> Task.andThen
                    (\( pipelineLayout, shader ) ->
                        RenderPipeline.create givenDevice
                            { label = "elm-3d-scene particles"
                            , layout = PipelineLayout.Explicit pipelineLayout
                            , vertex = { shader = shader, entryPoint = "vsParticle", constants = [], buffers = [] }
                            , primitive =
                                { topology = RenderPipeline.TriangleStrip
                                , stripIndexFormat = Nothing
                                , frontFace = RenderPipeline.Ccw
                                , cullMode = RenderPipeline.CullNone
                                , unclippedDepth = False
                                }
                            , depthStencil =
                                let
                                    depthTest =
                                        RenderPipeline.depthTest context.depthFormat
                                in
                                Just { depthTest | depthCompare = WebGPU.Greater, depthWriteEnabled = False }
                            , multisample =
                                { sampleCount =
                                    if multisampled then
                                        Texture.Samples4

                                    else
                                        Texture.Samples1
                                , mask = 0xFFFFFFFF
                                , alphaToCoverageEnabled = False
                                }
                            , fragment =
                                Just
                                    { shader = shader
                                    , entryPoint = "fsParticle"
                                    , constants = []
                                    , targets =
                                        [ { format = hdrFormat, blend = Just RenderPipeline.premultipliedAlphaBlending, writeMask = RenderPipeline.allChannels }
                                        , { format = toneMapWeightFormat, blend = Just RenderPipeline.premultipliedAlphaBlending, writeMask = RenderPipeline.allChannels }
                                        ]
                                    }
                            }
                    )

        sortPipeline =
            Task.map2 Tuple.pair
                (BindGroupLayout.create givenDevice
                    { label = "elm-3d-scene bitonic sort"
                    , entries =
                        [ { binding = 0
                          , visibility = [ BindGroupLayout.Compute ]
                          , resource = BindGroupLayout.Buffer { bufferType = BindGroupLayout.Uniform, hasDynamicOffset = True, minBindingSize = 8 }
                          }
                        , { binding = 1
                          , visibility = [ BindGroupLayout.Compute ]
                          , resource = BindGroupLayout.Buffer { bufferType = BindGroupLayout.Storage, hasDynamicOffset = False, minBindingSize = 0 }
                          }
                        , { binding = 2
                          , visibility = [ BindGroupLayout.Compute ]
                          , resource = BindGroupLayout.Buffer { bufferType = BindGroupLayout.Storage, hasDynamicOffset = False, minBindingSize = 0 }
                          }
                        ]
                    }
                    |> Task.andThen (\layout -> PipelineLayout.create givenDevice { label = "elm-3d-scene bitonic sort", bindGroupLayouts = [ layout ] })
                )
                (Shader.create givenDevice { label = "elm-3d-scene bitonic sort", code = BitonicSort.source })
                |> Task.andThen
                    (\( layout, shader ) ->
                        ComputePipeline.create givenDevice
                            { label = "elm-3d-scene bitonic sort"
                            , layout = PipelineLayout.Explicit layout
                            , compute = { shader = shader, entryPoint = "main", constants = [] }
                            }
                    )
    in
    Task.map3 (\a b c -> ( a, b, c ))
        (renderLayout False)
        (renderLayout True)
        (BindGroupLayout.create givenDevice { label = "elm-3d-scene nothing", entries = [] })
        |> Task.andThen
            (\( layout, multisampledLayout, emptyLayout ) ->
                Task.map5
                    (\givenRenderPipeline multisampledRenderPipeline givenSortPipeline sortSteps emptyBindGroup ->
                        { renderPipeline = givenRenderPipeline
                        , multisampledRenderPipeline = multisampledRenderPipeline
                        , renderLayout = layout
                        , multisampledRenderLayout = multisampledLayout
                        , emptyBindGroup = emptyBindGroup
                        , sortPipeline = givenSortPipeline
                        , sortSteps = sortSteps
                        }
                    )
                    (renderPipeline False layout emptyLayout)
                    (renderPipeline True multisampledLayout emptyLayout)
                    sortPipeline
                    (Buffer.createWithData givenDevice { label = "elm-3d-scene bitonic sort steps", usage = [ Buffer.Uniform ] } BitonicSort.stepsBytes)
                    (BindGroup.create givenDevice { label = "elm-3d-scene nothing", layout = emptyLayout, entries = [] })
            )


{-| Depth is reversed (1 at the near plane, 0 at the far plane), so depth
comparisons are the opposite of the original's: nearer is `Greater`.
-}
createPipeline : WebGPU.Device -> Texture.Format -> Shader.Shader -> PipelineLayout.PipelineLayout -> PipelineKey -> Task WebGPU.Error ( Int, RenderPipeline )
createPipeline givenDevice depthFormat shader layout key =
    let
        depthTest =
            RenderPipeline.depthTest depthFormat

        sceneTargets blend =
            [ { format = hdrFormat, blend = blend, writeMask = RenderPipeline.allChannels }
            , { format = toneMapWeightFormat, blend = blend, writeMask = RenderPipeline.allChannels }
            ]

        settings =
            case key.kind of
                MeshPipeline { shape, passMode, cullMode } ->
                    let
                        ( entryPoint, topology ) =
                            case shape of
                                MeshTriangles ->
                                    ( "vsMesh", RenderPipeline.TriangleList )

                                MeshLines ->
                                    ( "vsMesh", RenderPipeline.LineList )

                                MeshLineStrip ->
                                    ( "vsMesh", RenderPipeline.LineStrip )

                                QuadShape ->
                                    ( "vsQuad", RenderPipeline.TriangleList )

                                TriangleShape ->
                                    ( "vsTriangle", RenderPipeline.TriangleList )

                                LineSegmentShape ->
                                    ( "vsLineSegment", RenderPipeline.LineList )

                                PointShape ->
                                    -- a square per point, see `vsPoint`
                                    ( "vsPoint", RenderPipeline.TriangleStrip )

                                GlyphShape ->
                                    -- a quad per glyph, see `vsGlyph`
                                    ( "vsGlyph", RenderPipeline.TriangleStrip )

                                ThickLineShape ->
                                    -- a quad per line segment, see `vsThickLine`
                                    ( "vsThickLine", RenderPipeline.TriangleStrip )

                                ClippedMeshShape ->
                                    ( "vsMesh", RenderPipeline.TriangleList )

                        ( fragmentEntryPoint, buffers ) =
                            case shape of
                                PointShape ->
                                    ( "fsPoint", [ { vertexLayout | stepMode = RenderPipeline.PerInstance } ] )

                                GlyphShape ->
                                    ( "fsGlyph", [] )

                                ThickLineShape ->
                                    ( "fsThickLine", [] )

                                ClippedMeshShape ->
                                    ( "fsMainClipped", [ vertexLayout ] )

                                _ ->
                                    ( "fsMain", [ vertexLayout ] )

                        blended =
                            Just RenderPipeline.premultipliedAlphaBlending

                        additive =
                            Just
                                { color = { operation = RenderPipeline.Add, srcFactor = RenderPipeline.FactorOne, dstFactor = RenderPipeline.FactorOne }
                                , alpha = { operation = RenderPipeline.Add, srcFactor = RenderPipeline.FactorOne, dstFactor = RenderPipeline.FactorOne }
                                }

                        -- Into the outline mask, keeping the scene's depth: 1s
                        -- times the blend constant, which is the outline's
                        -- style and whether it's visible (see `outlineCommands`)
                        outlineSettings depthCompare =
                            { entryPoint = entryPoint
                            , buffers = buffers
                            , topology = topology
                            , cullMode = cullMode
                            , depthStencil = { depthTest | depthCompare = depthCompare, depthWriteEnabled = False }
                            , fragmentEntryPoint =
                                if shape == ClippedMeshShape then
                                    "fsOutlineClipped"

                                else
                                    "fsOutline"
                            , targets =
                                [ { format = outlineMaskFormat
                                  , blend =
                                        Just
                                            { color = { operation = RenderPipeline.Add, srcFactor = RenderPipeline.Constant, dstFactor = RenderPipeline.FactorZero }
                                            , alpha = { operation = RenderPipeline.Add, srcFactor = RenderPipeline.Constant, dstFactor = RenderPipeline.FactorZero }
                                            }
                                  , writeMask = RenderPipeline.allChannels
                                  }
                                ]
                            , alphaToCoverage = False
                            }

                        -- multiply by one minus the source
                        revealing =
                            Just
                                { color = { operation = RenderPipeline.Add, srcFactor = RenderPipeline.FactorZero, dstFactor = RenderPipeline.OneMinusSrc }
                                , alpha = { operation = RenderPipeline.Add, srcFactor = RenderPipeline.FactorZero, dstFactor = RenderPipeline.OneMinusSrc }
                                }
                    in
                    case passMode of
                        DrawNormally ->
                            { entryPoint = entryPoint
                            , buffers = buffers
                            , topology = topology
                            , cullMode = cullMode
                            , depthStencil = { depthTest | depthCompare = WebGPU.Greater }
                            , fragmentEntryPoint = fragmentEntryPoint
                            , targets = sceneTargets blended
                            , alphaToCoverage = True
                            }

                        DrawLate ->
                            { entryPoint = entryPoint
                            , buffers = buffers
                            , topology = topology
                            , cullMode = RenderPipeline.CullNone
                            , depthStencil = { depthTest | depthCompare = WebGPU.Greater, depthWriteEnabled = False }
                            , fragmentEntryPoint = fragmentEntryPoint
                            , targets = sceneTargets blended
                            , alphaToCoverage = False
                            }

                        DrawOnTop ->
                            { entryPoint = entryPoint
                            , buffers = buffers
                            , topology = topology
                            , cullMode = RenderPipeline.CullNone
                            , depthStencil = { depthTest | depthCompare = WebGPU.Always, depthWriteEnabled = False }
                            , fragmentEntryPoint = fragmentEntryPoint
                            , targets = sceneTargets blended
                            , alphaToCoverage = False
                            }

                        Accumulate ->
                            { entryPoint = entryPoint
                            , buffers = buffers
                            , topology = topology
                            , cullMode = RenderPipeline.CullNone
                            , depthStencil = { depthTest | depthCompare = WebGPU.Greater, depthWriteEnabled = False }
                            , fragmentEntryPoint = "fsAccumulate"
                            , targets =
                                [ { format = accumulatedFormat, blend = additive, writeMask = RenderPipeline.allChannels }
                                , { format = revealageFormat, blend = revealing, writeMask = RenderPipeline.allChannels }
                                , { format = accumulatedToneMapWeightFormat, blend = additive, writeMask = RenderPipeline.allChannels }
                                ]
                            , alphaToCoverage = False
                            }

                        PickPass ->
                            { entryPoint = entryPoint
                            , buffers = buffers
                            , topology = topology
                            , cullMode = cullMode
                            , depthStencil = { depthTest | depthCompare = WebGPU.Greater }
                            , fragmentEntryPoint =
                                case shape of
                                    PointShape ->
                                        "fsPickPoint"

                                    GlyphShape ->
                                        "fsPickGlyph"

                                    ThickLineShape ->
                                        "fsPickLine"

                                    ClippedMeshShape ->
                                        "fsPickClipped"

                                    _ ->
                                        "fsPick"
                            , targets =
                                [ { format = pickPositionFormat, blend = Nothing, writeMask = RenderPipeline.allChannels }
                                , { format = pickIdsFormat, blend = Nothing, writeMask = RenderPipeline.allChannels }
                                ]
                            , alphaToCoverage = False
                            }

                        Prepass ->
                            { entryPoint = entryPoint
                            , buffers = buffers
                            , topology = topology
                            , cullMode = cullMode
                            , depthStencil = { depthTest | depthCompare = WebGPU.Greater }
                            , fragmentEntryPoint =
                                if shape == ClippedMeshShape then
                                    "fsGeometryClipped"

                                else
                                    "fsGeometry"
                            , targets = [ { format = geometryFormat, blend = Nothing, writeMask = RenderPipeline.allChannels } ]
                            , alphaToCoverage = False
                            }

                        MotionPass ->
                            { entryPoint =
                                case shape of
                                    QuadShape ->
                                        "vsMotionQuad"

                                    TriangleShape ->
                                        "vsMotionTriangle"

                                    _ ->
                                        "vsMotionMesh"
                            , buffers = buffers
                            , topology = topology
                            , cullMode = cullMode
                            , depthStencil = { depthTest | depthCompare = WebGPU.Greater }
                            , fragmentEntryPoint =
                                if shape == ClippedMeshShape then
                                    "fsMotionClipped"

                                else
                                    "fsMotion"
                            , targets = [ { format = motionFormat, blend = Nothing, writeMask = RenderPipeline.allChannels } ]
                            , alphaToCoverage = False
                            }

                        DecalPass ->
                            -- covering the surfaces inside the box, whatever
                            -- the depth (see `fsDecal`)
                            { entryPoint = entryPoint
                            , buffers = buffers
                            , topology = topology
                            , cullMode = cullMode
                            , depthStencil = { depthTest | depthCompare = WebGPU.Always, depthWriteEnabled = False }
                            , fragmentEntryPoint = "fsDecal"
                            , targets = sceneTargets blended
                            , alphaToCoverage = False
                            }

                        OutlinePass ->
                            outlineSettings WebGPU.GreaterEqual

                        XRayOutlinePass ->
                            outlineSettings WebGPU.Always

                        VoxelPass ->
                            -- writes into the voxels, with a depth buffer
                            -- only because a render pass needs something to
                            -- render into
                            { entryPoint = entryPoint
                            , buffers = buffers
                            , topology = topology
                            , cullMode = RenderPipeline.CullNone
                            , depthStencil = { depthTest | depthCompare = WebGPU.Always, depthWriteEnabled = False }
                            , fragmentEntryPoint = "fsVoxelize"
                            , targets = []
                            , alphaToCoverage = False
                            }

                ShadowMapPipeline _ ->
                    -- created by `createShadowMapPipeline` instead
                    { entryPoint = ""
                    , buffers = []
                    , topology = RenderPipeline.TriangleList
                    , cullMode = RenderPipeline.CullNone
                    , depthStencil = depthTest
                    , fragmentEntryPoint = ""
                    , targets = []
                    , alphaToCoverage = False
                    }

                SkyboxPipeline ->
                    { entryPoint = "vsSkybox"
                    , buffers = []
                    , topology = RenderPipeline.TriangleList
                    , cullMode = RenderPipeline.CullNone
                    , depthStencil = { depthTest | depthCompare = WebGPU.Always, depthWriteEnabled = False }
                    , fragmentEntryPoint = "fsSkybox"
                    , targets = sceneTargets Nothing
                    , alphaToCoverage = False
                    }
    in
    RenderPipeline.create givenDevice
        { label = "elm-3d-scene"
        , layout = PipelineLayout.Explicit layout
        , vertex = { shader = shader, entryPoint = settings.entryPoint, constants = [], buffers = settings.buffers }
        , primitive =
            { topology = settings.topology
            , stripIndexFormat = Nothing
            , frontFace = RenderPipeline.Ccw
            , cullMode = settings.cullMode
            , unclippedDepth = False
            }
        , depthStencil = Just settings.depthStencil
        , multisample =
            { sampleCount =
                if key.multisampled then
                    Texture.Samples4

                else
                    Texture.Samples1
            , mask = 0xFFFFFFFF
            , alphaToCoverageEnabled = key.multisampled && settings.alphaToCoverage
            }
        , fragment =
            Just
                { shader = shader
                , entryPoint = settings.fragmentEntryPoint
                , constants = []
                , targets = settings.targets
                }
        }
        |> Task.map (Tuple.pair (pipelineIndex key))


{-| Render shadow geometry into a shadow map layer: depth only, with standard
(not reversed) depth and the view index as the instance index. Shadow acne is
avoided by offsetting lookups along the surface normal (see `shadowFactor` in
the shaders) rather than by a slope scaled depth bias, which pushes the depth of
faces seen edge-on so far back that light leaks through.
-}
createShadowMapPipeline : WebGPU.Device -> Shader.Shader -> PipelineLayout.PipelineLayout -> ShadowShape -> Task WebGPU.Error ( Int, RenderPipeline )
createShadowMapPipeline givenDevice shader layout shadowShape =
    let
        entryPoint =
            case shadowShape of
                MeshShadowShape ->
                    "vsShadowMapMesh"

                TriangleShadowShape ->
                    "vsShadowMapTriangle"

                QuadShadowShape ->
                    "vsShadowMapQuad"

                SphereShadowShape ->
                    "vsShadowMapSphere"

                CutoutQuadShadowShape ->
                    "vsShadowMapCutoutQuad"

                ClippedMeshShadowShape ->
                    "vsShadowMapMeshClipped"

                ClippedTriangleShadowShape ->
                    "vsShadowMapPositionsClipped"

                ClippedQuadShadowShape ->
                    "vsShadowMapPositionsClipped"

        depthTest =
            RenderPipeline.depthTest shadowMapFormat
    in
    RenderPipeline.create givenDevice
        { label = "elm-3d-scene shadow map"
        , layout = PipelineLayout.Explicit layout
        , vertex = { shader = shader, entryPoint = entryPoint, constants = [], buffers = [ vertexLayout ] }
        , primitive =
            { topology = RenderPipeline.TriangleList
            , stripIndexFormat = Nothing
            , frontFace = RenderPipeline.Ccw
            , cullMode = RenderPipeline.CullNone
            , unclippedDepth = False
            }
        , depthStencil =
            Just
                { depthTest
                    | depthCompare = WebGPU.Less
                    , depthBias = 2
                }
        , multisample = { sampleCount = Texture.Samples1, mask = 0xFFFFFFFF, alphaToCoverageEnabled = False }
        , fragment =
            case shadowShape of
                CutoutQuadShadowShape ->
                    -- leaves out see-through parts, see `fsShadowMapCutout`
                    Just { shader = shader, entryPoint = "fsShadowMapCutout", constants = [], targets = [] }

                ClippedMeshShadowShape ->
                    Just { shader = shader, entryPoint = "fsShadowMapClipped", constants = [], targets = [] }

                ClippedTriangleShadowShape ->
                    Just { shader = shader, entryPoint = "fsShadowMapClipped", constants = [], targets = [] }

                ClippedQuadShadowShape ->
                    Just { shader = shader, entryPoint = "fsShadowMapClipped", constants = [], targets = [] }

                _ ->
                    Nothing
        }
        |> Task.map (Tuple.pair (pipelineIndex { kind = ShadowMapPipeline shadowShape, multisampled = False }))


shadowMapFormat : Texture.Format
shadowMapFormat =
    Texture.Depth32Float


{-| A pipeline drawing a triangle that covers the whole render target, for the
passes in `Shaders.postSource`.
-}
fullScreenPipeline : WebGPU.Device -> Shader.Shader -> PipelineLayout.Mode -> String -> List RenderPipeline.ColorTargetState -> Task WebGPU.Error RenderPipeline
fullScreenPipeline givenDevice shader layout entryPoint targets =
    RenderPipeline.create givenDevice
        { label = "elm-3d-scene " ++ entryPoint
        , layout = layout
        , vertex = { shader = shader, entryPoint = "vsPost", constants = [], buffers = [] }
        , primitive =
            { topology = RenderPipeline.TriangleList
            , stripIndexFormat = Nothing
            , frontFace = RenderPipeline.Ccw
            , cullMode = RenderPipeline.CullNone
            , unclippedDepth = False
            }
        , depthStencil = Nothing
        , multisample = { sampleCount = Texture.Samples1, mask = 0xFFFFFFFF, alphaToCoverageEnabled = False }
        , fragment =
            Just
                { shader = shader
                , entryPoint = entryPoint
                , constants = []
                , targets = targets
                }
        }


createEffectResources :
    WebGPU.Device
    -> Shader.Shader
    ->
        { ambientOcclusionLayout : BindGroupLayout.BindGroupLayout
        , blurLayout : BindGroupLayout.BindGroupLayout
        , histogramBuffer : Buffer.Buffer
        , exposureBuffer : Buffer.Buffer
        , linearSampler : Sampler.Sampler
        }
    -> Task WebGPU.Error Types.EffectResources
createEffectResources givenDevice shader given =
    let
        target format blend =
            { format = format, blend = blend, writeMask = RenderPipeline.allChannels }

        additive =
            Just
                { color = { operation = RenderPipeline.Add, srcFactor = RenderPipeline.FactorOne, dstFactor = RenderPipeline.FactorOne }
                , alpha = { operation = RenderPipeline.Add, srcFactor = RenderPipeline.FactorOne, dstFactor = RenderPipeline.FactorOne }
                }

        explicitPipeline layout entryPoint targets =
            PipelineLayout.create givenDevice { label = "elm-3d-scene " ++ entryPoint, bindGroupLayouts = [ layout ] }
                |> Task.andThen (\pipelineLayout -> fullScreenPipeline givenDevice shader (PipelineLayout.Explicit pipelineLayout) entryPoint targets)

        autoPipeline entryPoint targets =
            fullScreenPipeline givenDevice shader PipelineLayout.Auto entryPoint targets

        computePipeline entryPoint =
            ComputePipeline.create givenDevice
                { label = "elm-3d-scene " ++ entryPoint
                , layout = PipelineLayout.Auto
                , compute = { shader = shader, entryPoint = entryPoint, constants = [] }
                }

        ambientOcclusionPipelines =
            Task.map3 (\a b c -> ( a, b, c ))
                (explicitPipeline given.ambientOcclusionLayout "fsAmbientOcclusion" [ target ambientOcclusionFormat Nothing ])
                (explicitPipeline given.blurLayout "fsBlurHorizontal" [ target ambientOcclusionFormat Nothing ])
                (explicitPipeline given.blurLayout "fsBlurVertical" [ target ambientOcclusionFormat Nothing ])

        bloomPipelines =
            Task.map3 (\a b c -> ( a, b, c ))
                (autoPipeline "fsBloomDownsampleFirst" [ target hdrFormat Nothing ])
                (autoPipeline "fsBloomDownsample" [ target hdrFormat Nothing ])
                (autoPipeline "fsBloomUpsample" [ target hdrFormat additive ])

        exposureAndDepthOfFieldPipelines =
            Task.map3 (\a b c -> ( a, b, c ))
                (computePipeline "csHistogram")
                (computePipeline "csAverage")
                (explicitPipeline given.blurLayout "fsDepthOfField" [ target hdrFormat Nothing ])
    in
    Task.map5
        (\( ambientOcclusionPipeline, blurHorizontal, blurVertical ) ( compositePipeline, ( transmissionCopy, transmissionCopyMultisampled ), screenReflections ) ( downsampleFirst, downsample, upsample ) ( histogram, average, depthOfFieldBlur ) ( outlineSpread, outlineComposite, outlineCompositeTemporal ) ->
            { ambientOcclusionPipeline = ambientOcclusionPipeline
            , ambientOcclusionLayout = given.ambientOcclusionLayout
            , blurHorizontalPipeline = blurHorizontal
            , blurVerticalPipeline = blurVertical
            , blurLayout = given.blurLayout
            , compositePipeline = compositePipeline
            , transmissionCopyPipeline = transmissionCopy
            , transmissionCopyMultisampledPipeline = transmissionCopyMultisampled
            , bloomDownsampleFirstPipeline = downsampleFirst
            , bloomDownsamplePipeline = downsample
            , bloomUpsamplePipeline = upsample
            , histogramPipeline = histogram
            , averagePipeline = average
            , depthOfFieldPipeline = depthOfFieldBlur
            , outlineSpreadPipeline = outlineSpread
            , outlineCompositePipeline = outlineComposite
            , outlineCompositeTemporalPipeline = outlineCompositeTemporal
            , screenReflectionsPipeline = screenReflections
            , histogramBuffer = given.histogramBuffer
            , exposureBuffer = given.exposureBuffer
            , linearSampler = given.linearSampler
            }
        )
        ambientOcclusionPipelines
        (Task.map3 (\a b c -> ( a, b, c ))
            (autoPipeline "fsComposite"
                [ target hdrFormat (Just RenderPipeline.premultipliedAlphaBlending)
                , target toneMapWeightFormat (Just RenderPipeline.premultipliedAlphaBlending)
                ]
            )
            (Task.map2 Tuple.pair
                (autoPipeline "fsTransmissionCopy" [ target hdrFormat Nothing ])
                (autoPipeline "fsTransmissionCopyMultisampled" [ target hdrFormat Nothing ])
            )
            (autoPipeline "fsScreenReflections" [ target reflectionFormat Nothing ])
        )
        bloomPipelines
        exposureAndDepthOfFieldPipelines
        (Task.map3 (\a b c -> ( a, b, c ))
            (autoPipeline "fsOutlineSpread" [ target outlineMaskFormat Nothing ])
            (autoPipeline "fsOutlineComposite"
                [ target hdrFormat (Just RenderPipeline.premultipliedAlphaBlending)
                , target toneMapWeightFormat (Just RenderPipeline.premultipliedAlphaBlending)
                ]
            )
            -- after temporal antialiasing
            (autoPipeline "fsOutlineComposite"
                [ target hdrFormat (Just RenderPipeline.premultipliedAlphaBlending)
                , target temporalToneMapWeightFormat (Just RenderPipeline.premultipliedAlphaBlending)
                ]
            )
        )



-- BUILT-IN GEOMETRY


uploadBuiltInGeometry : WebGPU.Device -> Task WebGPU.Error Types.BuiltInGeometry
uploadBuiltInGeometry givenDevice =
    let
        upload data =
            Types.uploadMeshData givenDevice data
    in
    Task.map4
        (\( sphereGeometry, blockGeometry ) ( ( cylinderGeometry, coneGeometry ), ( quadGeometry, triangleGeometry ) ) ( lineSegmentGeometry, pointGeometry ) shadows ->
            { sphere = sphereGeometry
            , block = blockGeometry
            , cylinder = cylinderGeometry
            , cone = coneGeometry
            , quad = quadGeometry
            , triangle = triangleGeometry
            , lineSegment = lineSegmentGeometry
            , point = pointGeometry
            , sphereShadow = shadows.sphere
            , blockShadow = shadows.block
            , cylinderShadow = shadows.cylinder
            , coneShadow = shadows.cone
            , triangleShadow = shadows.triangle
            , quadShadow = shadows.quad
            }
        )
        (Task.map2 Tuple.pair (upload (meshData Primitives.sphere)) (upload (meshData Primitives.block)))
        (Task.map2 Tuple.pair
            (Task.map2 Tuple.pair (upload (meshData Primitives.cylinder)) (upload (meshData Primitives.cone)))
            (Task.map2 Tuple.pair (upload quadData) (upload triangleData))
        )
        (Task.map2 Tuple.pair (upload lineSegmentData) (upload pointData))
        (Task.map3
            (\( sphereShadowGeometry, blockShadowGeometry ) ( cylinderShadowGeometry, coneShadowGeometry ) ( triangleShadowGeometry, quadShadowGeometry ) ->
                { sphere = sphereShadowGeometry
                , block = blockShadowGeometry
                , cylinder = cylinderShadowGeometry
                , cone = coneShadowGeometry
                , triangle = triangleShadowGeometry
                , quad = quadShadowGeometry
                }
            )
            (Task.map2 Tuple.pair (upload sphereShadowData) (upload (shadowData (Mesh.shadow Primitives.block))))
            (Task.map2 Tuple.pair (upload (shadowData (Mesh.shadow Primitives.cylinder))) (upload (shadowData (Mesh.shadow Primitives.cone))))
            (Task.map2 Tuple.pair (upload triangleShadowData) (upload quadShadowData))
        )


meshData : Mesh coordinates attributes -> Types.MeshData
meshData givenMesh =
    let
        fromBuffers buffers =
            case buffers of
                Types.NotUploaded data ->
                    data

                Types.Uploaded _ ->
                    emptyData
    in
    case givenMesh of
        Types.EmptyMesh ->
            emptyData

        Types.Triangles _ _ buffers _ ->
            fromBuffers buffers

        Types.Facets _ _ buffers _ ->
            fromBuffers buffers

        Types.Indexed _ _ buffers _ ->
            fromBuffers buffers

        Types.MeshWithNormals _ _ buffers _ ->
            fromBuffers buffers

        Types.MeshWithUvs _ _ buffers _ ->
            fromBuffers buffers

        Types.MeshWithNormalsAndUvs _ _ buffers _ ->
            fromBuffers buffers

        Types.MeshWithTangents _ _ buffers _ ->
            fromBuffers buffers

        Types.LineSegments _ _ buffers ->
            fromBuffers buffers

        Types.Polyline _ _ buffers ->
            fromBuffers buffers

        Types.Points _ _ _ buffers ->
            fromBuffers buffers


emptyData : Types.MeshData
emptyData =
    { vertices = Encode.encode (Encode.sequence (List.repeat 14 (Encode.float32 LE 0)))
    , indices = Nothing
    , count = 0
    , topology = TriangleTopology
    , morph = Nothing
    , skin = Nothing
    , colors = Nothing
    , extras = Types.noExtras
    }


{-| A vertex whose position holds arbitrary values for the quad and triangle
vertex shaders.
-}
dataVertex : Float -> Float -> Float -> Encode.Encoder
dataVertex x y z =
    Encode.sequence (List.map (Encode.float32 LE) ([ x, y, z ] ++ List.repeat 11 0))


{-| (u, v, vertex index) for each corner, as in the original `quadVertices`.
-}
quadData : Types.MeshData
quadData =
    { vertices =
        Encode.encode <|
            Encode.sequence
                [ dataVertex 0 0 0
                , dataVertex 1 0 1
                , dataVertex 1 1 2
                , dataVertex 0 1 3
                ]
    , indices =
        Just <|
            Encode.encode <|
                Encode.sequence (List.map (Encode.unsignedInt32 LE) [ 0, 1, 2, 0, 2, 3 ])
    , count = 6
    , topology = TriangleTopology
    , morph = Nothing
    , skin = Nothing
    , colors = Nothing
    , extras = Types.noExtras
    }


triangleData : Types.MeshData
triangleData =
    { vertices = Encode.encode (Encode.sequence [ dataVertex 0 0 0, dataVertex 1 0 0, dataVertex 2 0 0 ])
    , indices = Nothing
    , count = 3
    , topology = TriangleTopology
    , morph = Nothing
    , skin = Nothing
    , colors = Nothing
    , extras = Types.noExtras
    }


{-| Interpolation parameter 0 or 1 between the endpoints, as in the original
`lineSegmentVertices`.
-}
lineSegmentData : Types.MeshData
lineSegmentData =
    { vertices = Encode.encode (Encode.sequence [ dataVertex 0 0 0, dataVertex 1 0 0 ])
    , indices = Nothing
    , count = 2
    , topology = LineListTopology
    , morph = Nothing
    , skin = Nothing
    , colors = Nothing
    , extras = Types.noExtras
    }


shadowData : Types.Shadow coordinates -> Types.MeshData
shadowData givenShadow =
    case givenShadow of
        Types.Shadow _ _ (Types.NotUploaded data) ->
            data

        _ ->
            emptyData


{-| (vertex index, normal sign) for the top and bottom copies of each vertex,
as in the original `triangleShadowMesh`.
-}
triangleShadowData : Types.MeshData
triangleShadowData =
    indexedData
        [ ( 0, 1 ), ( 1, 1 ), ( 2, 1 ), ( 0, -1 ), ( 1, -1 ), ( 2, -1 ) ]
        [ ( 0, 1, 2 )
        , ( 3, 5, 4 )
        , ( 3, 4, 1 )
        , ( 3, 1, 0 )
        , ( 4, 5, 2 )
        , ( 4, 2, 1 )
        , ( 5, 3, 0 )
        , ( 5, 0, 2 )
        ]


quadShadowData : Types.MeshData
quadShadowData =
    indexedData
        [ ( 0, 1 ), ( 1, 1 ), ( 2, 1 ), ( 3, 1 ), ( 0, -1 ), ( 1, -1 ), ( 2, -1 ), ( 3, -1 ) ]
        [ ( 0, 1, 2 )
        , ( 0, 2, 3 )
        , ( 4, 6, 5 )
        , ( 4, 7, 6 )
        , ( 4, 5, 1 )
        , ( 1, 0, 4 )
        , ( 5, 6, 2 )
        , ( 2, 1, 5 )
        , ( 6, 7, 3 )
        , ( 3, 2, 6 )
        , ( 7, 4, 0 )
        , ( 0, 3, 7 )
        ]


indexedData : List ( Float, Float ) -> List ( Int, Int, Int ) -> Types.MeshData
indexedData vertices faces =
    { vertices = Encode.encode (Encode.sequence (List.map (\( x, y ) -> dataVertex x y 0) vertices))
    , indices =
        Just
            (Encode.encode
                (Encode.sequence
                    (List.concatMap (\( a, b, c ) -> [ Encode.unsignedInt32 LE a, Encode.unsignedInt32 LE b, Encode.unsignedInt32 LE c ]) faces)
                )
            )
    , count = 3 * List.length faces
    , topology = TriangleTopology
    , morph = Nothing
    , skin = Nothing
    , colors = Nothing
    , extras = Types.noExtras
    }


{-| (radiusScale, angle, offsetScale) per vertex, as in the original
`sphereShadowMesh`: pairs of vertices around the outline of the sphere (one
at the sphere, one extruded away from the light), plus the centers of the two
caps.
-}
sphereShadowData : Types.MeshData
sphereShadowData =
    let
        numStrips =
            72

        numOutlineVertices =
            2 * numStrips

        outlineVertices =
            List.range 0 (numStrips - 1)
                |> List.concatMap
                    (\stripIndex ->
                        let
                            angle =
                                2 * pi * toFloat stripIndex / toFloat numStrips
                        in
                        [ ( 1, angle, 0 ), ( 1, angle, 1 ) ]
                    )

        vertices =
            outlineVertices ++ [ ( 0, 0, 0 ), ( 0, 0, 1 ) ]

        faces =
            List.range 0 (numStrips - 1)
                |> List.concatMap
                    (\stripIndex ->
                        let
                            a =
                                numOutlineVertices

                            b =
                                2 * stripIndex

                            c =
                                2 * stripIndex + 1

                            d =
                                modBy numOutlineVertices (2 * stripIndex + 2)

                            e =
                                modBy numOutlineVertices (2 * stripIndex + 3)

                            f =
                                numOutlineVertices + 1
                        in
                        [ ( a, b, d ), ( b, e, d ), ( b, c, e ), ( c, f, e ) ]
                    )
    in
    { vertices = Encode.encode (Encode.sequence (List.map (\( x, y, z ) -> dataVertex x y z) vertices))
    , indices =
        Just
            (Encode.encode
                (Encode.sequence
                    (List.concatMap (\( a, b, c ) -> [ Encode.unsignedInt32 LE a, Encode.unsignedInt32 LE b, Encode.unsignedInt32 LE c ]) faces)
                )
            )
    , count = 3 * List.length faces
    , topology = TriangleTopology
    , morph = Nothing
    , skin = Nothing
    , colors = Nothing
    , extras = Types.noExtras
    }


{-| A single point at the origin; `Scene3d.point` translates it into place.
-}
pointData : Types.MeshData
pointData =
    { vertices = Encode.encode (dataVertex 0 0 0)
    , indices = Nothing
    , count = 1
    , topology = PointTopology
    , morph = Nothing
    , skin = Nothing
    , colors = Nothing
    , extras = Types.noExtras
    }



----- ENTITIES -----


{-| An `Entity` is a shape or group of shapes in a scene.
-}
type alias Entity id coordinates =
    Types.Entity id coordinates


{-| A dummy entity for which nothing will be drawn.
-}
nothing : Entity id coordinates
nothing =
    Entity.empty


{-| Draw a single point as a circular dot with the given radius. Only plain
materials ([`Material.color`](Scene3d-Material#color) or
[`Material.emissive`](Scene3d-Material#emissive)) are supported.

![Single point](https://ianmackenzie.github.io/elm-3d-scene/images/1.0.0/point.png)

-}
point :
    { radius : Quantity Float Pixels }
    -> Material.Plain coordinates
    -> Point3d Meters coordinates
    -> Entity id coordinates
point { radius } givenMaterial givenPoint =
    Entity.point radius givenMaterial givenPoint


{-| Draw a single line segment.

![Single line segment](https://ianmackenzie.github.io/elm-3d-scene/images/1.0.0/line-segment.png)

-}
lineSegment : Material.Plain coordinates -> LineSegment3d Meters coordinates -> Entity id coordinates
lineSegment givenMaterial givenLineSegment =
    Entity.lineSegment givenMaterial givenLineSegment


{-| Draw a single triangle.
-}
triangle :
    Material.Plain coordinates
    -> Triangle3d Meters coordinates
    -> Entity id coordinates
triangle givenMaterial givenTriangle =
    facet (Material.plain givenMaterial) givenTriangle


{-| Like [`triangle`](#triangle), but the triangle also casts a shadow.
-}
triangleWithShadow :
    Material.Plain coordinates
    -> Triangle3d Meters coordinates
    -> Entity id coordinates
triangleWithShadow givenMaterial givenTriangle =
    facetWithShadow (Material.plain givenMaterial) givenTriangle


{-| Only the shadow of a triangle, without the triangle itself.
-}
triangleShadow : Triangle3d Meters coordinates -> Entity id coordinates
triangleShadow givenTriangle =
    Entity.triangle { object = False, shadow = True } dummyMaterial givenTriangle


{-| Like `Scene3d.triangle`, but also generates a normal vector so that matte
and physically-based materials (materials that require lighting) can be used.
-}
facet :
    Material.Uniform coordinates
    -> Triangle3d Meters coordinates
    -> Entity id coordinates
facet givenMaterial givenTriangle =
    Entity.triangle { object = True, shadow = False } givenMaterial givenTriangle


{-| Like [`facet`](#facet), but the facet also casts a shadow.
-}
facetWithShadow :
    Material.Uniform coordinates
    -> Triangle3d Meters coordinates
    -> Entity id coordinates
facetWithShadow givenMaterial givenTriangle =
    Entity.triangle { object = True, shadow = True } givenMaterial givenTriangle


{-| Draw a 'quad' such as a rectangle, rhombus or parallelogram by providing its
four vertices in counterclockwise order.

Normal vectors will be automatically computed at each vertex which are
perpendicular to the two adjoining edges. (The four vertices should usually
be coplanar, in which case all normal vectors will be the same.)

The four vertices will also be given the UV (texture) coordinates (0,0), (1,0),
(1,1) and (0,1) respectively; this means that if you specify vertices
counterclockwise from the bottom left corner of a rectangle, a texture will map
onto the rectangle basically the way you would expect.

-}
quad :
    Material.Textured coordinates
    -> Point3d Meters coordinates
    -> Point3d Meters coordinates
    -> Point3d Meters coordinates
    -> Point3d Meters coordinates
    -> Entity id coordinates
quad givenMaterial p1 p2 p3 p4 =
    Entity.quad { object = True, shadow = False } givenMaterial p1 p2 p3 p4


{-| Like [`quad`](#quad), but the quad also casts a shadow.
-}
quadWithShadow :
    Material.Textured coordinates
    -> Point3d Meters coordinates
    -> Point3d Meters coordinates
    -> Point3d Meters coordinates
    -> Point3d Meters coordinates
    -> Entity id coordinates
quadWithShadow givenMaterial p1 p2 p3 p4 =
    Entity.quad { object = True, shadow = True } givenMaterial p1 p2 p3 p4


{-| Only the shadow of a quad, without the quad itself.
-}
quadShadow :
    Point3d Meters coordinates
    -> Point3d Meters coordinates
    -> Point3d Meters coordinates
    -> Point3d Meters coordinates
    -> Entity id coordinates
quadShadow p1 p2 p3 p4 =
    Entity.quad { object = False, shadow = True } dummyMaterial p1 p2 p3 p4


{-| Draw a sphere using the [`Sphere3d`](https://package.elm-lang.org/packages/ianmackenzie/elm-geometry/latest/Sphere3d)
type from `elm-geometry`.
-}
sphere : Material.Textured coordinates -> Sphere3d Meters coordinates -> Entity id coordinates
sphere givenMaterial givenSphere =
    bumpySphere (Material.textured givenMaterial) givenSphere


{-| Like [`sphere`](#sphere), but the sphere also casts a shadow.
-}
sphereWithShadow : Material.Textured coordinates -> Sphere3d Meters coordinates -> Entity id coordinates
sphereWithShadow givenMaterial givenSphere =
    bumpySphereWithShadow (Material.textured givenMaterial) givenSphere


{-| Like `sphere`, but can accept a normal-mapped material.
-}
bumpySphere : Material.Bumpy coordinates -> Sphere3d Meters coordinates -> Entity id coordinates
bumpySphere givenMaterial givenSphere =
    Entity.sphere { object = True, shadow = False } givenMaterial givenSphere


{-| Like `sphereWithShadow`, but can accept a normal-mapped material.
-}
bumpySphereWithShadow : Material.Bumpy coordinates -> Sphere3d Meters coordinates -> Entity id coordinates
bumpySphereWithShadow givenMaterial givenSphere =
    Entity.sphere { object = True, shadow = True } givenMaterial givenSphere


{-| Only the shadow of a sphere, without the sphere itself.
-}
sphereShadow : Sphere3d Meters coordinates -> Entity id coordinates
sphereShadow givenSphere =
    Entity.sphere { object = False, shadow = True } dummyMaterial givenSphere


{-| Draw a rectangular block using the [`Block3d`](https://package.elm-lang.org/packages/ianmackenzie/elm-geometry/latest/Block3d)
type from `elm-geometry`.
-}
block : Material.Uniform coordinates -> Block3d Meters coordinates -> Entity id coordinates
block givenMaterial givenBlock =
    Entity.block { object = True, shadow = False } givenMaterial givenBlock


{-| Like [`block`](#block), but the block also casts a shadow.
-}
blockWithShadow : Material.Uniform coordinates -> Block3d Meters coordinates -> Entity id coordinates
blockWithShadow givenMaterial givenBlock =
    Entity.block { object = True, shadow = True } givenMaterial givenBlock


{-| Only the shadow of a block, without the block itself.
-}
blockShadow : Block3d Meters coordinates -> Entity id coordinates
blockShadow givenBlock =
    Entity.block { object = False, shadow = True } dummyMaterial givenBlock


{-| Draw a cylinder using the [`Cylinder3d`](https://package.elm-lang.org/packages/ianmackenzie/elm-geometry/latest/Cylinder3d)
type from `elm-geometry`.
-}
cylinder : Material.Uniform coordinates -> Cylinder3d Meters coordinates -> Entity id coordinates
cylinder givenMaterial givenCylinder =
    Entity.cylinder { object = True, shadow = False } givenMaterial givenCylinder


{-| Like [`cylinder`](#cylinder), but the cylinder also casts a shadow.
-}
cylinderWithShadow : Material.Uniform coordinates -> Cylinder3d Meters coordinates -> Entity id coordinates
cylinderWithShadow givenMaterial givenCylinder =
    Entity.cylinder { object = True, shadow = True } givenMaterial givenCylinder


{-| Only the shadow of a cylinder, without the cylinder itself.
-}
cylinderShadow : Cylinder3d Meters coordinates -> Entity id coordinates
cylinderShadow givenCylinder =
    Entity.cylinder { object = False, shadow = True } dummyMaterial givenCylinder


{-| Draw a cone using the [`Cone3d`](https://package.elm-lang.org/packages/ianmackenzie/elm-geometry/latest/Cone3d)
type from `elm-geometry`.
-}
cone : Material.Uniform coordinates -> Cone3d Meters coordinates -> Entity id coordinates
cone givenMaterial givenCone =
    Entity.cone { object = True, shadow = False } givenMaterial givenCone


{-| Like [`cone`](#cone), but the cone also casts a shadow.
-}
coneWithShadow : Material.Uniform coordinates -> Cone3d Meters coordinates -> Entity id coordinates
coneWithShadow givenMaterial givenCone =
    Entity.cone { object = True, shadow = True } givenMaterial givenCone


{-| Only the shadow of a cone, without the cone itself.
-}
coneShadow : Cone3d Meters coordinates -> Entity id coordinates
coneShadow givenCone =
    Entity.cone { object = False, shadow = True } dummyMaterial givenCone


dummyMaterial : Material coordinates attributes
dummyMaterial =
    Material.color Color.black


{-| Draw the given mesh (shape) with the given material. The mesh must have
been uploaded with [`Mesh.upload`](Scene3d-Mesh#upload), otherwise nothing is
drawn. Note that the mesh and material types must line up, and this is
checked by the compiler; for example, a textured material that requires UV
coordinates can only be used on a mesh that includes UV coordinates!
-}
mesh : Material coordinates attributes -> Mesh coordinates attributes -> Entity id coordinates
mesh givenMaterial givenMesh =
    Entity.mesh givenMaterial givenMesh


{-| Draw a mesh and its shadow (or rather, render the mesh and also have it cast
a shadow). The shadow has to be created with [`Mesh.shadow`](Scene3d-Mesh#shadow)
and uploaded with [`Mesh.uploadShadow`](Scene3d-Mesh#uploadShadow).
-}
meshWithShadow :
    Material coordinates attributes
    -> Mesh coordinates attributes
    -> Mesh.Shadow coordinates
    -> Entity id coordinates
meshWithShadow givenMaterial givenMesh givenShadow =
    group [ Entity.mesh givenMaterial givenMesh, Entity.shadow givenShadow ]


{-| Draw an [`Isosurface`](Scene3d-Isosurface) for this frame: the surface
where `field` is at `threshold`. Every number in the field can change from
frame to frame, but its [structure](Scene3d-Isosurface-Field) has to be the one
the isosurface was created with (or nothing is drawn).

The surface is made in a compute pass before the frame is drawn, once per
frame however often the isosurface is drawn (with the field of the first
entity that draws it), so to show the same surface twice, draw it once and transform a
group. It can't be [instanced](#instances), its bounds are the bounds it was
created with, and it has no texture coordinates (so only uniform materials,
but [`Material.triplanar`](Scene3d-Material#triplanar) textures surfaces
without them). Its ambient occlusion, baked from the field, darkens the
material's ambient lighting. [`pick`](#pick) sees the surface of the last
frame.

    Scene3d.isosurface (Material.matte Color.lightBlue)
        blob
        { threshold = 0, field = Field.sphere (Sphere3d.atPoint center radius) }

-}
isosurface : Material.Uniform coordinates -> Isosurface coordinates -> { threshold : Float, field : Field coordinates } -> Entity id coordinates
isosurface givenMaterial givenSurface arguments =
    Entity.isosurface { object = True, shadow = False } givenMaterial givenSurface arguments


{-| Draw an isosurface that casts shadows.
-}
isosurfaceWithShadow : Material.Uniform coordinates -> Isosurface coordinates -> { threshold : Float, field : Field coordinates } -> Entity id coordinates
isosurfaceWithShadow givenMaterial givenSurface arguments =
    Entity.isosurface { object = True, shadow = True } givenMaterial givenSurface arguments


{-| Simulate a [`SoftBody`](Scene3d-SoftBody) for this frame and draw it, with
any material (texture coordinates go from 0 to 1 across cloth), with
[settings](Scene3d-SoftBody#Settings) for this frame.

Everything is in the soft body's coordinates; transforming the entity moves
where it's drawn, not the simulation. It's simulated once per frame however
often it's drawn, with the settings of the first entity, and it can't be
[instanced](#instances). [`pick`](#pick) sees it as it was drawn last.

-}
softBody :
    Material.Textured coordinates
    -> SoftBody coordinates
    -> SoftBody.Settings coordinates
    -> Entity id coordinates
softBody givenMaterial body settings =
    Entity.softBody { object = True, shadow = False } givenMaterial body settings


{-| Simulate and draw a soft body that casts shadows.
-}
softBodyWithShadow :
    Material.Textured coordinates
    -> SoftBody coordinates
    -> SoftBody.Settings coordinates
    -> Entity id coordinates
softBodyWithShadow givenMaterial body settings =
    Entity.softBody { object = True, shadow = True } givenMaterial body settings


{-| Simulate [liquid](Scene3d-Liquid) for this frame and draw its surface,
with its [settings](Scene3d-Liquid#Settings) for this frame. It's simulated
once a frame however often it's drawn.

    water =
        Material.nonmetal { baseColor = Color.white, roughness = 0.02 }
            |> Material.withTransmission 1
            |> Material.withIndexOfRefraction 1.33
            |> Material.withVolume
                { thickness = Length.centimeters 20
                , color = Color.rgb 0.6 0.85 0.9
                , distance = Length.centimeters 40
                }

-}
liquid :
    Material.Uniform coordinates
    -> Liquid coordinates
    -> Liquid.Settings coordinates
    -> Entity id coordinates
liquid givenMaterial givenLiquid settings =
    Entity.liquid { object = True, shadow = False } givenMaterial givenLiquid settings


{-| Draw liquid that casts shadows.
-}
liquidWithShadow :
    Material.Uniform coordinates
    -> Liquid coordinates
    -> Liquid.Settings coordinates
    -> Entity id coordinates
liquidWithShadow givenMaterial givenLiquid settings =
    Entity.liquid { object = True, shadow = True } givenMaterial givenLiquid settings


{-| Simulate a particle system for this frame and draw it, with its effect
(see [`Scene3d.Particles`](Scene3d-Particles)) as it is this frame: every
number can change from frame to frame, but its structure has to be the one the
system was created with (or nothing is drawn). `deltaTime` is how much time
passes for the particles (at most a tenth of a second; 0 pauses them).

The effect is in the entity's coordinates, so transforming the entity moves
where particles spawn (and, for [locally simulated](Scene3d-Particles#simulatedIn)
effects, the particles themselves). A system is simulated once per frame
however often it's drawn, with the settings and placement of the first entity
that draws it, so draw each system once. Particles are drawn over opaque
objects and under transparent ones. They don't cast shadows or
show up in [`pick`](#pick).

-}
particles :
    Particles.Style
    -> Particles coordinates
    -> { deltaTime : Duration, effect : Particles.Effect coordinates }
    -> Entity id coordinates
particles style system arguments =
    Entity.particles style system arguments


{-| Fog that fills the whole scene evenly:

    Scene3d.fog
        { color = Color.rgb255 220 225 230
        , visibility = Length.meters 80
        }

  - `color`: the color of the fog in white light (how much of the light it
    scatters, rather than absorbs): light grey or white for mist and water
    fog, brownish for smog, dark for smoke.
  - `visibility`: how far you can see through it, the distance at which
    things have faded to 2% of their contrast (the 'meteorological
    visibility'); light fog is a few hundred meters, thick fog tens of meters.

Fog is lit by the scene's lights, so it has the same exposure and white
balance as everything else: by soft lighting and environment lighting, and by
directional lights (brightest looking towards them). With
[`volumetricLight`](#volumetricLight) every light lights it, with shadows,
for shafts of light. Without lights it's black, like smoke.

Fog covers everything, including the background, which is as far away as can
be: in even fog, a skybox disappears completely, so use
[`heightFog`](#heightFog) to see the sky. Constant colors and the background
color are fogged too. Up to four fog entities affect a scene (their fog adds
up); in a [`composite`](#composite) scene, the fog of each sub-scene (lit by
its lights) covers the whole image.

-}
fog : { color : Color, visibility : Length } -> Entity id coordinates
fog { color, visibility } =
    fogEntity color visibility { x = 0, y = 0, z = 0 } { x = 0, y = 0, z = 1 } 0


{-| Fog that's thickest near the ground and thins out above it, like morning
mist in a valley or haze over a landscape:

    Scene3d.heightFog
        { color = Color.white
        , visibility = Length.meters 30
        , ground = Plane3d.xy
        , thickness = Length.meters 4
        }

  - `visibility`: how far you can see through the fog at the height of the
    `ground` plane.
  - `ground`: where the fog is as thick as given; it thins out in the
    direction of the plane's normal (and keeps getting thicker below it).
  - `thickness`: the height over which the fog thins out to about a third
    (1 / e) of its density.

Looking up out of the fog, the sky shows through. Otherwise it works like
[`fog`](#fog).

-}
heightFog :
    { color : Color
    , visibility : Length
    , ground : Plane3d Meters coordinates
    , thickness : Length
    }
    -> Entity id coordinates
heightFog { color, visibility, ground, thickness } =
    fogEntity color
        visibility
        (Point3d.toMeters (Plane3d.originPoint ground))
        (Direction3d.unwrap (Plane3d.normalDirection ground))
        (1 / max 1.0e-6 (Length.inMeters thickness))


fogEntity : Color -> Length -> { x : Float, y : Float, z : Float } -> { x : Float, y : Float, z : Float } -> Float -> Entity id coordinates
fogEntity color visibility origin up falloff =
    let
        (LinearRgb albedo) =
            ColorConversions.colorToLinearRgb color
    in
    Types.Entity
        (FogNode
            { -- contrast falls to 2% (e^-3.912) at the visibility distance
              density = 3.912 / max 1.0e-6 (Length.inMeters visibility)
            , albedo = { x = clamp 0 1 albedo.x, y = clamp 0 1 albedo.y, z = clamp 0 1 albedo.z }
            , origin = origin
            , up = up
            , falloff = falloff
            }
        )


{-| A layer of volumetric clouds, like fair weather cumulus or, as the
coverage goes up, an overcast sky:

    Scene3d.clouds
        { coverage = 0.4
        , ground = Plane3d.xy
        , altitude = Length.meters 1500
        , thickness = Length.meters 1500
        , wind = Vector3d.xyz (Speed.metersPerSecond 12) (Speed.metersPerSecond 4) Quantity.zero
        , time = Duration.seconds model.time
        }

  - `coverage`: how much of the sky they cover, from 0 (none) to 1
    (overcast).
  - `ground`: the clouds are above this plane, in the direction of its
    normal; the ground curves away from its origin point like the Earth's,
    so that clouds dip towards the horizon.
  - `altitude`: the height of the cloud base above the ground.
  - `thickness`: how far up from their base the tallest clouds reach.
  - `wind`: how fast the clouds drift (only along the ground counts).
  - `time`: the clouds drift with the wind and change their shapes slowly over
    time, so pass the time since your scene started for moving clouds, or a
    fixed time for still ones.

Clouds are drawn over the background and anything further away than they are
(like distant mountains), and fade out in the distance. They are lit by the
scene's directional lights (with silver linings looking towards them, and dark
bases where little light gets through), and by its soft and environment
lighting, so they turn orange at sunset with
[`Environment.sun`](Scene3d-Environment#sun) and
[`Environment.sky`](Scene3d-Environment#sky). Use them with a
[`skybox`](#skybox) or [background color](#backgroundColor) for the clear
sky. Only the first clouds entity in a scene is drawn.

Clouds cast shadows from the scene's first directional light onto everything
below them, within about 24 km of where the camera looks. In a
[`composite`](#composite), each scene's clouds are drawn in order, but only
the first scene with clouds gets cloud shadows. Clouds don't show up in
reflections or in the environment lighting (apart from the sky light getting
greyer as the coverage goes up).

Clouds are rendered at half resolution, a little differently each frame, and
blended with the frames before, so they take a moment to settle when they
first appear.

-}
clouds :
    { coverage : Float
    , ground : Plane3d Meters coordinates
    , altitude : Length
    , thickness : Length
    , wind : Vector3d MetersPerSecond coordinates
    , time : Duration
    }
    -> Entity id coordinates
clouds arguments =
    let
        wind =
            Vector3d.unwrap arguments.wind

        seconds =
            Duration.inSeconds arguments.time
    in
    Types.Entity
        (CloudsNode
            { coverage = clamp 0 1 arguments.coverage
            , origin = Point3d.toMeters (Plane3d.originPoint arguments.ground)
            , up = Direction3d.unwrap (Plane3d.normalDirection arguments.ground)
            , altitude = max 0 (Length.inMeters arguments.altitude)
            , thickness = max 1 (Length.inMeters arguments.thickness)
            , wind = { x = wind.x * seconds, y = wind.y * seconds, z = wind.z * seconds }
            , time = seconds
            }
        )


{-| The extinction coefficient (per meter) of the densest parts of clouds
(see `clouds`): real cumulus clouds are about 0.05 to 0.1 per meter inside.
-}
cloudExtinction : Float
cloudExtinction =
    0.04


{-| A water surface, with waves raised by the wind:

    Scene3d.water
        { surface =
            Rectangle3d.centeredOn SketchPlane3d.xy
                ( Length.kilometers 100, Length.kilometers 100 )
        , wind = Vector3d.xyz (Speed.metersPerSecond 8) (Speed.metersPerSecond 3) Quantity.zero
        , time = Duration.seconds model.time
        , color = Color.rgb255 10 60 80
        , clarity = Length.meters 8
        }

  - `surface`: the still water, facing the direction of the cross product of
    its axes (for `SketchPlane3d.xy`, up along Z). Waves rise and fall around
    it. For a sea that reaches the horizon, make it as large as you like: the
    surface is drawn in more detail close to the camera.
  - `wind`: how fast and which way the wind blows (only along the surface
    counts). Light winds ruffle the water with ripples; strong ones raise
    waves with whitecaps. How far the wind blows over the water (the size of
    the surface along the wind) counts too: a pond only gets ripples, however
    strong the wind.
  - `time`: the waves move with time, so pass the time since your scene
    started, or a fixed time for still waves.
  - `color`: the color of deep water, lit by the scene's lights.
  - `clarity`: how far you can see into the water: things that deep fade
    into the water's color. The channels the color is weak in are absorbed
    up to three times faster than its strongest one, so the deeper the water,
    the more it takes on its color.

Water reflects the sky (the environment), the [clouds](#clouds) and what's on
screen, and refracts what's under it. It's lit by the scene's lights, takes
their shadows, and foams where waves break and along shores. It doesn't cast
shadows, and seen from under it (with the camera below the still surface),
it only shows the water's color. Only the first water entity in a scene is
drawn; in a [`composite`](#composite), each scene gets its own water surface,
but they all share the waves of the first one.

-}
water :
    { surface : Rectangle3d Meters coordinates
    , wind : Vector3d MetersPerSecond coordinates
    , time : Duration
    , color : Color
    , clarity : Length
    }
    -> Entity id coordinates
water arguments =
    let
        plane =
            Rectangle3d.axes arguments.surface

        ( width, height ) =
            Rectangle3d.dimensions arguments.surface

        (LinearRgb color) =
            ColorConversions.colorToLinearRgb arguments.color
    in
    Types.Entity
        (WaterNode
            { center = Point3d.toMeters (SketchPlane3d.originPoint plane)
            , xAxis = Direction3d.unwrap (SketchPlane3d.xDirection plane)
            , yAxis = Direction3d.unwrap (SketchPlane3d.yDirection plane)
            , halfWidth = 0.5 * Length.inMeters width
            , halfHeight = 0.5 * Length.inMeters height
            , wind = Vector3d.unwrap arguments.wind
            , time = Duration.inSeconds arguments.time
            , color = { x = clamp 0 1 color.x, y = clamp 0 1 color.y, z = clamp 0 1 color.z }
            , clarity = max 0.01 (Length.inMeters arguments.clarity)
            }
        )


{-| Light that bounces off surfaces onto others: sunlight coming through a
window lights up the whole room, a red wall casts a red glow on the floor next
to it, and corners and the insides of things get darker, as less of the sky
reaches them.

    Scene3d.globalIllumination
        { volume =
            BoundingBox3d.from
                (Point3d.meters -4 -3 0)
                (Point3d.meters 4 3 3)
        , probeSpacing = Length.meters 0.5
        , voxelSize = Length.centimeters 10
        , raysPerProbe = 128
        , updating = True
        }

Within `volume`, light probes on a grid `probeSpacing` apart see the light
around them, and surfaces take their ambient light from the probes near them
(instead of the environment and [soft lights](Scene3d-Light#soft), which
reach them through the probes, as far as nothing is in the way). The probes
trace rays through a coarse copy of the scene in voxels of `voxelSize`, made
from its opaque meshes (and lit by its lights) every frame, so moving things
and lights change the light around them over a few frames. Each frame, every
probe traces `raysPerProbe` rays (from 16 to 256), and the light it sees
builds up over many frames, so more rays only make changes show sooner and
less noisily.

Fewer probes, larger voxels and fewer rays make it faster, for slower
computers. With `updating = False`, the probes stop updating once they've
settled (about two seconds after the scene first has global illumination or
its settings change), keeping the light as it was, which costs next to
nothing: for scenes whose lights and big objects don't move. There are at
most 128 voxels along each side of the volume and 4096 probes, so the volume
needs to fit around the part of the scene where it matters, like a room or a
courtyard; voxels too small to fit get bigger, and probes too many to fit
further apart.

Small things (thinner than a voxel) don't block light as well, and light
leaks through walls thinner than about a voxel, so make walls at least that
thick. Only the first global illumination entity counts, in the first scene
of a [`composite`](#composite) with one. It needs a device that can bind 17
textures in fragment shaders, which [`init`](#init) asks for; with
[`initWith`](#initWith), ask for at least 17 `maxSampledTexturesPerShaderStage`
when requesting the device. Without that, it does nothing.

-}
globalIllumination :
    { volume : BoundingBox3d Meters coordinates
    , probeSpacing : Length
    , voxelSize : Length
    , raysPerProbe : Int
    , updating : Bool
    }
    -> Entity id coordinates
globalIllumination arguments =
    let
        ( x, y, z ) =
            BoundingBox3d.dimensions arguments.volume
    in
    Types.Entity
        (GlobalIlluminationNode
            { center = Point3d.toMeters (BoundingBox3d.centerPoint arguments.volume)
            , halfSize = { x = 0.5 * Length.inMeters x, y = 0.5 * Length.inMeters y, z = 0.5 * Length.inMeters z }
            , probeSpacing = Length.inMeters arguments.probeSpacing
            , voxelSize = Length.inMeters arguments.voxelSize
            , raysPerProbe = arguments.raysPerProbe
            , updating = arguments.updating
            }
        )


{-| Render only the shadow of a mesh, without the mesh itself.
-}
meshShadow : Mesh.Shadow coordinates -> Entity id coordinates
meshShadow givenShadow =
    Entity.shadow givenShadow


{-| Draw copies of an entity, one placed in each of the given frames, as if
using [`placeIn`](#placeIn) once per frame:

    forest =
        Scene3d.instances treeFrames tree

Unlike a [`group`](#group) of copies, the entity is drawn once for all copies
(with GPU instancing), and the copies outside the camera's view are culled on
the GPU, so this can draw tens of thousands of copies; one canvas can draw up
to 65536 instances in total. Shadows work as usual (with each shadow map
only drawing the copies whose shadows can fall into it).

Points are still drawn once per copy, as are instanced entities inside
instanced entities. The copies are assumed to be all right handed or all left
handed (as the first one is), for back face culling.

-}
instances : List (Frame3d Meters coordinates { defines : localCoordinates }) -> Entity id localCoordinates -> Entity id coordinates
instances frames entity =
    Entity.instances (List.map Transformation.placeIn frames) entity


{-| Like [`instances`](#instances), with each copy also scaled (about the
origin of its frame) by the given factor.
-}
scaledInstances : List { frame : Frame3d Meters coordinates { defines : localCoordinates }, scale : Float } -> Entity id localCoordinates -> Entity id coordinates
scaledInstances copies entity =
    Entity.instances
        (List.map
            (\copy ->
                Transformation.compose
                    (Transformation.scaleAbout Point3d.origin copy.scale)
                    (Transformation.placeIn copy.frame)
            )
            copies
        )
        entity


{-| Give an entity an id that [`pick`](#pick) reports when it hits the entity
(or anything in it, if it's a group). The innermost id wins.
-}
withId : id -> Entity id coordinates -> Entity id coordinates
withId id entity =
    Entity.withId id entity


{-| Change the ids of an entity and everything in it, like `Html.map`, for
putting together entities from parts of a program with ids of their own:

    Scene3d.group
        [ Scene3d.mapId Furniture livingRoom
        , Scene3d.mapId Character player
        ]

-}
mapId : (a -> b) -> Entity a coordinates -> Entity b coordinates
mapId f entity =
    Entity.mapId f entity


{-| A rectangle of the given size in the XY plane, centered on the origin,
with texture coordinates from (0, 0) at its bottom left corner to (1, 1) at its
top right corner. Parts of the texture that are see-through blend with what's
behind them.

    Scene3d.sprite (Material.texturedColor treeTexture)
        { width = Length.meters 2, height = Length.meters 3 }
        |> Scene3d.billboard treePosition

-}
sprite : Material.Textured coordinates -> { width : Length, height : Length } -> Entity id coordinates
sprite givenMaterial dimensions =
    Entity.sprite { shadow = False } givenMaterial dimensions


{-| A sprite that casts a shadow, leaving out the parts of its texture that are
see-through (below its material's [alpha cutoff](Scene3d-Material#withAlphaCutoff),
or below 0.5 without one). Since [billboards](#billboard) face the camera, so
do their shadows, which turn when the camera does.

    Scene3d.spriteWithShadow
        (Material.texturedColor treeTexture |> Material.withAlphaCutoff 0.5)
        { width = Length.meters 2, height = Length.meters 3 }
        |> Scene3d.translateBy (Vector3d.meters 0 1.5 0)
        |> Scene3d.uprightBillboard Direction3d.z treePosition

-}
spriteWithShadow : Material.Textured coordinates -> { width : Length, height : Length } -> Entity id coordinates
spriteWithShadow givenMaterial dimensions =
    Entity.sprite { shadow = True } givenMaterial dimensions


{-| Text in the XY plane, rendered from a [`Font`](Scene3d-Font). The first
line's baseline runs along the X axis, and further lines (separated by `\n`)
go down from there; [`alignment`](Scene3d-Font#Alignment) says whether lines
start at, are centered on or end at the origin. `size` is the font size (the
height of an em). Characters the font doesn't have are skipped.

Text can have any uniform material, so it can be lit or glow:

    Scene3d.text (Material.color Color.white)
        font
        { size = Length.centimeters 20, alignment = Font.alignCenter }
        "Hello!"

For labels that always face the camera, use [`billboard`](#billboard) or
[`pixelSizedBillboard`](#pixelSizedBillboard).

-}
text :
    Material.Uniform coordinates
    -> Font
    -> { size : Length, alignment : Scene3d.Font.Alignment }
    -> String
    -> Entity id coordinates
text givenMaterial font options string =
    Entity.text font { material = givenMaterial, size = options.size, alignment = options.alignment } string


{-| Solid, three dimensional text, from the glyphs of an
[`ExtrudedFont`](Scene3d-ExtrudedFont). It's laid out like [`text`](#text):
the first line's baseline runs along the X axis, further lines go down from
there, and `size` is the height of an em. The letters' fronts are in the XY
plane, facing +Z, and they reach back to -Z by the font's depth (times
`size`).

    Scene3d.extrudedTextWithShadow
        (Material.metal { baseColor = Color.orange, roughness = 0.3 })
        font
        { size = Length.meters 1, alignment = Font.alignCenter }
        "Hello!"
        -- stand it up, with its back on the ground
        |> Scene3d.rotateAround Axis3d.x (Angle.degrees 90)

Repeated characters are drawn as [instances](#instances) of the same mesh,
and the letters are closed meshes, so [sliced](#slice) text looks solid too.

-}
extrudedText :
    Material.Uniform coordinates
    -> ExtrudedFont
    -> { size : Length, alignment : Scene3d.Font.Alignment }
    -> String
    -> Entity id coordinates
extrudedText givenMaterial font options string =
    extrudedTextWith False givenMaterial font options string


{-| Like [`extrudedText`](#extrudedText), casting shadows.
-}
extrudedTextWithShadow :
    Material.Uniform coordinates
    -> ExtrudedFont
    -> { size : Length, alignment : Scene3d.Font.Alignment }
    -> String
    -> Entity id coordinates
extrudedTextWithShadow givenMaterial font options string =
    extrudedTextWith True givenMaterial font options string


extrudedTextWith :
    Bool
    -> Material.Uniform coordinates
    -> ExtrudedFont
    -> { size : Length, alignment : Scene3d.Font.Alignment }
    -> String
    -> Entity id coordinates
extrudedTextWith withShadow givenMaterial (Types.ExtrudedFont font) options string =
    let
        size =
            Length.inMeters options.size

        -- where each glyph goes, in ems, by character code
        layoutLine lineIndex line placedSoFar =
            let
                baseline =
                    -font.lineHeight * toFloat lineIndex

                ( placed, width ) =
                    String.foldl
                        (\char ( accumulated, ( penX, previous ) ) ->
                            case Dict.get (Char.toCode char) font.glyphs of
                                Just glyph ->
                                    let
                                        kerning =
                                            previous
                                                |> Maybe.andThen (\previousIndex -> Dict.get (previousIndex * 65536 + glyph.index) font.kerning)
                                                |> Maybe.withDefault 0
                                    in
                                    ( if glyph.shape == Nothing then
                                        accumulated

                                      else
                                        ( Char.toCode char, penX + kerning ) :: accumulated
                                    , ( penX + kerning + glyph.advance, Just glyph.index )
                                    )

                                Nothing ->
                                    ( accumulated, ( penX, previous ) )
                        )
                        ( [], ( 0, Nothing ) )
                        line
                        |> (\( accumulated, ( penX, _ ) ) -> ( accumulated, penX ))

                shift =
                    case options.alignment of
                        Entity.AlignLeft ->
                            0

                        Entity.AlignCenter ->
                            -width / 2

                        Entity.AlignRight ->
                            -width
            in
            List.foldl
                (\( code, x ) dict ->
                    Dict.update code (\existing -> Just (( x + shift, baseline ) :: Maybe.withDefault [] existing)) dict
                )
                placedSoFar
                placed

        placements =
            String.lines string
                |> List.indexedMap Tuple.pair
                |> List.foldl (\( index, line ) dict -> layoutLine index line dict) Dict.empty

        material =
            Types.retypeMaterial givenMaterial

        glyphEntity code positions =
            case Dict.get code font.glyphs |> Maybe.andThen .shape of
                Just shape ->
                    Entity.instances
                        (List.map
                            (\( x, y ) ->
                                Transformation.compose
                                    (Transformation.scaleAbout Point3d.origin size)
                                    (Transformation.translateBy (Vector3d.meters (size * x) (size * y) 0))
                            )
                            positions
                        )
                        (if withShadow then
                            meshWithShadow material shape.mesh shape.shadow

                         else
                            Entity.mesh material shape.mesh
                        )

                Nothing ->
                    Entity.empty
    in
    Dict.foldl (\code positions entities -> glyphEntity code positions :: entities) [] placements
        |> Entity.group


{-| Line segments of a given width in pixels, with round ends. Like
[`point`](#point), only plain materials are supported. (Unlike
[`lineSegment`](#lineSegment) and line segment meshes, which are always one
pixel wide.) [`pick`](#pick) reports which segment it hit as the `index`.
-}
thickLineSegments :
    { width : Quantity Float Pixels }
    -> Material.Plain coordinates
    -> List (LineSegment3d Meters coordinates)
    -> Entity id coordinates
thickLineSegments { width } givenMaterial segments =
    Entity.thickLines width givenMaterial segments


{-| A polyline of a given width in pixels, with round ends and joins.
-}
thickPolyline :
    { width : Quantity Float Pixels }
    -> Material.Plain coordinates
    -> Polyline3d Meters coordinates
    -> Entity id coordinates
thickPolyline { width } givenMaterial givenPolyline =
    Entity.thickLines width givenMaterial (Polyline3d.segments givenPolyline)


{-| Turn an entity to face the camera: its origin goes to the given point, its
X and Y axes point right and up on screen, and its Z axis points towards the
camera. (Its shading and shadows follow, as if the entity had actually been
turned.) Scaling the billboard scales the entity, but other transformations
only move the point.

Billboards in [instanced](#instances) entities are drawn once per copy rather
than instanced.

-}
billboard : Point3d Meters coordinates -> Entity id localCoordinates -> Entity id coordinates
billboard anchor entity =
    Entity.billboard False Nothing anchor entity


{-| Like [`billboard`](#billboard), but the entity stays the same size on
screen however far away it is, at the given number of pixels per meter of it:
text 20 centimeters tall at 80 pixels per meter is 16 pixels tall.

    Scene3d.text (Material.color Color.black)
        font
        { size = Length.centimeters 20, alignment = Font.alignCenter }
        "Label"
        |> Scene3d.pixelSizedBillboard
            (Pixels.float 80 |> Quantity.per (Length.meters 1))
            labelPosition

-}
pixelSizedBillboard : Quantity Float (Rate Pixels Meters) -> Point3d Meters coordinates -> Entity id localCoordinates -> Entity id coordinates
pixelSizedBillboard resolution anchor entity =
    Entity.billboard True
        Nothing
        anchor
        (Entity.scaleAbout Point3d.origin (Pixels.toFloat (Quantity.at resolution (Length.meters 1))) entity)


{-| Like [`billboard`](#billboard), but the entity's Y axis points in the given
up direction, and it only turns around that to face the camera, so it stays
upright when seen from above or below, like trees drawn as sprites (and their
shadows):

    Scene3d.spriteWithShadow treeMaterial
        { width = Length.meters 2, height = Length.meters 3 }
        |> Scene3d.translateBy (Vector3d.meters 0 1.5 0)
        |> Scene3d.uprightBillboard Direction3d.z treePosition

-}
uprightBillboard : Direction3d coordinates -> Point3d Meters coordinates -> Entity id localCoordinates -> Entity id coordinates
uprightBillboard up anchor entity =
    Entity.billboard False (Just up) anchor entity


{-| What [`pick`](#pick) hit:

  - `id`: the id of the innermost entity with an id ([`withId`](#withId))
    that was hit, or `Nothing` if it wasn't inside one.
  - `index`: which copy was hit for [instanced](#instances) entities, which
    point for meshes of points, which segment for [thick lines](#thickLineSegments),
    or which glyph for [text](#text); 0 otherwise.
  - `point`: where it was hit.

-}
type alias Pick id coordinates =
    { id : Maybe id
    , index : Int
    , point : Point3d Meters coordinates
    }


{-| Find out what's under a point on the screen (in pixels from the top left
corner, with Y going down, as from a mouse event), given the same camera, clip
depth, dimensions and entities as used to render the scene:

    Scene3d.pick context
        { camera = camera
        , clipDepth = Length.meters 0.1
        , dimensions = ( Pixels.int 800, Pixels.int 600 )
        , entities = entities
        , point = Point2d.pixels mouseX mouseY
        }
        |> Task.attempt Picked

This renders just the one pixel on the GPU and reads it back, so it's exact
(down to the shape of each triangle) and cheap even for large scenes.
Transparent objects can be picked like opaque ones, and so can
[thick lines](#thickLineSegments), but one pixel wide lines
([`lineSegment`](#lineSegment) and line segment meshes) can't.

-}
pick :
    Context
    ->
        { camera : Camera3d Meters coordinates
        , clipDepth : Length
        , dimensions : ( Quantity Int Pixels, Quantity Int Pixels )
        , entities : List (Entity id coordinates)
        , point : Point2d Pixels screenCoordinates
        }
    -> Task WebGPU.Error (Maybe (Pick id coordinates))
pick (Types.Context context) arguments =
    let
        ( width, height ) =
            arguments.dimensions

        { x, y } =
            Point2d.toPixels arguments.point

        widthInPixels =
            toFloat (Pixels.toInt width)

        heightInPixels =
            toFloat (Pixels.toInt height)

        prepared =
            prepareScene
                { camera = arguments.camera
                , clipDepth = arguments.clipDepth
                , aspectRatio = widthInPixels / heightInPixels
                , supersampling = 1

                -- point sizes are relative to the viewport, which is
                -- magnified to the canvas size
                , viewportWidth = 1
                , viewportHeight = 1
                , multisampled = False
                , dimensionsHeight = heightInPixels
                , toneMapInShader = False
                , screenAmbientOcclusion = False
                , screenReflections = False
                , sharedShadows = False
                , volumetricLight = Nothing
                , temporalAntialiasing = False
                , inView = True
                , viewClip = Nothing
                , screenTexture = context.placeholderTexture
                , pickPixel =
                    Just
                        { x = toFloat (floor x)
                        , y = toFloat (floor y)
                        , width = widthInPixels
                        , height = heightInPixels
                        }
                }
                { lights = noLights
                , exposure = exposureValue 0
                , toneMapping = noToneMapping
                , whiteBalance = Light.daylight
                , entities = arguments.entities
                }

        slotted =
            assignSlots context.builtIn (textureBindGroup context) False 0 [ prepared ]

        pickIds =
            Array.fromList prepared.pickIds

        defaultViewInfo =
            Texture.defaultViewInfo

        instancing =
            context.instancing

        sceneBindGroup =
            BindGroup.lazy context.device
                { label = "elm-3d-scene picking"
                , layout = context.sceneLayout
                , entries =
                    [ { binding = 0, resource = BindGroup.bufferRange { buffer = context.sceneBuffer, offset = 0, size = Just sceneUniformSize } }
                    , { binding = 1, resource = BindGroup.bufferRange { buffer = context.lightBuffer, offset = 0, size = Nothing } }
                    , { binding = 2, resource = BindGroup.bufferRange { buffer = context.shadows.viewBuffer, offset = 0, size = Nothing } }
                    , { binding = 3
                      , resource =
                            BindGroup.textureView
                                (Texture.view { defaultViewInfo | dimension = Just Texture.View2DArray, aspect = Texture.DepthOnly } instancing.pickShadowMap)
                      }
                    , { binding = 4, resource = BindGroup.sampler context.shadows.sampler }
                    , { binding = 5, resource = BindGroup.textureView context.placeholderTexture.view }
                    , { binding = 6, resource = BindGroup.sampler context.transmissionSampler }
                    , { binding = 7, resource = BindGroup.textureView context.placeholderTexture.view }
                    , { binding = 8, resource = BindGroup.bufferRange { buffer = instancing.instanceBuffer, offset = 0, size = Nothing } }
                    , { binding = 9, resource = BindGroup.bufferRange { buffer = instancing.visibleBuffer, offset = 0, size = Nothing } }
                    , { binding = 10, resource = BindGroup.textureView context.placeholderTexture.view }
                    , { binding = 11, resource = BindGroup.bufferRange { buffer = context.clouds.shadowBuffer, offset = 0, size = Nothing } }
                    ]
                        ++ (if context.globalIllumination /= Nothing then
                                [ { binding = 12
                                  , resource =
                                        BindGroup.textureView
                                            (Texture.view { defaultViewInfo | dimension = Just Texture.View2DArray } context.placeholderTexture.texture)
                                  }
                                ]

                            else
                                []
                           )
                        ++ (case context.reflectionProbes of
                                Just probeResources ->
                                    [ { binding = 14, resource = BindGroup.textureView probeResources.placeholder }
                                    , { binding = 15, resource = BindGroup.bufferRange { buffer = probeResources.buffer, offset = 0, size = Nothing } }
                                    ]

                                Nothing ->
                                    []
                           )
                }

        pickDraws scene =
            List.concatMap (drawCommands context False PickPass CullPerMesh)
                (scene.opaqueMeshes ++ scene.transmissiveMeshes ++ scene.transparentMeshes ++ scene.points)

        writeBuffer buffer encoders =
            if List.isEmpty encoders then
                []

            else
                [ Command.writeBuffer { buffer = buffer, offset = 0, data = Encode.encode (Encode.sequence encoders) } ]

        colorAttachment texture =
            { view = Texture.defaultView texture
            , resolveTarget = Nothing
            , depthSlice = Nothing
            , load = RenderPass.Clear { r = 0, g = 0, b = 0, a = 0 }
            , store = RenderPass.Store
            }

        copy texture offset readback =
            Command.copyTextureToBuffer
                { source = Command.textureLocation texture
                , destination = { buffer = readback, layout = { offset = offset, bytesPerRow = 256, rowsPerImage = Nothing } }
                , size = { width = 1, height = 1, depthOrArrayLayers = 1 }
                }

        commands readback =
            List.concat
                [ writeBuffer context.sceneBuffer slotted.sceneUniforms
                , writeBuffer context.drawBuffer (List.map encodeDrawUniforms slotted.draws)
                , writeBuffer instancing.instanceBuffer slotted.instanceData
                , [ Command.renderPass
                        { label = "elm-3d-scene picking"
                        , colorAttachments = [ colorAttachment instancing.pickPosition, colorAttachment instancing.pickIds ]
                        , depthStencilAttachment =
                            Just
                                { view = Texture.defaultView instancing.pickDepth
                                , depth = RenderPass.ReadWrite { load = RenderPass.Clear 0, store = RenderPass.Discard }
                                , stencil = RenderPass.Unused
                                }
                        , occlusionQuerySet = Nothing
                        , timestampWrites = Nothing
                        }
                        (RenderPass.setBindGroupWithOffsets 1 context.drawBindGroup [ 0 ]
                            :: RenderPass.setBindGroup 2 context.noTextures
                            :: List.concatMap
                                (\scene -> sceneCommands context sceneBindGroup False scene (pickDraws scene))
                                slotted.scenes
                        )
                  , copy instancing.pickPosition 0 readback
                  , copy instancing.pickIds 256 readback
                  ]
                ]

        decoder =
            Decode.map3
                (\( px, py, pz ) hit ( id, index ) ->
                    if hit == 0 then
                        Nothing

                    else
                        Just
                            { id = Array.get (id - 1) pickIds
                            , index = index
                            , point = Point3d.meters px py pz
                            }
                )
                (Decode.map3 (\a b c -> ( a, b, c )) (Decode.float32 LE) (Decode.float32 LE) (Decode.float32 LE))
                (Decode.float32 LE)
                (Decode.bytes 240
                    |> Decode.andThen (\_ -> Decode.map2 Tuple.pair (Decode.unsignedInt32 LE) (Decode.unsignedInt32 LE))
                )
    in
    Buffer.create context.device
        { label = "elm-3d-scene pick readback"
        , size = 512
        , usage = [ Buffer.MapRead, Buffer.CopyDestination ]
        }
        |> Task.andThen
            (\readback ->
                Command.submit context.device (commands readback)
                    |> Task.andThen (\() -> Buffer.read { buffer = readback, offset = 0, size = Just 512 })
                    |> Task.andThen
                        (\bytes ->
                            Buffer.destroy readback
                                |> Task.mapError never
                                |> Task.map (\() -> Decode.decode decoder bytes |> Maybe.andThen identity)
                        )
            )


{-| Group a list of entities into a single entity. This combined entity can then
be transformed, grouped with other entities, etc.
-}
group : List (Entity id coordinates) -> Entity id coordinates
group entities =
    Entity.group entities


{-| Rotate an entity around a given axis by a given angle.
-}
rotateAround : Axis3d Meters coordinates -> Angle -> Entity id coordinates -> Entity id coordinates
rotateAround axis angle entity =
    Entity.rotateAround axis angle entity


{-| Translate (move) an entity by a given displacement vector.
-}
translateBy : Vector3d Meters coordinates -> Entity id coordinates -> Entity id coordinates
translateBy displacement entity =
    Entity.translateBy displacement entity


{-| Translate an entity in a given direction by a given distance.
-}
translateIn : Direction3d coordinates -> Length -> Entity id coordinates -> Entity id coordinates
translateIn direction distance entity =
    Entity.translateIn direction distance entity


{-| Scale an entity about a given point by a given scale.
-}
scaleAbout : Point3d Meters coordinates -> Float -> Entity id coordinates -> Entity id coordinates
scaleAbout centerPoint scale entity =
    Entity.scaleAbout centerPoint scale entity


{-| Mirror an entity across a plane.
-}
mirrorAcross : Plane3d Meters coordinates -> Entity id coordinates -> Entity id coordinates
mirrorAcross plane entity =
    Entity.mirrorAcross plane entity


{-| Cut an entity along a plane, keeping the part on the side the plane's
normal points to. The plane is in the entity's coordinates, so it moves with
any transformations applied afterwards: a sliced piece can be moved, spun or
thrown away from the rest.

    -- the top half of a sphere of radius 1
    Scene3d.sphere material (Sphere3d.withRadius (Length.meters 1) Point3d.origin)
        |> Scene3d.clip Plane3d.xy

Closed meshes (ones whose back faces are culled, like [`block`](#block),
[`sphere`](#sphere), [`cylinder`](#cylinder) and [`cone`](#cone), and
[`Mesh.cullBackFaces`](Scene3d-Mesh#cullBackFaces) meshes) look solid: the
cut surface is filled in with their material (its constant values, without
textures). Open surfaces like quads just stop at the plane, as do shadows.

Clipping an already clipped entity cuts it again, up to four planes per
entity (more are ignored); planes in instanced entities count per instance.
Cuts are per pixel: the entity is still culled and drawn as a whole (closed
meshes twice, the second time for the cut surface), and its bounding box
doesn't change. Transparent meshes are cut without filling in the cut surface.

-}
clip : Plane3d Meters coordinates -> Entity id coordinates -> Entity id coordinates
clip plane entity =
    Entity.clip plane entity


{-| Cut an entity along a plane into two pieces: the part on the side the
plane's normal points to, and the part behind the plane (see [`clip`](#clip)).

    slices : Entity id WorldCoordinates
    slices =
        let
            { front, back } =
                Scene3d.slice Plane3d.yz melon
        in
        Scene3d.group
            [ front |> Scene3d.translateIn Direction3d.x (Length.centimeters 5)
            , back |> Scene3d.translateIn Direction3d.negativeX (Length.centimeters 5)
            ]

-}
slice : Plane3d Meters coordinates -> Entity id coordinates -> { front : Entity id coordinates, back : Entity id coordinates }
slice plane entity =
    { front = Entity.clip plane entity
    , back = Entity.clip (Plane3d.reverseNormal plane) entity
    }


{-| Project a material onto the opaque surfaces inside a box, along the box's
negative Z direction: the box's X and Y directions become the material's
texture coordinates (0 to 1 across the box), so a decal of a poster is as wide
and tall as the poster, and as deep as how far in front of and behind the wall
it should reach.

    poster =
        Scene3d.decal (Material.texturedNonmetal { baseColor = posterTexture, roughness = Material.constant 0.8 })
            (Block3d.centeredOn
                (Frame3d.atPoint (Point3d.meters 0 3.95 1.5) |> Frame3d.rotateAround Axis3d.x (Angle.degrees 90))
                ( Length.meters 0.6, Length.meters 0.9, Length.centimeters 20 )
            )

Decals are lit like the surfaces they're on (with their own normal map,
roughness and so on, keeping the surface's shape), and see-through parts of
their textures let the surface show through, so color textures with alpha
work best. They fade out on surfaces that don't face the box's +Z direction,
instead of stretching down their sides. Everything opaque inside the box gets
the decal, also things moving through it, but not transparent and
transmissive objects, points, sprites or text, which are drawn over decals.

Decals are drawn per pixel over the screen area of their box, with the depth
prepass that ambient occlusion also uses (which they turn on), so many small
decals are cheap and a few huge ones less so. Mirrors, portals and
`renderToTexture` don't show them.

-}
decal : Material.Material coordinates attributes -> Block3d Meters coordinates -> Entity id coordinates
decal givenMaterial givenBlock =
    Entity.decal givenMaterial givenBlock


{-| Draw a line of the given color and width around the parts of an entity
that can be seen, on top of everything in front of it.

    -- the entity under the mouse
    if Just id == hovered then
        entity |> Scene3d.outline { color = Color.rgb255 255 200 60, width = Pixels.float 3 }

    else
        entity

Outlines follow the entity's silhouette in the image (with see-through parts
of textures and clipped parts left out), antialiased, in exactly the given
color (they're not lit or tone mapped). Several outlined entities touching
each other get one outline around them all. Meshes, quads and sprites can be
outlined, but not points, text or lines. Up to 16 different outlines (colors
and widths) can be in a frame, widths up to about 30 pixels, and mirrors,
portals and `renderToTexture` don't show outlines. An outline inside another
outlined entity replaces it.

-}
outline : { color : Color, width : Quantity Float Pixels } -> Entity id coordinates -> Entity id coordinates
outline { color, width } entity =
    outlined
        { color = colorRecord color
        , hiddenColor = colorRecord color
        , width = Pixels.toFloat width
        , throughWalls = False
        }
        entity


{-| Like [`outline`](#outline), but around the whole entity, also the parts of
it behind other things, where the outline has `hiddenColor` instead: units
seen through walls, or the selected one of a pile of things.

    Scene3d.outlineThroughWalls
        { color = Color.white
        , hiddenColor = Color.rgba 1 1 1 0.4
        , width = Pixels.float 2
        }
        selectedUnit

-}
outlineThroughWalls : { color : Color, hiddenColor : Color, width : Quantity Float Pixels } -> Entity id coordinates -> Entity id coordinates
outlineThroughWalls { color, hiddenColor, width } entity =
    outlined
        { color = colorRecord color
        , hiddenColor = colorRecord hiddenColor
        , width = Pixels.toFloat width
        , throughWalls = True
        }
        entity


outlined : Types.OutlineStyle -> Entity id coordinates -> Entity id coordinates
outlined style (Types.Entity node) =
    case node of
        EmptyNode ->
            Types.Entity EmptyNode

        _ ->
            Types.Entity (Outlined { style | width = max 0 style.width } node)


colorRecord : Color -> { r : Float, g : Float, b : Float, a : Float }
colorRecord color =
    let
        { red, green, blue, alpha } =
            Color.toRgba color
    in
    { r = red, g = green, b = blue, a = alpha }


{-| Turn an entity's surfaces into a mirror, reflecting the scene across a
plane (in the entity's coordinates, so the mirror moves with it), multiplied
by a tint.

    bathroomMirror =
        Scene3d.quad (Material.matte Color.white) p1 p2 p3 p4
            |> Scene3d.mirror { plane = Plane3d.yz, tint = Color.rgb 0.9 0.92 0.92 }

The surfaces should lie in the plane (otherwise the reflection is still
across it). The entity is drawn with the reflection instead of its materials,
unlit, and casts shadows like before. Each mirror in view adds a view, of the
whole canvas, rendered before the scene. Mirrors in [instanced](#instances)
entities, or in mirrors and portals, keep their materials.

-}
mirror : { plane : Plane3d Meters coordinates, tint : Color } -> Entity id coordinates -> Entity id coordinates
mirror { plane, tint } (Types.Entity node) =
    let
        origin =
            Point3d.toMeters (Plane3d.originPoint plane)

        normal =
            Direction3d.unwrap (Plane3d.normalDirection plane)

        (LinearRgb linear) =
            ColorConversions.colorToLinearRgb tint
    in
    Types.Entity
        (ScreenSurface
            (Types.MirrorSurface
                { plane = { px = origin.x, py = origin.y, pz = origin.z, nx = normal.x, ny = normal.y, nz = normal.z }
                , tint = { x = linear.x, y = linear.y, z = linear.z }
                }
            )
            node
        )


{-| Turn an entity's surfaces into a portal: looking through them shows the
scene as seen from `to`, where `from` is (both frames in the entity's
coordinates). What's behind `to` (on the side of its negative Z axis) is
shown; put the portal's surfaces in the XY plane of `from`.

    -- a doorway at the origin facing +Y looking out of a doorway 10 meters
    -- away facing the other way
    Scene3d.quad material p1 p2 p3 p4
        |> Scene3d.portal
            { from = Frame3d.atOrigin |> Frame3d.rotateAround Axis3d.x (Angle.degrees 90)
            , to =
                Frame3d.atPoint (Point3d.meters 10 0 0)
                    |> Frame3d.rotateAround Axis3d.x (Angle.degrees -90)
            }

A pair of portals showing each other's sides makes a passage from one place to
another. Like [`mirror`](#mirror)s, each portal in view adds a canvas-sized
view, and portals in instanced entities, or in mirrors and portals, keep their
materials.

-}
portal : { from : Frame3d Meters coordinates defines, to : Frame3d Meters coordinates defines } -> Entity id coordinates -> Entity id coordinates
portal { from, to } (Types.Entity node) =
    Types.Entity
        (ScreenSurface
            (Types.PortalSurface { from = frameData from, to = frameData to })
            node
        )


{-| A reflection probe: the scene seen from `position`, rendered into a cube
map every frame, which shiny surfaces inside `box` reflect in place of the
environment (and the reflections of [soft lights](Scene3d-Light#soft)). Use one
per room, or for any space whose surroundings the environment doesn't look
like: indoors, under bridges, in streets between tall buildings. The probe
doesn't draw anything itself.

Reflections are projected onto the walls of the box: a floor or a chrome ball
in a room reflects the room's walls where they really are, as long as the box
is the shape of the room (it's aligned with the coordinate axes after any
transformations). They fade out over a short distance outside the box, and
where boxes overlap the smallest one wins. Put the probe somewhere with a clear
view, around head height for example.

Every probe renders the scene six times a frame (at 128 x 128 pixels, without
antialiasing, with the scene's shadows, but without transmissive objects,
water, fog, clouds, particles, the effects, or reflections from probes), so it
costs about as much as a few small mirrors; a canvas renders at most four.
Reflections of things inside the box are projected onto its walls too, so
they're out of place, more so the further they are from the walls. Only opaque meshes with physically
based materials get reflections from probes. Probes need a device that can
bind 18 textures in fragment shaders, which [`init`](#init) asks for; with
[`initWith`](#initWith), ask for at least 18 `maxSampledTexturesPerShaderStage`
when requesting the device. Without that, they do nothing. [Screen space
reflections](#screenSpaceReflections) still take over where they find
something.

-}
reflectionProbe : { position : Point3d Meters coordinates, box : BoundingBox3d Meters coordinates } -> Entity id coordinates
reflectionProbe { position, box } =
    let
        extrema =
            BoundingBox3d.extrema box
    in
    Types.Entity
        (ReflectionProbeNode
            { position = Point3d.toMeters position
            , min = { x = Length.inMeters extrema.minX, y = Length.inMeters extrema.minY, z = Length.inMeters extrema.minZ }
            , max = { x = Length.inMeters extrema.maxX, y = Length.inMeters extrema.maxY, z = Length.inMeters extrema.maxZ }
            }
        )


{-| Render a scene into a [`RenderTarget`](Scene3d-RenderTarget) every frame,
for its [texture](Scene3d-RenderTarget#texture) to be shown in materials: TV
screens, security monitors, rear-view mirrors, minimaps.

The entity draws nothing itself; put it in the scene that shows the texture.
The camera and entities are in the scene's coordinates (transforming the
entity doesn't move them), and the rendered scene is tone mapped with the
given exposure and tone mapping, like [`custom`](#custom). It uses the scene's
antialiasing (multisampling, or none), and has the limitations of
[views](#mirrors-portals-and-screens). Render targets rendered into inside
rendered scenes are ignored.

-}
renderToTexture :
    RenderTarget
    ->
        { camera : Camera3d Meters coordinates
        , clipDepth : Length
        , lights : Lights coordinates
        , exposure : Exposure
        , toneMapping : ToneMapping
        , whiteBalance : Chromaticity
        , background : Background coordinates
        , entities : List (Entity id coordinates)
        }
    -> Entity id coordinates
renderToTexture (Types.RenderTarget target) arguments =
    let
        (Lights sceneLights) =
            arguments.lights

        (Exposure luminance) =
            arguments.exposure
    in
    Types.Entity
        (RenderToTexture
            { target = target
            , camera = viewCameraData arguments.camera
            , clipDepth = Length.inMeters arguments.clipDepth
            , lights = List.map (\(Types.Light light) -> Types.Light light) sceneLights.lights
            , numShadowCasters = sceneLights.numShadowCasters
            , environment = sceneLights.environment
            , exposure = Luminance.inNits luminance
            , toneMapping = toneMappingParameters arguments.toneMapping
            , whiteBalance = arguments.whiteBalance
            , background =
                case arguments.background of
                    BackgroundColor color ->
                        Types.ViewBackgroundColor color

                    SkyboxBackground environment ->
                        Types.ViewSkybox environment
            , entities = Group (List.map (\(Types.Entity entityNode) -> entityNode) arguments.entities)
            }
        )


{-| Blend in the [morph targets](Scene3d-Mesh#withMorphTargets) of the meshes
of an entity, with one weight per target (missing weights are 0): each vertex
moves by the sum of its targets' deltas times their weights. This happens on
the GPU, so the weights can change every frame (like animated glTF weights).
Meshes without morph targets are unaffected.
-}
morph : List Float -> Entity id coordinates -> Entity id coordinates
morph weights entity =
    Entity.morph weights entity


{-| A joint of a skeleton (a bone), which moves the vertices of a
[skinned mesh](Scene3d-Mesh#withSkin) that follow it.
-}
type Joint coordinates
    = Joint Mat4 (Maybe Mat4)


{-| A joint that has moved from where it was when the mesh was made (its bind
pose, `bindFrame`) to `frame`, taking the vertices that follow it along; both
frames are in the entity's coordinates. For example, an elbow joint whose
frame has its origin at the elbow, rotated about its axis to bend the arm.
-}
joint : { bindFrame : Frame3d Meters coordinates defines, frame : Frame3d Meters coordinates defines } -> Joint coordinates
joint { bindFrame, frame } =
    Joint (Math.Matrix4.mul (frameMatrix frame) (inverseFrameMatrix bindFrame)) (Just (frameMatrix frame))


{-| A joint given directly by the affine transformation it applies to the
vertices that follow it, from the mesh's coordinates to the entity's (like
glTF's joint matrices: a joint's transformation times its inverse bind
matrix). Unlike [`joint`](#joint) this can include any scaling.
-}
jointFromMatrix : Mat4 -> Joint coordinates
jointFromMatrix matrix =
    Joint matrix Nothing


{-| Position the [skinned meshes](Scene3d-Mesh#withSkin) of an entity with a
skeleton: each vertex moves with its joints (indices into this list),
blended by its weights. This happens on the GPU, so skeletons can move every
frame. Meshes that aren't skinned are unaffected.
-}
skin : List (Joint coordinates) -> Entity id coordinates -> Entity id coordinates
skin joints entity =
    Entity.skin False (List.map jointMatrix joints) (List.map skeletonJoint joints) entity


{-| Like [`skin`](#skin), blending the joints' rotations as dual quaternions
instead of blending their matrices. Where joints twist or bend a lot (wrists,
shoulders), blended matrices shrink the mesh (the "candy wrapper" effect),
while blended rotations keep its volume. Any scaling in the joints is blended
separately, as matrices. It costs a little more on the GPU and moves vertices
differently from what glTF files are made for (blended matrices), so it's
something to try on models that pinch.
-}
dualQuaternionSkin : List (Joint coordinates) -> Entity id coordinates -> Entity id coordinates
dualQuaternionSkin joints entity =
    Entity.skin True (List.map jointMatrix joints) (List.map skeletonJoint joints) entity


jointMatrix : Joint coordinates -> Mat4
jointMatrix (Joint matrix _) =
    matrix


skeletonJoint : Joint coordinates -> Maybe Types.SkeletonJoint
skeletonJoint (Joint _ frame) =
    Maybe.map (\givenFrame -> { frame = givenFrame, parent = Nothing }) frame


frameMatrix : Frame3d Meters coordinates defines -> Mat4
frameMatrix frame =
    let
        o =
            Point3d.toMeters (Frame3d.originPoint frame)

        x =
            Direction3d.unwrap (Frame3d.xDirection frame)

        y =
            Direction3d.unwrap (Frame3d.yDirection frame)

        z =
            Direction3d.unwrap (Frame3d.zDirection frame)
    in
    { m11 = x.x
    , m12 = y.x
    , m13 = z.x
    , m14 = o.x
    , m21 = x.y
    , m22 = y.y
    , m23 = z.y
    , m24 = o.y
    , m31 = x.z
    , m32 = y.z
    , m33 = z.z
    , m34 = o.z
    , m41 = 0
    , m42 = 0
    , m43 = 0
    , m44 = 1
    }


{-| The inverse of `frameMatrix` (the transpose of its rotation, for frames'
orthonormal axes).
-}
inverseFrameMatrix : Frame3d Meters coordinates defines -> Mat4
inverseFrameMatrix frame =
    let
        o =
            Point3d.toMeters (Frame3d.originPoint frame)

        x =
            Direction3d.unwrap (Frame3d.xDirection frame)

        y =
            Direction3d.unwrap (Frame3d.yDirection frame)

        z =
            Direction3d.unwrap (Frame3d.zDirection frame)
    in
    { m11 = x.x
    , m12 = x.y
    , m13 = x.z
    , m14 = -(x.x * o.x + x.y * o.y + x.z * o.z)
    , m21 = y.x
    , m22 = y.y
    , m23 = y.z
    , m24 = -(y.x * o.x + y.y * o.y + y.z * o.z)
    , m31 = z.x
    , m32 = z.y
    , m33 = z.z
    , m34 = -(z.x * o.x + z.y * o.y + z.z * o.z)
    , m41 = 0
    , m42 = 0
    , m43 = 0
    , m44 = 1
    }


{-| Take an entity that is defined in a 'local' coordinate system and convert
it to a 'global' coordinate system.
-}
placeIn : Frame3d Meters coordinates { defines : localCoordinates } -> Entity id localCoordinates -> Entity id coordinates
placeIn frame entity =
    Entity.placeIn frame entity


{-| Convert an entity from a global to a local coordinate system.
-}
relativeTo : Frame3d Meters coordinates { defines : localCoordinates } -> Entity id coordinates -> Entity id localCoordinates
relativeTo frame entity =
    Entity.relativeTo frame entity


{-| A `Lights` value represents the set of all lights in a scene. Only the first
eight lights that cast shadows actually do so.

The functions below take up to eight lights, with the type system
guaranteeing these constraints; [`lights`](#lights) takes any number of
lights.

-}
type Lights coordinates
    = Lights
        { -- in the order the shader sees them: shadow casters first
          lights : List (Light coordinates ())
        , numShadowCasters : Int
        , environment : Maybe Types.EnvironmentData
        }


lightCastsShadows : Light coordinates castsShadows -> Bool
lightCastsShadows (Types.Light properties) =
    properties.castsShadows


isEnabled : Light coordinates castsShadows -> Bool
isEnabled (Types.Light properties) =
    properties.type_ /= 0


eraseLight : Light coordinates castsShadows -> Light coordinates ()
eraseLight (Types.Light light) =
    Types.Light light


{-| Put the lights that cast shadows first (only the first eight of them get
shadows), and leave out disabled lights.
-}
lightsWithShadowCasters : List (Light coordinates ()) -> List (Light coordinates ()) -> Lights coordinates
lightsWithShadowCasters possibleShadowCasters otherLights =
    let
        ( shadowCasters, nonShadowCasters ) =
            List.partition lightCastsShadows possibleShadowCasters
    in
    Lights
        { lights = shadowCasters ++ List.filter isEnabled (nonShadowCasters ++ otherLights)
        , numShadowCasters = min Types.maxShadowCasters (List.length shadowCasters)
        , environment = Nothing
        }


{-| No lights at all! You don't need lights if you're only using materials
like [`color`](Scene3d-Material#color) or [`emissive`](Scene3d-Material#emissive) (since those
materials don't react to external light anyways). But in that case it might be
simplest to use [`Scene3d.unlit`](Scene3d#unlit) instead of [`Scene3d.custom`](Scene3d#custom)
so that you don't have to explicitly provide a `Lights` value at all.
-}
noLights : Lights coordinates
noLights =
    Lights { lights = [], numShadowCasters = 0, environment = Nothing }


{-| Any number of lights. Lights that may cast shadows (point and directional
lights created with [`Light.castsShadows`](Scene3d-Light#castsShadows)) go in
`shadowCasters`, all other lights in `others`:

    Scene3d.lights
        { shadowCasters = [ sun ]
        , others = sky :: List.map streetLight streetLightPositions
        }

Only the first eight lights that actually cast shadows get them; any further
shadow-casting lights light the scene as if they didn't cast shadows. Every
light adds to the cost of rendering each pixel, but scenes with dozens of lights
are fine.

-}
lights :
    { shadowCasters : List (Light coordinates Bool)
    , others : List (Light coordinates Never)
    }
    -> Lights coordinates
lights { shadowCasters, others } =
    lightsWithShadowCasters (List.map eraseLight shadowCasters) (List.map eraseLight others)


{-| Light the scene with a single light.
-}
oneLight : Light coordinates a -> Lights coordinates
oneLight light =
    Lights
        { lights = List.filter isEnabled [ eraseLight light ]
        , numShadowCasters =
            if lightCastsShadows light then
                1

            else
                0
        , environment = Nothing
        }


{-| Add light from an [environment](Scene3d-Environment) (a sky or a cube map)
to the given lights: physically based materials reflect it, blurrier the rougher
they are, and matte materials are lit by it from all directions.

    Scene3d.oneLight (Environment.sun (Light.castsShadows True) sky)
        |> Scene3d.withEnvironment (Environment.sky sky)

Environment lighting is not blocked by shadows (use ambient occlusion maps for
that), but scales with any [ambient occlusion](Scene3d-Material#pbr) of the
material.

-}
withEnvironment : Environment coordinates -> Lights coordinates -> Lights coordinates
withEnvironment (Types.Environment environment) (Lights properties) =
    Lights { properties | environment = Just environment }


{-| Light the scene with two lights.
-}
twoLights :
    Light coordinates a
    -> Light coordinates b
    -> Lights coordinates
twoLights first second =
    lightsWithShadowCasters [ eraseLight first, eraseLight second ] []


{-| Light the scene with three lights.
-}
threeLights :
    Light coordinates a
    -> Light coordinates b
    -> Light coordinates c
    -> Lights coordinates
threeLights first second third =
    lightsWithShadowCasters [ eraseLight first, eraseLight second, eraseLight third ] []


{-| Light the scene with four lights.
-}
fourLights :
    Light coordinates a
    -> Light coordinates b
    -> Light coordinates c
    -> Light coordinates d
    -> Lights coordinates
fourLights first second third fourth =
    lightsWithShadowCasters [ eraseLight first, eraseLight second, eraseLight third, eraseLight fourth ] []


{-| Light the scene with five lights.
-}
fiveLights :
    Light coordinates a
    -> Light coordinates b
    -> Light coordinates c
    -> Light coordinates d
    -> Light coordinates Never
    -> Lights coordinates
fiveLights first second third fourth fifth =
    lightsWithShadowCasters
        [ eraseLight first, eraseLight second, eraseLight third, eraseLight fourth ]
        [ eraseLight fifth ]


{-| Light the scene with six lights.
-}
sixLights :
    Light coordinates a
    -> Light coordinates b
    -> Light coordinates c
    -> Light coordinates d
    -> Light coordinates Never
    -> Light coordinates Never
    -> Lights coordinates
sixLights first second third fourth fifth sixth =
    lightsWithShadowCasters
        [ eraseLight first, eraseLight second, eraseLight third, eraseLight fourth ]
        [ eraseLight fifth, eraseLight sixth ]


{-| Light the scene with seven lights.
-}
sevenLights :
    Light coordinates a
    -> Light coordinates b
    -> Light coordinates c
    -> Light coordinates d
    -> Light coordinates Never
    -> Light coordinates Never
    -> Light coordinates Never
    -> Lights coordinates
sevenLights first second third fourth fifth sixth seventh =
    lightsWithShadowCasters
        [ eraseLight first, eraseLight second, eraseLight third, eraseLight fourth ]
        [ eraseLight fifth, eraseLight sixth, eraseLight seventh ]


{-| Light the scene with eight lights.
-}
eightLights :
    Light coordinates a
    -> Light coordinates b
    -> Light coordinates c
    -> Light coordinates d
    -> Light coordinates Never
    -> Light coordinates Never
    -> Light coordinates Never
    -> Light coordinates Never
    -> Lights coordinates
eightLights first second third fourth fifth sixth seventh eighth =
    lightsWithShadowCasters
        [ eraseLight first, eraseLight second, eraseLight third, eraseLight fourth ]
        [ eraseLight fifth, eraseLight sixth, eraseLight seventh, eraseLight eighth ]


encodeLight : Light coordinates () -> Encode.Encoder
encodeLight (Types.Light light) =
    Encode.sequence
        [ f32 light.x
        , f32 light.y
        , f32 light.z
        , f32 light.type_
        , f32 light.r
        , f32 light.g
        , f32 light.b
        , f32 light.parameter
        , f32 light.dx
        , f32 light.dy
        , f32 light.dz
        , f32 light.cosCone
        , f32 light.ex
        , f32 light.ey
        , f32 light.ez
        , f32 light.size
        ]



----- BACKGROUND -----


{-| Specifies the background used when rendering a scene: a constant color, or
a [skybox](#skybox).
-}
type Background coordinates
    = BackgroundColor Color
    | SkyboxBackground Types.EnvironmentData


{-| A fully transparent background.
-}
transparentBackground : Background coordinates
transparentBackground =
    backgroundColor (Color.rgba 0 0 0 0)


{-| A custom background color.
-}
backgroundColor : Color -> Background coordinates
backgroundColor color =
    BackgroundColor color


{-| Show an [environment](Scene3d-Environment) behind everything, such as a
procedural sky (including the sun) or a loaded cube map. It is exposed and tone
mapped like the first scene passed to [`composite`](#composite).
-}
skybox : Environment coordinates -> Background coordinates
skybox (Types.Environment environment) =
    SkyboxBackground environment



----- RENDERING -----


{-| A draw placed in the scene: a `Draw` from an entity together with the
transformation accumulated from the entity tree, the pick id of the innermost
entity with an id it's in (0 for none, see `pick`), for instanced draws, how
it's instanced (the transformation is then relative to the instanced entity),
and for text and thick lines, their batch of quads.
-}
type alias PlacedDraw =
    { draw : Draw
    , transformation : Transformation

    -- scaling along the mesh's own axes before the transformation (see
    -- `Entity.preScale`)
    , preScale : ( Float, Float, Float )
    , pickId : Int
    , instancing : Maybe Instancing
    , batch : Maybe Types.Batch

    -- the bounding sphere in world coordinates of a mesh or shadow that isn't
    -- instanced, for culling it on the GPU (see `DrawCullJob` in the shaders)
    , sphere : Maybe { x : Float, y : Float, z : Float, radius : Float }

    -- the clip planes of the `Clipped` nodes it's in, in world coordinates
    -- (see `SLICING` in the shaders)
    , clip : List WorldPlane

    -- in the view of a mirror or portal, the plane through it, keeping what
    -- it shows (see `screenViews`)
    , viewClip : Maybe WorldPlane

    -- the outline of the innermost `Outlined` node it's in
    , outline : Maybe Types.OutlineStyle
    }


{-| A plane in world coordinates: a point is on its kept side if
`x * point.x + y * point.y + z * point.z + w >= 0`.
-}
type alias WorldPlane =
    { x : Float, y : Float, z : Float, w : Float }


{-| The most clip planes a draw can have (see `Scene3d.clip`).
-}
maxClipPlanes : Int
maxClipPlanes =
    4


{-| A clip plane in world coordinates.
-}
worldPlane : Transformation -> Types.ClipPlane -> WorldPlane
worldPlane t plane =
    let
        scale =
            t.scale

        px =
            t.px + scale * (plane.px * t.ix + plane.py * t.jx + plane.pz * t.kx)

        py =
            t.py + scale * (plane.px * t.iy + plane.py * t.jy + plane.pz * t.ky)

        pz =
            t.pz + scale * (plane.px * t.iz + plane.py * t.jz + plane.pz * t.kz)

        nx =
            plane.nx * t.ix + plane.ny * t.jx + plane.nz * t.kx

        ny =
            plane.nx * t.iy + plane.ny * t.jy + plane.nz * t.ky

        nz =
            plane.nx * t.iz + plane.ny * t.jz + plane.nz * t.kz
    in
    { x = nx, y = ny, z = nz, w = -(nx * px + ny * py + nz * pz) }


{-| How a draw is instanced: which of its scene's instance groups (`Instanced`
nodes) it belongs to and how many instances that has, the transformation of
the instanced entity, the bounding sphere of the draw relative to the instanced
entity (for GPU culling), and whether the copies end up right handed.
-}
type alias Instancing =
    { group : Int
    , count : Int
    , parent : Transformation
    , sphere : { x : Float, y : Float, z : Float, radius : Float }
    , isRightHanded : Bool
    }


placedIsRightHanded : PlacedDraw -> Bool
placedIsRightHanded placed =
    case placed.instancing of
        Just instancing ->
            instancing.isRightHanded

        Nothing ->
            placed.transformation.isRightHanded


type alias CollectedDraws id =
    { opaqueMeshes : List PlacedDraw
    , transmissiveMeshes : List PlacedDraw
    , transparentMeshes : List PlacedDraw

    -- the boxes of decals (see `fsDecal`)
    , decals : List PlacedDraw

    -- points, and the sprites, text and thick lines drawn after the opaque
    -- meshes with them
    , points : List PlacedDraw
    , shadows : List PlacedDraw

    -- world space bounds of shadow casters, and of everything
    , casterBounds : Maybe Shadows.Box
    , bounds : Maybe Shadows.Box

    -- instanced entities (latest first) and the ids of entities with ids (latest
    -- first)
    , instanceGroups : List Types.Instances
    , instanceGroupCount : Int
    , pickIds : List id
    , pickCount : Int

    -- whether to show the statistics panel (see `debugStatistics`)
    , statistics : Bool

    -- compute work for the frame (see `isosurface`), latest first
    , computeJobs : List Types.ComputeJob

    -- particle systems (see `particles`), latest first
    , particles : List Types.ParticleDraw

    -- fog in world coordinates (see `fog`), latest first
    , fogs : List Types.Fog

    -- clouds in world coordinates (see `clouds`), latest first
    , clouds : List Types.Clouds

    -- water surfaces in world coordinates (see `water`), latest first
    , waters : List Types.Water

    -- global illumination in world coordinates (see `globalIllumination`),
    -- latest first
    , globalIlluminations : List Types.GlobalIllumination

    -- mirrors and portals whose surfaces are in view (see `mirror`), latest
    -- first, and how many were numbered
    , screens : List ScreenRequest
    , screenCount : Int

    -- views rendered into textures (see `renderToTexture`), latest first
    , renderViews : List (Types.RenderView id)

    -- reflection probes in world coordinates (see `reflectionProbe`), latest
    -- first
    , reflectionProbes : List Types.ReflectionProbe
    }


{-| A mirror or portal, its number among its scene's, and the transformation
of its node.
-}
type alias ScreenRequest =
    { index : Int
    , surface : Types.Surface
    , transformation : Transformation
    }


emptyCollectedDraws : CollectedDraws id
emptyCollectedDraws =
    { opaqueMeshes = []
    , transmissiveMeshes = []
    , transparentMeshes = []
    , decals = []
    , points = []
    , shadows = []
    , casterBounds = Nothing
    , bounds = Nothing
    , instanceGroups = []
    , instanceGroupCount = 0
    , pickIds = []
    , pickCount = 0
    , statistics = False
    , computeJobs = []
    , particles = []
    , fogs = []
    , clouds = []
    , waters = []
    , globalIlluminations = []
    , screens = []
    , screenCount = 0
    , renderViews = []
    , reflectionProbes = []
    }


{-| What applies to the part of the entity tree being collected: the view
frustum, the camera (for billboards), the current pick id, and whether it's
inside an instanced entity.
-}
type alias CollectContext =
    { frustum : Frustum
    , camera : BillboardCamera
    , pickId : Int
    , instancing : Maybe InstancedSubtree

    -- the scaling of the `PreScaled` nodes the current node is in
    , preScale : ( Float, Float, Float )

    -- the clip planes of the `Clipped` nodes the current node is in
    , clip : List WorldPlane

    -- in the view of a mirror or portal: the plane keeping what it shows
    , viewClip : Maybe WorldPlane

    -- in a view (of a mirror, portal or `renderToTexture`), where mirrors
    -- and portals show their own materials and there are no more views
    , inView : Bool

    -- the stand-in texture for the views of mirrors and portals (see
    -- `screenSurfaceDraw`)
    , screenTexture : Types.TextureData

    -- the mirror or portal whose surface is being collected
    , screen : Maybe { index : Int, surface : Types.Surface }

    -- the outline of the innermost `Outlined` node the current node is in
    , outline : Maybe Types.OutlineStyle

    -- inside a `Decal` node, whose meshes are decal boxes
    , decal : Bool
    }


{-| What billboards need to face the camera: its axes and eye point in world
coordinates, and how big a pixel is (at a distance of one meter in front of
the camera for perspective projections, anywhere for orthographic ones).
-}
type alias BillboardCamera =
    { xDirection : { x : Float, y : Float, z : Float }
    , yDirection : { x : Float, y : Float, z : Float }
    , zDirection : { x : Float, y : Float, z : Float }
    , eyePoint : { x : Float, y : Float, z : Float }
    , pixelSize : Float
    , isPerspective : Bool
    }


{-| The transformation that turns a billboard (whose own coordinates are given
by `transformation`) to face the camera.
-}
billboardTransformation : BillboardCamera -> Transformation -> Types.Billboard -> Transformation
billboardTransformation camera transformation facing =
    let
        a =
            facing.anchor

        t =
            transformation

        x =
            t.px + t.scale * (a.x * t.ix + a.y * t.jx + a.z * t.kx)

        y =
            t.py + t.scale * (a.x * t.iy + a.y * t.jy + a.z * t.ky)

        z =
            t.pz + t.scale * (a.x * t.iz + a.y * t.jz + a.z * t.kz)

        scale =
            if facing.inPixels then
                if camera.isPerspective then
                    let
                        e =
                            camera.eyePoint

                        forward =
                            camera.zDirection

                        depth =
                            -((x - e.x) * forward.x + (y - e.y) * forward.y + (z - e.z) * forward.z)
                    in
                    camera.pixelSize * max 1.0e-6 depth

                else
                    camera.pixelSize

            else
                abs t.scale

        ( xAxis, yAxis, zAxis ) =
            case facing.up of
                Nothing ->
                    ( camera.xDirection, camera.yDirection, camera.zDirection )

                Just localUp ->
                    let
                        up =
                            normalize
                                { x = localUp.x * t.ix + localUp.y * t.jx + localUp.z * t.kx
                                , y = localUp.x * t.iy + localUp.y * t.jy + localUp.z * t.ky
                                , z = localUp.x * t.iz + localUp.y * t.jz + localUp.z * t.kz
                                }

                        toCamera =
                            if camera.isPerspective then
                                { x = camera.eyePoint.x - x, y = camera.eyePoint.y - y, z = camera.eyePoint.z - z }

                            else
                                camera.zDirection

                        -- the direction to the camera, turned to be
                        -- perpendicular to `up`
                        flatten v =
                            let
                                along =
                                    dot v up
                            in
                            { x = v.x - along * up.x, y = v.y - along * up.y, z = v.z - along * up.z }

                        flattened =
                            flatten toCamera

                        forward =
                            if dot flattened flattened > 1.0e-12 then
                                normalize flattened

                            else
                                -- looking along `up`: face down the screen
                                normalize (flatten { x = -camera.yDirection.x, y = -camera.yDirection.y, z = -camera.yDirection.z })
                    in
                    ( cross up forward, up, forward )
    in
    { ix = xAxis.x
    , iy = xAxis.y
    , iz = xAxis.z
    , jx = yAxis.x
    , jy = yAxis.y
    , jz = yAxis.z
    , kx = zAxis.x
    , ky = zAxis.y
    , kz = zAxis.z
    , px = x
    , py = y
    , pz = z
    , scale = scale
    , isRightHanded = True
    }


type alias Vector =
    { x : Float, y : Float, z : Float }


dot : Vector -> Vector -> Float
dot a b =
    a.x * b.x + a.y * b.y + a.z * b.z


cross : Vector -> Vector -> Vector
cross a b =
    { x = a.y * b.z - a.z * b.y
    , y = a.z * b.x - a.x * b.z
    , z = a.x * b.y - a.y * b.x
    }


normalize : Vector -> Vector
normalize v =
    let
        length =
            sqrt (dot v v)
    in
    if length == 0 then
        v

    else
        { x = v.x / length, y = v.y / length, z = v.z / length }


type alias InstancedSubtree =
    { group : Int
    , instances : Types.Instances
    , parent : Transformation

    -- bounds of every copy, in world coordinates
    , sphere : { x : Float, y : Float, z : Float, radius : Float }

    -- whether none of the copies are in view (their shadows may still be)
    , hidden : Bool

    -- whether the first copy combined with the parent is right handed
    , outerRightHanded : Bool
    }


{-| A mesh on the surface of a mirror or portal: drawn with the screen material
(see `ScreenMaterialType`), whose texture slots 0 and 1 are stand-ins (see
`Types.TextureData`) for the color and tone map weight of the view, sampled at
screen positions. A mirror's view is rendered by a camera whose X axis is
reversed (see `screenViews`), so it's sampled with X reversed.
-}
screenSurfaceDraw : Types.TextureData -> { index : Int, surface : Types.Surface } -> Types.Draw -> Types.Draw
screenSurfaceDraw base screen draw =
    let
        ( tint, uvTransform ) =
            case screen.surface of
                Types.MirrorSurface mirrorSurface ->
                    ( mirrorSurface.tint, { m11 = -1, m12 = 0, m13 = 1, m21 = 0, m22 = 1, m23 = 0 } )

                Types.PortalSurface _ ->
                    ( { x = 1, y = 1, z = 1 }, Types.identityUvTransform )

        standIn n =
            { base | screenView = Just (2 * screen.index + n), uvSet = 2, uvTransform = uvTransform, channel = 0, pixelArt = False }
    in
    DrawMaterial.withMaterial
        { draw
            | materialType = Types.ScreenMaterialType
            , color = { x = tint.x, y = tint.y, z = tint.z, w = 1 }
            , textures = { color = Just (standIn 0), roughness = Just (standIn 1), metallic = Nothing, ambientOcclusion = Nothing, normalMap = Nothing }
            , normalMapType = 0
            , alphaCutoff = 0
            , triplanar = Nothing
            , layers = Types.noLayers
        }


{-| Collect the draws of an entity tree, leaving out meshes that are outside the
view frustum. Points (which are small anyway) and shadows (which may fall into
view from outside it) are always kept.

Inside an instanced entity, transformations are relative to it and draws are
instanced (and culled per instance on the GPU); points, and instanced entities
inside instanced entities, are drawn once per copy instead.

-}
collectDraws : CollectContext -> Transformation -> Node id -> CollectedDraws id -> CollectedDraws id
collectDraws context currentTransformation node accumulated =
    let
        -- a mesh's bounds, scaled like its draw
        scaled bounds =
            Entity.preScaleBounds context.preScale bounds

        placed draw =
            { draw = draw
            , transformation = currentTransformation
            , preScale = context.preScale
            , pickId = context.pickId
            , instancing = Nothing
            , batch = Nothing
            , sphere = Nothing
            , clip = context.clip
            , viewClip = context.viewClip
            , outline = context.outline
            }

        placedWithin boundingSphere draw =
            { draw = draw
            , transformation = currentTransformation
            , preScale = context.preScale
            , pickId = context.pickId
            , instancing = Nothing
            , batch = Nothing
            , sphere = Just boundingSphere
            , clip = context.clip
            , viewClip = context.viewClip
            , outline = context.outline
            }

        -- drawn once per copy of the instanced entity it's in
        forEachCopy subtree collect =
            List.foldl
                (\instance collected ->
                    collect
                        (Transformation.compose
                            (Transformation.compose currentTransformation instance)
                            subtree.parent
                        )
                        collected
                )
                accumulated
                subtree.instances.transformations

        instancedPlaced subtree bounds draw =
            { draw = draw
            , batch = Nothing
            , sphere = Nothing
            , clip = context.clip
            , viewClip = context.viewClip
            , outline = context.outline
            , transformation = currentTransformation
            , preScale = context.preScale
            , pickId = context.pickId
            , instancing =
                Just
                    { group = subtree.group
                    , count = subtree.instances.count
                    , parent = subtree.parent
                    , sphere = worldSphere currentTransformation (scaled bounds)
                    , isRightHanded = currentTransformation.isRightHanded == subtree.outerRightHanded
                    }
            }

        -- the surface of a mirror or portal shows its view instead
        surfaceDraw draw =
            case context.screen of
                Just screen ->
                    screenSurfaceDraw context.screenTexture screen draw

                Nothing ->
                    draw

        -- shadows are cast by everything, also what a view's plane cuts off
        unclipped placedDraw =
            { placedDraw | viewClip = Nothing }

        addOpaque placedDraw collected =
            if context.decal then
                { collected | decals = placedDraw :: collected.decals }

            else if placedDraw.draw.layers.enabled && placedDraw.draw.layers.transmission > 0 then
                { collected | transmissiveMeshes = placedDraw :: collected.transmissiveMeshes }

            else
                { collected | opaqueMeshes = placedDraw :: collected.opaqueMeshes }
    in
    case node of
        EmptyNode ->
            accumulated

        Transformed transformation childNode ->
            collectDraws context (Transformation.compose transformation currentTransformation) childNode accumulated

        PreScaled scalingFactors childNode ->
            collectDraws { context | preScale = Entity.multiplyScales context.preScale scalingFactors } currentTransformation childNode accumulated

        OpaqueMeshNode bounds givenDraw ->
            let
                draw =
                    surfaceDraw givenDraw
            in
            case context.instancing of
                Just subtree ->
                    if subtree.hidden then
                        accumulated

                    else
                        addOpaque (instancedPlaced subtree bounds draw) accumulated

                Nothing ->
                    let
                        boundingSphere =
                            worldSphere currentTransformation (scaled bounds)

                        withBounds =
                            { accumulated | bounds = Shadows.addBox boundingSphere accumulated.bounds }
                    in
                    if isVisible context.frustum boundingSphere then
                        addOpaque (placedWithin boundingSphere draw) withBounds

                    else
                        withBounds

        TransparentMeshNode bounds givenDraw ->
            let
                draw =
                    surfaceDraw givenDraw
            in
            case context.instancing of
                Just subtree ->
                    if subtree.hidden then
                        accumulated

                    else
                        { accumulated | transparentMeshes = instancedPlaced subtree bounds draw :: accumulated.transparentMeshes }

                Nothing ->
                    let
                        boundingSphere =
                            worldSphere currentTransformation (scaled bounds)

                        withBounds =
                            { accumulated | bounds = Shadows.addBox boundingSphere accumulated.bounds }
                    in
                    if context.decal then
                        if isVisible context.frustum boundingSphere then
                            { accumulated | decals = placedWithin boundingSphere draw :: accumulated.decals }

                        else
                            accumulated

                    else if isVisible context.frustum boundingSphere then
                        { withBounds | transparentMeshes = placedWithin boundingSphere draw :: withBounds.transparentMeshes }

                    else
                        withBounds

        PointNode _ draw ->
            case context.instancing of
                Just subtree ->
                    forEachCopy subtree
                        (\transformation collected ->
                            { collected | points = { draw = draw, transformation = transformation, preScale = context.preScale, pickId = context.pickId, instancing = Nothing, batch = Nothing, sphere = Nothing, clip = context.clip, viewClip = context.viewClip, outline = context.outline } :: collected.points }
                        )

                Nothing ->
                    { accumulated | points = placed draw :: accumulated.points }

        LateNode bounds draw batch ->
            case context.instancing of
                Just subtree ->
                    forEachCopy subtree
                        (\transformation collected ->
                            collectDraws { context | instancing = Nothing } transformation node collected
                        )

                Nothing ->
                    let
                        boundingSphere =
                            worldSphere currentTransformation (scaled bounds)

                        -- debug lines don't change how shadows are fitted
                        withBounds =
                            if draw.overlay then
                                accumulated

                            else
                                { accumulated | bounds = Shadows.addBox boundingSphere accumulated.bounds }
                    in
                    -- thick lines reach beyond their bounds by their width
                    if draw.vertexKind == ThickLineVertex || isVisible context.frustum boundingSphere then
                        { withBounds | points = { draw = draw, transformation = currentTransformation, preScale = context.preScale, pickId = context.pickId, instancing = Nothing, batch = batch, sphere = Nothing, clip = context.clip, viewClip = context.viewClip, outline = context.outline } :: withBounds.points }

                    else
                        withBounds

        FacingCamera facing childNode ->
            case context.instancing of
                Just subtree ->
                    forEachCopy subtree
                        (\transformation collected ->
                            collectDraws { context | instancing = Nothing } transformation node collected
                        )

                Nothing ->
                    collectDraws context (billboardTransformation context.camera currentTransformation facing) childNode accumulated

        ShadowNode bounds givenDraw ->
            let
                -- the shadow of a sphere is a disc facing the light, which
                -- can't be clipped like the sphere, so sliced spheres cast
                -- the shadow of their mesh instead
                draw =
                    if givenDraw.vertexKind == SphereShadowVertex && not (List.isEmpty context.clip) then
                        { givenDraw | vertexKind = ShadowMeshVertex, geometry = Types.BuiltInSphere }

                    else
                        givenDraw
            in
            case context.instancing of
                Just subtree ->
                    { accumulated
                        | shadows = unclipped (instancedPlaced subtree bounds draw) :: accumulated.shadows
                        , casterBounds = Shadows.addBox subtree.sphere accumulated.casterBounds
                    }

                Nothing ->
                    let
                        boundingSphere =
                            worldSphere currentTransformation (scaled bounds)
                    in
                    { accumulated
                        | shadows = unclipped (placedWithin boundingSphere draw) :: accumulated.shadows
                        , casterBounds = Shadows.addBox boundingSphere accumulated.casterBounds
                        , bounds = Shadows.addBox boundingSphere accumulated.bounds
                    }

        Group childNodes ->
            List.foldl (collectDraws context currentTransformation) accumulated childNodes

        Instanced copies childNode ->
            case context.instancing of
                Just _ ->
                    List.foldl
                        (\instance collected ->
                            collectDraws context (Transformation.compose instance currentTransformation) childNode collected
                        )
                        accumulated
                        copies.transformations

                Nothing ->
                    let
                        boundingSphere =
                            worldSphere currentTransformation copies.bounds

                        firstRightHanded =
                            List.head copies.transformations
                                |> Maybe.map .isRightHanded
                                |> Maybe.withDefault True

                        subtree =
                            { group = accumulated.instanceGroupCount
                            , instances = copies
                            , parent = currentTransformation
                            , sphere = boundingSphere
                            , hidden = not (isVisible context.frustum boundingSphere)
                            , outerRightHanded = firstRightHanded == currentTransformation.isRightHanded
                            }
                    in
                    collectDraws { context | instancing = Just subtree }
                        Transformation.identity
                        childNode
                        { accumulated
                            | instanceGroups = copies :: accumulated.instanceGroups
                            , instanceGroupCount = accumulated.instanceGroupCount + 1
                            , bounds = Shadows.addBox boundingSphere accumulated.bounds
                        }

        Clipped plane childNode ->
            case context.instancing of
                Just subtree ->
                    -- (in world coordinates, so for each copy)
                    forEachCopy subtree
                        (\transformation collected ->
                            collectDraws { context | instancing = Nothing } transformation node collected
                        )

                Nothing ->
                    collectDraws { context | clip = List.take maxClipPlanes (context.clip ++ [ worldPlane currentTransformation plane ]) }
                        currentTransformation
                        childNode
                        accumulated

        Decal childNode ->
            case context.instancing of
                Just subtree ->
                    -- decals aren't instanced, but drawn for each copy
                    forEachCopy subtree
                        (\transformation collected ->
                            collectDraws { context | instancing = Nothing } transformation node collected
                        )

                Nothing ->
                    -- (views have no decals)
                    if context.inView then
                        accumulated

                    else
                        collectDraws { context | decal = True } currentTransformation childNode accumulated

        Outlined style childNode ->
            -- (views have no outlines)
            collectDraws
                (if context.inView then
                    context

                 else
                    { context | outline = Just style }
                )
                currentTransformation
                childNode
                accumulated

        Pickable name childNode ->
            collectDraws { context | pickId = accumulated.pickCount + 1 }
                currentTransformation
                childNode
                { accumulated
                    | pickIds = name :: accumulated.pickIds
                    , pickCount = accumulated.pickCount + 1
                }

        StatisticsNode ->
            { accumulated | statistics = True }

        ParticleNode draw ->
            { accumulated
                | particles =
                    { system = draw.system, sorted = draw.sorted, frame = draw.frame currentTransformation }
                        :: accumulated.particles
            }

        Computed job childNode ->
            collectDraws context currentTransformation childNode { accumulated | computeJobs = job :: accumulated.computeJobs }

        FogNode givenFog ->
            { accumulated | fogs = transformFog currentTransformation givenFog :: accumulated.fogs }

        CloudsNode givenClouds ->
            { accumulated | clouds = transformClouds currentTransformation givenClouds :: accumulated.clouds }

        WaterNode givenWater ->
            { accumulated | waters = transformWater currentTransformation givenWater :: accumulated.waters }

        GlobalIlluminationNode settings ->
            { accumulated | globalIlluminations = transformGlobalIllumination currentTransformation settings :: accumulated.globalIlluminations }

        ScreenSurface surface childNode ->
            if context.inView || context.instancing /= Nothing || context.screen /= Nothing then
                -- its own materials, without a view
                collectDraws context currentTransformation childNode accumulated

            else
                let
                    index =
                        accumulated.screenCount

                    surfaceCount collected =
                        List.length collected.opaqueMeshes + List.length collected.transparentMeshes + List.length collected.transmissiveMeshes

                    withSurface =
                        collectDraws { context | screen = Just { index = index, surface = surface } }
                            currentTransformation
                            childNode
                            { accumulated | screenCount = index + 1 }
                in
                if surfaceCount withSurface > surfaceCount accumulated then
                    { withSurface | screens = { index = index, surface = surface, transformation = currentTransformation } :: withSurface.screens }

                else
                    -- out of view, so no need for its view
                    { withSurface | screenCount = index }

        RenderToTexture view ->
            if context.inView then
                accumulated

            else
                { accumulated | renderViews = view :: accumulated.renderViews }

        ReflectionProbeNode probe ->
            if context.inView || context.instancing /= Nothing then
                accumulated

            else
                { accumulated | reflectionProbes = transformReflectionProbe currentTransformation probe :: accumulated.reflectionProbes }


{-| A reflection probe in world coordinates: its position transformed, and its
box the bounding box of its transformed corners.
-}
transformReflectionProbe : Transformation -> Types.ReflectionProbe -> Types.ReflectionProbe
transformReflectionProbe t probe =
    let
        place p =
            { x = t.px + t.scale * (p.x * t.ix + p.y * t.jx + p.z * t.kx)
            , y = t.py + t.scale * (p.x * t.iy + p.y * t.jy + p.z * t.ky)
            , z = t.pz + t.scale * (p.x * t.iz + p.y * t.jz + p.z * t.kz)
            }

        corners =
            List.concatMap
                (\x ->
                    List.concatMap
                        (\y ->
                            List.map (\z -> place { x = x, y = y, z = z }) [ probe.min.z, probe.max.z ]
                        )
                        [ probe.min.y, probe.max.y ]
                )
                [ probe.min.x, probe.max.x ]

        extreme choose component =
            Maybe.withDefault 0 (choose (List.map component corners))
    in
    { position = place probe.position
    , min = { x = extreme List.minimum .x, y = extreme List.minimum .y, z = extreme List.minimum .z }
    , max = { x = extreme List.maximum .x, y = extreme List.maximum .y, z = extreme List.maximum .z }
    }


{-| Fog in world coordinates: its origin and up direction transformed, and
its falloff scaled with the transformation (its density stays the same).
-}
transformFog : Transformation -> Types.Fog -> Types.Fog
transformFog t givenFog =
    let
        o =
            givenFog.origin

        u =
            givenFog.up

        upX =
            u.x * t.ix + u.y * t.jx + u.z * t.kx

        upY =
            u.x * t.iy + u.y * t.jy + u.z * t.ky

        upZ =
            u.x * t.iz + u.y * t.jz + u.z * t.kz

        upLength =
            max 1.0e-12 (sqrt (upX * upX + upY * upY + upZ * upZ))
    in
    { givenFog
        | origin =
            { x = t.px + t.scale * (o.x * t.ix + o.y * t.jx + o.z * t.kx)
            , y = t.py + t.scale * (o.x * t.iy + o.y * t.jy + o.z * t.ky)
            , z = t.pz + t.scale * (o.x * t.iz + o.y * t.jz + o.z * t.kz)
            }
        , up = { x = upX / upLength, y = upY / upLength, z = upZ / upLength }
        , falloff = givenFog.falloff / max 1.0e-12 t.scale
    }


{-| Clouds in world coordinates: their origin, up direction and wind
transformed, and their heights scaled.
-}
transformClouds : Transformation -> Types.Clouds -> Types.Clouds
transformClouds t givenClouds =
    let
        rotate v =
            { x = v.x * t.ix + v.y * t.jx + v.z * t.kx
            , y = v.x * t.iy + v.y * t.jy + v.z * t.ky
            , z = v.x * t.iz + v.y * t.jz + v.z * t.kz
            }

        o =
            rotate givenClouds.origin

        u =
            rotate givenClouds.up

        upLength =
            max 1.0e-12 (sqrt (u.x * u.x + u.y * u.y + u.z * u.z))

        w =
            rotate givenClouds.wind
    in
    { givenClouds
        | origin = { x = t.px + t.scale * o.x, y = t.py + t.scale * o.y, z = t.pz + t.scale * o.z }
        , up = { x = u.x / upLength, y = u.y / upLength, z = u.z / upLength }
        , altitude = t.scale * givenClouds.altitude
        , thickness = t.scale * givenClouds.thickness
        , wind = { x = t.scale * w.x, y = t.scale * w.y, z = t.scale * w.z }
    }


{-| A water surface in world coordinates: its center and axes transformed,
and its size scaled (the wind only turns).
-}
transformWater : Transformation -> Types.Water -> Types.Water
transformWater t givenWater =
    let
        rotate v =
            { x = v.x * t.ix + v.y * t.jx + v.z * t.kx
            , y = v.x * t.iy + v.y * t.jy + v.z * t.ky
            , z = v.x * t.iz + v.y * t.jz + v.z * t.kz
            }

        unit v =
            let
                vectorLength =
                    max 1.0e-12 (sqrt (v.x * v.x + v.y * v.y + v.z * v.z))
            in
            { x = v.x / vectorLength, y = v.y / vectorLength, z = v.z / vectorLength }

        c =
            rotate givenWater.center
    in
    { givenWater
        | center = { x = t.px + t.scale * c.x, y = t.py + t.scale * c.y, z = t.pz + t.scale * c.z }
        , xAxis = unit (rotate givenWater.xAxis)
        , yAxis = unit (rotate givenWater.yAxis)
        , halfWidth = t.scale * givenWater.halfWidth
        , halfHeight = t.scale * givenWater.halfHeight
        , wind = rotate givenWater.wind
    }


{-| Global illumination in world coordinates: the box around its box,
transformed, with the distances scaled.
-}
transformGlobalIllumination : Transformation -> Types.GlobalIllumination -> Types.GlobalIllumination
transformGlobalIllumination t settings =
    let
        c =
            settings.center

        h =
            settings.halfSize

        -- the half size of the box around the rotated box, along one axis
        extent ax ay az =
            t.scale * (abs ax * h.x + abs ay * h.y + abs az * h.z)
    in
    { settings
        | center =
            { x = t.px + t.scale * (c.x * t.ix + c.y * t.jx + c.z * t.kx)
            , y = t.py + t.scale * (c.x * t.iy + c.y * t.jy + c.z * t.ky)
            , z = t.pz + t.scale * (c.x * t.iz + c.y * t.jz + c.z * t.kz)
            }
        , halfSize =
            { x = extent t.ix t.jx t.kx
            , y = extent t.iy t.jy t.ky
            , z = extent t.iz t.jz t.kz
            }
        , probeSpacing = t.scale * settings.probeSpacing
        , voxelSize = t.scale * settings.voxelSize
    }


{-| The planes bounding the view frustum, in world coordinates. A point is
inside the frustum if `x * point.x + y * point.y + z * point.z + w >= 0` for
every plane; `x`, `y` and `z` form a unit vector.
-}
type alias Frustum =
    List { x : Float, y : Float, z : Float, w : Float }


{-| Extract the frustum planes from a view-projection matrix (Gribb and
Hartmann's method, for OpenGL style clip coordinates).
-}
frustumPlanes : Mat4 -> Frustum
frustumPlanes viewProjection =
    let
        m =
            viewProjection

        plane sign row =
            let
                x =
                    m.m41 + sign * row.x

                y =
                    m.m42 + sign * row.y

                z =
                    m.m43 + sign * row.z

                w =
                    m.m44 + sign * row.w

                length =
                    sqrt (x * x + y * y + z * z)
            in
            if length == 0 then
                -- degenerate plane, never culls anything
                { x = 0, y = 0, z = 0, w = 1 }

            else
                { x = x / length, y = y / length, z = z / length, w = w / length }

        row1 =
            { x = m.m11, y = m.m12, z = m.m13, w = m.m14 }

        row2 =
            { x = m.m21, y = m.m22, z = m.m23, w = m.m24 }

        row3 =
            { x = m.m31, y = m.m32, z = m.m33, w = m.m34 }
    in
    [ plane 1 row1, plane -1 row1, plane 1 row2, plane -1 row2, plane 1 row3, plane -1 row3 ]


{-| Whether a bounding sphere intersects the frustum.
-}
isVisible : Frustum -> { x : Float, y : Float, z : Float, radius : Float } -> Bool
isVisible frustum { x, y, z, radius } =
    List.all (\p -> p.x * x + p.y * y + p.z * z + p.w >= -radius) frustum


{-| The bounding sphere of a mesh's bounding box, in world coordinates.
-}
worldSphere : Transformation -> Bounds -> { x : Float, y : Float, z : Float, radius : Float }
worldSphere t bounds =
    let
        c =
            bounds.centerPoint

        scale =
            t.scale

        x =
            t.px + scale * (c.x * t.ix + c.y * t.jx + c.z * t.kx)

        y =
            t.py + scale * (c.x * t.iy + c.y * t.jy + c.z * t.ky)

        z =
            t.pz + scale * (c.x * t.iz + c.y * t.jz + c.z * t.kz)
    in
    { x = x
    , y = y
    , z = z
    , radius = abs scale * sqrt (bounds.halfX * bounds.halfX + bounds.halfY * bounds.halfY + bounds.halfZ * bounds.halfZ)
    }


updateViewBounds : Frame3d Meters modelCoordinates { defines : viewCoordinates } -> Float -> Bounds -> Maybe (BoundingBox3d Meters viewCoordinates) -> Maybe (BoundingBox3d Meters viewCoordinates)
updateViewBounds viewFrame scale modelBounds current =
    let
        i =
            Direction3d.unwrap (Frame3d.xDirection viewFrame)

        j =
            Direction3d.unwrap (Frame3d.yDirection viewFrame)

        k =
            Direction3d.unwrap (Frame3d.zDirection viewFrame)

        originalCenter =
            modelBounds.centerPoint

        modelCenterX =
            originalCenter.x * scale

        modelCenterY =
            originalCenter.y * scale

        modelCenterZ =
            originalCenter.z * scale

        modelXDimension =
            2 * modelBounds.halfX * scale

        modelYDimension =
            2 * modelBounds.halfY * scale

        modelZDimension =
            2 * modelBounds.halfZ * scale

        xDimension =
            abs (modelXDimension * i.x) + abs (modelYDimension * i.y) + abs (modelZDimension * i.z)

        yDimension =
            abs (modelXDimension * j.x) + abs (modelYDimension * j.y) + abs (modelZDimension * j.z)

        zDimension =
            abs (modelXDimension * k.x) + abs (modelYDimension * k.y) + abs (modelZDimension * k.z)

        nodeBounds =
            BoundingBox3d.withDimensions
                ( Quantity xDimension, Quantity yDimension, Quantity zDimension )
                (Point3d.relativeTo viewFrame (Point3d.meters modelCenterX modelCenterY modelCenterZ))
    in
    case current of
        Just currentBounds ->
            Just (BoundingBox3d.union currentBounds nodeBounds)

        Nothing ->
            Just nodeBounds


getViewBounds : Frame3d Meters modelCoordinates { defines : viewCoordinates } -> Float -> Maybe (BoundingBox3d Meters viewCoordinates) -> List (Node id) -> Maybe (BoundingBox3d Meters viewCoordinates)
getViewBounds =
    getViewBoundsWith ( 1, 1, 1 )


{-| Like `getViewBounds`, inside `PreScaled` nodes with the given scaling.
-}
getViewBoundsWith : ( Float, Float, Float ) -> Frame3d Meters modelCoordinates { defines : viewCoordinates } -> Float -> Maybe (BoundingBox3d Meters viewCoordinates) -> List (Node id) -> Maybe (BoundingBox3d Meters viewCoordinates)
getViewBoundsWith factors viewFrame scale current nodes =
    case nodes of
        first :: rest ->
            case first of
                Types.EmptyNode ->
                    getViewBoundsWith factors viewFrame scale current rest

                Types.OpaqueMeshNode modelBounds _ ->
                    getViewBoundsWith factors viewFrame scale (updateViewBounds viewFrame scale (Entity.preScaleBounds factors modelBounds) current) rest

                Types.TransparentMeshNode modelBounds _ ->
                    getViewBoundsWith factors viewFrame scale (updateViewBounds viewFrame scale (Entity.preScaleBounds factors modelBounds) current) rest

                Types.PointNode modelBounds _ ->
                    getViewBoundsWith factors viewFrame scale (updateViewBounds viewFrame scale (Entity.preScaleBounds factors modelBounds) current) rest

                Types.LateNode modelBounds _ _ ->
                    getViewBoundsWith factors viewFrame scale (updateViewBounds viewFrame scale (Entity.preScaleBounds factors modelBounds) current) rest

                Types.FacingCamera facing childNode ->
                    let
                        -- billboards turn to face the camera, so only their
                        -- extent matters; billboards sized in pixels are
                        -- assumed to be flat
                        reach =
                            if facing.inPixels then
                                0

                            else
                                Entity.nodeRadius Transformation.identity (Types.PreScaled factors childNode)

                        billboardBounds =
                            { centerPoint = facing.anchor, halfX = reach, halfY = reach, halfZ = reach }
                    in
                    getViewBoundsWith factors viewFrame scale (updateViewBounds viewFrame scale billboardBounds current) rest

                Types.ShadowNode _ _ ->
                    getViewBoundsWith factors viewFrame scale current rest

                Types.Group childNodes ->
                    getViewBoundsWith factors
                        viewFrame
                        scale
                        (getViewBoundsWith factors viewFrame scale current childNodes)
                        rest

                Types.Instanced copies _ ->
                    getViewBoundsWith factors viewFrame scale (updateViewBounds viewFrame scale copies.bounds current) rest

                Types.Pickable _ childNode ->
                    getViewBoundsWith factors viewFrame scale (getViewBoundsWith factors viewFrame scale current [ childNode ]) rest

                Types.Clipped _ childNode ->
                    getViewBoundsWith factors viewFrame scale (getViewBoundsWith factors viewFrame scale current [ childNode ]) rest

                Types.Computed _ childNode ->
                    getViewBoundsWith factors viewFrame scale (getViewBoundsWith factors viewFrame scale current [ childNode ]) rest

                Types.ScreenSurface _ childNode ->
                    getViewBoundsWith factors viewFrame scale (getViewBoundsWith factors viewFrame scale current [ childNode ]) rest

                Types.Outlined _ childNode ->
                    getViewBoundsWith factors viewFrame scale (getViewBoundsWith factors viewFrame scale current [ childNode ]) rest

                Types.Decal childNode ->
                    getViewBoundsWith factors viewFrame scale (getViewBoundsWith factors viewFrame scale current [ childNode ]) rest

                Types.RenderToTexture _ ->
                    getViewBoundsWith factors viewFrame scale current rest

                Types.ReflectionProbeNode _ ->
                    getViewBoundsWith factors viewFrame scale current rest

                Types.StatisticsNode ->
                    getViewBoundsWith factors viewFrame scale current rest

                Types.FogNode _ ->
                    getViewBoundsWith factors viewFrame scale current rest

                Types.CloudsNode _ ->
                    getViewBoundsWith factors viewFrame scale current rest

                Types.WaterNode _ ->
                    getViewBoundsWith factors viewFrame scale current rest

                Types.GlobalIlluminationNode _ ->
                    getViewBoundsWith factors viewFrame scale current rest

                Types.ParticleNode _ ->
                    getViewBoundsWith factors viewFrame scale current rest

                Types.PreScaled innerFactors childNode ->
                    getViewBoundsWith factors
                        viewFrame
                        scale
                        (getViewBoundsWith (Entity.multiplyScales factors innerFactors) viewFrame scale current [ childNode ])
                        rest

                Types.Transformed transformation childNode ->
                    let
                        localScale =
                            scale * transformation.scale

                        localViewFrame =
                            viewFrame
                                |> Frame3d.relativeTo (Transformation.placementFrame transformation)
                    in
                    getViewBoundsWith factors
                        viewFrame
                        scale
                        (getViewBoundsWith factors localViewFrame localScale current [ childNode ])
                        rest

        [] ->
            current


sceneDiameter : BoundingBox3d Meters coordinates -> Length
sceneDiameter viewBounds =
    let
        ( xDimension, yDimension, zDimension ) =
            BoundingBox3d.dimensions viewBounds
    in
    Vector3d.length (Vector3d.xyz xDimension yDimension zDimension)


computeClipDepths : Length -> BoundingBox3d Meters coordinates -> ( Length, Length )
computeClipDepths givenClipDepth viewBounds =
    let
        nearClipDepth =
            -- If nearest object is further away than the given
            -- clip depth, then use that (larger) depth instead
            -- to get better depth buffer accuracy for free
            Quantity.max
                (Quantity.abs givenClipDepth)
                (Quantity.negate (BoundingBox3d.maxZ viewBounds))
                -- Accommodate for a bit of roundoff error,
                -- ensure things right at the near plane
                -- don't get clipped
                |> Quantity.multiplyBy 0.99

        farClipDepth =
            -- Start at the maximum distance anything is from
            -- the camera
            Quantity.negate (BoundingBox3d.minZ viewBounds)
                -- Accommodate for a bit of roundoff error,
                -- ensure things right at the far plane
                -- don't get clipped
                |> Quantity.multiplyBy 1.01
    in
    ( nearClipDepth, farClipDepth )


{-| One sub-scene of `composite`, ready to be drawn: its scene uniforms (given
the index of its first light in the light buffer and where the shadow views of
its shadow casting lights ended up), its lights and shadow views, and the draws
in each render pass.
-}
type alias PreparedScene id =
    { -- given its slot, its first light and first reflection probe, and its
      -- shadow casters
      sceneUniforms : Int -> Int -> Int -> List ShadowCaster -> Encode.Encoder

    -- the views of its mirrors and portals, and those rendered into textures,
    -- which are rendered first (see `renderViews`)
    , views : PreparedViews id

    -- render target pixels per pixel of the scene's dimensions (for the
    -- widths of outlines)
    , pixelScale : Float

    -- with global illumination: the uniforms of the voxel pass along an axis
    -- (0 to 2), in a slot, with the scene's lights and shadows
    , voxelUniforms : Int -> Int -> Int -> List ShadowCaster -> Encode.Encoder
    , globalIllumination : Maybe GlobalIlluminationLayout
    , skyboxUniforms : Types.EnvironmentData -> Encode.Encoder
    , environment : Maybe Types.EnvironmentData
    , lights : List Encode.Encoder
    , shadowCasters : List Shadows.CasterViews

    -- the faces of reflection probes use the shadow views of their scene
    -- (see `reflectionProbe`), whose number among the canvas's scenes is
    -- filled in by `render` in `shadowsFrom`
    , sharesShadows : Bool
    , shadowsFrom : Int
    , opaqueMeshes : List PlacedDraw
    , transmissiveMeshes : List PlacedDraw
    , transparentMeshes : List PlacedDraw
    , decals : List PlacedDraw
    , points : List PlacedDraw
    , shadows : List PlacedDraw
    , projection : { xScale : Float, yScale : Float, projectionType : Float }
    , referenceLuminance : Float

    -- the camera's projection times its view (for occlusion culling and
    -- screen space reflections), and its view
    , viewProjection : Mat4
    , viewMatrix : Mat4
    , frustum : Frustum
    , instanceGroups : List Types.Instances
    , pickIds : List id
    , statistics : Bool
    , computeJobs : List Types.ComputeJob
    , particles : List Types.ParticleDraw
    , fogs : List Types.Fog
    , clouds : Maybe Types.Clouds
    , water : Maybe Types.Water

    -- in world coordinates (see `reflectionProbe`), none for views
    , reflectionProbes : List Types.ReflectionProbe
    }


{-| The views a scene renders before itself (see `PreparedScene`).
-}
type PreparedViews id
    = PreparedViews (List (PreparedView id))


type alias PreparedView id =
    { scene : PreparedScene id
    , output : ViewOutput
    }


{-| Where a view goes: the view of a mirror or portal (with its number among
its scene's) is sampled where its surface is on the screen, so it's the size
of the canvas, and has the scene's background; views rendered into a texture
(see `renderToTexture`) have their own background; and the faces of
reflection probes (see `reflectionProbe`) are copied into their cube maps.
-}
type ViewOutput
    = ScreenOutput Int
    | TextureOutput Types.RenderTargetData Types.ViewBackground
      -- a face of a reflection probe (its number among the canvas's, and the
      -- face in cube map order), with the scene's background
    | ProbeOutput Int Int


viewsOf : PreparedScene id -> List (PreparedView id)
viewsOf scene =
    let
        (PreparedViews views) =
            scene.views
    in
    views


{-| The camera of the view of a mirror or portal, and the plane in world
coordinates keeping what the view shows:

  - a mirror's camera is the scene's camera reflected across the mirror,
    with its X axis reversed to keep it right-handed (so its image is
    reversed, see `screenSurfaceDraw`), and the view keeps the camera's side
    of the mirror
  - a portal's camera is the scene's camera moved from `from` to `to`, and
    the view keeps what's behind `to`

-}
screenViewCamera : Camera3d Meters coordinates -> ScreenRequest -> Maybe ( Camera3d Meters coordinates, WorldPlane )
screenViewCamera camera request =
    let
        t =
            request.transformation

        withViewPlane givenPlane =
            Camera3d.with
                { viewPlane = givenPlane
                , focalDistance = Camera3d.focalDistance camera
                , projection = Camera3d.projection camera
                , fov =
                    case Camera3d.projection camera of
                        Camera3d.Perspective ->
                            Camera3d.angle (Camera3d.fovAngle camera)

                        Camera3d.Orthographic ->
                            Camera3d.height (Camera3d.fovHeight camera)
                }

        viewPlane =
            Camera3d.viewPlane camera

        -- a millimeter further, cutting away surfaces in the plane, like the
        -- mirror's own (or the other end of a pair of portals)
        pastSurface plane =
            { plane | w = plane.w - 0.001 }
    in
    case request.surface of
        Types.MirrorSurface mirrorSurface ->
            let
                plane =
                    worldPlane t mirrorSurface.plane

                eye =
                    Point3d.toMeters (Camera3d.eyePoint camera)

                kept =
                    if plane.x * eye.x + plane.y * eye.y + plane.z * eye.z + plane.w >= 0 then
                        plane

                    else
                        { x = -plane.x, y = -plane.y, z = -plane.z, w = -plane.w }

                normalLength =
                    sqrt (plane.x * plane.x + plane.y * plane.y + plane.z * plane.z)
            in
            if normalLength < 1.0e-9 then
                Nothing

            else
                let
                    reflection =
                        Plane3d.through
                            (Point3d.meters (-plane.w * plane.x) (-plane.w * plane.y) (-plane.w * plane.z))
                            (Direction3d.unsafe { x = plane.x, y = plane.y, z = plane.z })
                in
                Just
                    ( withViewPlane (viewPlane |> SketchPlane3d.mirrorAcross reflection |> SketchPlane3d.reverseX)
                    , pastSurface kept
                    )

        Types.PortalSurface portalSurface ->
            let
                to =
                    transformFrame t portalSurface.to

                z =
                    to.zDirection

                o =
                    to.origin
            in
            Just
                ( withViewPlane
                    (viewPlane
                        |> SketchPlane3d.relativeTo (frameFromData (transformFrame t portalSurface.from))
                        |> SketchPlane3d.placeIn (frameFromData to)
                    )
                , pastSurface { x = -z.x, y = -z.y, z = -z.z, w = z.x * o.x + z.y * o.y + z.z * o.z }
                )


transformFrame : Transformation -> Types.FrameData -> Types.FrameData
transformFrame t frame =
    let
        placePoint p =
            { x = t.px + t.scale * (p.x * t.ix + p.y * t.jx + p.z * t.kx)
            , y = t.py + t.scale * (p.x * t.iy + p.y * t.jy + p.z * t.ky)
            , z = t.pz + t.scale * (p.x * t.iz + p.y * t.jz + p.z * t.kz)
            }

        direction d =
            { x = d.x * t.ix + d.y * t.jx + d.z * t.kx
            , y = d.x * t.iy + d.y * t.jy + d.z * t.ky
            , z = d.x * t.iz + d.y * t.jz + d.z * t.kz
            }
    in
    { origin = placePoint frame.origin
    , xDirection = direction frame.xDirection
    , yDirection = direction frame.yDirection
    , zDirection = direction frame.zDirection
    }


frameFromData : Types.FrameData -> Frame3d Meters coordinates defines
frameFromData frame =
    Frame3d.unsafe
        { originPoint = Point3d.fromMeters frame.origin
        , xDirection = Direction3d.unsafe frame.xDirection
        , yDirection = Direction3d.unsafe frame.yDirection
        , zDirection = Direction3d.unsafe frame.zDirection
        }


frameData : Frame3d Meters coordinates defines -> Types.FrameData
frameData frame =
    { origin = Point3d.toMeters (Frame3d.originPoint frame)
    , xDirection = Direction3d.unwrap (Frame3d.xDirection frame)
    , yDirection = Direction3d.unwrap (Frame3d.yDirection frame)
    , zDirection = Direction3d.unwrap (Frame3d.zDirection frame)
    }


viewCamera3d : Types.ViewCamera -> Camera3d Meters coordinates
viewCamera3d c =
    Camera3d.with
        { viewPlane =
            SketchPlane3d.unsafe
                { originPoint = Point3d.fromMeters c.origin
                , xDirection = Direction3d.unsafe c.xDirection
                , yDirection = Direction3d.unsafe c.yDirection
                }
        , focalDistance = Length.meters c.focalDistance
        , projection =
            if c.orthographic then
                Camera3d.Orthographic

            else
                Camera3d.Perspective
        , fov =
            if c.orthographic then
                Camera3d.height (Length.meters c.fov)

            else
                Camera3d.angle (Angle.radians c.fov)
        }


viewCameraData : Camera3d Meters coordinates -> Types.ViewCamera
viewCameraData camera =
    let
        plane =
            Camera3d.viewPlane camera

        orthographic =
            Camera3d.projection camera == Camera3d.Orthographic
    in
    { origin = Point3d.toMeters (SketchPlane3d.originPoint plane)
    , xDirection = Direction3d.unwrap (SketchPlane3d.xDirection plane)
    , yDirection = Direction3d.unwrap (SketchPlane3d.yDirection plane)
    , focalDistance = Length.inMeters (Camera3d.focalDistance camera)
    , orthographic = orthographic
    , fov =
        if orthographic then
            Length.inMeters (Camera3d.fovHeight camera)

        else
            Angle.inRadians (Camera3d.fovAngle camera)
    }


withoutReflectionProbes : PreparedScene id -> PreparedScene id
withoutReflectionProbes scene =
    { scene
        | reflectionProbes = []
        , views =
            PreparedViews
                (List.filter
                    (\view ->
                        case view.output of
                            ProbeOutput _ _ ->
                                False

                            _ ->
                                True
                    )
                    (viewsOf scene)
                )
    }


{-| A reflection probe in the uniforms (`ReflectionProbe` in the shaders):
its position and how far outside its box it fades out (a tenth of the box's
smallest side, up to a meter), and its box.
-}
encodeReflectionProbe : Types.ReflectionProbe -> Encode.Encoder
encodeReflectionProbe probe =
    let
        smallest =
            min (probe.max.x - probe.min.x) (min (probe.max.y - probe.min.y) (probe.max.z - probe.min.z))
    in
    Encode.sequence
        [ f32 probe.position.x
        , f32 probe.position.y
        , f32 probe.position.z
        , f32 (clamp 0.01 1 (0.1 * smallest))
        , f32 probe.min.x
        , f32 probe.min.y
        , f32 probe.min.z
        , f32 0
        , f32 probe.max.x
        , f32 probe.max.y
        , f32 probe.max.z
        , f32 0
        ]


{-| The cameras of the six faces of a reflection probe, in cube map face order
(+X, -X, +Y, -Y, +Z, -Z), with a 90 degree field of view. Each one's up
direction is its face's, but being right-handed, it sees its face mirrored
left to right (see `csProbeFaces`).
-}
reflectionProbeCameras : Types.ReflectionProbe -> List (Camera3d Meters coordinates)
reflectionProbeCameras probe =
    let
        camera ( xx, xy, xz ) ( yx, yy, yz ) =
            Camera3d.with
                { viewPlane =
                    SketchPlane3d.unsafe
                        { originPoint = Point3d.fromMeters probe.position
                        , xDirection = Direction3d.unsafe { x = xx, y = xy, z = xz }
                        , yDirection = Direction3d.unsafe { x = yx, y = yy, z = yz }
                        }
                , focalDistance = Length.meters 1
                , projection = Camera3d.Perspective
                , fov = Camera3d.angle (Angle.degrees 90)
                }
    in
    -- looking along each axis, with x = looking direction cross up
    [ camera ( 0, 0, 1 ) ( 0, 1, 0 )
    , camera ( 0, 0, -1 ) ( 0, 1, 0 )
    , camera ( -1, 0, 0 ) ( 0, 0, -1 )
    , camera ( -1, 0, 0 ) ( 0, 0, 1 )
    , camera ( -1, 0, 0 ) ( 0, 1, 0 )
    , camera ( 1, 0, 0 ) ( 0, 1, 0 )
    ]


{-| A scene rendered into a texture (see `renderToTexture`), with the scene's
multisampling, tone mapped as it's rendered (so that rendering it only needs
gamma correcting).
-}
prepareRenderView : { a | multisampled : Bool, screenTexture : Types.TextureData } -> Types.RenderView id -> PreparedScene id
prepareRenderView main view =
    let
        width =
            view.target.width

        height =
            view.target.height
    in
    prepareScene
        { camera = viewCamera3d view.camera
        , clipDepth = Length.meters view.clipDepth
        , aspectRatio = toFloat width / toFloat height
        , supersampling = 1
        , viewportWidth = width
        , viewportHeight = height
        , multisampled = main.multisampled
        , dimensionsHeight = toFloat height
        , toneMapInShader = True
        , screenAmbientOcclusion = False
        , screenReflections = False
        , sharedShadows = False
        , pickPixel = Nothing
        , volumetricLight = Nothing
        , temporalAntialiasing = False
        , inView = True
        , viewClip = Nothing
        , screenTexture = main.screenTexture
        }
        { lights =
            Lights
                { lights = List.map (\(Types.Light light) -> Types.Light light) view.lights
                , numShadowCasters = view.numShadowCasters
                , environment = view.environment
                }
        , exposure = Exposure (Luminance.nits view.exposure)
        , toneMapping = toneMappingFromParameters view.toneMapping
        , whiteBalance = view.whiteBalance
        , entities = [ Types.Entity view.entities ]
        }


toneMappingFromParameters : ( Float, Float ) -> ToneMapping
toneMappingFromParameters ( toneMapType, toneMapParam ) =
    if toneMapType == 1 then
        ReinhardLuminanceToneMapping

    else if toneMapType == 2 then
        ReinhardPerChannelToneMapping

    else if toneMapType == 3 then
        ExtendedReinhardLuminanceToneMapping toneMapParam

    else if toneMapType == 4 then
        ExtendedReinhardPerChannelToneMapping toneMapParam

    else if toneMapType == 5 then
        HableFilmicToneMapping

    else
        NoToneMapping


{-| Where a shadow casting light's shadow views are in the shadow view buffer
(and shadow map layers), and the light type.
-}
type alias ShadowCaster =
    { firstView : Int
    , numViews : Int
    , kind : Int
    }


toneMappingParameters : ToneMapping -> ( Float, Float )
toneMappingParameters toneMapping =
    case toneMapping of
        NoToneMapping ->
            ( 0, 0 )

        ReinhardLuminanceToneMapping ->
            ( 1, 0 )

        ReinhardPerChannelToneMapping ->
            ( 2, 0 )

        ExtendedReinhardLuminanceToneMapping overexposureLimit ->
            ( 3, overexposureLimit )

        ExtendedReinhardPerChannelToneMapping overexposureLimit ->
            ( 4, overexposureLimit )

        HableFilmicToneMapping ->
            ( 5, 0 )


prepareScene :
    { camera : Camera3d Meters coordinates
    , clipDepth : Length
    , aspectRatio : Float
    , supersampling : Float
    , viewportWidth : Int
    , viewportHeight : Int
    , multisampled : Bool

    -- in pixels (before supersampling), for billboards sized in pixels
    , dimensionsHeight : Float
    , toneMapInShader : Bool
    , screenAmbientOcclusion : Bool

    -- see `withScreenReflections` in the shaders
    , screenReflections : Bool

    -- for the faces of reflection probes: use the shadow views of the scene
    -- before (see `sharesShadowViews` in the shaders)
    , sharedShadows : Bool
    , pickPixel : Maybe { x : Float, y : Float, width : Float, height : Float }
    , volumetricLight : Maybe VolumetricLight
    , temporalAntialiasing : Bool

    -- for views (of mirrors, portals and `renderToTexture`): that it is
    -- one, and for mirrors and portals the plane cutting off what they don't
    -- show (see `ScreenRequest`)
    , inView : Bool
    , viewClip : Maybe WorldPlane

    -- see `screenSurfaceDraw`
    , screenTexture : Types.TextureData
    }
    ->
        { lights : Lights coordinates
        , exposure : Exposure
        , toneMapping : ToneMapping
        , whiteBalance : Chromaticity
        , entities : List (Entity id coordinates)
        }
    -> PreparedScene id
prepareScene arguments scene =
    let
        (Types.Entity rootNode) =
            Entity.group scene.entities

        cameraFrame =
            Camera3d.frame arguments.camera
    in
    let
        ( ( nearClipDepth, farClipDepth ), diameter ) =
            case getViewBounds cameraFrame 1 Nothing [ rootNode ] of
                Just viewBounds ->
                    ( computeClipDepths arguments.clipDepth viewBounds, sceneDiameter viewBounds )

                Nothing ->
                    -- Nothing to render, but there may still be a
                    -- skybox
                    ( ( arguments.clipDepth, Quantity.multiplyBy 1000 arguments.clipDepth ), Quantity.zero )

        cameraProjectionMatrix =
            WebGL.Matrices.projectionMatrix arguments.camera
                { aspectRatio = arguments.aspectRatio
                , nearClipDepth = nearClipDepth
                , farClipDepth = farClipDepth
                }

        -- Picking magnifies the pixel under the cursor to fill the whole
        -- (single pixel) render target
        projectionMatrix =
            case arguments.pickPixel of
                Just pixel ->
                    let
                        centerX =
                            2 * (pixel.x + 0.5) / pixel.width - 1

                        centerY =
                            1 - 2 * (pixel.y + 0.5) / pixel.height
                    in
                    Math.Matrix4.mul
                        { m11 = pixel.width
                        , m21 = 0
                        , m31 = 0
                        , m41 = 0
                        , m12 = 0
                        , m22 = pixel.height
                        , m32 = 0
                        , m42 = 0
                        , m13 = 0
                        , m23 = 0
                        , m33 = 1
                        , m43 = 0
                        , m14 = -pixel.width * centerX
                        , m24 = -pixel.height * centerY
                        , m34 = 0
                        , m44 = 1
                        }
                        cameraProjectionMatrix

                Nothing ->
                    cameraProjectionMatrix

        projectionType =
            projectionMatrix.m44

        eyePointOrDirectionToCamera =
            if projectionType == 0 then
                -- Perspective projection
                Point3d.toMeters (Camera3d.eyePoint arguments.camera)

            else
                -- Orthographic projection
                Direction3d.unwrap (Frame3d.zDirection cameraFrame)

        (Exposure exposureLuminance) =
            scene.exposure

        (LinearRgb referenceWhite) =
            ColorConversions.chromaticityToLinearRgb exposureLuminance scene.whiteBalance

        ( toneMapType, toneMapParam ) =
            toneMappingParameters scene.toneMapping

        -- ## Overall scene Properties
        --
        -- [ multisampled  cameraX         whiteR           supersampling ]
        -- [ *             cameraY         whiteG           sceneDiameter ]
        -- [ *             cameraZ         whiteB           toneMapType   ]
        -- [ *             projectionType  toneMapInShader  toneMapParam  ]
        --
        sceneProperties =
            { m11 =
                if arguments.multisampled then
                    1

                else
                    0
            , m21 = 0
            , m31 = 0
            , m41 = 0
            , m12 = eyePointOrDirectionToCamera.x
            , m22 = eyePointOrDirectionToCamera.y
            , m32 = eyePointOrDirectionToCamera.z
            , m42 = projectionType
            , m13 = referenceWhite.x
            , m23 = referenceWhite.y
            , m33 = referenceWhite.z
            , m43 =
                if arguments.toneMapInShader then
                    1

                else
                    0
            , m14 = arguments.supersampling
            , m24 = Length.inMeters diameter
            , m34 = toneMapType
            , m44 = toneMapParam
            }

        viewMatrix =
            WebGL.Matrices.viewMatrix arguments.camera

        (Lights sceneLights) =
            scene.lights

        lightCount =
            List.length sceneLights.lights

        encodeCaster index =
            case index of
                Just caster ->
                    Encode.sequence [ u32 caster.firstView, u32 caster.numViews, u32 caster.kind, u32 0 ]

                Nothing ->
                    padding 16

        -- [ jitter (see `csTemporalJitter`), row in `previousViews`, 1 to
        --   jitter ]
        temporalUniforms slot jitter =
            Encode.sequence
                [ f32 0
                , f32 0
                , f32 (toFloat slot)
                , if jitter then
                    f32 1

                  else
                    f32 0
                ]

        uniformsWithEnvironment =
            uniformsWith viewMatrix projectionMatrix arguments.temporalAntialiasing

        uniformsWith givenView givenProjection jitter environment numLights numProbes slot firstLight firstProbe casters =
            Encode.sequence
                [ encodeMat4 sceneProperties
                , encodeMat4 givenView
                , encodeMat4 givenProjection
                , f32 (toFloat (List.length casters))
                , f32 (toFloat Types.shadowMapSize)
                , if arguments.screenAmbientOcclusion then
                    f32 1

                  else
                    f32 0
                , if arguments.pickPixel == Nothing then
                    f32 1

                  else
                    f32 0
                , f32 (toFloat arguments.viewportWidth)
                , f32 (toFloat arguments.viewportHeight)
                , if arguments.screenReflections then
                    f32 1

                  else
                    f32 0
                , if arguments.sharedShadows then
                    f32 1

                  else
                    f32 0
                , u32 firstLight
                , u32 numLights
                , u32 firstProbe
                , u32 numProbes
                , EnvironmentMap.uniforms environment
                , List.range 0 (Types.maxShadowCasters - 1)
                    |> List.map (\index -> encodeCaster (List.head (List.drop index casters)))
                    |> Encode.sequence
                , fogUniforms
                , temporalUniforms slot jitter
                , cloudUniforms
                , waterUniforms
                , globalIlluminationUniforms
                , padding (Types.sceneSlotSize - sceneUniformSize)
                ]

        -- the first global illumination entity
        sceneGlobalIllumination =
            List.head (List.reverse collected.globalIlluminations)
                |> Maybe.map globalIlluminationLayout

        -- [ first probe, 1 ], [ spacing, range ], [ probes, rays per probe ],
        -- [ corner of the voxels, voxel size ], [ voxels, 1 to keep
        -- updating ], [ hash of the settings, unused ]
        globalIlluminationUniforms =
            case sceneGlobalIllumination of
                Just gi ->
                    Encode.sequence
                        [ f32 gi.origin.x
                        , f32 gi.origin.y
                        , f32 gi.origin.z
                        , f32 1
                        , f32 gi.spacing.x
                        , f32 gi.spacing.y
                        , f32 gi.spacing.z
                        , f32 gi.range
                        , u32 gi.probes.x
                        , u32 gi.probes.y
                        , u32 gi.probes.z
                        , u32 gi.rays
                        , f32 gi.voxelOrigin.x
                        , f32 gi.voxelOrigin.y
                        , f32 gi.voxelOrigin.z
                        , f32 gi.voxelSize
                        , u32 gi.voxels.x
                        , u32 gi.voxels.y
                        , u32 gi.voxels.z
                        , if gi.updating then
                            u32 1

                          else
                            u32 0
                        , u32 gi.hash
                        , padding 12
                        ]

                Nothing ->
                    padding 96

        -- the voxel pass along an axis: an orthographic projection of the
        -- voxels, one pixel per voxel, depth along the axis
        voxelUniforms axis =
            case sceneGlobalIllumination of
                Just gi ->
                    \slot firstLight casters -> uniformsWith Math.Matrix4.identity (voxelProjection gi axis) False sceneLights.environment lightCount 0 slot firstLight 0 casters

                Nothing ->
                    \_ _ _ -> padding Types.sceneSlotSize

        frustum =
            frustumPlanes (Math.Matrix4.mul projectionMatrix viewMatrix)

        -- the first clouds entity
        sceneClouds =
            List.head (List.reverse collected.clouds)

        -- [ origin, coverage ], [ up, altitude ], [ wind offset, time ],
        -- [ thickness, extinction, unused, 1 if there are clouds ]
        cloudUniforms =
            case sceneClouds of
                Just c ->
                    Encode.sequence
                        (List.map f32
                            [ c.origin.x
                            , c.origin.y
                            , c.origin.z
                            , c.coverage
                            , c.up.x
                            , c.up.y
                            , c.up.z
                            , c.altitude
                            , c.wind.x
                            , c.wind.y
                            , c.wind.z
                            , c.time
                            , c.thickness
                            , cloudExtinction
                            , 0
                            , 1
                            ]
                        )

                Nothing ->
                    padding 64

        -- the first water entity
        sceneWater =
            List.head (List.reverse collected.waters)

        -- [ center, time ], [ x axis, half width ], [ y axis, half height ],
        -- [ wind along the axes, fetch (how far the wind blows over the
        --   water), 1 if there is water ], [ color, clarity ], unused
        waterUniforms =
            case sceneWater of
                Just w ->
                    let
                        windX =
                            w.wind.x * w.xAxis.x + w.wind.y * w.xAxis.y + w.wind.z * w.xAxis.z

                        windY =
                            w.wind.x * w.yAxis.x + w.wind.y * w.yAxis.y + w.wind.z * w.yAxis.z

                        windSpeed =
                            sqrt (windX * windX + windY * windY)

                        fetch =
                            if windSpeed < 1.0e-6 then
                                1

                            else
                                (2 * w.halfWidth * abs windX + 2 * w.halfHeight * abs windY) / windSpeed
                    in
                    Encode.sequence
                        (List.map f32
                            [ w.center.x
                            , w.center.y
                            , w.center.z
                            , w.time
                            , w.xAxis.x
                            , w.xAxis.y
                            , w.xAxis.z
                            , w.halfWidth
                            , w.yAxis.x
                            , w.yAxis.y
                            , w.yAxis.z
                            , w.halfHeight
                            , windX
                            , windY
                            , clamp 1 1.0e6 fetch
                            , 1
                            , w.color.x
                            , w.color.y
                            , w.color.z
                            , w.clarity
                            , 0
                            , 0
                            , 0
                            , 0
                            ]
                        )

                Nothing ->
                    padding 96

        fogs =
            List.take Types.maxFogs (List.reverse collected.fogs)

        -- [ number of fogs, volumetric light range (0 without), its depth
        --   slices, unused ]
        -- then for each fog:
        -- [ origin, density ], [ albedo, falloff ], [ up, unused ]
        fogUniforms =
            let
                ( range, slices ) =
                    case arguments.volumetricLight of
                        Just volumetric ->
                            ( volumetric.range, toFloat volumetric.slices )

                        Nothing ->
                            ( 0, 0 )

                encodeFog index =
                    case List.head (List.drop index fogs) of
                        Just f ->
                            Encode.sequence
                                [ f32 f.origin.x
                                , f32 f.origin.y
                                , f32 f.origin.z
                                , f32 f.density
                                , f32 f.albedo.x
                                , f32 f.albedo.y
                                , f32 f.albedo.z
                                , f32 f.falloff
                                , f32 f.up.x
                                , f32 f.up.y
                                , f32 f.up.z
                                , f32 0
                                ]

                        Nothing ->
                            padding 48
            in
            Encode.sequence
                (f32 (toFloat (List.length fogs))
                    :: f32 range
                    :: f32 slices
                    :: f32 0
                    :: List.map encodeFog (List.range 0 (Types.maxFogs - 1))
                )

        billboardCamera =
            { xDirection = Direction3d.unwrap (Frame3d.xDirection cameraFrame)
            , yDirection = Direction3d.unwrap (Frame3d.yDirection cameraFrame)
            , zDirection = Direction3d.unwrap (Frame3d.zDirection cameraFrame)
            , eyePoint = Point3d.toMeters (Camera3d.eyePoint arguments.camera)

            -- the projection maps 2 / m22 meters (at a distance of one meter
            -- for perspective projections) to the viewport height
            , pixelSize = 2 / (cameraProjectionMatrix.m22 * arguments.dimensionsHeight)
            , isPerspective = cameraProjectionMatrix.m44 == 0
            }

        collectWith givenFrustum =
            collectDraws
                { frustum = givenFrustum
                , camera = billboardCamera
                , pickId = 0
                , instancing = Nothing
                , preScale = ( 1, 1, 1 )
                , clip = []
                , viewClip = arguments.viewClip
                , inView = arguments.inView
                , screenTexture = arguments.screenTexture
                , screen = Nothing
                , outline = Nothing
                , decal = False
                }
                Transformation.identity
                rootNode
                emptyCollectedDraws

        -- global illumination needs everything, in view or not, in its voxels
        collected =
            let
                culled =
                    collectWith frustum
            in
            if List.isEmpty culled.globalIlluminations then
                culled

            else
                collectWith []

        -- points, sprites, text and thick lines blend with what's behind them,
        -- so they're drawn back to front
        depthBehindCamera placed =
            let
                t =
                    placed.transformation

                e =
                    billboardCamera.eyePoint

                z =
                    billboardCamera.zDirection
            in
            (t.px - e.x) * z.x + (t.py - e.y) * z.y + (t.pz - e.z) * z.z

        shadowCasters =
            List.take
                (if arguments.sharedShadows then
                    0

                 else
                    sceneLights.numShadowCasters
                )
                sceneLights.lights
                |> List.map
                    (Shadows.casterViews
                        { viewMatrix = viewMatrix
                        , projectionMatrix = projectionMatrix
                        , nearClipDepth = Length.inMeters nearClipDepth
                        , farClipDepth = Length.inMeters farClipDepth
                        , casters = collected.casterBounds
                        , everything = collected.bounds
                        }
                    )

        viewArguments =
            { arguments
                | temporalAntialiasing = False
                , inView = True
                , volumetricLight = Nothing
                , screenAmbientOcclusion = False
                , screenReflections = False
                , sharedShadows = False
                , pickPixel = Nothing
            }

        -- the views of the mirrors and portals in view, then those rendered
        -- into textures
        views =
            List.filterMap
                (\request ->
                    screenViewCamera arguments.camera request
                        |> Maybe.map
                            (\( viewCamera, plane ) ->
                                { scene = prepareScene { viewArguments | camera = viewCamera, viewClip = Just plane } scene
                                , output = ScreenOutput request.index
                                }
                            )
                )
                (List.reverse collected.screens)
                ++ List.map
                    (\view ->
                        { scene = prepareRenderView arguments view
                        , output = TextureOutput view.target view.background
                        }
                    )
                    (List.reverse collected.renderViews)
                ++ List.concat
                    (List.indexedMap
                        (\index probe ->
                            List.indexedMap
                                (\face camera ->
                                    { scene =
                                        prepareScene
                                            { viewArguments
                                                | camera = camera
                                                , aspectRatio = 1
                                                , supersampling = 1
                                                , viewportWidth = Types.reflectionProbeSize
                                                , viewportHeight = Types.reflectionProbeSize
                                                , dimensionsHeight = toFloat Types.reflectionProbeSize
                                                , sharedShadows = True
                                                , multisampled = False
                                            }
                                            scene
                                    , output = ProbeOutput index face
                                    }
                                )
                                (reflectionProbeCameras probe)
                        )
                        reflectionProbes
                    )

        -- (none for views and picking)
        reflectionProbes =
            if arguments.inView || arguments.pickPixel /= Nothing then
                []

            else
                List.take Types.maxReflectionProbes (List.reverse collected.reflectionProbes)
    in
    { views = PreparedViews views
    , pixelScale = toFloat arguments.viewportHeight / max 1 arguments.dimensionsHeight
    , sceneUniforms = uniformsWithEnvironment sceneLights.environment lightCount (List.length reflectionProbes)
    , voxelUniforms = voxelUniforms
    , globalIllumination = sceneGlobalIllumination
    , skyboxUniforms =
        \environment ->
            uniformsWithEnvironment (Just environment) 0 0 0 0 0 []
    , environment = sceneLights.environment
    , lights = List.map encodeLight sceneLights.lights
    , shadowCasters = shadowCasters
    , sharesShadows = arguments.sharedShadows
    , shadowsFrom = 0
    , opaqueMeshes = collected.opaqueMeshes
    , transmissiveMeshes = collected.transmissiveMeshes
    , transparentMeshes = collected.transparentMeshes
    , decals = collected.decals
    , points = List.sortBy depthBehindCamera collected.points
    , shadows =
        if arguments.sharedShadows then
            []

        else
            collected.shadows
    , projection =
        let
            projection =
                projectionMatrix
        in
        { xScale = projection.m11, yScale = projection.m22, projectionType = projectionType }
    , referenceLuminance = Luminance.inNits exposureLuminance
    , viewProjection = Math.Matrix4.mul projectionMatrix viewMatrix
    , viewMatrix = viewMatrix
    , frustum = frustum
    , instanceGroups = List.reverse collected.instanceGroups
    , pickIds = List.reverse collected.pickIds
    , statistics = collected.statistics
    , computeJobs = List.reverse collected.computeJobs
    , particles = List.reverse collected.particles
    , fogs = fogs
    , reflectionProbes = reflectionProbes
    , clouds = sceneClouds
    , water = sceneWater
    }


{-| How global illumination is laid out in world coordinates (see
`GLOBAL ILLUMINATION` in the shaders): where the first probe is, the
distance between probes along each axis, how many there are and how many
rays each traces, the corner of the voxels, their size and how many there
are, the furthest distance the probes keep, whether it keeps updating and a
hash of the settings.
-}
type alias GlobalIlluminationLayout =
    { origin : { x : Float, y : Float, z : Float }
    , spacing : { x : Float, y : Float, z : Float }
    , probes : { x : Int, y : Int, z : Int }
    , rays : Int
    , voxelOrigin : { x : Float, y : Float, z : Float }
    , voxelSize : Float
    , voxels : { x : Int, y : Int, z : Int }
    , range : Float
    , updating : Bool
    , hash : Int
    }


{-| Probes fill the box, half a spacing in from its sides, at least two
along each axis, and fewer than asked for if there would be too many (the
probes of a row along Z sit side by side in the atlas, see
`giProbeTileOrigin`). Voxels cover the box from its corner, at most 128
along each axis (2D array textures have at most 256 layers, and voxels have
two layers of light each).
-}
globalIlluminationLayout : Types.GlobalIllumination -> GlobalIlluminationLayout
globalIlluminationLayout settings =
    let
        size =
            { x = max 0.01 (2 * settings.halfSize.x)
            , y = max 0.01 (2 * settings.halfSize.y)
            , z = max 0.01 (2 * settings.halfSize.z)
            }

        corner =
            { x = settings.center.x - 0.5 * size.x
            , y = settings.center.y - 0.5 * size.y
            , z = settings.center.z - 0.5 * size.z
            }

        probesFor triedSpacing attempts =
            let
                along extent =
                    clamp 2 64 (round (extent / triedSpacing))

                counts =
                    { x = along size.x, y = along size.y, z = along size.z }
            in
            if attempts > 0 && (counts.x * counts.z > 819 || counts.y > 819 || counts.x * counts.y * counts.z > 4096) then
                probesFor (triedSpacing * 1.2) (attempts - 1)

            else
                counts

        probes =
            probesFor (max 0.01 settings.probeSpacing) 40

        spacing =
            { x = size.x / toFloat probes.x
            , y = size.y / toFloat probes.y
            , z = size.z / toFloat probes.z
            }

        voxelSize =
            max (max 0.001 settings.voxelSize) (max size.x (max size.y size.z) / 128)

        voxelsAlong extent =
            clamp 1 128 (ceiling (extent / voxelSize))

        hashOf values =
            List.foldl (\value hash -> modBy 1000000007 (hash * 31 + value)) 17 values
    in
    { origin =
        { x = corner.x + 0.5 * spacing.x
        , y = corner.y + 0.5 * spacing.y
        , z = corner.z + 0.5 * spacing.z
        }
    , spacing = spacing
    , probes = probes
    , rays = clamp 16 256 settings.raysPerProbe
    , voxelOrigin = corner
    , voxelSize = voxelSize
    , voxels = { x = voxelsAlong size.x, y = voxelsAlong size.y, z = voxelsAlong size.z }
    , range = 1.5 * sqrt (spacing.x * spacing.x + spacing.y * spacing.y + spacing.z * spacing.z)
    , updating = settings.updating
    , hash =
        hashOf
            (settings.raysPerProbe
                :: List.map (\value -> round (value * 1000))
                    [ settings.center.x
                    , settings.center.y
                    , settings.center.z
                    , settings.halfSize.x
                    , settings.halfSize.y
                    , settings.halfSize.z
                    , settings.probeSpacing
                    , settings.voxelSize
                    ]
            )
    }


{-| The projection of a voxel pass along an axis (0 to 2): the voxels across
the other two axes to the viewport, and along the axis to depth.
-}
voxelProjection : GlobalIlluminationLayout -> Int -> Mat4
voxelProjection gi axis =
    let
        extent =
            { x = toFloat gi.voxels.x * gi.voxelSize
            , y = toFloat gi.voxels.y * gi.voxelSize
            , z = toFloat gi.voxels.z * gi.voxelSize
            }

        o =
            gi.voxelOrigin

        -- a row taking a coordinate from the corner to the far side of the
        -- voxels to -1 to 1
        row index =
            case index of
                0 ->
                    ( { x = 2 / extent.x, y = 0, z = 0 }, -2 * o.x / extent.x - 1 )

                1 ->
                    ( { x = 0, y = 2 / extent.y, z = 0 }, -2 * o.y / extent.y - 1 )

                _ ->
                    ( { x = 0, y = 0, z = 2 / extent.z }, -2 * o.z / extent.z - 1 )

        ( ( r1, t1 ), ( r2, t2 ), ( r3, t3 ) ) =
            case axis of
                0 ->
                    ( row 1, row 2, row 0 )

                1 ->
                    ( row 0, row 2, row 1 )

                _ ->
                    ( row 0, row 1, row 2 )
    in
    { m11 = r1.x
    , m12 = r1.y
    , m13 = r1.z
    , m14 = t1
    , m21 = r2.x
    , m22 = r2.y
    , m23 = r2.z
    , m24 = t2
    , m31 = r3.x
    , m32 = r3.y
    , m33 = r3.z
    , m34 = t3
    , m41 = 0
    , m42 = 0
    , m43 = 0
    , m44 = 1
    }


{-| The size of the viewport of a voxel pass along an axis, in pixels: one
per voxel.
-}
voxelViewport : GlobalIlluminationLayout -> Int -> ( Int, Int )
voxelViewport gi axis =
    case axis of
        0 ->
            ( gi.voxels.y, gi.voxels.z )

        1 ->
            ( gi.voxels.x, gi.voxels.z )

        _ ->
            ( gi.voxels.x, gi.voxels.y )



-- UNIFORMS


f32 : Float -> Encode.Encoder
f32 value =
    Encode.float32 LE value


u32 : Int -> Encode.Encoder
u32 value =
    Encode.unsignedInt32 LE value


{-| Column-major, as WGSL expects.
-}
encodeMat4 : Mat4 -> Encode.Encoder
encodeMat4 matrix =
    Encode.bytes (Layout.toBytes mat4Layout matrix)


encodeVec4 : Vec4 -> Encode.Encoder
encodeVec4 vector =
    Encode.bytes (Layout.toBytes vec4Layout vector)


padding : Int -> Encode.Encoder
padding bytes =
    Encode.sequence (List.repeat (bytes // 4) (Encode.unsignedInt32 LE 0))


drawPadding : Encode.Encoder
drawPadding =
    padding (Types.drawSlotSize - drawUniformSize)


{-| Put a newly slotted draw's joint matrices in the instance buffer, if its
mesh is skinned and they fit.
-}
withJoints :
    Types.BuiltInGeometry
    -> PlacedDraw
    -> { a | instance : Int, batchData : List Encode.Encoder, slotted : List SlottedDraw }
    -> { a | instance : Int, batchData : List Encode.Encoder, slotted : List SlottedDraw }
withJoints builtIn placed assigned =
    case ( Types.resolveGeometry builtIn placed.draw.geometry |> Maybe.andThen .skin, placed.draw.joints, assigned.slotted ) of
        ( Just _, (_ :: _) as joints, newest :: older ) ->
            let
                count =
                    List.length joints
            in
            if assigned.instance + count <= Types.maxInstances then
                { assigned
                    | instance = assigned.instance + count
                    , batchData = Encode.bytes (Layout.listToBytes mat4Layout joints) :: assigned.batchData
                    , slotted = { newest | firstJoint = Just assigned.instance } :: older
                }

            else
                assigned

        _ ->
            assigned


{-| Mark a newly slotted draw whose mesh has vertex colors, or ambient
occlusion in its second texture coordinates (made on the GPU, see
`Scene3d.Isosurface`, or baked into voxel meshes, see `Scene3d.Voxels`).
-}
withVertexColors :
    Types.BuiltInGeometry
    -> PlacedDraw
    -> { a | slotted : List SlottedDraw }
    -> { a | slotted : List SlottedDraw }
withVertexColors builtIn placed assigned =
    case ( Types.resolveGeometry builtIn placed.draw.geometry, assigned.slotted ) of
        ( Just geometry, newest :: older ) ->
            if geometry.colors /= Nothing then
                { assigned | slotted = { newest | vertexColors = VertexColors } :: older }

            else if geometry.indirect /= Nothing || geometry.extras.occlusionInSecondUvs then
                { assigned | slotted = { newest | vertexColors = VertexOcclusion } :: older }

            else
                assigned

        _ ->
            assigned


{-| What a mesh has per vertex on top of the usual attributes (see
`vertexColors` in the shaders).
-}
type VertexExtras
    = NoVertexExtras
    | VertexColors
    | VertexOcclusion


{-| Put a newly slotted draw's morph target weights in the instance buffer
(after the batches so far), if its mesh has morph targets, any of the weights
aren't zero and they fit.
-}
withMorphWeights :
    Types.BuiltInGeometry
    -> PlacedDraw
    -> { a | instance : Int, batchData : List Encode.Encoder, slotted : List SlottedDraw }
    -> { a | instance : Int, batchData : List Encode.Encoder, slotted : List SlottedDraw }
withMorphWeights builtIn placed assigned =
    case ( Types.resolveGeometry builtIn placed.draw.geometry |> Maybe.andThen .morph, assigned.slotted ) of
        ( Just morphTargets, newest :: older ) ->
            let
                weights =
                    List.take morphTargets.targets placed.draw.morphWeights

                -- 16 weights per instance matrix
                count =
                    (morphTargets.targets + 15) // 16

                padded =
                    weights ++ List.repeat (16 * count - List.length weights) 0
            in
            if List.any (\weight -> weight /= 0) weights && assigned.instance + count <= Types.maxInstances then
                { assigned
                    | instance = assigned.instance + count
                    , batchData = Encode.sequence (List.map f32 padded) :: assigned.batchData
                    , slotted = { newest | morphRange = Just { first = assigned.instance, targets = morphTargets.targets } } :: older
                }

            else
                assigned

        _ ->
            assigned


{-| The `Draw` struct in the shader, padded to a full slot.
-}
encodeDrawUniforms : SlottedDraw -> Encode.Encoder
encodeDrawUniforms { placed, instanceRange, batchFirst, morphRange, firstJoint, vertexColors } =
    let
        { draw, transformation } =
            placed

        ( scaleX, scaleY, scaleZ ) =
            placed.preScale

        normalSign =
            if transformation.isRightHanded then
                1

            else
                -1
    in
    Encode.sequence
        [ encodeTransformation transformation
        , f32 (transformation.scale * scaleX)
        , f32 (transformation.scale * scaleY)
        , f32 (transformation.scale * scaleZ)
        , f32 normalSign
        , case draw.vertexKind of
            -- only quads, triangles and line segments have vertex positions
            MeshVertex ->
                identityMat4

            ShadowMeshVertex ->
                identityMat4

            _ ->
                encodeMat4 draw.vertexPositions
        , Encode.bytes draw.material.front
        , f32 draw.pointRadius
        , Encode.bytes draw.material.middle
        , case ( placed.instancing, instanceRange ) of
            ( Just instancing, Just slotted ) ->
                Encode.sequence
                    [ Entity.encodeInstance instancing.parent
                    , u32 slotted.first
                    , u32 slotted.count
                    , u32 slotted.visible
                    , u32 placed.pickId
                    ]

            _ ->
                Encode.sequence
                    [ identityInstance
                    , u32 batchFirst
                    , u32 0
                    , u32 0
                    , u32 placed.pickId
                    ]
        , Encode.bytes draw.material.textured
        , case morphRange of
            Just morphWeights ->
                Encode.sequence [ f32 (toFloat morphWeights.first), f32 (toFloat morphWeights.targets) ]

            Nothing ->
                padding8
        , f32 (toFloat (Maybe.withDefault -1 firstJoint + 1))
        , Encode.bytes draw.material.back
        , f32
            (case vertexColors of
                NoVertexExtras ->
                    0

                VertexColors ->
                    1

                VertexOcclusion ->
                    2
            )
        , f32
            (if draw.dualQuaternionSkinning then
                1

             else
                0
            )
        , f32 (toFloat draw.debugView)
        , encodeClipPlanes placed
        , drawPadding
        ]


{-| `clipPlanes` and `clipping` in `Draw`: up to `maxClipPlanes` world-space
planes (unused ones keep everything), how many there are, and 1 if the cut
surface is capped (closed meshes, see `isCapped`).
-}
encodeClipPlanes : PlacedDraw -> Encode.Encoder
encodeClipPlanes placed =
    let
        -- (a view's plane first, the rest as many as fit)
        planes =
            List.take maxClipPlanes
                (case placed.viewClip of
                    Just plane ->
                        plane :: placed.clip

                    Nothing ->
                        placed.clip
                )

        count =
            List.length planes
    in
    Encode.sequence
        [ Encode.sequence (List.map (\plane -> Encode.sequence [ f32 plane.x, f32 plane.y, f32 plane.z, f32 plane.w ]) planes)
        , Encode.sequence (List.repeat (maxClipPlanes - count) (Encode.sequence [ zero32, zero32, zero32, f32 1 ]))
        , f32 (toFloat count)
        , f32
            (if isCapped placed then
                1

             else
                0
            )
        , zero32
        , zero32
        ]


{-| Clipped closed meshes (meshes drawn with back faces culled) fill in the
cut surface (see `fsMainClipped`), drawn with `ClippedMeshShape` (if they're
made of triangles, see `drawCommandsWith`).
-}
isCapped : PlacedDraw -> Bool
isCapped placed =
    not (List.isEmpty placed.clip)
        && (placed.draw.vertexKind == MeshVertex)
        && (placed.draw.backFaces == CullBackFaces)


{-| A transformation's model matrix, column-major (like
`encodeMat4 (Transformation.modelMatrix transformation)`, without making the
matrix).
-}
encodeTransformation : Transformation -> Encode.Encoder
encodeTransformation t =
    Encode.sequence
        [ f32 t.ix
        , f32 t.iy
        , f32 t.iz
        , zero32
        , f32 t.jx
        , f32 t.jy
        , f32 t.jz
        , zero32
        , f32 t.kx
        , f32 t.ky
        , f32 t.kz
        , zero32
        , f32 t.px
        , f32 t.py
        , f32 t.pz
        , f32 1
        ]


zero32 : Encode.Encoder
zero32 =
    f32 0


identityMat4 : Encode.Encoder
identityMat4 =
    Encode.bytes (Encode.encode (encodeMat4 Math.Matrix4.identity))


identityInstance : Encode.Encoder
identityInstance =
    Encode.bytes (Encode.encode (Entity.encodeInstance Transformation.identity))


padding8 : Encode.Encoder
padding8 =
    padding 8



-- COMMANDS


{-| A draw whose uniforms have been assigned a slot in the draw buffer, and for
instanced draws, where its instances are in the instance buffer and (when it's
culled on the GPU) where its visible instances and indirect draw arguments are.
-}
type alias SlottedDraw =
    { placed : PlacedDraw
    , slot : Int
    , instanceRange : Maybe SlottedInstances

    -- for draws that aren't instanced but culled on the GPU (see `csCullDraws`
    -- in the shaders): its first indirect draw arguments (one for each view)
    , drawJob : Maybe Int

    -- where a batch's items are in the instance buffer
    , batchFirst : Int

    -- where the morph target weights are in the instance buffer, and how
    -- many targets there are (see `morphWeights`)
    , morphRange : Maybe { first : Int, targets : Int }

    -- where the joint matrices of a skinned mesh are in the instance buffer
    , firstJoint : Maybe Int

    -- whether the mesh has vertex colors (see `Mesh.withVertexColors`) or
    -- ambient occlusion
    , vertexColors : VertexExtras

    -- bind group 2 (see `textureBindGroup`), shared by every pass
    , textures : BindGroup.BindGroup

    -- with occlusion culling, its late draw (see `OCCLUSION CULLING` in the
    -- shaders), and which of its draws to draw
    , late : LateDraw
    , phase : DrawPhase
    }


{-| The late draw of a draw that's occlusion culled in two phases (see
`OCCLUSION CULLING` in the shaders): for draws that aren't instanced, the
indirect draw arguments after the early draw's; for instanced draws, also its
own draw slot, whose draw uniforms point at the late draw's list of visible
instances (in `assignSlots`, first the number of the late draw slot among
them, see `withLateSlots`).
-}
type LateDraw
    = NoLateDraw
    | LateIndirectDraw
    | LateInstancedDraw Int


{-| Which of a draw's draws a pass draws: both (one if it has no late draw),
or only the early or late one.
-}
type DrawPhase
    = BothPhases
    | EarlyPhase
    | LatePhase


type alias SlottedInstances =
    { first : Int
    , count : Int

    -- first entry in the visible instance buffer, and the first indirect
    -- draw arguments, or -1 when not culled (each view of the culling job has
    -- its own of both, following these)
    , visible : Int
    , indirect : Int
    }


type alias SlottedScene =
    { slot : Int

    -- its index in the list of scenes given to `assignSlots`
    , index : Int
    , environment : Maybe Types.EnvironmentData
    , opaqueMeshes : List SlottedDraw
    , transmissiveMeshes : List SlottedDraw
    , transparentMeshes : List SlottedDraw
    , decals : List SlottedDraw
    , points : List SlottedDraw
    , shadows : List SlottedDraw
    , particles : List Types.ParticleDraw
    , hasFog : Bool
    , hasClouds : Bool
    , hasWater : Bool

    -- with global illumination: its layout, and the first of the three
    -- slots of its voxel passes (after the scene's)
    , globalIllumination : Maybe { layout : GlobalIlluminationLayout, voxelSlot : Int }
    }


{-| A shadow map layer to render: the global index of its shadow view, which
of its scene's shadow views it is, and the shadow geometry of its scene.
-}
type alias ShadowPass =
    { view : Int
    , viewInScene : Int
    , shadows : List SlottedDraw
    }


{-| Assign every scene its scene uniform slot, lights and shadow views, every
draw a draw uniform slot, and every instanced entity its range of the instance
buffer, dropping any beyond the capacity of the buffers (shadow casting lights
whose views don't fit don't cast shadows).

Instanced draws in the main render passes, and shadow geometry in every shadow
view of its scene, are culled on the GPU (see `DrawCulling`), so they get a
culling job with indirect draw arguments for each view.

Returns the slotted scenes, the scene uniforms in slot order, the draws in slot
order, the lights in light buffer order, the shadow views in shadow view buffer
order, the shadow map passes (and the shadow view numbers they bind), the
instance data, and the culling jobs with their initial indirect draw arguments
(and the most instances and views any of them has).

-}
assignSlots :
    Types.BuiltInGeometry
    -> (Draw -> BindGroup.BindGroup)
    -> Bool
    -> Int
    -> List (PreparedScene id)
    ->
        { scenes : List SlottedScene
        , sceneUniforms : List Encode.Encoder

        -- the first scene uniform slot after the scenes'
        , nextSceneSlot : Int
        , draws : List SlottedDraw
        , lights : List Encode.Encoder
        , shadowViews : List Encode.Encoder
        , shadowPasses : List ShadowPass
        , shadowPassUniforms : List Encode.Encoder
        , instanceData : List Encode.Encoder
        , cullJobs : List Encode.Encoder
        , drawCullJobs : List Encode.Encoder
        , indirectArguments : List Encode.Encoder
        , maxCulledInstances : Int
        , maxCullViews : Int

        -- whether any draw is occlusion culled
        , occlusionCulled : Bool
        }
assignSlots builtIn textureGroup withOcclusion firstSceneSlot scenes =
    let
        assignViews casterViews ( nextView, assigned ) =
            let
                numViews =
                    List.length casterViews.views
            in
            if numViews > 0 && nextView + numViews <= Types.maxShadowViews then
                ( nextView + numViews, ( { firstView = nextView, numViews = numViews, kind = casterViews.kind }, casterViews.views ) :: assigned )

            else
                ( nextView, ( { firstView = 0, numViews = 0, kind = casterViews.kind }, [] ) :: assigned )

        step scene state =
            let
                numLights =
                    List.length scene.lights

                -- and three for the voxel passes of global illumination
                sceneSlots =
                    if scene.globalIllumination == Nothing then
                        1

                    else
                        4
            in
            if state.nextSceneSlot + sceneSlots > Types.maxSceneSlots || state.nextLight + numLights > Types.maxLights then
                { state | nextIndex = state.nextIndex + 1 }

            else
                let
                    -- where each instanced entity's instances go, if they fit
                    ( afterInstances, reversedGroupOffsets, reversedInstanceData ) =
                        List.foldl
                            (\instanceGroup ( nextInstance, offsets, data ) ->
                                if nextInstance + instanceGroup.count <= Types.maxInstances then
                                    ( nextInstance + instanceGroup.count, Just nextInstance :: offsets, Encode.bytes instanceGroup.data :: data )

                                else
                                    ( nextInstance, Nothing :: offsets, data )
                            )
                            ( state.nextInstance, [], [] )
                            scene.instanceGroups

                    groupOffsets =
                        Array.fromList (List.reverse reversedGroupOffsets)

                    groupOffset groupIndex =
                        Array.get groupIndex groupOffsets |> Maybe.andThen identity

                    -- (the faces of reflection probes use the shadow views
                    -- of their scene, see `sharesShadowViews` in the
                    -- shaders)
                    ( afterViews, reversedCasters ) =
                        if scene.sharesShadows then
                            ( state.nextView
                            , Dict.get scene.shadowsFrom state.sceneCasters
                                |> Maybe.withDefault []
                                |> List.map (\caster -> ( caster, [] ))
                                |> List.reverse
                            )

                        else
                            List.foldl assignViews ( state.nextView, [] ) scene.shadowCasters

                    casters =
                        List.reverse reversedCasters

                    -- the scene's shadow views (which follow each other)
                    sceneViews =
                        { first = state.nextView, count = afterViews - state.nextView }

                    assign culling placedDraws assignState =
                        List.foldl
                            (\placed current ->
                                assignDraw culling placed current
                                    |> (\assigned ->
                                            if assigned.slot > current.slot then
                                                withMorphWeights builtIn placed assigned
                                                    |> withJoints builtIn placed
                                                    |> withVertexColors builtIn placed

                                            else
                                                assigned
                                       )
                            )
                            { assignState | slotted = [] }
                            placedDraws

                    assignDraw culling placed current =
                        if current.slot + current.late >= Types.maxDraws then
                            current

                        else
                            let
                                views =
                                    cullViews culling

                                viewCount =
                                    cullViewCount culling

                                plainSlotted drawJob batchFirst =
                                    { placed = placed
                                    , slot = current.slot
                                    , instanceRange = Nothing
                                    , drawJob = drawJob
                                    , batchFirst = batchFirst
                                    , morphRange = Nothing
                                    , firstJoint = Nothing
                                    , vertexColors = NoVertexExtras
                                    , textures = textureGroup placed.draw
                                    , late = NoLateDraw
                                    , phase = BothPhases
                                    }

                                notCulled =
                                    { current
                                        | slot = current.slot + 1
                                        , slotted = plainSlotted Nothing 0 :: current.slotted
                                    }

                                -- indirect draw arguments with no instances
                                -- yet, one for each view
                                initialArguments geometry =
                                    List.repeat viewCount (Encode.sequence [ u32 geometry.count, u32 0, u32 0, u32 0, u32 0 ])
                            in
                            case placed.instancing of
                                Nothing ->
                                    case placed.batch of
                                        Nothing ->
                                            case ( placed.sphere, Types.resolveGeometry builtIn placed.draw.geometry ) of
                                                ( Just boundingSphere, Just geometry ) ->
                                                    if
                                                        cullsDraws culling
                                                            && (geometry.indirect == Nothing)
                                                            && (geometry.topology /= PointTopology)
                                                            && (current.drawJob < Types.maxDrawCullJobs)
                                                            && (current.indirect + viewCount <= Types.maxIndirectDraws)
                                                    then
                                                        let
                                                            culled =
                                                                plainSlotted (Just current.indirect) 0
                                                        in
                                                        { current
                                                            | slot = current.slot + 1
                                                            , drawJob = current.drawJob + 1
                                                            , indirect = current.indirect + viewCount
                                                            , slotted =
                                                                (if culling == OccludedEarlyAndLate then
                                                                    { culled | late = LateIndirectDraw }

                                                                 else
                                                                    culled
                                                                )
                                                                    :: current.slotted
                                                            , drawCullJobs = encodeDrawCullJob scene.frustum views (occlusionMode culling) boundingSphere current.indirect :: current.drawCullJobs
                                                            , indirectArguments = initialArguments geometry ++ current.indirectArguments
                                                            , maxCullViews = max current.maxCullViews viewCount
                                                        }

                                                    else
                                                        notCulled

                                                _ ->
                                                    notCulled

                                        Just batch ->
                                            -- batches share the instance buffer with instanced entities
                                            if current.instance + batch.count <= Types.maxInstances then
                                                { current
                                                    | slot = current.slot + 1
                                                    , instance = current.instance + batch.count
                                                    , batchData = Encode.bytes batch.data :: current.batchData
                                                    , slotted = plainSlotted Nothing current.instance :: current.slotted
                                                }

                                            else
                                                current

                                Just instancing ->
                                    case ( groupOffset instancing.group, Types.resolveGeometry builtIn placed.draw.geometry ) of
                                        ( Just first, Just geometry ) ->
                                            let
                                                instancedSlotted range =
                                                    { placed = placed
                                                    , slot = current.slot
                                                    , instanceRange = Just range
                                                    , drawJob = Nothing
                                                    , batchFirst = 0
                                                    , morphRange = Nothing
                                                    , firstJoint = Nothing
                                                    , vertexColors = NoVertexExtras
                                                    , textures = textureGroup placed.draw
                                                    , late = NoLateDraw
                                                    , phase = BothPhases
                                                    }

                                                -- the late draw's slot
                                                lateSlots =
                                                    if culling == OccludedEarlyAndLate then
                                                        1

                                                    else
                                                        0
                                            in
                                            if culling == NotCulled then
                                                { current
                                                    | slot = current.slot + 1
                                                    , slotted = instancedSlotted { first = first, count = instancing.count, visible = 0, indirect = -1 } :: current.slotted
                                                }

                                            else if
                                                (current.job < Types.maxCullJobs)
                                                    && (current.visible + instancing.count * viewCount <= Types.maxVisibleInstances)
                                                    && (current.indirect + viewCount <= Types.maxIndirectDraws)
                                                    && (current.slot + current.late + lateSlots < Types.maxDraws)
                                            then
                                                let
                                                    range =
                                                        { first = first, count = instancing.count, visible = current.visible, indirect = current.indirect }

                                                    culled =
                                                        instancedSlotted range
                                                in
                                                { current
                                                    | slot = current.slot + 1
                                                    , late = current.late + lateSlots
                                                    , job = current.job + 1
                                                    , visible = current.visible + instancing.count * viewCount
                                                    , indirect = current.indirect + viewCount
                                                    , slotted =
                                                        (if lateSlots == 1 then
                                                            { culled | late = LateInstancedDraw current.late }

                                                         else
                                                            culled
                                                        )
                                                            :: current.slotted
                                                    , cullJobs = encodeCullJob scene.frustum views (occlusionMode culling) instancing range :: current.cullJobs
                                                    , indirectArguments = initialArguments geometry ++ current.indirectArguments
                                                    , maxCulledInstances = max current.maxCulledInstances instancing.count
                                                    , maxCullViews = max current.maxCullViews viewCount
                                                }

                                            else
                                                current

                                        _ ->
                                            current

                    initial =
                        { slot = state.nextDrawSlot
                        , late = state.nextLate
                        , instance = afterInstances
                        , batchData = []
                        , job = state.nextJob
                        , drawJob = state.nextDrawJob
                        , indirect = state.nextIndirect
                        , visible = state.nextVisible
                        , slotted = []
                        , cullJobs = []
                        , drawCullJobs = []
                        , indirectArguments = []
                        , maxCulledInstances = 0
                        , maxCullViews = 0
                        }

                    -- the meshes of scenes with global illumination aren't
                    -- culled on the CPU (see `prepareScene`); with occlusion
                    -- culling (only ever of the first scene), opaque meshes
                    -- are culled in both phases and the others only late
                    occluded =
                        withOcclusion && state.nextIndex == 0

                    mainCulling =
                        CulledInMainView (scene.globalIllumination /= Nothing)

                    afterOpaque =
                        assign
                            (if occluded then
                                OccludedEarlyAndLate

                             else
                                mainCulling
                            )
                            scene.opaqueMeshes
                            initial

                    lateCulling =
                        if occluded then
                            OccludedLate

                        else
                            mainCulling

                    afterTransmissive =
                        assign lateCulling scene.transmissiveMeshes afterOpaque

                    afterTransparent =
                        assign lateCulling scene.transparentMeshes afterTransmissive

                    afterDecals =
                        assign NotCulled scene.decals afterTransparent

                    afterPoints =
                        assign NotCulled scene.points afterDecals

                    afterShadows =
                        assign
                            (if sceneViews.count > 0 then
                                CulledInShadowViews sceneViews

                             else
                                NotCulled
                            )
                            scene.shadows
                            afterPoints

                    sceneUniforms =
                        scene.sceneUniforms state.nextSceneSlot state.nextLight state.nextProbe (List.map Tuple.first casters)
                            :: (if sceneSlots == 4 then
                                    List.map
                                        (\axis -> scene.voxelUniforms axis (state.nextSceneSlot + 1 + axis) state.nextLight (List.map Tuple.first casters))
                                        [ 0, 1, 2 ]

                                else
                                    []
                               )
                            |> Encode.sequence

                    slottedScene =
                        { slot = state.nextSceneSlot
                        , index = state.nextIndex
                        , environment = scene.environment
                        , opaqueMeshes = List.reverse afterOpaque.slotted
                        , transmissiveMeshes = List.reverse afterTransmissive.slotted
                        , transparentMeshes = List.reverse afterTransparent.slotted
                        , decals = List.reverse afterDecals.slotted
                        , points = List.reverse afterPoints.slotted
                        , shadows = List.reverse afterShadows.slotted
                        , particles = scene.particles
                        , hasFog = not (List.isEmpty scene.fogs)
                        , hasClouds = scene.clouds /= Nothing
                        , hasWater = scene.water /= Nothing
                        , globalIllumination =
                            Maybe.map (\layout -> { layout = layout, voxelSlot = state.nextSceneSlot + 1 }) scene.globalIllumination
                        }

                    passes =
                        List.concatMap
                            (\( caster, casterViews ) ->
                                if List.isEmpty casterViews then
                                    []

                                else
                                    List.range caster.firstView (caster.firstView + caster.numViews - 1)
                                        |> List.map (\view -> { view = view, viewInScene = view - sceneViews.first, shadows = slottedScene.shadows })
                            )
                            casters
                in
                { nextSceneSlot = state.nextSceneSlot + sceneSlots
                , nextIndex = state.nextIndex + 1
                , nextDrawSlot = afterShadows.slot
                , nextLate = afterShadows.late
                , occlusionCulled = state.occlusionCulled || occluded
                , nextLight = state.nextLight + numLights
                , nextProbe = state.nextProbe + List.length scene.reflectionProbes
                , sceneCasters =
                    if scene.sharesShadows then
                        state.sceneCasters

                    else
                        Dict.insert state.nextIndex (List.map Tuple.first casters) state.sceneCasters
                , nextView = afterViews
                , nextInstance = afterShadows.instance
                , nextJob = afterShadows.job
                , nextDrawJob = afterShadows.drawJob
                , nextIndirect = afterShadows.indirect
                , nextVisible = afterShadows.visible
                , maxCulledInstances = max state.maxCulledInstances afterShadows.maxCulledInstances
                , maxCullViews = max state.maxCullViews afterShadows.maxCullViews
                , accumulated =
                    { sceneUniforms = sceneUniforms
                    , lights = scene.lights
                    , scene = slottedScene
                    , views = List.concatMap Tuple.second casters
                    , passes = passes
                    , instanceData = List.reverse reversedInstanceData ++ List.reverse afterShadows.batchData
                    , cullJobs = List.reverse afterShadows.cullJobs
                    , drawCullJobs = List.reverse afterShadows.drawCullJobs
                    , indirectArguments = List.reverse afterShadows.indirectArguments
                    }
                        :: state.accumulated
                }

        final =
            List.foldl step
                { nextSceneSlot = firstSceneSlot
                , nextIndex = 0
                , nextDrawSlot = 0
                , nextLate = 0
                , occlusionCulled = False
                , nextLight = 0
                , nextProbe = 0
                , sceneCasters = Dict.empty
                , nextView = 0
                , nextInstance = 0
                , nextJob = 0
                , nextDrawJob = 0
                , nextIndirect = 0
                , nextVisible = 0
                , maxCulledInstances = 0
                , maxCullViews = 0
                , accumulated = []
                }
                scenes

        -- the late draw slots follow every other
        ordered =
            List.map (\accumulated -> { accumulated | scene = withLateSlots final.nextDrawSlot accumulated.scene })
                (List.reverse final.accumulated)

        lateDraws =
            List.concatMap (\{ scene } -> List.filterMap lateSlotDraw scene.opaqueMeshes) ordered

        shadowPasses =
            List.concatMap .passes ordered

        drawCullJobs =
            List.concatMap .drawCullJobs ordered

        -- see `csCullDraws`
        drawCullJobPadding =
            List.repeat (modBy 64 (64 - modBy 64 final.nextDrawJob)) noDrawCullJob
    in
    { scenes = List.map .scene ordered
    , sceneUniforms = List.map .sceneUniforms ordered
    , nextSceneSlot = final.nextSceneSlot
    , draws = List.concatMap (\{ scene } -> scene.opaqueMeshes ++ scene.transmissiveMeshes ++ scene.transparentMeshes ++ scene.decals ++ scene.points ++ scene.shadows) ordered ++ lateDraws
    , lights = List.concatMap .lights ordered
    , shadowViews = List.concatMap .views ordered
    , shadowPasses = shadowPasses

    -- shadow passes are in the order of their views, which start at 0
    , shadowPassUniforms =
        List.map
            (\pass -> Encode.sequence [ u32 pass.view, u32 pass.viewInScene, u32 0, u32 0, padding (Types.shadowPassSlotSize - 16) ])
            shadowPasses
    , instanceData = List.concatMap .instanceData ordered
    , cullJobs = List.concatMap .cullJobs ordered
    , drawCullJobs =
        if List.isEmpty drawCullJobs then
            []

        else
            drawCullJobs ++ drawCullJobPadding
    , indirectArguments = List.concatMap .indirectArguments ordered
    , maxCulledInstances = final.maxCulledInstances
    , maxCullViews = final.maxCullViews
    , occlusionCulled = final.occlusionCulled
    }


{-| Turn the numbers of the late draw slots of a scene's opaque meshes (see
`LateDraw`) into draw slots, after the given one.
-}
withLateSlots : Int -> SlottedScene -> SlottedScene
withLateSlots firstLateSlot scene =
    { scene
        | opaqueMeshes =
            List.map
                (\slotted ->
                    case slotted.late of
                        LateInstancedDraw index ->
                            { slotted | late = LateInstancedDraw (firstLateSlot + index) }

                        _ ->
                            slotted
                )
                scene.opaqueMeshes
    }


{-| The draw in the late draw slot of an instanced draw: its list of visible
instances is the late draw's, which follows the early draw's.
-}
lateSlotDraw : SlottedDraw -> Maybe SlottedDraw
lateSlotDraw slotted =
    case ( slotted.late, slotted.instanceRange ) of
        ( LateInstancedDraw lateSlot, Just range ) ->
            Just { slotted | slot = lateSlot, instanceRange = Just { range | visible = range.visible + range.count }, late = NoLateDraw }

        _ ->
            Nothing


{-| Which draws GPU culling culls, and for which views: in the main view
(instanced draws, and with `True` the other meshes too), the scene's shadow
views (shadow geometry), or with occlusion culling (every mesh, see `OCCLUSION
CULLING` in the shaders) in both phases or only the late one.
-}
type DrawCulling
    = NotCulled
    | CulledInMainView Bool
    | CulledInShadowViews { first : Int, count : Int }
    | OccludedEarlyAndLate
    | OccludedLate


{-| How many views a culling job has: the early and late draws for occlusion
culling in two phases.
-}
cullViewCount : DrawCulling -> Int
cullViewCount culling =
    case culling of
        OccludedEarlyAndLate ->
            2

        _ ->
            max 1 (cullViews culling).count


{-| `kOcclusionNone` and friends in the shaders.
-}
occlusionMode : DrawCulling -> Int
occlusionMode culling =
    case culling of
        OccludedEarlyAndLate ->
            1

        OccludedLate ->
            2

        _ ->
            0


{-| The views of `CullJob` and `DrawCullJob` in the shaders: no shadow views
for the main view.
-}
cullViews : DrawCulling -> { first : Int, count : Int }
cullViews culling =
    case culling of
        CulledInShadowViews views ->
            views

        _ ->
            { first = 0, count = 0 }


{-| Whether draws that aren't instanced are culled on the GPU.
-}
cullsDraws : DrawCulling -> Bool
cullsDraws culling =
    case culling of
        NotCulled ->
            False

        CulledInMainView plain ->
            plain

        CulledInShadowViews _ ->
            True

        OccludedEarlyAndLate ->
            True

        OccludedLate ->
            True


encodePlanes : Frustum -> Encode.Encoder
encodePlanes frustum =
    List.take 6 frustum
        |> List.map (\plane -> Encode.sequence [ f32 plane.x, f32 plane.y, f32 plane.z, f32 plane.w ])
        |> Encode.sequence


{-| `CullJob` in the shaders.
-}
encodeCullJob : Frustum -> { first : Int, count : Int } -> Int -> Instancing -> SlottedInstances -> Encode.Encoder
encodeCullJob frustum views mode instancing range =
    Encode.sequence
        [ Entity.encodeInstance instancing.parent
        , f32 instancing.sphere.x
        , f32 instancing.sphere.y
        , f32 instancing.sphere.z
        , f32 instancing.sphere.radius
        , u32 range.first
        , u32 instancing.count
        , u32 range.visible

        -- the instance count of the first view's indirect draw arguments
        , u32 (range.indirect * (Types.indirectArgumentsSize // 4) + 1)
        , u32 views.first
        , u32 views.count
        , u32 mode
        , u32 0
        , encodePlanes frustum
        ]


{-| `DrawCullJob` in the shaders.
-}
encodeDrawCullJob : Frustum -> { first : Int, count : Int } -> Int -> { x : Float, y : Float, z : Float, radius : Float } -> Int -> Encode.Encoder
encodeDrawCullJob frustum views mode boundingSphere indirect =
    Encode.sequence
        [ f32 boundingSphere.x
        , f32 boundingSphere.y
        , f32 boundingSphere.z
        , f32 boundingSphere.radius
        , u32 (indirect * (Types.indirectArgumentsSize // 4) + 1)
        , u32 views.first
        , u32 views.count
        , u32 mode
        , encodePlanes frustum
        ]


{-| A `DrawCullJob` that `csCullDraws` skips.
-}
noDrawCullJob : Encode.Encoder
noDrawCullJob =
    Encode.sequence [ padding 20, u32 0xFFFFFFFF, padding (Types.drawCullJobSize - 24) ]


{-| The number of shadow views (and so shadow map layers) the given scenes
need, capped like in `assignSlots`.
-}
shadowViewCount : List (PreparedScene id) -> Int
shadowViewCount scenes =
    scenes
        |> List.concatMap .shadowCasters
        |> List.foldl
            (\caster total ->
                let
                    numViews =
                        List.length caster.views
                in
                if total + numViews <= Types.maxShadowViews then
                    total + numViews

                else
                    total
            )
            0


drawShape : Draw -> Geometry -> Shape
drawShape draw geometry =
    case draw.vertexKind of
        QuadVertex ->
            QuadShape

        TriangleVertex ->
            TriangleShape

        LineSegmentVertex ->
            LineSegmentShape

        PointVertex ->
            PointShape

        GlyphVertex ->
            GlyphShape

        ThickLineVertex ->
            ThickLineShape

        _ ->
            case geometry.topology of
                TriangleTopology ->
                    MeshTriangles

                LineListTopology ->
                    MeshLines

                LineStripTopology ->
                    MeshLineStrip

                PointTopology ->
                    PointShape


{-| How a pass treats back faces: like the original `meshSettings`, opaque
passes cull according to the mesh, while the transparent passes force culling of
one side so that back faces are drawn before front faces.
-}
type CullSetting
    = CullPerMesh
    | ForceCull RenderPipeline.CullMode


{-| How draws are drawn: what GPU culling found visible (main render passes),
or every instance, with the instance index starting at the given value
(picking and the voxel passes of global illumination use 0).
-}
type InstanceMode
    = CulledInstances
    | AllInstances Int


{-| Set the draw uniforms and textures, then draw the geometry.
-}
drawGeometry : Types.ContextData -> Maybe BindGroup.BindGroup -> RenderPipeline -> SlottedDraw -> Geometry -> InstanceMode -> List RenderPass.Command
drawGeometry context motionGroup pipeline slotted geometry instanceMode =
    let
        draw =
            slotted.placed.draw

        ( instanceCount, firstInstance, indirectIndex ) =
            case ( slotted.instanceRange, instanceMode ) of
                ( Nothing, AllInstances first ) ->
                    ( 1, first, Nothing )

                ( Nothing, CulledInstances ) ->
                    ( 1, 0, slotted.drawJob )

                ( Just range, AllInstances first ) ->
                    ( range.count, first, Nothing )

                ( Just range, CulledInstances ) ->
                    ( range.count, 0, Just range.indirect )

        -- the draw uniforms and the draw's slot (see `drawSlot` in the
        -- shaders), and the draw call, with the indirect draw arguments of
        -- the given view of its culling job
        drawIn slot view =
            [ case motionGroup of
                Just givenMotionGroup ->
                    RenderPass.setBindGroupWithOffsets 1 givenMotionGroup [ slot * Types.drawSlotSize, slot * motionSlotStride ]

                Nothing ->
                    RenderPass.setBindGroupWithOffsets 1 context.drawBindGroup [ slot * Types.drawSlotSize ]
            , case slotted.placed.batch of
                Just batch ->
                    -- a quad per item, see `vsGlyph` and `vsThickLine`
                    RenderPass.draw { vertexCount = 4, instanceCount = batch.count, firstVertex = 0, firstInstance = 0 }

                Nothing ->
                    geometryDraw context geometry instanceCount firstInstance (Maybe.map (\index -> (index + view) * Types.indirectArgumentsSize) indirectIndex)
            ]

        -- with occlusion culling, the late draw (the second view of the
        -- culling job), when culled
        lateDraw =
            case ( slotted.late, instanceMode ) of
                ( LateIndirectDraw, CulledInstances ) ->
                    drawIn slotted.slot 1

                ( LateInstancedDraw lateSlot, CulledInstances ) ->
                    drawIn lateSlot 1

                _ ->
                    []

        phaseDraws =
            case slotted.phase of
                BothPhases ->
                    drawIn slotted.slot 0 ++ lateDraw

                EarlyPhase ->
                    drawIn slotted.slot 0

                LatePhase ->
                    lateDraw
    in
    if List.isEmpty phaseDraws then
        []

    else
        RenderPass.setPipeline pipeline
            :: RenderPass.setBindGroup 2 slotted.textures
            :: RenderPass.setVertexBuffer 0 geometry.vertexBuffer
            :: phaseDraws


{-| The compute work of every scene (see `isosurface`), once for each key.
-}
computeCommands : List (PreparedScene id) -> List Command
computeCommands scenes =
    List.concatMap .computeJobs scenes
        |> List.foldl
            (\job ( seen, commands ) ->
                if List.member job.key seen then
                    ( seen, commands )

                else
                    ( job.key :: seen, commands ++ job.commands )
            )
            ( [], [] )
        |> Tuple.second


geometryDraw : Types.ContextData -> Geometry -> Int -> Int -> Maybe Int -> RenderPass.Command
geometryDraw context geometry instanceCount firstInstance indirectOffset =
    case ( geometry.topology, geometry.indexBuffer, indirectOffset ) of
        ( _, Just indexBuffer, Nothing ) ->
            case geometry.indirect of
                Just arguments ->
                    -- made on the GPU (not instanced, so the first instance is 0)
                    RenderPass.batch
                        [ RenderPass.setIndexBuffer RenderPipeline.Uint32Index indexBuffer
                        , RenderPass.drawIndexedIndirect { buffer = arguments, offset = Types.indirectArgumentsOffset }
                        ]

                Nothing ->
                    RenderPass.batch
                        [ RenderPass.setIndexBuffer RenderPipeline.Uint32Index indexBuffer
                        , RenderPass.drawIndexed { indexCount = geometry.count, instanceCount = instanceCount, firstIndex = 0, baseVertex = 0, firstInstance = firstInstance }
                        ]

        ( PointTopology, _, _ ) ->
            RenderPass.draw { vertexCount = 4, instanceCount = geometry.count, firstVertex = 0, firstInstance = 0 }

        ( _, Just indexBuffer, Just offset ) ->
            RenderPass.batch
                [ RenderPass.setIndexBuffer RenderPipeline.Uint32Index indexBuffer
                , RenderPass.drawIndexedIndirect { buffer = context.instancing.indirectBuffer, offset = offset }
                ]

        ( _, Nothing, Just offset ) ->
            RenderPass.drawIndirect { buffer = context.instancing.indirectBuffer, offset = offset }

        ( _, Nothing, Nothing ) ->
            RenderPass.draw { vertexCount = geometry.count, instanceCount = instanceCount, firstVertex = 0, firstInstance = firstInstance }


{-| The stride of draw slot numbers in `Types.TemporalResources.slotBuffer`,
the smallest dynamic offset alignment WebGPU allows everywhere.
-}
motionSlotStride : Int
motionSlotStride =
    256


drawCommands : Types.ContextData -> Bool -> PassMode -> CullSetting -> SlottedDraw -> List RenderPass.Command
drawCommands context multisampled passMode cullSetting slotted =
    drawCommandsWith context Nothing multisampled passMode cullSetting slotted


{-| A draw in the motion vector pass, with its bind group 1 (see
`createMotionLayout`).
-}
motionDrawCommands : Types.ContextData -> BindGroup.BindGroup -> SlottedDraw -> List RenderPass.Command
motionDrawCommands context motionGroup slotted =
    drawCommandsWith context (Just motionGroup) False MotionPass CullPerMesh slotted


drawCommandsWith : Types.ContextData -> Maybe BindGroup.BindGroup -> Bool -> PassMode -> CullSetting -> SlottedDraw -> List RenderPass.Command
drawCommandsWith context motionGroup multisampled passMode cullSetting slotted =
    let
        placed =
            slotted.placed

        draw =
            placed.draw
    in
    case Types.resolveGeometry context.builtIn draw.geometry of
        Nothing ->
            []

        Just geometry ->
            let
                cullMode =
                    case cullSetting of
                        ForceCull forced ->
                            forced

                        CullPerMesh ->
                            case draw.backFaces of
                                KeepBackFaces ->
                                    RenderPipeline.CullNone

                                CullBackFaces ->
                                    if placedIsRightHanded placed then
                                        RenderPipeline.CullBack

                                    else
                                        RenderPipeline.CullFront

                shape =
                    drawShape draw geometry

                instanceMode =
                    if passMode == PickPass || passMode == VoxelPass then
                        AllInstances 0

                    else
                        CulledInstances

                drawWith maybePipeline =
                    case maybePipeline of
                        Nothing ->
                            []

                        Just pipeline ->
                            drawGeometry context motionGroup pipeline slotted geometry instanceMode
            in
            drawWith (meshPipeline context multisampled shape passMode cullMode)
                ++ (if shape == MeshTriangles && cullSetting == CullPerMesh && cullMode /= RenderPipeline.CullNone && isCapped placed && List.member passMode cappedPassModes then
                        -- the back faces again, as the cut surface
                        drawWith
                            (meshPipeline context
                                multisampled
                                ClippedMeshShape
                                passMode
                                (if cullMode == RenderPipeline.CullBack then
                                    RenderPipeline.CullFront

                                 else
                                    RenderPipeline.CullBack
                                )
                            )

                    else
                        []
                   )


{-| Draw shadow geometry into the shadow map layer of the given view (of its
scene's shadow views), what GPU culling found inside it.
-}
shadowMapCommands : Types.ContextData -> Int -> SlottedDraw -> List RenderPass.Command
shadowMapCommands context viewInScene slotted =
    let
        draw =
            slotted.placed.draw

        isClipped =
            not (List.isEmpty slotted.placed.clip)

        maybeShape =
            case draw.vertexKind of
                ShadowMeshVertex ->
                    Just (ifClipped isClipped ClippedMeshShadowShape MeshShadowShape)

                TriangleShadowVertex ->
                    Just (ifClipped isClipped ClippedTriangleShadowShape TriangleShadowShape)

                QuadShadowVertex ->
                    Just (ifClipped isClipped ClippedQuadShadowShape QuadShadowShape)

                SphereShadowVertex ->
                    Just SphereShadowShape

                CutoutQuadShadowVertex ->
                    Just CutoutQuadShadowShape

                _ ->
                    Nothing
    in
    case ( maybeShape, Types.resolveGeometry context.builtIn draw.geometry ) of
        ( Just shape, Just geometry ) ->
            case lookupPipeline context False (ShadowMapPipeline shape) of
                Just pipeline ->
                    let
                        -- see `useShadowInstance` in the shaders
                        maybeDrawCall =
                            case ( slotted.instanceRange, slotted.drawJob ) of
                                ( Just range, _ ) ->
                                    if range.indirect >= 0 then
                                        Just ( range.count, Just ((range.indirect + viewInScene) * Types.indirectArgumentsSize) )

                                    else
                                        Nothing

                                ( Nothing, Just drawJob ) ->
                                    Just ( 1, Just ((drawJob + viewInScene) * Types.indirectArgumentsSize) )

                                ( Nothing, Nothing ) ->
                                    Just ( 1, Nothing )
                    in
                    case maybeDrawCall of
                        Just ( instanceCount, indirectOffset ) ->
                            [ RenderPass.setPipeline pipeline
                            , RenderPass.setBindGroupWithOffsets 1 context.drawBindGroup [ slotted.slot * Types.drawSlotSize ]
                            , if shape == CutoutQuadShadowShape || shape == MeshShadowShape || shape == ClippedMeshShadowShape then
                                RenderPass.setBindGroup 2 slotted.textures

                              else
                                RenderPass.batch []
                            , RenderPass.setVertexBuffer 0 geometry.vertexBuffer
                            , geometryDraw context geometry instanceCount 0 indirectOffset
                            ]

                        Nothing ->
                            []

                Nothing ->
                    []

        _ ->
            []


ifClipped : Bool -> a -> a -> a
ifClipped isClipped clippedValue value =
    if isClipped then
        clippedValue

    else
        value


{-| The commands of one scene in one of the main render passes: bind its
scene uniforms and environment, then draw the given draws.
-}
sceneCommands : Types.ContextData -> BindGroup.BindGroup -> Bool -> SlottedScene -> List RenderPass.Command -> List RenderPass.Command
sceneCommands context sceneBindGroup multisampled scene drawCommandsForScene =
    if List.isEmpty drawCommandsForScene then
        []

    else
        RenderPass.setBindGroupWithOffsets 0 sceneBindGroup [ scene.slot * Types.sceneSlotSize ]
            :: RenderPass.setBindGroup 3 (EnvironmentMap.environmentBindGroup context.environment scene.environment)
            :: drawCommandsForScene


{-| The canvas textures `render` needs (see `Canvas.Attachments`):

  - the high dynamic range color and tone map weight targets that
    post-processing reads
  - the depth buffer
  - the shadow maps (one layer per shadow view, or a single 1x1 layer without
    shadows)
  - the order-independent transparency targets (see `fsAccumulate` in the
    shaders)
  - a copy of the opaque objects with mip levels, for transmission
  - for screen space ambient occlusion, the view space geometry and depth
    buffer of the depth prepass, and the ambient occlusion before and after
    blurring (in turns)
  - the mip chain for bloom
  - the view space geometry and depth buffer of the back faces of transmissive
    objects
  - the image after depth of field
  - for motion vectors (temporal antialiasing and motion blur): the motion
    vectors, and the last frame's draw uniforms, instance buffer and cameras
    (see `MOTION VECTORS` in the shaders; the depth buffer is the prepass's)
  - for temporal antialiasing, the resolved image and tone map weight, and
    their copies kept for the next frame (the history)
  - the image after motion blur
  - when multisampling, the multisampled color and transparency targets that
    resolve into the ones above

Targets of effects that aren't used are a single pixel.

-}
type alias RenderTargets =
    { hdr : Canvas.Target
    , toneMapWeight : Canvas.Target
    , depth : Canvas.Target
    , shadowMap : Canvas.Target
    , accumulated : Canvas.Target
    , revealage : Canvas.Target
    , accumulatedToneMapWeight : Canvas.Target
    , transmission : Canvas.Target
    , geometry : Canvas.Target
    , prepassDepth : Canvas.Target
    , ambientOcclusion : Canvas.Target
    , blurred : Canvas.Target
    , bloom : Canvas.Target
    , backFace : Canvas.Target
    , backFaceDepth : Canvas.Target
    , depthOfField : Canvas.Target
    , froxelScatter : Canvas.Target
    , froxelHistory : Canvas.Target
    , froxels : Canvas.Target
    , clouds : Canvas.Target
    , cloudDistance : Canvas.Target
    , cloudHistory : Canvas.Target
    , cloudDistanceHistory : Canvas.Target
    , waterSky : Canvas.Target
    , waterSkyHistory : Canvas.Target
    , motion : Canvas.Target
    , previousDraws : Canvas.Target
    , previousInstances : Canvas.Target
    , previousViews : Canvas.Target
    , resolved : Canvas.Target
    , resolvedToneMapWeight : Canvas.Target
    , history : Canvas.Target
    , historyToneMapWeight : Canvas.Target
    , motionBlurred : Canvas.Target
    , giAlbedo : Canvas.Target
    , giNormal : Canvas.Target
    , giEmission : Canvas.Target
    , giRadiance : Canvas.Target
    , giRays : Canvas.Target
    , giAtlas : Canvas.Target
    , giHistory : Canvas.Target
    , giVoxelDepth : Canvas.Target

    -- occlusion culling: this frame's depth pyramid and a copy of the last
    -- frame's (see `hiZLayout`), and the size of the depth buffer it's made
    -- from
    , hiZ : Canvas.Target
    , hiZPrevious : Canvas.Target
    , hiZScreen : Maybe { width : Int, height : Int }

    -- screen space reflections: the reflections, the last frame's image and
    -- camera (see `fsScreenReflections`), and a single pixel of nothing
    -- for draws that don't get reflections (see `withScreenReflections`)
    , reflections : Canvas.Target
    , reflectionHistory : Canvas.Target
    , reflectionCamera : Canvas.Target
    , noReflections : Canvas.Target

    -- the size of the canvas
    , screen : { width : Int, height : Int }
    , multisampled :
        Maybe
            { hdr : Canvas.Target
            , toneMapWeight : Canvas.Target
            , accumulated : Canvas.Target
            , revealage : Canvas.Target
            , accumulatedToneMapWeight : Canvas.Target
            }
    }


renderTargets : Types.ContextData -> Bool -> Effects -> Temporal -> Bool -> Bool -> Int -> Maybe { width : Int, height : Int, slices : Int } -> Maybe { width : Int, height : Int } -> Bool -> Maybe GlobalIlluminationLayout -> Maybe { width : Int, height : Int } -> { width : Int, height : Int } -> RenderTargets
renderTargets context multisampled effects temporal hasTransmissive withDecals numShadowViews froxelGrid cloudSize withWaterSky giLayout hiZScreen canvasSize =
    let
        -- global illumination: the voxels (a layer per slice along Z), the
        -- light leaving them (two layers per slice), the rays of the probes
        -- (a row per probe), the probes (see `giProbeTileOrigin`) and the
        -- depth buffer of the voxel passes
        giTarget label format usage size =
            { label = label
            , format = format
            , sampleCount = Texture.Samples1
            , usage = usage
            , size =
                case ( context.globalIllumination, giLayout ) of
                    ( Just _, Just gi ) ->
                        Just (size gi)

                    _ ->
                        Just { width = 1, height = 1, depthOrArrayLayers = 1 }
            , mipmaps = False
            }

        voxelSize gi =
            { width = gi.voxels.x, height = gi.voxels.y, depthOrArrayLayers = gi.voxels.z }

        atlasSize gi =
            { width = gi.probes.x * gi.probes.z * 10, height = gi.probes.y * 10, depthOrArrayLayers = 2 }

        storageUsage =
            [ Texture.TextureBinding, Texture.StorageBinding ]

        sampleCount =
            if multisampled then
                Texture.Samples4

            else
                Texture.Samples1

        shadowMapSize =
            if numShadowViews == 0 then
                { width = 1, height = 1, depthOrArrayLayers = 1 }

            else
                { width = Types.shadowMapSize, height = Types.shadowMapSize, depthOrArrayLayers = Shadows.numLayers numShadowViews }

        target label format usage =
            { label = label, format = format, sampleCount = Texture.Samples1, usage = usage, size = Nothing, mipmaps = False }

        multisampledTarget label format =
            { label = label ++ " (multisampled)", format = format, sampleCount = Texture.Samples4, usage = [], size = Nothing, mipmaps = False }

        onlyIf enabled givenTarget =
            if enabled then
                givenTarget

            else
                { givenTarget | size = Just { width = 1, height = 1, depthOrArrayLayers = 1 }, mipmaps = False }

        withAmbientOcclusion =
            effects.ambientOcclusion /= Nothing

        -- the depth prepass's view space geometry, for ambient occlusion and
        -- depth of field
        withGeometry =
            withAmbientOcclusion || effects.depthOfField /= Nothing || withDecals || effects.screenSpaceReflections

        withMotion =
            temporal.antialiasing || effects.motionBlur /= Nothing

        sized label format size =
            { label = label, format = format, sampleCount = Texture.Samples1, usage = [ Texture.TextureBinding, Texture.CopyDestination ], size = Just size, mipmaps = False }

        withUsage usage givenTarget =
            { givenTarget | usage = usage }

        withMipmaps givenTarget =
            { givenTarget | mipmaps = True }

        -- at half resolution
        cloudTarget label format usage =
            { label = label
            , format = format
            , sampleCount = Texture.Samples1
            , usage = usage
            , size =
                case cloudSize of
                    Just size ->
                        Just { width = size.width, height = size.height, depthOrArrayLayers = 1 }

                    Nothing ->
                        Just { width = 1, height = 1, depthOrArrayLayers = 1 }
            , mipmaps = False
            }

        -- the levels of a depth pyramid side by side (see `hiZLayout`)
        hiZTarget label usage =
            { label = label
            , format = Texture.R32Float
            , sampleCount = Texture.Samples1
            , usage = usage
            , size =
                case hiZScreen of
                    Just screen ->
                        let
                            layout =
                                hiZLayout screen
                        in
                        Just { width = layout.width + layout.levels, height = layout.height + (layout.height + 1) // 2, depthOrArrayLayers = 1 }

                    Nothing ->
                        Just { width = 1, height = 1, depthOrArrayLayers = 1 }
            , mipmaps = False
            }

        -- a layer per depth slice
        froxelTarget label usage =
            { label = label
            , format = froxelFormat
            , sampleCount = Texture.Samples1
            , usage = usage
            , size =
                case froxelGrid of
                    Just grid ->
                        Just { width = grid.width, height = grid.height, depthOrArrayLayers = grid.slices }

                    Nothing ->
                        Just { width = 1, height = 1, depthOrArrayLayers = 1 }
            , mipmaps = False
            }
    in
    { hdr = target "hdr" hdrFormat [ Texture.TextureBinding, Texture.CopySource ]
    , toneMapWeight = target "tone map weight" toneMapWeightFormat [ Texture.TextureBinding ]
    , depth = { label = "depth", format = context.depthFormat, sampleCount = sampleCount, usage = [ Texture.TextureBinding ], size = Nothing, mipmaps = False }
    , shadowMap = { label = "shadow maps", format = shadowMapFormat, sampleCount = Texture.Samples1, usage = [ Texture.TextureBinding ], size = Just shadowMapSize, mipmaps = False }
    , accumulated = target "accumulated" accumulatedFormat [ Texture.TextureBinding ]
    , revealage = target "revealage" revealageFormat [ Texture.TextureBinding ]
    , accumulatedToneMapWeight = target "accumulated tone map weight" accumulatedToneMapWeightFormat [ Texture.TextureBinding ]
    , transmission = onlyIf hasTransmissive { label = "transmission", format = hdrFormat, sampleCount = Texture.Samples1, usage = [ Texture.TextureBinding ], size = Nothing, mipmaps = True }
    , geometry = onlyIf withGeometry (target "geometry" geometryFormat [ Texture.TextureBinding ])
    , prepassDepth =
        onlyIf (withGeometry || withMotion)
            (target "prepass depth"
                context.depthFormat
                -- occlusion culling may make its depth pyramid from it
                (if hiZScreen == Nothing then
                    []

                 else
                    [ Texture.TextureBinding ]
                )
            )
    , ambientOcclusion = onlyIf withAmbientOcclusion (target "ambient occlusion" ambientOcclusionFormat [ Texture.TextureBinding ])
    , blurred = onlyIf withAmbientOcclusion (target "blurred ambient occlusion" ambientOcclusionFormat [ Texture.TextureBinding ])
    , bloom = onlyIf (effects.bloom /= Nothing) { label = "bloom", format = hdrFormat, sampleCount = Texture.Samples1, usage = [ Texture.TextureBinding ], size = Nothing, mipmaps = True }
    , backFace = onlyIf hasTransmissive (target "back faces" geometryFormat [ Texture.TextureBinding ])
    , backFaceDepth = onlyIf hasTransmissive (target "back face depth" context.depthFormat [])
    , depthOfField = onlyIf (effects.depthOfField /= Nothing) (target "depth of field" hdrFormat [ Texture.TextureBinding ])
    , froxelScatter = froxelTarget "froxel scattering" [ Texture.TextureBinding, Texture.StorageBinding, Texture.CopySource ]
    , froxelHistory = froxelTarget "froxel history" [ Texture.TextureBinding, Texture.CopyDestination ]
    , froxels = froxelTarget "froxels" [ Texture.TextureBinding, Texture.StorageBinding ]
    , clouds = cloudTarget "clouds" cloudFormat [ Texture.TextureBinding, Texture.StorageBinding, Texture.CopySource ]
    , cloudDistance = cloudTarget "cloud distance" cloudDistanceFormat [ Texture.TextureBinding, Texture.StorageBinding, Texture.CopySource ]
    , cloudHistory = cloudTarget "cloud history" cloudFormat [ Texture.TextureBinding, Texture.CopyDestination ]
    , cloudDistanceHistory = cloudTarget "cloud distance history" cloudDistanceFormat [ Texture.TextureBinding, Texture.CopyDestination ]
    , waterSky = onlyIf withWaterSky (sized "clouds reflected on water" cloudFormat { width = 128, height = 128, depthOrArrayLayers = 1 } |> withUsage [ Texture.TextureBinding, Texture.StorageBinding, Texture.CopySource ] |> withMipmaps)
    , waterSkyHistory = onlyIf withWaterSky (sized "clouds reflected on water history" cloudFormat { width = 128, height = 128, depthOrArrayLayers = 1 })
    , motion = onlyIf withMotion (target "motion vectors" motionFormat [ Texture.TextureBinding ])
    , previousDraws = onlyIf withMotion (sized "previous draws" Texture.Rgba32Uint { width = Types.drawSlotSize // 16, height = temporal.drawRows, depthOrArrayLayers = 1 })
    , previousInstances = onlyIf withMotion (sized "previous instances" Texture.Rgba32Float { width = 4 * Types.previousInstancesPerRow, height = Types.maxInstances // Types.previousInstancesPerRow, depthOrArrayLayers = 1 })
    , previousViews = onlyIf withMotion (sized "previous views" Texture.Rgba32Float { width = 8, height = Types.maxPreviousViews, depthOrArrayLayers = 1 })
    , resolved = onlyIf temporal.antialiasing (target "temporal antialiasing" hdrFormat [ Texture.TextureBinding, Texture.CopySource ])
    , resolvedToneMapWeight = onlyIf temporal.antialiasing (target "temporal antialiasing tone map weight" temporalToneMapWeightFormat [ Texture.TextureBinding, Texture.CopySource ])
    , history = onlyIf temporal.antialiasing (target "temporal antialiasing history" hdrFormat [ Texture.TextureBinding, Texture.CopyDestination ])
    , historyToneMapWeight = onlyIf temporal.antialiasing (target "temporal antialiasing tone map weight history" temporalToneMapWeightFormat [ Texture.TextureBinding, Texture.CopyDestination ])
    , motionBlurred = onlyIf (effects.motionBlur /= Nothing) (target "motion blur" hdrFormat [ Texture.TextureBinding ])
    , giAlbedo = giTarget "voxel colors" Texture.Rgba8Unorm storageUsage voxelSize
    , giNormal = giTarget "voxel normals" Texture.Rgba8Unorm storageUsage voxelSize
    , giEmission = giTarget "voxel emission" Texture.Rgba16Float storageUsage voxelSize
    , giRadiance = giTarget "voxel light" Texture.Rgba16Float storageUsage (\gi -> { width = gi.voxels.x, height = gi.voxels.y, depthOrArrayLayers = 2 * gi.voxels.z })
    , giRays = giTarget "probe rays" Texture.Rgba16Float storageUsage (\gi -> { width = gi.rays, height = gi.probes.x * gi.probes.y * gi.probes.z, depthOrArrayLayers = 1 })
    , giAtlas = giTarget "probes" Texture.Rgba16Float [ Texture.StorageBinding, Texture.CopySource ] atlasSize
    , giHistory = giTarget "probe history" Texture.Rgba16Float [ Texture.TextureBinding, Texture.CopyDestination ] atlasSize
    , giVoxelDepth =
        giTarget "voxel pass depth"
            context.depthFormat
            []
            (\gi ->
                let
                    largest =
                        max gi.voxels.x (max gi.voxels.y gi.voxels.z)
                in
                { width = largest, height = largest, depthOrArrayLayers = 1 }
            )
    , hiZ = hiZTarget "depth pyramid" [ Texture.TextureBinding, Texture.StorageBinding, Texture.CopySource ]
    , hiZPrevious = hiZTarget "previous depth pyramid" [ Texture.TextureBinding, Texture.CopyDestination ]
    , hiZScreen = hiZScreen
    , reflections = onlyIf effects.screenSpaceReflections (target "screen space reflections" reflectionFormat [ Texture.TextureBinding ])
    , reflectionHistory = onlyIf effects.screenSpaceReflections (target "screen space reflection history" hdrFormat [ Texture.TextureBinding, Texture.CopyDestination ])
    , reflectionCamera = sized "screen space reflection camera" Texture.Rgba32Float { width = 5, height = 1, depthOrArrayLayers = 1 }
    , noReflections = sized "no screen space reflections" reflectionFormat { width = 1, height = 1, depthOrArrayLayers = 1 }
    , screen = canvasSize
    , multisampled =
        if multisampled then
            Just
                { hdr = multisampledTarget "hdr" hdrFormat
                , toneMapWeight = multisampledTarget "tone map weight" toneMapWeightFormat
                , accumulated = multisampledTarget "accumulated" accumulatedFormat
                , revealage = multisampledTarget "revealage" revealageFormat
                , accumulatedToneMapWeight = multisampledTarget "accumulated tone map weight" accumulatedToneMapWeightFormat
                }

        else
            Nothing
    }


{-| The size of the first level of a depth pyramid for occlusion culling
(half the depth buffer's, rounded up), and how many levels it has (each half
the one before, rounded up, down to a single texel). The levels are side by
side in a single texture: the first at the top left, the second below it, and
the others to the right of the second (see `hiZLevelOrigin` in the shaders).
-}
hiZLayout : { width : Int, height : Int } -> { width : Int, height : Int, levels : Int }
hiZLayout screen =
    let
        width =
            (screen.width + 1) // 2

        height =
            (screen.height + 1) // 2

        count size levels =
            if size <= 1 then
                levels

            else
                count ((size + 1) // 2) (levels + 1)
    in
    { width = width, height = height, levels = min Types.maxHiZLevels (count (max width height) 1) }


{-| Temporal antialiasing (with which scenes are jittered, see
`csTemporalJitter`), and how many rows the canvas's texture of the last
frame's draw uniforms has (enough for every draw).
-}
type alias Temporal =
    { antialiasing : Bool
    , drawRows : Int
    }


{-| Replace some of the texture slots of a scene's draws.
-}
substituteSlots : (Types.TextureSlot -> Maybe Types.TextureSlot) -> PreparedScene id -> PreparedScene id
substituteSlots substitute scene =
    let
        substituteIn placed =
            let
                material =
                    placed.draw.material

                substituted =
                    List.map substitute material.slots
            in
            if List.all ((==) Nothing) substituted then
                placed

            else
                let
                    newSlots =
                        List.map2 (\slot maybeSlot -> Maybe.withDefault slot maybeSlot) material.slots substituted

                    draw =
                        placed.draw
                in
                { placed | draw = { draw | material = { material | slots = newSlots, slotEntries = DrawMaterial.slotEntries 0 newSlots } } }
    in
    { scene
        | opaqueMeshes = List.map substituteIn scene.opaqueMeshes
        , transmissiveMeshes = List.map substituteIn scene.transmissiveMeshes
        , transparentMeshes = List.map substituteIn scene.transparentMeshes
        , decals = List.map substituteIn scene.decals
        , points = List.map substituteIn scene.points
        , shadows = List.map substituteIn scene.shadows
    }


{-| A background color as a clear color: linear and premultiplied, like the
HDR target.
-}
linearClearColor : Color -> { r : Float, g : Float, b : Float, a : Float }
linearClearColor color =
    let
        (LinearRgb linear) =
            ColorConversions.colorToLinearRgb color
    in
    { r = linear.x * linear.w, g = linear.y * linear.w, b = linear.z * linear.w, a = linear.w }


{-| Render the scenes, then tone map them into the canvas:

1.  Shadow maps, one render pass per layer (of the views too).
2.  The views of mirrors, portals and `renderToTexture` (see `renderView`).
3.  With screen space ambient occlusion: a depth prepass of the opaque objects
    into the view space geometry texture, then ambient occlusion from it, blurred
    horizontally and vertically.
4.  Opaque objects and points (and the skybox).
5.  If there are transmissive objects or water: copy what's been rendered so
    far into the transmission texture, fill its mip levels, then draw the
    water and the transmissive objects, which see the opaque objects through
    it.
6.  If there are transparent objects: draw them into the order-independent
    transparency targets, then blend them over the rest.
7.  With bloom: downsample into the bloom mip chain, then add the levels back
    up from the smallest.
8.  With automatic exposure: count the luminances in a histogram and compute
    the exposure from it.
9.  Post-processing: add bloom, apply automatic exposure, tone map and gamma
    correct.

-}
render :
    Types.ContextData
    -> Bool
    -> Effects
    -> Temporal
    -> ToneMapping
    -> { r : Float, g : Float, b : Float, a : Float }
    -> Maybe Types.EnvironmentData
    -> List (PreparedScene id)
    -> RenderTargets
    -> Canvas.Attachments
    -> List Command
render context multisampled effects temporal toneMapping clearColor skyboxEnvironment givenScenes targets attachments =
    let
        -- (devices that can't bind the textures of reflection probes don't
        -- render them)
        scenes =
            case context.reflectionProbes of
                Just _ ->
                    givenScenes

                Nothing ->
                    List.map withoutReflectionProbes givenScenes

        targetTexture =
            attachments.target

        hdrTexture =
            targetTexture targets.hdr

        toneMapWeightTexture =
            targetTexture targets.toneMapWeight

        depthTexture =
            targetTexture targets.depth

        shadowMapTexture =
            targetTexture targets.shadowMap

        accumulatedTexture =
            targetTexture targets.accumulated

        revealageTexture =
            targetTexture targets.revealage

        accumulatedToneMapWeightTexture =
            targetTexture targets.accumulatedToneMapWeight

        transmissionTexture =
            targetTexture targets.transmission

        geometryTexture =
            targetTexture targets.geometry

        prepassDepthTexture =
            targetTexture targets.prepassDepth

        ambientOcclusionTexture =
            targetTexture targets.ambientOcclusion

        blurredTexture =
            targetTexture targets.blurred

        bloomTexture =
            targetTexture targets.bloom

        backFaceTexture =
            targetTexture targets.backFace

        backFaceDepthTexture =
            targetTexture targets.backFaceDepth

        depthOfFieldTexture =
            targetTexture targets.depthOfField

        froxelScatterTexture =
            targetTexture targets.froxelScatter

        froxelTexture =
            targetTexture targets.froxels

        froxelHistoryTexture =
            targetTexture targets.froxelHistory

        motionTexture =
            targetTexture targets.motion

        previousDrawsTexture =
            targetTexture targets.previousDraws

        previousInstancesTexture =
            targetTexture targets.previousInstances

        previousViewsTexture =
            targetTexture targets.previousViews

        resolvedTexture =
            targetTexture targets.resolved

        resolvedToneMapWeightTexture =
            targetTexture targets.resolvedToneMapWeight

        historyTexture =
            targetTexture targets.history

        historyToneMapWeightTexture =
            targetTexture targets.historyToneMapWeight

        motionBlurredTexture =
            targetTexture targets.motionBlurred

        giHistoryTexture =
            targetTexture targets.giHistory
    in
    let
        -- The skybox uses the first scene slot, with the camera and
        -- exposure of the first scene
        skyboxUniforms =
            case ( skyboxEnvironment, scenes ) of
                ( Just environment, firstScene :: _ ) ->
                    Just (firstScene.skyboxUniforms environment)

                _ ->
                    Nothing

        -- The views of mirrors, portals and `renderToTexture` (see
        -- `PreparedScene`), of every scene, are slotted after the scenes
        mainCount =
            List.length scenes

        views =
            Array.fromList (List.concatMap viewsOf scenes)

        -- the scene each view belongs to
        viewOwners =
            List.concat (List.indexedMap (\owner scene -> List.repeat (List.length (viewsOf scene)) owner) scenes)

        -- the number in `views` of each scene's first view
        firstViews =
            List.foldl (\scene ( next, firsts ) -> ( next + List.length (viewsOf scene), next :: firsts )) ( 0, [] ) scenes
                |> Tuple.second
                |> List.reverse

        viewTarget index view name format usage sampleCount =
            targetTexture
                { label = "elm-3d-scene view " ++ String.fromInt index ++ " " ++ name
                , format = format
                , sampleCount = sampleCount
                , usage = usage
                , size =
                    case view.output of
                        ScreenOutput _ ->
                            Nothing

                        TextureOutput target _ ->
                            Just { width = target.width, height = target.height, depthOrArrayLayers = 1 }

                        ProbeOutput _ _ ->
                            Just { width = Types.reflectionProbeSize, height = Types.reflectionProbeSize, depthOrArrayLayers = 1 }
                , mipmaps = False
                }

        -- (the faces of reflection probes are copied into their cube maps)
        viewHdr index view =
            case view.output of
                ProbeOutput _ _ ->
                    viewTarget index view "hdr" hdrFormat [ Texture.TextureBinding, Texture.CopySource ] Texture.Samples1

                _ ->
                    viewTarget index view "hdr" hdrFormat [ Texture.TextureBinding ] Texture.Samples1

        viewToneMapWeight index view =
            viewTarget index view "tone map weight" toneMapWeightFormat [ Texture.TextureBinding ] Texture.Samples1

        -- the surfaces of mirrors and portals sample their views (see
        -- `screenSurfaceDraw`), and a view rendered into a texture can't
        -- sample it
        mainWithViews scene first =
            let
                screenViewNumbers =
                    List.indexedMap
                        (\offset view ->
                            case view.output of
                                ScreenOutput screen ->
                                    Just ( screen, first + offset )

                                TextureOutput _ _ ->
                                    Nothing

                                ProbeOutput _ _ ->
                                    Nothing
                        )
                        (viewsOf scene)
                        |> List.filterMap identity
                        |> Dict.fromList
            in
            substituteSlots
                (\slot ->
                    slot.screenView
                        |> Maybe.andThen
                            (\standIn ->
                                Dict.get (standIn // 2) screenViewNumbers
                                    |> Maybe.andThen
                                        (\index ->
                                            Array.get index views
                                                |> Maybe.map
                                                    (\view ->
                                                        { slot
                                                            | view =
                                                                Texture.defaultView
                                                                    (if modBy 2 standIn == 0 then
                                                                        viewHdr index view

                                                                     else
                                                                        viewToneMapWeight index view
                                                                    )
                                                            , screenView = Nothing
                                                        }
                                                    )
                                        )
                            )
                )
                scene

        -- What views don't have (see `renderView`). A view can show its
        -- own render target's texture (as it was the frame before), which is
        -- only written after the view's passes.
        viewScene view =
            let
                scene =
                    view.scene
            in
            { scene
                | views = PreparedViews []
                , transmissiveMeshes = []
                , decals = []
                , particles = []
                , computeJobs = []
                , fogs = []
                , clouds = Nothing
                , water = Nothing
                , globalIllumination = Nothing
            }

        allSlotted =
            assignSlots context.builtIn
                (textureBindGroup context)
                (effects.occlusionCulling && mainCount == 1)
                (case skyboxUniforms of
                    Just _ ->
                        1

                    Nothing ->
                        0
                )
                (List.map2 mainWithViews scenes firstViews
                    ++ List.map2 (\owner view -> viewScene view |> (\prepared -> { prepared | shadowsFrom = owner }))
                        viewOwners
                        (Array.toList views)
                )

        slotted =
            { allSlotted | scenes = List.filter (\scene -> scene.index < mainCount) allSlotted.scenes }

        -- the skyboxes of views, in the slots after the scenes'
        viewSkyboxSlot index =
            allSlotted.nextSceneSlot + index

        viewBackground view =
            case view.output of
                ScreenOutput _ ->
                    ( clearColor, skyboxEnvironment )

                ProbeOutput _ _ ->
                    ( clearColor, skyboxEnvironment )

                TextureOutput _ (Types.ViewBackgroundColor color) ->
                    ( linearClearColor color, Nothing )

                TextureOutput _ (Types.ViewSkybox environment) ->
                    ( { r = 0, g = 0, b = 0, a = 0 }, Just environment )

        viewSkyboxUniforms =
            Array.toList views
                |> List.indexedMap
                    (\index view ->
                        case Tuple.second (viewBackground view) of
                            Just environment ->
                                if viewSkyboxSlot index < Types.maxSceneSlots then
                                    [ view.scene.skyboxUniforms environment ]

                                else
                                    []

                            Nothing ->
                                [ padding Types.sceneSlotSize ]
                    )
                |> List.concat
                |> List.take (Types.maxSceneSlots - allSlotted.nextSceneSlot)

        defaultViewInfo =
            Texture.defaultViewInfo

        -- Bind group 0: scene uniforms, lights, shadow views, shadow
        -- maps, the transmission texture and the back faces of
        -- transmissive objects
        sceneBindGroup =
            sceneBindGroupWith backFaceTexture

        sceneBindGroupWith backFaces =
            BindGroup.lazy context.device
                { label = "elm-3d-scene scene uniforms, lights and shadows"
                , layout = context.sceneLayout
                , entries =
                    [ { binding = 0, resource = BindGroup.bufferRange { buffer = context.sceneBuffer, offset = 0, size = Just sceneUniformSize } }
                    , { binding = 1, resource = BindGroup.bufferRange { buffer = context.lightBuffer, offset = 0, size = Nothing } }
                    , { binding = 2, resource = BindGroup.bufferRange { buffer = context.shadows.viewBuffer, offset = 0, size = Nothing } }
                    , { binding = 3
                      , resource =
                            BindGroup.textureView
                                (Texture.view
                                    { defaultViewInfo | dimension = Just Texture.View2DArray, aspect = Texture.DepthOnly }
                                    shadowMapTexture
                                )
                      }
                    , { binding = 4, resource = BindGroup.sampler context.shadows.sampler }
                    , { binding = 5, resource = BindGroup.textureView (Texture.defaultView transmissionTexture) }
                    , { binding = 6, resource = BindGroup.sampler context.transmissionSampler }
                    , { binding = 7, resource = BindGroup.textureView (Texture.defaultView ambientOcclusionTexture) }
                    , { binding = 8, resource = BindGroup.bufferRange { buffer = context.instancing.instanceBuffer, offset = 0, size = Nothing } }
                    , { binding = 9, resource = BindGroup.bufferRange { buffer = context.instancing.visibleBuffer, offset = 0, size = Nothing } }
                    , { binding = 10, resource = BindGroup.textureView (Texture.defaultView backFaces) }
                    , { binding = 11, resource = BindGroup.bufferRange { buffer = context.clouds.shadowBuffer, offset = 0, size = Nothing } }
                    ]
                        ++ (if context.globalIllumination /= Nothing then
                                [ { binding = 12
                                  , resource =
                                        BindGroup.textureView
                                            (Texture.view { defaultViewInfo | dimension = Just Texture.View2DArray } giHistoryTexture)
                                  }
                                ]

                            else
                                []
                           )
                        ++ reflectionProbeEntries
                }

        cullJobCount =
            List.length slotted.cullJobs

        drawCullJobCount =
            List.length slotted.drawCullJobs

        cullCommands =
            cullPhaseCommands 1

        -- see `OCCLUSION CULLING` in the shaders: the first phase culls
        -- everything (and the early draws), the second the late draws
        cullPhaseCommands phase =
            if (cullJobCount == 0 && drawCullJobCount == 0) || (phase == 2 && not occlusionCulled) then
                []

            else
                let
                    bufferEntry binding buffer =
                        { binding = binding, resource = BindGroup.bufferRange { buffer = buffer, offset = 0, size = Nothing } }

                    occlusionEntries =
                        [ { binding = 50, resource = BindGroup.textureView (Texture.defaultView hiZTexture) }
                        , { binding = 51, resource = BindGroup.textureView (Texture.defaultView hiZPreviousTexture) }
                        , bufferEntry 52 occlusion.viewBuffer
                        , bufferEntry 53 occlusion.previousViewBuffer
                        , { binding = 54, resource = BindGroup.bufferRange { buffer = occlusion.nextBuffer, offset = Types.hiZPhaseOffset phase, size = Just 16 } }
                        ]

                    -- the second phase only has the late draws' view
                    phaseViews =
                        if phase == 1 then
                            slotted.maxCullViews

                        else
                            1
                in
                [ Command.computePass
                    { label =
                        if phase == 1 then
                            "elm-3d-scene GPU culling"

                        else
                            "elm-3d-scene late occlusion culling"
                    , timestampWrites = Nothing
                    }
                    ((if cullJobCount == 0 then
                        []

                      else
                        [ ComputePass.setPipeline context.instancing.cullPipeline
                        , ComputePass.setBindGroup 0
                            (BindGroup.lazy context.device
                                { label = "elm-3d-scene GPU culling"
                                , layout = ComputePipeline.bindGroupLayout 0 context.instancing.cullPipeline
                                , entries =
                                    [ bufferEntry 13 context.instancing.instanceBuffer
                                    , bufferEntry 14 context.instancing.visibleBuffer
                                    , bufferEntry 15 context.instancing.indirectBuffer
                                    , bufferEntry 16 context.instancing.cullJobBuffer
                                    , bufferEntry 19 context.shadows.viewBuffer
                                    ]
                                        ++ occlusionEntries
                                }
                            )
                        , ComputePass.dispatch { x = (slotted.maxCulledInstances + 63) // 64, y = cullJobCount, z = phaseViews }
                        ]
                     )
                        ++ (if drawCullJobCount == 0 then
                                []

                            else
                                -- (padded to a multiple of 64, see `assignSlots`)
                                [ ComputePass.setPipeline context.instancing.drawCullPipeline
                                , ComputePass.setBindGroup 0
                                    (BindGroup.lazy context.device
                                        { label = "elm-3d-scene GPU culling of draws"
                                        , layout = ComputePipeline.bindGroupLayout 0 context.instancing.drawCullPipeline
                                        , entries =
                                            [ bufferEntry 15 context.instancing.indirectBuffer
                                            , bufferEntry 19 context.shadows.viewBuffer
                                            , bufferEntry 20 context.instancing.drawCullJobBuffer
                                            ]
                                                ++ occlusionEntries
                                        }
                                    )
                                , ComputePass.dispatch { x = drawCullJobCount // 64, y = phaseViews, z = 1 }
                                ]
                           )
                    )
                ]

        -- SCREEN SPACE REFLECTIONS (see `fsScreenReflections`): traced
        -- after the depth prepass, from the last frame's image and camera;
        -- this frame's are kept at the end of the frame
        reflectionsTexture =
            targetTexture targets.reflections

        reflectionHistoryTexture =
            targetTexture targets.reflectionHistory

        reflectionCameraTexture =
            targetTexture targets.reflectionCamera

        noReflectionsTexture =
            targetTexture targets.noReflections

        reflectionScene =
            if effects.screenSpaceReflections then
                List.head scenes

            else
                Nothing

        reflectionCommands =
            case reflectionScene of
                Just firstScene ->
                    [ Command.writeBuffer
                        { buffer = occlusion.reflectionCameraBuffer
                        , offset = 0
                        , data = Encode.encode (Encode.sequence [ encodeMat4 firstScene.viewProjection, f32 1, padding 12 ])
                        }
                    , Command.writeBuffer
                        { buffer = context.postBuffer
                        , offset = reflectionUniformOffset
                        , data = Encode.encode (Encode.sequence [ encodeMat4 firstScene.viewMatrix, f32 1000, padding 12 ])
                        }
                    , fullScreenPass "elm-3d-scene screen space reflections"
                        (viewOf reflectionsTexture)
                        (RenderPass.Clear { r = 0, g = 0, b = 0, a = 0 })
                        effectsResources.screenReflectionsPipeline
                        [ effectsEntry
                        , { binding = 4, resource = BindGroup.sampler effectsResources.linearSampler }
                        , textureEntry 8 geometryTexture
                        , { binding = 57, resource = BindGroup.bufferRange { buffer = context.postBuffer, offset = reflectionUniformOffset, size = Just reflectionUniformSize } }
                        , textureEntry 58 reflectionHistoryTexture
                        , textureEntry 59 reflectionCameraTexture
                        ]
                    ]

                Nothing ->
                    []

        -- after transparent objects
        rememberReflectionCommands =
            case reflectionScene of
                Just _ ->
                    [ Command.copyTextureToTexture
                        { source = Command.textureLocation hdrTexture
                        , destination = Command.textureLocation reflectionHistoryTexture
                        , size = { width = targets.screen.width, height = targets.screen.height, depthOrArrayLayers = 1 }
                        }
                    , Command.copyBufferToTexture
                        { source = { buffer = occlusion.reflectionCameraBuffer, layout = { offset = 0, bytesPerRow = 256, rowsPerImage = Nothing } }
                        , destination = Command.textureLocation reflectionCameraTexture
                        , size = { width = 5, height = 1, depthOrArrayLayers = 1 }
                        }
                    ]

                Nothing ->
                    []

        -- OCCLUSION CULLING (see the shaders)
        occlusion =
            context.instancing.occlusion

        hiZTexture =
            targetTexture targets.hiZ

        hiZPreviousTexture =
            targetTexture targets.hiZPrevious

        ( occlusionCulled, hiZ ) =
            case ( targets.hiZScreen, scenes ) of
                ( Just screen, firstScene :: _ ) ->
                    if allSlotted.occlusionCulled then
                        ( True, Just { screen = screen, layout = hiZLayout screen, viewProjection = firstScene.viewProjection } )

                    else
                        ( False, Nothing )

                _ ->
                    ( False, Nothing )

        -- Before culling: keep the last frame's depth pyramid and camera,
        -- and make this frame's camera current (`nextBuffer` is written
        -- before any command runs)
        occlusionStartCommands =
            case hiZ of
                Just { screen, layout, viewProjection } ->
                    [ Command.writeBuffer
                        { buffer = occlusion.nextBuffer
                        , offset = 0
                        , data =
                            Encode.encode
                                (Encode.sequence
                                    [ encodeMat4 viewProjection
                                    , u32 layout.width
                                    , u32 layout.height
                                    , u32 layout.levels
                                    , u32 1
                                    , f32 (toFloat screen.width)
                                    , f32 (toFloat screen.height)
                                    , padding (Types.hiZPhaseOffset 1 - Types.hiZViewSize + 8)
                                    , u32 1
                                    , padding 252
                                    , u32 2
                                    , padding 252
                                    , List.range 0 (Types.maxHiZLevels - 1)
                                        |> List.map (\level -> Encode.sequence [ u32 level, padding 252 ])
                                        |> Encode.sequence
                                    ]
                                )
                        }
                    , Command.copyBufferToBuffer { source = occlusion.viewBuffer, sourceOffset = 0, destination = occlusion.previousViewBuffer, destinationOffset = 0, size = Types.hiZViewSize }
                    , Command.copyTextureToTexture
                        { source = Command.textureLocation hiZTexture
                        , destination = Command.textureLocation hiZPreviousTexture
                        , size = { width = layout.width + layout.levels, height = layout.height + (layout.height + 1) // 2, depthOrArrayLayers = 1 }
                        }
                    , Command.copyBufferToBuffer { source = occlusion.nextBuffer, sourceOffset = 0, destination = occlusion.viewBuffer, destinationOffset = 0, size = Types.hiZViewSize }
                    ]

                Nothing ->
                    []

        -- After the early draws: make the depth pyramid from their depth,
        -- then cull the late draws against it
        hiZCommands depthSource multisampledSource =
            case hiZ of
                Just { layout } ->
                    let
                        groups size =
                            (size + 7) // 8

                        storageEntry =
                            { binding = 55, resource = BindGroup.textureView (Texture.defaultView hiZTexture) }

                        viewEntry =
                            { binding = 52, resource = BindGroup.bufferRange { buffer = occlusion.viewBuffer, offset = 0, size = Nothing } }

                        firstPipeline =
                            if multisampledSource then
                                occlusion.firstMultisampledPipeline

                            else
                                occlusion.firstPipeline

                        levelSize level size =
                            if level <= 0 then
                                size

                            else
                                levelSize (level - 1) ((size + 1) // 2)
                    in
                    Command.computePass { label = "elm-3d-scene depth pyramid", timestampWrites = Nothing }
                        ([ ComputePass.setPipeline firstPipeline
                         , ComputePass.setBindGroup 0
                            (BindGroup.lazy context.device
                                { label = "elm-3d-scene depth pyramid"
                                , layout = ComputePipeline.bindGroupLayout 0 firstPipeline
                                , entries =
                                    [ { binding =
                                            if multisampledSource then
                                                18

                                            else
                                                17
                                      , resource = BindGroup.textureView (Texture.defaultView depthSource)
                                      }
                                    , viewEntry
                                    , storageEntry
                                    ]
                                }
                            )
                         , ComputePass.dispatch { x = groups layout.width, y = groups layout.height, z = 1 }
                         ]
                            ++ List.concatMap
                                (\level ->
                                    [ ComputePass.setPipeline occlusion.levelPipeline
                                    , ComputePass.setBindGroup 0
                                        (BindGroup.lazy context.device
                                            { label = "elm-3d-scene depth pyramid level"
                                            , layout = ComputePipeline.bindGroupLayout 0 occlusion.levelPipeline
                                            , entries =
                                                [ viewEntry
                                                , storageEntry
                                                , { binding = 56, resource = BindGroup.bufferRange { buffer = occlusion.nextBuffer, offset = Types.hiZLevelOffset level, size = Just 16 } }
                                                ]
                                            }
                                        )
                                    , ComputePass.dispatch { x = groups (levelSize level layout.width), y = groups (levelSize level layout.height), z = 1 }
                                    ]
                                )
                                (List.range 1 (layout.levels - 1))
                        )
                        :: cullPhaseCommands 2

                Nothing ->
                    []

        -- with occlusion culling, the early or late draws of opaque meshes
        -- (without it, every draw is early)
        earlyDraws =
            List.map (\slottedDraw -> { slottedDraw | phase = EarlyPhase })

        lateDraws =
            List.filterMap
                (\slottedDraw ->
                    if slottedDraw.late == NoLateDraw then
                        Nothing

                    else
                        Just { slottedDraw | phase = LatePhase }
                )

        shadowPass { view, viewInScene, shadows } =
            Command.renderPass
                { label = "elm-3d-scene shadow map"
                , colorAttachments = []
                , depthStencilAttachment =
                    Just
                        { view =
                            Texture.view
                                { defaultViewInfo
                                    | dimension = Just Texture.View2D
                                    , baseArrayLayer = view
                                    , arrayLayerCount = Just 1
                                }
                                shadowMapTexture
                        , depth = RenderPass.ReadWrite { load = RenderPass.Clear 1, store = RenderPass.Store }
                        , stencil = RenderPass.Unused
                        }
                , occlusionQuerySet = Nothing
                , timestampWrites = Nothing
                }
                (RenderPass.setBindGroupWithOffsets 0 context.shadows.passBindGroup [ view * Types.shadowPassSlotSize ]
                    :: List.concatMap (shadowMapCommands context viewInScene) shadows
                )

        skyboxCommands =
            case ( skyboxUniforms, skyboxEnvironment, lookupPipeline context multisampled SkyboxPipeline ) of
                ( Just _, Just environment, Just pipeline ) ->
                    [ RenderPass.setPipeline pipeline
                    , RenderPass.setBindGroupWithOffsets 0 sceneBindGroup [ 0 ]
                    , RenderPass.setBindGroup 3 (EnvironmentMap.environmentBindGroup context.environment (Just environment))
                    , RenderPass.draw { vertexCount = 3, instanceCount = 1, firstVertex = 0, firstInstance = 0 }
                    ]

                _ ->
                    []

        -- Bind groups 1 and 2 are set by every draw; setting them up
        -- front lets the skybox (which uses neither) draw first
        startPass commands =
            RenderPass.setBindGroupWithOffsets 1 context.drawBindGroup [ 0 ]
                :: RenderPass.setBindGroup 2 context.noTextures
                :: commands

        draws =
            drawsWith multisampled

        drawsWith givenMultisampled passMode cullSetting =
            List.concatMap (drawCommands context givenMultisampled passMode cullSetting)

        hasTransparent =
            List.any (\scene -> not (List.isEmpty scene.transparentMeshes)) slotted.scenes

        effectsResources =
            context.effects

        -- A full screen pass drawing into a single target
        fullScreenPass label targetView load pipeline entries =
            Command.renderPass
                { label = label
                , colorAttachments =
                    [ { view = targetView
                      , resolveTarget = Nothing
                      , depthSlice = Nothing
                      , load = load
                      , store = RenderPass.Store
                      }
                    ]
                , depthStencilAttachment = Nothing
                , occlusionQuerySet = Nothing
                , timestampWrites = Nothing
                }
                [ RenderPass.setPipeline pipeline
                , RenderPass.setBindGroup 0 (autoBindGroup label pipeline entries)
                , RenderPass.draw { vertexCount = 3, instanceCount = 1, firstVertex = 0, firstInstance = 0 }
                ]

        autoBindGroup label pipeline entries =
            BindGroup.lazy context.device
                { label = label
                , layout = RenderPipeline.bindGroupLayout 0 pipeline
                , entries = entries
                }

        explicitBindGroup label layout entries =
            BindGroup.lazy context.device { label = label, layout = layout, entries = entries }

        textureEntry binding texture =
            { binding = binding, resource = BindGroup.textureView (viewOf texture) }

        effectsEntry =
            { binding = 0, resource = BindGroup.bufferRange { buffer = context.postBuffer, offset = 0, size = Nothing } }

        -- the depth prepass (for ambient occlusion, depth of field, decals
        -- and screen space reflections), then ambient occlusion
        ambientOcclusionCommands =
            case ( effects.ambientOcclusion, effects.depthOfField, hasDecals || effects.screenSpaceReflections ) of
                ( Nothing, Nothing, False ) ->
                    []

                _ ->
                    let
                        blurPass label pipeline source destination =
                            Command.renderPass
                                { label = label
                                , colorAttachments =
                                    [ { view = viewOf destination, resolveTarget = Nothing, depthSlice = Nothing, load = RenderPass.Clear { r = 1, g = 1, b = 1, a = 1 }, store = RenderPass.Store } ]
                                , depthStencilAttachment = Nothing
                                , occlusionQuerySet = Nothing
                                , timestampWrites = Nothing
                                }
                                [ RenderPass.setPipeline pipeline
                                , RenderPass.setBindGroup 0
                                    (explicitBindGroup label
                                        effectsResources.blurLayout
                                        [ effectsEntry, textureEntry 8 geometryTexture, textureEntry 9 source ]
                                    )
                                , RenderPass.draw { vertexCount = 3, instanceCount = 1, firstVertex = 0, firstInstance = 0 }
                                ]

                        prepass label colorLoad depthLoad depthStore selectDraws =
                            Command.renderPass
                                { label = label
                                , colorAttachments =
                                    [ { view = viewOf geometryTexture, resolveTarget = Nothing, depthSlice = Nothing, load = colorLoad, store = RenderPass.Store } ]
                                , depthStencilAttachment =
                                    Just
                                        { view = viewOf prepassDepthTexture
                                        , depth = RenderPass.ReadWrite { load = depthLoad, store = depthStore }
                                        , stencil = RenderPass.Unused
                                        }
                                , occlusionQuerySet = Nothing
                                , timestampWrites = Nothing
                                }
                                (startPass
                                    (List.concatMap
                                        (\scene ->
                                            sceneCommands context sceneBindGroup False scene <|
                                                List.concatMap (drawCommands context False Prepass CullPerMesh) (selectDraws scene.opaqueMeshes)
                                        )
                                        slotted.scenes
                                    )
                                )

                        clearGeometry =
                            RenderPass.Clear { r = 0, g = 0, b = 0, a = 0 }
                    in
                    (if occlusionCulled then
                        -- with occlusion culling, the early draws, the depth
                        -- pyramid from their depth, then the late draws
                        prepass "elm-3d-scene depth prepass (early draws)" clearGeometry (RenderPass.Clear 0) RenderPass.Store earlyDraws
                            :: hiZCommands prepassDepthTexture False
                            ++ [ prepass "elm-3d-scene depth prepass (late draws)" RenderPass.Load RenderPass.Load RenderPass.Discard lateDraws ]

                     else
                        [ prepass "elm-3d-scene depth prepass" clearGeometry (RenderPass.Clear 0) RenderPass.Discard identity ]
                    )
                        ++ (if effects.ambientOcclusion == Nothing then
                                []

                            else
                                [ Command.renderPass
                                    { label = "elm-3d-scene ambient occlusion"
                                    , colorAttachments =
                                        [ { view = viewOf ambientOcclusionTexture, resolveTarget = Nothing, depthSlice = Nothing, load = RenderPass.Clear { r = 1, g = 1, b = 1, a = 1 }, store = RenderPass.Store } ]
                                    , depthStencilAttachment = Nothing
                                    , occlusionQuerySet = Nothing
                                    , timestampWrites = Nothing
                                    }
                                    [ RenderPass.setPipeline effectsResources.ambientOcclusionPipeline
                                    , RenderPass.setBindGroup 0
                                        (explicitBindGroup "elm-3d-scene ambient occlusion"
                                            effectsResources.ambientOcclusionLayout
                                            [ effectsEntry, textureEntry 8 geometryTexture ]
                                        )
                                    , RenderPass.draw { vertexCount = 3, instanceCount = 1, firstVertex = 0, firstInstance = 0 }
                                    ]
                                , blurPass "elm-3d-scene ambient occlusion horizontal blur" effectsResources.blurHorizontalPipeline ambientOcclusionTexture blurredTexture
                                , blurPass "elm-3d-scene ambient occlusion vertical blur" effectsResources.blurVerticalPipeline blurredTexture ambientOcclusionTexture
                                ]
                           )

        -- Depth of field blurs the finished image into its own texture,
        -- which the passes after it read instead
        depthOfFieldCommands =
            case effects.depthOfField of
                Nothing ->
                    []

                Just _ ->
                    [ Command.renderPass
                        { label = "elm-3d-scene depth of field"
                        , colorAttachments =
                            [ { view = viewOf depthOfFieldTexture, resolveTarget = Nothing, depthSlice = Nothing, load = RenderPass.Clear { r = 0, g = 0, b = 0, a = 0 }, store = RenderPass.Store } ]
                        , depthStencilAttachment = Nothing
                        , occlusionQuerySet = Nothing
                        , timestampWrites = Nothing
                        }
                        [ RenderPass.setPipeline effectsResources.depthOfFieldPipeline
                        , RenderPass.setBindGroup 0
                            (explicitBindGroup "elm-3d-scene depth of field"
                                effectsResources.blurLayout
                                [ effectsEntry, textureEntry 8 geometryTexture, textureEntry 9 blurredHdrTexture ]
                            )
                        , RenderPass.draw { vertexCount = 3, instanceCount = 1, firstVertex = 0, firstInstance = 0 }
                        ]
                    ]

        finalHdrTexture =
            if effects.depthOfField == Nothing then
                blurredHdrTexture

            else
                depthOfFieldTexture

        -- MOTION VECTORS, TEMPORAL ANTIALIASING AND MOTION BLUR
        withMotion =
            temporal.antialiasing || effects.motionBlur /= Nothing

        -- the image (and tone map weight) after temporal antialiasing
        sceneHdrTexture =
            if temporal.antialiasing then
                resolvedTexture

            else
                hdrTexture

        finalToneMapWeightTexture =
            if temporal.antialiasing then
                resolvedToneMapWeightTexture

            else
                toneMapWeightTexture

        blurredHdrTexture =
            if effects.motionBlur == Nothing then
                sceneHdrTexture

            else
                motionBlurredTexture

        wholeBuffer binding buffer =
            { binding = binding, resource = BindGroup.bufferRange { buffer = buffer, offset = 0, size = Nothing } }

        temporalResources =
            context.temporal

        -- count the frame and jitter every scene asking for it (after the
        -- scene uniforms are written)
        jitterCommands =
            if temporal.antialiasing then
                [ Command.computePass { label = "elm-3d-scene temporal antialiasing jitter", timestampWrites = Nothing }
                    [ ComputePass.setPipeline temporalResources.framePipeline
                    , ComputePass.setBindGroup 0
                        (BindGroup.lazy context.device
                            { label = "elm-3d-scene frame count"
                            , layout = ComputePipeline.bindGroupLayout 0 temporalResources.framePipeline
                            , entries = [ wholeBuffer 28 temporalResources.frameBuffer ]
                            }
                        )
                    , ComputePass.dispatch { x = 1, y = 1, z = 1 }
                    , ComputePass.setPipeline temporalResources.jitterPipeline
                    , ComputePass.setBindGroup 0
                        (BindGroup.lazy context.device
                            { label = "elm-3d-scene temporal antialiasing jitter"
                            , layout = ComputePipeline.bindGroupLayout 0 temporalResources.jitterPipeline
                            , entries = [ wholeBuffer 28 temporalResources.frameBuffer, wholeBuffer 29 context.sceneBuffer ]
                            }
                        )
                    , ComputePass.dispatch { x = (Types.maxSceneSlots + 63) // 64, y = 1, z = 1 }
                    ]
                ]

            else
                []

        motionGroup =
            BindGroup.lazy context.device
                { label = "elm-3d-scene motion vectors"
                , layout = temporalResources.motionLayout
                , entries =
                    [ { binding = 0, resource = BindGroup.bufferRange { buffer = context.drawBuffer, offset = 0, size = Just drawUniformSize } }
                    , textureEntry 1 previousDrawsTexture
                    , textureEntry 2 previousInstancesTexture
                    , textureEntry 3 previousViewsTexture
                    , { binding = 4, resource = BindGroup.bufferRange { buffer = temporalResources.slotBuffer, offset = 0, size = Just 16 } }
                    ]
                }

        -- the background's motion (with the first scene's camera), then the
        -- opaque and transmissive meshes'
        motionCommands =
            case ( withMotion, slotted.scenes ) of
                ( True, firstScene :: _ ) ->
                    [ Command.renderPass
                        { label = "elm-3d-scene motion vectors"
                        , colorAttachments =
                            [ { view = viewOf motionTexture, resolveTarget = Nothing, depthSlice = Nothing, load = RenderPass.Clear { r = 0, g = 0, b = 0, a = 0 }, store = RenderPass.Store } ]
                        , depthStencilAttachment =
                            Just
                                { view = viewOf prepassDepthTexture
                                , depth = RenderPass.ReadWrite { load = RenderPass.Clear 0, store = RenderPass.Discard }
                                , stencil = RenderPass.Unused
                                }
                        , occlusionQuerySet = Nothing
                        , timestampWrites = Nothing
                        }
                        ([ RenderPass.setPipeline temporalResources.backgroundPipeline
                         , RenderPass.setBindGroupWithOffsets 0 sceneBindGroup [ firstScene.slot * Types.sceneSlotSize ]
                         , RenderPass.setBindGroupWithOffsets 1 motionGroup [ 0, 0 ]
                         , RenderPass.draw { vertexCount = 3, instanceCount = 1, firstVertex = 0, firstInstance = 0 }
                         ]
                            ++ List.concatMap
                                (\scene ->
                                    sceneCommands context sceneBindGroup False scene <|
                                        List.concatMap (motionDrawCommands context motionGroup) (scene.opaqueMeshes ++ scene.transmissiveMeshes)
                                )
                                slotted.scenes
                            ++ List.concatMap waterMotionCommands slotted.scenes
                        )
                    ]

                _ ->
                    []

        -- blend the frame into the history, and keep the result as the
        -- next frame's history
        resolveCommands =
            if temporal.antialiasing then
                let
                    wholeTexture =
                        { width = Texture.width hdrTexture, height = Texture.height hdrTexture, depthOrArrayLayers = 1 }
                in
                [ Command.renderPass
                    { label = "elm-3d-scene temporal antialiasing"
                    , colorAttachments =
                        [ { view = viewOf resolvedTexture, resolveTarget = Nothing, depthSlice = Nothing, load = RenderPass.Clear { r = 0, g = 0, b = 0, a = 0 }, store = RenderPass.Store }
                        , { view = viewOf resolvedToneMapWeightTexture, resolveTarget = Nothing, depthSlice = Nothing, load = RenderPass.Clear { r = 0, g = 0, b = 0, a = 0 }, store = RenderPass.Store }
                        ]
                    , depthStencilAttachment = Nothing
                    , occlusionQuerySet = Nothing
                    , timestampWrites = Nothing
                    }
                    [ RenderPass.setPipeline temporalResources.resolvePipeline
                    , RenderPass.setBindGroup 0
                        (autoBindGroup "elm-3d-scene temporal antialiasing"
                            temporalResources.resolvePipeline
                            [ textureEntry 1 hdrTexture
                            , textureEntry 2 toneMapWeightTexture
                            , samplerEntry
                            , textureEntry 17 depthTexture
                            , textureEntry 24 historyTexture
                            , textureEntry 25 historyToneMapWeightTexture
                            , textureEntry 26 motionTexture
                            , textureEntry 27 previousViewsTexture
                            ]
                        )
                    , RenderPass.draw { vertexCount = 3, instanceCount = 1, firstVertex = 0, firstInstance = 0 }
                    ]
                , Command.copyTextureToTexture
                    { source = Command.textureLocation resolvedTexture
                    , destination = Command.textureLocation historyTexture
                    , size = wholeTexture
                    }
                , Command.copyTextureToTexture
                    { source = Command.textureLocation resolvedToneMapWeightTexture
                    , destination = Command.textureLocation historyToneMapWeightTexture
                    , size = wholeTexture
                    }
                ]

            else
                []

        motionBlurCommands =
            if effects.motionBlur == Nothing then
                []

            else
                [ fullScreenPass "elm-3d-scene motion blur"
                    (viewOf motionBlurredTexture)
                    (RenderPass.Clear { r = 0, g = 0, b = 0, a = 0 })
                    temporalResources.motionBlurPipeline
                    [ effectsEntry
                    , { binding = 3, resource = BindGroup.textureView (viewOf sceneHdrTexture) }
                    , samplerEntry
                    , textureEntry 26 motionTexture
                    ]
                ]

        instanceBytes =
            Encode.encode (Encode.sequence slotted.instanceData)

        -- what the next frame's motion vectors need of this frame: the draw
        -- uniforms, the instance buffer and the scenes' cameras (see
        -- `MOTION VECTORS` in the shaders)
        rememberCommands =
            if withMotion then
                let
                    drawCount =
                        min (List.length slotted.draws) (Texture.height previousDrawsTexture)

                    instanceRows =
                        min ((Bytes.width instanceBytes // Types.instanceSize + Types.previousInstancesPerRow - 1) // Types.previousInstancesPerRow) (Texture.height previousInstancesTexture)

                    sceneSlots =
                        min (Maybe.withDefault 0 (Maybe.map (\last -> last.slot + 1) (List.head (List.reverse slotted.scenes)))) Types.maxPreviousViews

                    copy buffer offset bytesPerRow destination width rows =
                        if rows > 0 then
                            [ Command.copyBufferToTexture
                                { source = { buffer = buffer, layout = { offset = offset, bytesPerRow = bytesPerRow, rowsPerImage = Nothing } }
                                , destination = Command.textureLocation destination
                                , size = { width = width, height = rows, depthOrArrayLayers = 1 }
                                }
                            ]

                        else
                            []
                in
                copy context.drawBuffer 0 Types.drawSlotSize previousDrawsTexture (Types.drawSlotSize // 16) drawCount
                    ++ copy context.instancing.instanceBuffer 0 (Types.previousInstancesPerRow * Types.instanceSize) previousInstancesTexture (4 * Types.previousInstancesPerRow) instanceRows
                    -- the view and projection matrices
                    ++ copy context.sceneBuffer 64 Types.sceneSlotSize previousViewsTexture 8 sceneSlots

            else
                []

        -- Bloom uses mip levels 1 and up (half the size of the canvas
        -- and smaller), at most six of them
        bloomLevels =
            let
                mipLevels =
                    floor (logBase 2 (toFloat (max (Texture.width bloomTexture) (Texture.height bloomTexture)))) + 1
            in
            clamp 0 6 (mipLevels - 1)

        bloomMip level =
            Texture.view { defaultViewInfo | baseMipLevel = level, mipLevelCount = Just 1 } bloomTexture

        useBloom =
            effects.bloom /= Nothing && bloomLevels > 0

        samplerEntry =
            { binding = 4, resource = BindGroup.sampler effectsResources.linearSampler }

        -- OUTLINES
        --
        -- Outlined meshes are drawn into the outline mask, keeping the
        -- scene's depth: first the ones outlined through walls anywhere
        -- (hidden), then every outlined mesh where it's in front of the
        -- scene's depth (visible). The blend constant tells the mask each
        -- draw's style and whether it's visible (see `fsOutline`). Then
        -- `fsOutlineSpread` and `fsOutlineComposite` find the outlines around
        -- the mask and blend them over the image, after depth of field and
        -- motion blur so that they stay sharp.
        outlinedScenes =
            List.filterMap
                (\scene ->
                    case List.filter (\slottedDraw -> slottedDraw.placed.outline /= Nothing) (scene.opaqueMeshes ++ scene.transmissiveMeshes ++ scene.transparentMeshes ++ scene.points) of
                        [] ->
                            Nothing

                        outlinedDraws ->
                            Just ( scene, outlinedDraws )
                )
                slotted.scenes

        outlineStyles =
            outlinedScenes
                |> List.concatMap (\( _, outlinedDraws ) -> List.filterMap (.placed >> .outline) outlinedDraws)
                |> List.foldl
                    (\style styles ->
                        if List.member style styles then
                            styles

                        else
                            styles ++ [ style ]
                    )
                    []
                |> List.take maxOutlineStyles

        outlineScale =
            List.head scenes |> Maybe.map .pixelScale |> Maybe.withDefault 1

        outlineRadius =
            outlineStyles
                |> List.map (\style -> ceiling (style.width * outlineScale) + 1)
                |> List.maximum
                |> Maybe.withDefault 0
                |> min maxOutlineRadius

        outlineUniforms =
            Encode.sequence
                (f32 (toFloat outlineRadius)
                    :: padding 12
                    :: List.map
                        (\style ->
                            Encode.sequence
                                [ f32 style.color.r
                                , f32 style.color.g
                                , f32 style.color.b
                                , f32 style.color.a
                                , f32 style.hiddenColor.r
                                , f32 style.hiddenColor.g
                                , f32 style.hiddenColor.b
                                , f32 style.hiddenColor.a
                                , f32 (style.width * outlineScale)
                                , padding 12
                                ]
                        )
                        outlineStyles
                    ++ [ padding ((maxOutlineStyles - List.length outlineStyles) * 48) ]
                )

        outlineEntry =
            { binding = 40, resource = BindGroup.bufferRange { buffer = context.postBuffer, offset = outlineUniformOffset, size = Just outlineUniformSize } }

        outlineCommands =
            if List.isEmpty outlineStyles then
                []

            else
                let
                    outlineTarget name sampleCount =
                        targetTexture
                            { label = "elm-3d-scene outline " ++ name
                            , format = outlineMaskFormat
                            , sampleCount = sampleCount
                            , usage = [ Texture.TextureBinding ]
                            , size = Nothing
                            , mipmaps = False
                            }

                    maskTexture =
                        outlineTarget "mask" Texture.Samples1

                    spreadTexture =
                        outlineTarget "spread" Texture.Samples1

                    styleDraws passMode visible ( index, style ) outlinedDraws =
                        case List.filter (\slottedDraw -> slottedDraw.placed.outline == Just style) outlinedDraws of
                            [] ->
                                []

                            drawsOfStyle ->
                                RenderPass.setBlendConstant
                                    { r = toFloat (index + 1)
                                    , g =
                                        if visible then
                                            1

                                        else
                                            0
                                    , b = 1
                                    , a = 1
                                    }
                                    :: draws passMode CullPerMesh drawsOfStyle

                    indexedStyles =
                        List.indexedMap Tuple.pair outlineStyles

                    -- (for the format of the tone map weight)
                    outlineCompositePipeline =
                        if temporal.antialiasing then
                            effectsResources.outlineCompositeTemporalPipeline

                        else
                            effectsResources.outlineCompositePipeline
                in
                [ Command.writeBuffer { buffer = context.postBuffer, offset = outlineUniformOffset, data = Encode.encode outlineUniforms }
                , Command.renderPass
                    { label = "elm-3d-scene outline mask"
                    , colorAttachments =
                        [ colorAttachment maskTexture
                            (if multisampled then
                                Just (outlineTarget "mask (multisampled)" Texture.Samples4)

                             else
                                Nothing
                            )
                            (RenderPass.Clear { r = 0, g = 0, b = 0, a = 0 })
                            False
                        ]
                    , depthStencilAttachment = Just { view = viewOf depthTexture, depth = RenderPass.ReadOnly, stencil = RenderPass.Unused }
                    , occlusionQuerySet = Nothing
                    , timestampWrites = Nothing
                    }
                    (startPass
                        (List.concatMap
                            (\( scene, outlinedDraws ) ->
                                sceneCommands context sceneBindGroup multisampled scene <|
                                    List.concatMap
                                        (\( index, style ) ->
                                            if style.throughWalls then
                                                styleDraws XRayOutlinePass False ( index, style ) outlinedDraws

                                            else
                                                []
                                        )
                                        indexedStyles
                                        ++ List.concatMap (\indexed -> styleDraws OutlinePass True indexed outlinedDraws) indexedStyles
                            )
                            outlinedScenes
                        )
                    )
                , fullScreenPass "elm-3d-scene outline spread"
                    (viewOf spreadTexture)
                    (RenderPass.Clear { r = 0, g = 0, b = 0, a = 0 })
                    effectsResources.outlineSpreadPipeline
                    [ outlineEntry, textureEntry 41 maskTexture ]
                , Command.renderPass
                    { label = "elm-3d-scene outlines"
                    , colorAttachments =
                        [ colorAttachment finalHdrTexture Nothing RenderPass.Load False
                        , colorAttachment finalToneMapWeightTexture Nothing RenderPass.Load False
                        ]
                    , depthStencilAttachment = Nothing
                    , occlusionQuerySet = Nothing
                    , timestampWrites = Nothing
                    }
                    [ RenderPass.setPipeline outlineCompositePipeline
                    , RenderPass.setBindGroup 0
                        (autoBindGroup "elm-3d-scene outlines"
                            outlineCompositePipeline
                            [ outlineEntry, textureEntry 42 spreadTexture ]
                        )
                    , RenderPass.draw { vertexCount = 3, instanceCount = 1, firstVertex = 0, firstInstance = 0 }
                    ]
                ]

        bloomCommands =
            if useBloom then
                List.map
                    (\level ->
                        let
                            ( pipeline, source ) =
                                if level == 1 then
                                    ( effectsResources.bloomDownsampleFirstPipeline, viewOf finalHdrTexture )

                                else
                                    ( effectsResources.bloomDownsamplePipeline, bloomMip (level - 1) )
                        in
                        fullScreenPass "elm-3d-scene bloom downsample"
                            (bloomMip level)
                            (RenderPass.Clear { r = 0, g = 0, b = 0, a = 0 })
                            pipeline
                            [ { binding = 3, resource = BindGroup.textureView source }, samplerEntry ]
                    )
                    (List.range 1 bloomLevels)
                    ++ List.map
                        (\level ->
                            fullScreenPass "elm-3d-scene bloom upsample"
                                (bloomMip level)
                                RenderPass.Load
                                effectsResources.bloomUpsamplePipeline
                                [ { binding = 3, resource = BindGroup.textureView (bloomMip (level + 1)) }, samplerEntry ]
                        )
                        (List.reverse (List.range 1 (bloomLevels - 1)))

            else
                []

        exposureCommands =
            case effects.automaticExposure of
                Nothing ->
                    []

                Just _ ->
                    let
                        bufferEntry binding buffer =
                            { binding = binding, resource = BindGroup.bufferRange { buffer = buffer, offset = 0, size = Nothing } }

                        computeBindGroup label pipeline entries =
                            BindGroup.lazy context.device
                                { label = label
                                , layout = ComputePipeline.bindGroupLayout 0 pipeline
                                , entries = entries
                                }
                    in
                    [ Command.clearBuffer { buffer = effectsResources.histogramBuffer, offset = 0, size = Nothing }
                    , Command.computePass { label = "elm-3d-scene automatic exposure", timestampWrites = Nothing }
                        [ ComputePass.setPipeline effectsResources.histogramPipeline
                        , ComputePass.setBindGroup 0
                            (computeBindGroup "elm-3d-scene luminance histogram"
                                effectsResources.histogramPipeline
                                [ textureEntry 1 finalHdrTexture
                                , textureEntry 2 finalToneMapWeightTexture
                                , bufferEntry 7 effectsResources.histogramBuffer
                                ]
                            )
                        , ComputePass.dispatch
                            { x = (Texture.width hdrTexture + 15) // 16
                            , y = (Texture.height hdrTexture + 15) // 16
                            , z = 1
                            }
                        , ComputePass.setPipeline effectsResources.averagePipeline
                        , ComputePass.setBindGroup 0
                            (computeBindGroup "elm-3d-scene automatic exposure"
                                effectsResources.averagePipeline
                                [ effectsEntry
                                , bufferEntry 6 effectsResources.exposureBuffer
                                , bufferEntry 7 effectsResources.histogramBuffer
                                ]
                            )
                        , ComputePass.dispatch { x = 1, y = 1, z = 1 }
                        ]
                    ]

        hasTransmissive =
            List.any (\scene -> not (List.isEmpty scene.transmissiveMeshes)) slotted.scenes

        hasParticles =
            context.particles /= Nothing && List.any (\scene -> not (List.isEmpty scene.particles)) slotted.scenes

        -- Simulating (and sorting) every particle system once, after
        -- the opaque objects are in the depth buffer for collisions
        particleSimulationCommands =
            case context.particles of
                Just particleResources ->
                    slotted.scenes
                        |> List.concatMap (\scene -> List.map (Tuple.pair scene.slot) scene.particles)
                        |> List.foldl
                            (\( slot, particleDraw ) ( seen, commands ) ->
                                if List.member particleDraw.system.frame seen then
                                    ( seen, commands )

                                else
                                    ( particleDraw.system.frame :: seen
                                    , commands ++ simulateParticles particleResources slot particleDraw
                                    )
                            )
                            ( [], [] )
                        |> Tuple.second

                Nothing ->
                    []

        simulateParticles particleResources slot particleDraw =
            let
                system =
                    particleDraw.system

                simulatePipeline =
                    if multisampled then
                        system.multisampledSimulatePipeline

                    else
                        system.simulatePipeline

                bufferEntry binding buffer =
                    { binding = binding, resource = BindGroup.bufferRange { buffer = buffer, offset = 0, size = Nothing } }
            in
            [ Command.writeBuffer { buffer = system.frame, offset = 0, data = particleDraw.frame }
            , Command.computePass { label = "elm-3d-scene particles", timestampWrites = Nothing }
                ([ ComputePass.setPipeline system.preparePipeline
                 , ComputePass.setBindGroup 0
                    (BindGroup.lazy context.device
                        { label = "elm-3d-scene particle spawning"
                        , layout = ComputePipeline.bindGroupLayout 0 system.preparePipeline
                        , entries =
                            [ { binding = 0, resource = BindGroup.bufferRange { buffer = context.sceneBuffer, offset = slot * Types.sceneSlotSize, size = Just sceneUniformSize } }
                            , bufferEntry 2 system.frame
                            , bufferEntry 3 system.state
                            ]
                        }
                    )
                 , ComputePass.dispatch { x = 1, y = 1, z = 1 }
                 , ComputePass.setPipeline simulatePipeline
                 , ComputePass.setBindGroup 0
                    (BindGroup.lazy context.device
                        { label = "elm-3d-scene particle simulation"
                        , layout = ComputePipeline.bindGroupLayout 0 simulatePipeline
                        , entries =
                            [ { binding = 0, resource = BindGroup.bufferRange { buffer = context.sceneBuffer, offset = slot * Types.sceneSlotSize, size = Just sceneUniformSize } }
                            , bufferEntry 1 system.particles
                            , bufferEntry 2 system.frame
                            , bufferEntry 3 system.state
                            , bufferEntry 4 system.keys
                            , bufferEntry 5 system.order
                            , { binding = 6, resource = BindGroup.textureView (viewOf depthTexture) }
                            ]
                        }
                    )
                 , ComputePass.dispatch { x = system.sortSize // 64, y = 1, z = 1 }
                 ]
                    ++ (if particleDraw.sorted then
                            BitonicSort.commands particleResources.sortPipeline system.sortBindGroup system.sortSize

                        else
                            []
                       )
                )
            ]

        -- Particles are drawn over the opaque and transmissive objects
        -- (reading their depth to fade near them), and under
        -- transparent ones
        particleCommands =
            case ( context.particles, hasParticles ) of
                ( Just particleResources, True ) ->
                    let
                        ( particlePipeline, particleLayout ) =
                            if multisampled then
                                ( particleResources.multisampledRenderPipeline, particleResources.multisampledRenderLayout )

                            else
                                ( particleResources.renderPipeline, particleResources.renderLayout )

                        bufferEntry binding buffer =
                            { binding = binding, resource = BindGroup.bufferRange { buffer = buffer, offset = 0, size = Nothing } }

                        drawParticles particleDraw =
                            let
                                system =
                                    particleDraw.system
                            in
                            [ RenderPass.setPipeline particlePipeline
                            , RenderPass.setBindGroup 1
                                (BindGroup.lazy context.device
                                    { label = "elm-3d-scene particles"
                                    , layout = particleLayout
                                    , entries =
                                        [ bufferEntry 20 system.particles
                                        , bufferEntry 21 system.order
                                        , bufferEntry 22 system.frame
                                        , { binding = 23, resource = BindGroup.textureView (viewOf depthTexture) }
                                        ]
                                    }
                                )
                            , RenderPass.setBindGroup 2 particleResources.emptyBindGroup
                            , RenderPass.draw { vertexCount = 4, instanceCount = system.maxParticles, firstVertex = 0, firstInstance = 0 }
                            ]
                    in
                    particleSimulationCommands
                        ++ [ Command.renderPass
                                { label = "elm-3d-scene particles"
                                , colorAttachments =
                                    [ colorAttachment hdrTexture multisampledHdr RenderPass.Load False
                                    , colorAttachment toneMapWeightTexture multisampledToneMapWeight RenderPass.Load False
                                    ]
                                , depthStencilAttachment =
                                    Just
                                        { view = viewOf depthTexture
                                        , depth = RenderPass.ReadOnly
                                        , stencil = RenderPass.Unused
                                        }
                                , occlusionQuerySet = Nothing
                                , timestampWrites = Nothing
                                }
                                (startPass
                                    (List.concatMap
                                        (\scene ->
                                            sceneCommands context sceneBindGroup multisampled scene <|
                                                List.concatMap drawParticles scene.particles
                                        )
                                        slotted.scenes
                                    )
                                )
                           ]

                _ ->
                    []

        viewOf =
            Texture.defaultView

        -- A color attachment, resolving a multisampled texture into
        -- the given single sampled texture when multisampling
        colorAttachment singleSampledTexture maybeMultisampled load keepMultisampled =
            case maybeMultisampled of
                Just multisampledTexture ->
                    { view = viewOf multisampledTexture
                    , resolveTarget = Just (viewOf singleSampledTexture)
                    , depthSlice = Nothing
                    , load = load
                    , store =
                        if keepMultisampled then
                            RenderPass.Store

                        else
                            RenderPass.Discard
                    }

                Nothing ->
                    { view = viewOf singleSampledTexture
                    , resolveTarget = Nothing
                    , depthSlice = Nothing
                    , load = load
                    , store = RenderPass.Store
                    }

        ( multisampledHdr, multisampledToneMapWeight, multisampledTransparency ) =
            case targets.multisampled of
                Just multisampledTargets ->
                    ( Just (targetTexture multisampledTargets.hdr)
                    , Just (targetTexture multisampledTargets.toneMapWeight)
                    , { accumulated = Just (targetTexture multisampledTargets.accumulated)
                      , revealage = Just (targetTexture multisampledTargets.revealage)
                      , accumulatedToneMapWeight = Just (targetTexture multisampledTargets.accumulatedToneMapWeight)
                      }
                    )

                Nothing ->
                    ( Nothing, Nothing, { accumulated = Nothing, revealage = Nothing, accumulatedToneMapWeight = Nothing } )

        scenePass label colorLoad depthLoad keepMultisampled commands =
            Command.renderPass
                { label = label
                , colorAttachments =
                    [ colorAttachment hdrTexture multisampledHdr (colorLoad clearColor) keepMultisampled
                    , colorAttachment toneMapWeightTexture multisampledToneMapWeight (colorLoad { r = 0, g = 0, b = 0, a = 0 }) keepMultisampled
                    ]
                , depthStencilAttachment =
                    Just
                        { view = viewOf depthTexture
                        , depth = RenderPass.ReadWrite { load = depthLoad, store = RenderPass.Store }
                        , stencil = RenderPass.Unused
                        }
                , occlusionQuerySet = Nothing
                , timestampWrites = Nothing
                }
                (startPass commands)

        keepOpaqueMultisampled =
            hasTransmissive || hasWater || hasParticles || hasFog || hasClouds

        opaqueCommands =
            if occlusionCulled && List.isEmpty ambientOcclusionCommands then
                -- with occlusion culling (and no depth prepass that does
                -- this): the early draws, the depth pyramid from their
                -- depth, then the late draws
                scenePass "elm-3d-scene opaque objects (early draws)"
                    RenderPass.Clear
                    (RenderPass.Clear 0)
                    True
                    (skyboxCommands
                        ++ List.concatMap
                            (\scene -> sceneCommands context opaqueBindGroup multisampled scene (draws DrawNormally CullPerMesh (earlyDraws scene.opaqueMeshes)))
                            slotted.scenes
                    )
                    :: hiZCommands depthTexture multisampled
                    ++ [ scenePass "elm-3d-scene opaque objects (late draws)"
                            (\_ -> RenderPass.Load)
                            RenderPass.Load
                            keepOpaqueMultisampled
                            (List.concatMap
                                (\scene -> sceneCommands context opaqueBindGroup multisampled scene (draws DrawNormally CullPerMesh (lateDraws scene.opaqueMeshes) ++ decalCommands scene ++ pointDraws scene))
                                slotted.scenes
                            )
                       ]

            else
                [ scenePass "elm-3d-scene opaque objects"
                    RenderPass.Clear
                    (RenderPass.Clear 0)
                    keepOpaqueMultisampled
                    (skyboxCommands
                        ++ List.concatMap
                            (\scene -> sceneCommands context opaqueBindGroup multisampled scene (opaqueDraws multisampled scene ++ decalCommands scene ++ pointDraws scene))
                            slotted.scenes
                    )
                ]

        -- Decals, over the opaque meshes and under points, sprites, text and
        -- lines: the back faces of their boxes, with the depth prepass's
        -- geometry in bind group 0 (see `fsDecal`)
        decalCommands scene =
            if List.isEmpty scene.decals then
                []

            else
                RenderPass.setBindGroupWithOffsets 0 (sceneBindGroupWith geometryTexture) [ scene.slot * Types.sceneSlotSize ]
                    :: List.concatMap
                        (\slottedDraw ->
                            draws DecalPass
                                (ForceCull
                                    (if placedIsRightHanded slottedDraw.placed then
                                        RenderPipeline.CullFront

                                     else
                                        RenderPipeline.CullBack
                                    )
                                )
                                [ slottedDraw ]
                        )
                        scene.decals
                    ++ [ RenderPass.setBindGroupWithOffsets 0 opaqueBindGroup [ scene.slot * Types.sceneSlotSize ] ]

        -- With screen space reflections, the opaque pass has them in bind
        -- group 0 in place of the back faces of transmissive objects (see
        -- `withScreenReflections` in the shaders), and nothing there for
        -- points, sprites, text and lines
        opaqueBindGroup =
            if effects.screenSpaceReflections then
                sceneBindGroupWith reflectionsTexture

            else
                sceneBindGroup

        hasDecals =
            List.any (\scene -> not (List.isEmpty scene.decals)) slotted.scenes

        -- opaque meshes, then points, sprites, text and lines (views have no
        -- decals)
        opaqueDraws givenMultisampled scene =
            drawsWith givenMultisampled DrawNormally CullPerMesh scene.opaqueMeshes

        pointDraws =
            pointDrawsWith multisampled

        pointDrawsWith givenMultisampled scene =
            (if effects.screenSpaceReflections && not (List.isEmpty scene.points) then
                [ RenderPass.setBindGroupWithOffsets 0 (sceneBindGroupWith noReflectionsTexture) [ scene.slot * Types.sceneSlotSize ] ]

             else
                []
            )
                ++ pointDrawCommands givenMultisampled scene

        pointDrawCommands givenMultisampled scene =
            List.concatMap
                (\slottedDraw ->
                    if slottedDraw.placed.draw.overlay then
                        drawsWith givenMultisampled DrawOnTop CullPerMesh [ slottedDraw ]

                    else if slottedDraw.placed.draw.vertexKind == PointVertex then
                        drawsWith givenMultisampled DrawNormally CullPerMesh [ slottedDraw ]

                    else
                        drawsWith givenMultisampled DrawLate CullPerMesh [ slottedDraw ]
                )
                scene.points

        -- The views of mirrors, portals and `renderToTexture`, after the
        -- shadow maps (theirs too) and before everything else: opaque
        -- objects, points and the skybox, then transparent objects like the
        -- scene's. A view rendered into a texture is then gamma corrected
        -- into it (its scene was tone mapped as it was rendered), and its mip
        -- levels filled. Views don't have transmissive objects, water, fog,
        -- clouds, particles or the effects.
        viewCommands =
            List.filter (\scene -> scene.index >= mainCount) allSlotted.scenes
                |> List.concatMap
                    (\scene ->
                        case Array.get (scene.index - mainCount) views of
                            Just view ->
                                renderView (scene.index - mainCount) view scene

                            Nothing ->
                                []
                    )

        renderView index view scene =
            let
                -- (the faces of reflection probes are blurred anyway)
                viewMultisampled =
                    case view.output of
                        ProbeOutput _ _ ->
                            False

                        _ ->
                            multisampled

                target name format sampleCount =
                    viewTarget index view name format [ Texture.TextureBinding ] sampleCount

                multisampledTarget name format =
                    if viewMultisampled then
                        Just (viewTarget index view (name ++ " (multisampled)") format [] Texture.Samples4)

                    else
                        Nothing

                hdr =
                    viewHdr index view

                toneMapWeight =
                    viewToneMapWeight index view

                depth =
                    viewTarget index
                        view
                        "depth"
                        context.depthFormat
                        []
                        (if viewMultisampled then
                            Texture.Samples4

                         else
                            Texture.Samples1
                        )

                depthAttachment depthMode =
                    Just { view = viewOf depth, depth = depthMode, stencil = RenderPass.Unused }

                ( viewClearColor, viewSkybox ) =
                    viewBackground view

                viewSkyboxCommands =
                    case ( viewSkybox, lookupPipeline context viewMultisampled SkyboxPipeline ) of
                        ( Just environment, Just pipeline ) ->
                            if viewSkyboxSlot index < Types.maxSceneSlots then
                                [ RenderPass.setPipeline pipeline
                                , RenderPass.setBindGroupWithOffsets 0 sceneBindGroup [ viewSkyboxSlot index * Types.sceneSlotSize ]
                                , RenderPass.setBindGroup 3 (EnvironmentMap.environmentBindGroup context.environment (Just environment))
                                , RenderPass.draw { vertexCount = 3, instanceCount = 1, firstVertex = 0, firstInstance = 0 }
                                ]

                            else
                                []

                        _ ->
                            []

                opaqueViewPass =
                    Command.renderPass
                        { label = "elm-3d-scene view"
                        , colorAttachments =
                            [ colorAttachment hdr (multisampledTarget "hdr" hdrFormat) (RenderPass.Clear viewClearColor) False
                            , colorAttachment toneMapWeight (multisampledTarget "tone map weight" toneMapWeightFormat) (RenderPass.Clear { r = 0, g = 0, b = 0, a = 0 }) False
                            ]
                        , depthStencilAttachment = depthAttachment (RenderPass.ReadWrite { load = RenderPass.Clear 0, store = RenderPass.Store })
                        , occlusionQuerySet = Nothing
                        , timestampWrites = Nothing
                        }
                        (startPass (viewSkyboxCommands ++ sceneCommands context sceneBindGroup viewMultisampled scene (opaqueDraws viewMultisampled scene ++ pointDrawsWith viewMultisampled scene)))

                transparentViewPasses =
                    if List.isEmpty scene.transparentMeshes then
                        []

                    else
                        let
                            accumulated =
                                target "accumulated" accumulatedFormat Texture.Samples1

                            revealage =
                                target "revealage" revealageFormat Texture.Samples1

                            accumulatedToneMapWeight =
                                target "accumulated tone map weight" accumulatedToneMapWeightFormat Texture.Samples1
                        in
                        [ Command.renderPass
                            { label = "elm-3d-scene view transparent objects"
                            , colorAttachments =
                                [ colorAttachment accumulated (multisampledTarget "accumulated" accumulatedFormat) (RenderPass.Clear { r = 0, g = 0, b = 0, a = 0 }) False
                                , colorAttachment revealage (multisampledTarget "revealage" revealageFormat) (RenderPass.Clear { r = 1, g = 1, b = 1, a = 1 }) False
                                , colorAttachment accumulatedToneMapWeight (multisampledTarget "accumulated tone map weight" accumulatedToneMapWeightFormat) (RenderPass.Clear { r = 0, g = 0, b = 0, a = 0 }) False
                                ]
                            , depthStencilAttachment = depthAttachment RenderPass.ReadOnly
                            , occlusionQuerySet = Nothing
                            , timestampWrites = Nothing
                            }
                            (startPass
                                (sceneCommands context sceneBindGroup viewMultisampled scene <|
                                    drawsWith viewMultisampled Accumulate (ForceCull RenderPipeline.CullNone) scene.transparentMeshes
                                )
                            )
                        , Command.renderPass
                            { label = "elm-3d-scene view transparency compositing"
                            , colorAttachments =
                                [ colorAttachment hdr Nothing RenderPass.Load False
                                , colorAttachment toneMapWeight Nothing RenderPass.Load False
                                ]
                            , depthStencilAttachment = Nothing
                            , occlusionQuerySet = Nothing
                            , timestampWrites = Nothing
                            }
                            [ RenderPass.setPipeline effectsResources.compositePipeline
                            , RenderPass.setBindGroup 0
                                (autoBindGroup "elm-3d-scene view transparency compositing"
                                    effectsResources.compositePipeline
                                    [ textureEntry 10 accumulated
                                    , textureEntry 11 revealage
                                    , textureEntry 12 accumulatedToneMapWeight
                                    ]
                                )
                            , RenderPass.draw { vertexCount = 3, instanceCount = 1, firstVertex = 0, firstInstance = 0 }
                            ]
                        ]

                outputPasses =
                    case view.output of
                        ScreenOutput _ ->
                            []

                        ProbeOutput probeIndex face ->
                            Command.copyTextureToTexture
                                { source = Command.textureLocation hdr
                                , destination =
                                    let
                                        location =
                                            Command.textureLocation (probeCaptureTexture ())
                                    in
                                    { location | origin = { x = 0, y = 0, z = 6 * probeIndex + face } }
                                , size = { width = Types.reflectionProbeSize, height = Types.reflectionProbeSize, depthOrArrayLayers = 1 }
                                }
                                :: (if face == 5 then
                                        -- the last face
                                        EnvironmentMap.filterProbe context.environment
                                            { capture = probeCaptureTexture ()
                                            , source = probeSourceTexture ()
                                            , probes = probeMapsTexture ()
                                            , index = probeIndex
                                            , size = Types.reflectionProbeSize
                                            }

                                    else
                                        []
                                   )

                        TextureOutput renderTarget _ ->
                            [ Command.writeBuffer { buffer = context.postBuffer, offset = viewPostOffset, data = Encode.encode (padding postUniformSize) }
                            , Command.renderPass
                                { label = "elm-3d-scene view gamma correction"
                                , colorAttachments =
                                    [ { view = Texture.view { defaultViewInfo | mipLevelCount = Just 1 } renderTarget.texture
                                      , resolveTarget = Nothing
                                      , depthSlice = Nothing
                                      , load = RenderPass.Clear { r = 0, g = 0, b = 0, a = 0 }
                                      , store = RenderPass.Store
                                      }
                                    ]
                                , depthStencilAttachment = Nothing
                                , occlusionQuerySet = Nothing
                                , timestampWrites = Nothing
                                }
                                [ RenderPass.setPipeline context.postPipeline
                                , RenderPass.setBindGroup 0
                                    (BindGroup.lazy context.device
                                        { label = "elm-3d-scene view gamma correction"
                                        , layout = context.postLayout
                                        , entries =
                                            [ { binding = 0, resource = BindGroup.bufferRange { buffer = context.postBuffer, offset = viewPostOffset, size = Just postUniformSize } }
                                            , textureEntry 1 hdr
                                            , textureEntry 2 toneMapWeight
                                            , textureEntry 3 noBloomTexture
                                            , samplerEntry
                                            , { binding = 5, resource = BindGroup.bufferRange { buffer = effectsResources.exposureBuffer, offset = 0, size = Nothing } }
                                            ]
                                        }
                                    )
                                , RenderPass.draw { vertexCount = 3, instanceCount = 1, firstVertex = 0, firstInstance = 0 }
                                ]
                            , Command.generateMipmaps renderTarget.texture
                            ]
            in
            opaqueViewPass :: transparentViewPasses ++ outputPasses

        -- REFLECTION PROBES (see `reflectionProbe`): their faces are
        -- rendered as views, copied into `probeCaptureTexture` (six layers
        -- each), and filtered (see `EnvironmentMap.filterProbe`) through
        -- `probeSourceTexture` into their layers of `probeMapsTexture`, which
        -- the scenes sample
        reflectionProbes =
            List.take Types.maxReflectionProbes (List.concatMap .reflectionProbes scenes)

        probeTarget name layers usage mipmaps =
            targetTexture
                { label = "elm-3d-scene reflection probe " ++ name
                , format = hdrFormat
                , sampleCount = Texture.Samples1
                , usage = usage
                , size = Just { width = Types.reflectionProbeSize, height = Types.reflectionProbeSize, depthOrArrayLayers = layers }
                , mipmaps = mipmaps
                }

        probeCaptureTexture () =
            probeTarget "views" (6 * Types.maxReflectionProbes) [ Texture.TextureBinding, Texture.CopyDestination ] False

        probeSourceTexture () =
            probeTarget "source" 6 [ Texture.TextureBinding, Texture.StorageBinding ] True

        probeMapsTexture () =
            probeTarget "maps" (6 * Types.maxReflectionProbes) [ Texture.TextureBinding, Texture.StorageBinding ] True

        reflectionProbeEntries =
            case context.reflectionProbes of
                Just probeResources ->
                    [ { binding = 14
                      , resource =
                            BindGroup.textureView
                                (if List.isEmpty reflectionProbes then
                                    probeResources.placeholder

                                 else
                                    Texture.view { defaultViewInfo | dimension = Just Texture.ViewCubeArray } (probeMapsTexture ())
                                )
                      }
                    , { binding = 15, resource = BindGroup.bufferRange { buffer = probeResources.buffer, offset = 0, size = Nothing } }
                    ]

                Nothing ->
                    []

        reflectionProbeCommands =
            case ( context.reflectionProbes, reflectionProbes ) of
                ( Just probeResources, _ :: _ ) ->
                    [ Command.writeBuffer
                        { buffer = probeResources.buffer
                        , offset = 0
                        , data =
                            Encode.encode
                                (Encode.sequence
                                    (List.map encodeReflectionProbe reflectionProbes
                                        ++ List.repeat (Types.maxReflectionProbes - List.length reflectionProbes) (padding Types.reflectionProbeUniformSize)
                                    )
                                )
                        }
                    ]

                _ ->
                    []

        -- (never drawn into, so black)
        noBloomTexture =
            targetTexture
                { label = "elm-3d-scene no bloom"
                , format = hdrFormat
                , sampleCount = Texture.Samples1
                , usage = [ Texture.TextureBinding ]
                , size = Just { width = 1, height = 1, depthOrArrayLayers = 1 }
                , mipmaps = False
                }

        -- The background of transmissive objects: the opaque
        -- objects, with their depth in alpha (see
        -- `fsTransmissionCopy`)
        transmissionCopyPipeline =
            if multisampled then
                effectsResources.transmissionCopyMultisampledPipeline

            else
                effectsResources.transmissionCopyPipeline

        transmissionCommands =
            if hasTransmissive || hasWater then
                (if hasTransmissive then
                    [ backFacePass ]

                 else
                    []
                )
                    ++ [ fullScreenPass "elm-3d-scene transmission background"
                            (Texture.view { defaultViewInfo | mipLevelCount = Just 1 } transmissionTexture)
                            (RenderPass.Clear { r = 0, g = 0, b = 0, a = 0 })
                            transmissionCopyPipeline
                            [ textureEntry 1 hdrTexture
                            , if multisampled then
                                textureEntry 18 depthTexture

                              else
                                textureEntry 17 depthTexture
                            ]
                       , Command.generateMipmaps transmissionTexture
                       , scenePass "elm-3d-scene transmissive objects and water"
                            (\_ -> RenderPass.Load)
                            RenderPass.Load
                            (hasParticles || hasFog || hasClouds)
                            (List.concatMap
                                (\scene ->
                                    sceneCommands context sceneBindGroup multisampled scene <|
                                        waterDrawCommands scene
                                            ++ draws DrawNormally CullPerMesh scene.transmissiveMeshes
                                )
                                slotted.scenes
                            )
                       ]

            else
                []

        -- the view depth of the nearest back faces of transmissive objects,
        -- for how thick they are (the pass binds another texture in place of
        -- the one it renders into)
        backFacePass =
            Command.renderPass
                { label = "elm-3d-scene transmissive back faces"
                , colorAttachments =
                    [ { view = viewOf backFaceTexture, resolveTarget = Nothing, depthSlice = Nothing, load = RenderPass.Clear { r = 0, g = 0, b = 0, a = 0 }, store = RenderPass.Store } ]
                , depthStencilAttachment =
                    Just
                        { view = viewOf backFaceDepthTexture
                        , depth = RenderPass.ReadWrite { load = RenderPass.Clear 0, store = RenderPass.Discard }
                        , stencil = RenderPass.Unused
                        }
                , occlusionQuerySet = Nothing
                , timestampWrites = Nothing
                }
                (startPass
                    (List.concatMap
                        (\scene ->
                            sceneCommands context (sceneBindGroupWith geometryTexture) False scene <|
                                List.concatMap (drawCommands context False Prepass (ForceCull RenderPipeline.CullFront)) scene.transmissiveMeshes
                        )
                        slotted.scenes
                    )
                )

        -- WATER
        hasWater =
            List.any .hasWater slotted.scenes

        waterResources =
            context.water

        waterScenes =
            List.filter .hasWater slotted.scenes

        waterSkyTexture =
            targetTexture targets.waterSky

        waterSkyHistoryTexture =
            targetTexture targets.waterSkyHistory

        waterGroup =
            explicitBindGroup "elm-3d-scene water"
                waterResources.layout
                [ { binding = 74, resource = BindGroup.textureView (arrayView waterResources.displacement) }
                , { binding = 75, resource = BindGroup.textureView (arrayView waterResources.slopes) }
                , { binding = 76, resource = BindGroup.sampler waterResources.sampler }
                , textureEntry 77 waterSkyTexture
                ]

        -- rings of cells, two triangles each (see `waterPoint`)
        waterVertexCount =
            128 * 256 * 6

        waterDrawCommands scene =
            if scene.hasWater then
                [ RenderPass.setPipeline
                    (if multisampled then
                        waterResources.multisampledPipeline

                     else
                        waterResources.pipeline
                    )
                , RenderPass.setBindGroupWithOffsets 1 context.drawBindGroup [ 0 ]
                , RenderPass.setBindGroup 2 waterGroup
                , RenderPass.draw { vertexCount = waterVertexCount, instanceCount = 1, firstVertex = 0, firstInstance = 0 }
                ]

            else
                []

        waterMotionCommands scene =
            if scene.hasWater then
                [ RenderPass.setPipeline waterResources.motionPipeline
                , RenderPass.setBindGroupWithOffsets 0 sceneBindGroup [ scene.slot * Types.sceneSlotSize ]
                , RenderPass.setBindGroupWithOffsets 1 motionGroup [ 0, 0 ]
                , RenderPass.setBindGroup 2 waterGroup
                , RenderPass.draw { vertexCount = waterVertexCount, instanceCount = 1, firstVertex = 0, firstInstance = 0 }
                ]

            else
                []

        -- the waves of the first scene with water: their spectrum at this
        -- time, transformed along rows and then columns, then turned into
        -- displacements and slopes, with their mip levels
        waterWaveCommands =
            case waterScenes of
                scene :: _ ->
                    let
                        firstLevel texture =
                            BindGroup.textureView (Texture.view { defaultViewInfo | dimension = Just Texture.View2DArray, mipLevelCount = Just 1 } texture)

                        waveGroup input output =
                            explicitBindGroup "elm-3d-scene water waves"
                                waterResources.waveLayout
                                [ -- the scene's `water`
                                  { binding = 0, resource = BindGroup.bufferRange { buffer = context.sceneBuffer, offset = 768, size = Just 96 } }
                                , { binding = 1, resource = firstLevel input }
                                , { binding = 2, resource = firstLevel output }
                                , { binding = 3, resource = firstLevel waterResources.displacement }
                                , { binding = 4, resource = firstLevel waterResources.slopes }
                                ]

                        sceneOffset =
                            [ scene.slot * Types.sceneSlotSize ]

                        intoSpectrum =
                            waveGroup waterResources.transformed waterResources.spectrum

                        intoTransformed =
                            waveGroup waterResources.spectrum waterResources.transformed
                    in
                    [ Command.computePass { label = "elm-3d-scene water waves", timestampWrites = Nothing }
                        [ ComputePass.setPipeline waterResources.spectrumPipeline
                        , ComputePass.setBindGroupWithOffsets 0 intoSpectrum sceneOffset
                        , ComputePass.dispatch { x = 32, y = 32, z = 3 }
                        , ComputePass.setPipeline waterResources.rowsPipeline
                        , ComputePass.setBindGroupWithOffsets 0 intoTransformed sceneOffset
                        , ComputePass.dispatch { x = 1, y = 256, z = 3 }
                        , ComputePass.setPipeline waterResources.columnsPipeline
                        , ComputePass.setBindGroupWithOffsets 0 intoSpectrum sceneOffset
                        , ComputePass.dispatch { x = 1, y = 256, z = 3 }
                        , ComputePass.setPipeline waterResources.assemblePipeline
                        , ComputePass.setBindGroupWithOffsets 0 intoTransformed sceneOffset
                        , ComputePass.dispatch { x = 32, y = 32, z = 3 }
                        ]
                    , Command.generateMipmaps waterResources.displacement
                    , Command.generateMipmaps waterResources.slopes
                    ]

                [] ->
                    []

        -- the clouds seen in reflections, from the first scene with water and
        -- clouds
        waterSkyCommands =
            case List.filter .hasClouds waterScenes of
                scene :: _ ->
                    [ Command.computePass { label = "elm-3d-scene clouds reflected on water", timestampWrites = Nothing }
                        [ ComputePass.setPipeline cloudResources.waterSkyPipeline
                        , ComputePass.setBindGroupWithOffsets 0 sceneBindGroup [ scene.slot * Types.sceneSlotSize ]
                        , ComputePass.setBindGroup 1
                            (explicitBindGroup "elm-3d-scene clouds reflected on water"
                                cloudResources.marchLayout
                                [ textureEntry 50 cloudResources.shapeNoise
                                , textureEntry 51 cloudResources.detailNoise
                                , textureEntry 52 cloudResources.weather
                                , { binding = 53, resource = BindGroup.sampler cloudResources.noiseSampler }
                                , { binding = 54, resource = BindGroup.textureView (Texture.view { defaultViewInfo | mipLevelCount = Just 1 } waterSkyTexture) }
                                , textureEntry 55 cloudDistanceTexture
                                , textureEntry 56 waterSkyHistoryTexture
                                , textureEntry 57 cloudDistanceHistoryTexture
                                , { binding = 58, resource = BindGroup.bufferRange { buffer = cloudResources.history, offset = 0, size = Nothing } }
                                , { binding = 59, resource = BindGroup.sampler fogResources.sampler }
                                ]
                            )
                        , ComputePass.setBindGroup 2 fogResources.empty
                        , ComputePass.setBindGroup 3 (EnvironmentMap.environmentBindGroup context.environment scene.environment)
                        , ComputePass.dispatch { x = 128 // 8, y = 128 // 8, z = 1 }
                        ]
                    , Command.copyTextureToTexture
                        { source = Command.textureLocation waterSkyTexture
                        , destination = Command.textureLocation waterSkyHistoryTexture
                        , size = { width = 128, height = 128, depthOrArrayLayers = 1 }
                        }

                    -- blurred for rough water
                    , Command.generateMipmaps waterSkyTexture
                    ]

                [] ->
                    []

        -- Fog over the opaque and transmissive objects and the background,
        -- once per scene with fog, after lighting the froxels with its lights
        -- for volumetric light
        hasFog =
            List.any .hasFog slotted.scenes

        arrayView texture =
            Texture.view { defaultViewInfo | dimension = Just Texture.View2DArray } texture

        fogResources =
            context.fog

        fogScenes =
            List.filter .hasFog slotted.scenes

        -- temporal smoothing keeps one history, so only with a single scene
        -- with fog
        fogTemporal =
            List.length fogScenes == 1

        fogCommands =
            List.concatMap fogSceneCommands fogScenes

        fogSceneCommands scene =
            let
                sceneOffset =
                    [ scene.slot * Types.sceneSlotSize ]

                environmentGroup =
                    EnvironmentMap.environmentBindGroup context.environment scene.environment

                froxelWidth =
                    Texture.width froxelTexture

                froxelHeight =
                    Texture.height froxelTexture

                ( fogPipeline, fogGroup ) =
                    if multisampled then
                        ( fogResources.multisampledPipeline
                        , explicitBindGroup "elm-3d-scene fog"
                            fogResources.multisampledLayout
                            [ textureEntry 41 depthTexture
                            , { binding = 42, resource = BindGroup.textureView (arrayView froxelTexture) }
                            , { binding = 43, resource = BindGroup.sampler fogResources.sampler }
                            ]
                        )

                    else
                        ( fogResources.pipeline
                        , explicitBindGroup "elm-3d-scene fog"
                            fogResources.layout
                            [ textureEntry 40 depthTexture
                            , { binding = 42, resource = BindGroup.textureView (arrayView froxelTexture) }
                            , { binding = 43, resource = BindGroup.sampler fogResources.sampler }
                            ]
                        )
            in
            (case effects.volumetricLight of
                Just volumetric ->
                    let
                        scatterGroup =
                            explicitBindGroup "elm-3d-scene froxel scattering"
                                fogResources.scatterLayout
                                [ { binding = 43, resource = BindGroup.sampler fogResources.sampler }
                                , { binding = 44, resource = BindGroup.textureView (arrayView froxelScatterTexture) }
                                , { binding = 47, resource = BindGroup.bufferRange { buffer = fogResources.history, offset = 0, size = Nothing } }
                                , { binding = 48, resource = BindGroup.textureView (arrayView froxelHistoryTexture) }
                                ]

                        wholeFroxels =
                            { width = froxelWidth, height = froxelHeight, depthOrArrayLayers = volumetric.slices }
                    in
                    [ Command.computePass { label = "elm-3d-scene volumetric light", timestampWrites = Nothing }
                        ([ ComputePass.setPipeline
                            (if fogTemporal then
                                fogResources.scatterPipeline

                             else
                                fogResources.scatterWithoutHistoryPipeline
                            )
                         , ComputePass.setBindGroupWithOffsets 0 sceneBindGroup sceneOffset
                         , ComputePass.setBindGroup 1 scatterGroup
                         , ComputePass.setBindGroup 2 fogResources.empty
                         , ComputePass.setBindGroup 3 environmentGroup
                         , ComputePass.dispatch { x = (froxelWidth + 7) // 8, y = (froxelHeight + 7) // 8, z = volumetric.slices }
                         ]
                            ++ (if fogTemporal then
                                    [ ComputePass.setPipeline fogResources.rememberPipeline
                                    , ComputePass.dispatch { x = 1, y = 1, z = 1 }
                                    ]

                                else
                                    []
                               )
                            ++ [ ComputePass.setPipeline fogResources.integratePipeline
                               , ComputePass.setBindGroupWithOffsets 0 sceneBindGroup sceneOffset
                               , ComputePass.setBindGroup 1
                                    (explicitBindGroup "elm-3d-scene froxel integration"
                                        fogResources.integrateLayout
                                        [ { binding = 45, resource = BindGroup.textureView (arrayView froxelScatterTexture) }
                                        , { binding = 46, resource = BindGroup.textureView (arrayView froxelTexture) }
                                        ]
                                    )
                               , ComputePass.dispatch { x = (froxelWidth + 7) // 8, y = (froxelHeight + 7) // 8, z = 1 }
                               ]
                        )
                    ]
                        ++ (if fogTemporal then
                                [ Command.copyTextureToTexture
                                    { source = Command.textureLocation froxelScatterTexture
                                    , destination = Command.textureLocation froxelHistoryTexture
                                    , size = wholeFroxels
                                    }
                                ]

                            else
                                []
                           )

                Nothing ->
                    []
            )
                ++ [ Command.renderPass
                        { label = "elm-3d-scene fog"
                        , colorAttachments =
                            [ colorAttachment hdrTexture multisampledHdr RenderPass.Load True
                            , colorAttachment toneMapWeightTexture multisampledToneMapWeight RenderPass.Load True
                            ]
                        , depthStencilAttachment = Nothing
                        , occlusionQuerySet = Nothing
                        , timestampWrites = Nothing
                        }
                        [ RenderPass.setPipeline fogPipeline
                        , RenderPass.setBindGroupWithOffsets 0 sceneBindGroup sceneOffset
                        , RenderPass.setBindGroup 1 fogGroup
                        , RenderPass.setBindGroup 2 fogResources.empty
                        , RenderPass.setBindGroup 3 environmentGroup
                        , RenderPass.draw { vertexCount = 3, instanceCount = 1, firstVertex = 0, firstInstance = 0 }
                        ]
                   ]

        -- Clouds over the background and what's further away, once per scene
        -- with clouds, after marching them at half resolution
        hasClouds =
            List.any .hasClouds slotted.scenes

        -- the first scene with global illumination (see `GLOBAL
        -- ILLUMINATION` in the shaders): advance its frame and empty the
        -- voxels, draw its opaque meshes into them along each axis, light
        -- them, trace the rays of the probes, update the probes and keep
        -- them for the main passes
        globalIlluminationCommands =
            case ( context.globalIllumination, List.filterMap (\scene -> Maybe.map (Tuple.pair scene) scene.globalIllumination) slotted.scenes ) of
                ( Just giResources, ( giScene, gi ) :: _ ) ->
                    let
                        layout =
                            gi.layout

                        voxels =
                            layout.voxels

                        probeCount =
                            layout.probes.x * layout.probes.y * layout.probes.z

                        atlasTexture =
                            targetTexture targets.giAtlas

                        arrayEntry binding texture =
                            { binding = binding, resource = BindGroup.textureView (arrayView texture) }

                        stateEntry binding =
                            { binding = binding, resource = BindGroup.bufferRange { buffer = giResources.state, offset = 0, size = Nothing } }

                        albedoTexture =
                            targetTexture targets.giAlbedo

                        normalTexture =
                            targetTexture targets.giNormal

                        emissionTexture =
                            targetTexture targets.giEmission

                        radianceTexture =
                            targetTexture targets.giRadiance

                        raysTexture =
                            targetTexture targets.giRays

                        voxelGroup =
                            explicitBindGroup "elm-3d-scene voxels"
                                giResources.voxelLayout
                                [ arrayEntry 90 albedoTexture
                                , arrayEntry 91 normalTexture
                                , arrayEntry 92 emissionTexture
                                , stateEntry 93
                                ]

                        injectGroup =
                            explicitBindGroup "elm-3d-scene lighting voxels"
                                giResources.injectLayout
                                [ arrayEntry 80 albedoTexture
                                , arrayEntry 81 normalTexture
                                , arrayEntry 82 emissionTexture
                                , arrayEntry 83 radianceTexture
                                , stateEntry 88
                                ]

                        traceGroup =
                            explicitBindGroup "elm-3d-scene tracing probe rays"
                                giResources.traceLayout
                                [ arrayEntry 81 normalTexture
                                , arrayEntry 84 radianceTexture
                                , textureEntry 85 raysTexture
                                , stateEntry 88
                                ]

                        updateGroup =
                            explicitBindGroup "elm-3d-scene updating probes"
                                giResources.updateLayout
                                [ textureEntry 86 raysTexture
                                , arrayEntry 87 atlasTexture
                                , stateEntry 88
                                ]

                        sceneOffset =
                            [ giScene.slot * Types.sceneSlotSize ]

                        environmentGroup =
                            EnvironmentMap.environmentBindGroup context.environment giScene.environment

                        voxelDispatch =
                            ComputePass.dispatch { x = (voxels.x + 3) // 4, y = (voxels.y + 3) // 4, z = (voxels.z + 3) // 4 }

                        voxelPass axis =
                            let
                                ( width, height ) =
                                    voxelViewport layout axis
                            in
                            Command.renderPass
                                { label = "elm-3d-scene voxels"
                                , colorAttachments = []
                                , depthStencilAttachment =
                                    Just
                                        { view = viewOf (targetTexture targets.giVoxelDepth)
                                        , depth = RenderPass.ReadWrite { load = RenderPass.Clear 0, store = RenderPass.Discard }
                                        , stencil = RenderPass.Unused
                                        }
                                , occlusionQuerySet = Nothing
                                , timestampWrites = Nothing
                                }
                                (RenderPass.setViewport { x = 0, y = 0, width = toFloat width, height = toFloat height, minDepth = 0, maxDepth = 1 }
                                    :: RenderPass.setBindGroupWithOffsets 0 sceneBindGroup [ (gi.voxelSlot + axis) * Types.sceneSlotSize ]
                                    :: RenderPass.setBindGroup 3 voxelGroup
                                    :: List.concatMap (drawCommands context False VoxelPass (ForceCull RenderPipeline.CullNone)) giScene.opaqueMeshes
                                )
                    in
                    Command.computePass { label = "elm-3d-scene global illumination frame", timestampWrites = Nothing }
                        [ ComputePass.setPipeline giResources.advancePipeline
                        , ComputePass.setBindGroupWithOffsets 0 sceneBindGroup sceneOffset
                        , ComputePass.setBindGroup 1 injectGroup
                        , ComputePass.setBindGroup 2 giResources.empty
                        , ComputePass.setBindGroup 3 environmentGroup
                        , ComputePass.dispatch { x = 1, y = 1, z = 1 }
                        , ComputePass.setPipeline giResources.clearPipeline
                        , ComputePass.setBindGroup 1 giResources.empty
                        , ComputePass.setBindGroup 3 voxelGroup
                        , voxelDispatch
                        ]
                        :: List.map voxelPass [ 0, 1, 2 ]
                        ++ [ Command.computePass { label = "elm-3d-scene global illumination", timestampWrites = Nothing }
                                [ ComputePass.setPipeline giResources.injectPipeline
                                , ComputePass.setBindGroupWithOffsets 0 sceneBindGroup sceneOffset
                                , ComputePass.setBindGroup 1 injectGroup
                                , ComputePass.setBindGroup 2 giResources.empty
                                , ComputePass.setBindGroup 3 environmentGroup
                                , voxelDispatch
                                , ComputePass.setPipeline giResources.tracePipeline
                                , ComputePass.setBindGroup 1 traceGroup
                                , ComputePass.dispatch { x = (layout.rays + 63) // 64, y = probeCount, z = 1 }
                                , ComputePass.setPipeline giResources.updatePipeline
                                , ComputePass.setBindGroup 1 updateGroup
                                , ComputePass.dispatch { x = probeCount, y = 1, z = 1 }
                                ]
                           , Command.copyTextureToTexture
                                { source = Command.textureLocation atlasTexture
                                , destination = Command.textureLocation giHistoryTexture
                                , size = { width = Texture.width atlasTexture, height = Texture.height atlasTexture, depthOrArrayLayers = 2 }
                                }
                           ]

                _ ->
                    []

        cloudResources =
            context.clouds

        cloudScenes =
            List.filter .hasClouds slotted.scenes

        -- blending in the previous frame keeps one history, so only with a
        -- single scene with clouds
        cloudTemporal =
            List.length cloudScenes == 1

        cloudsTexture =
            targetTexture targets.clouds

        cloudDistanceTexture =
            targetTexture targets.cloudDistance

        cloudHistoryTexture =
            targetTexture targets.cloudHistory

        cloudDistanceHistoryTexture =
            targetTexture targets.cloudDistanceHistory

        cloudCommands =
            List.concatMap cloudSceneCommands cloudScenes

        -- the shadows of the first scene with clouds
        cloudShadowCommands =
            case cloudScenes of
                scene :: _ ->
                    [ Command.computePass { label = "elm-3d-scene cloud shadows", timestampWrites = Nothing }
                        [ ComputePass.setPipeline cloudResources.shadowPipeline
                        , ComputePass.setBindGroupWithOffsets 0
                            (explicitBindGroup "elm-3d-scene cloud shadow scene uniforms"
                                cloudResources.shadowSceneLayout
                                [ { binding = 0, resource = BindGroup.bufferRange { buffer = context.sceneBuffer, offset = 0, size = Just sceneUniformSize } }
                                , { binding = 1, resource = BindGroup.bufferRange { buffer = context.lightBuffer, offset = 0, size = Nothing } }
                                ]
                            )
                            [ scene.slot * Types.sceneSlotSize ]
                        , ComputePass.setBindGroup 1
                            (explicitBindGroup "elm-3d-scene cloud shadows"
                                cloudResources.shadowLayout
                                [ textureEntry 50 cloudResources.shapeNoise
                                , textureEntry 51 cloudResources.detailNoise
                                , textureEntry 52 cloudResources.weather
                                , { binding = 53, resource = BindGroup.sampler cloudResources.noiseSampler }
                                , { binding = 64, resource = BindGroup.bufferRange { buffer = cloudResources.shadowBuffer, offset = 0, size = Nothing } }
                                ]
                            )
                        , ComputePass.dispatch { x = 512 // 8, y = 512 // 8, z = 1 }
                        ]
                    ]

                [] ->
                    []

        cloudSceneCommands scene =
            let
                sceneOffset =
                    [ scene.slot * Types.sceneSlotSize ]

                cloudWidth =
                    Texture.width cloudsTexture

                cloudHeight =
                    Texture.height cloudsTexture

                marchGroup =
                    explicitBindGroup "elm-3d-scene clouds"
                        cloudResources.marchLayout
                        [ textureEntry 50 cloudResources.shapeNoise
                        , textureEntry 51 cloudResources.detailNoise
                        , textureEntry 52 cloudResources.weather
                        , { binding = 53, resource = BindGroup.sampler cloudResources.noiseSampler }
                        , textureEntry 54 cloudsTexture
                        , textureEntry 55 cloudDistanceTexture
                        , textureEntry 56 cloudHistoryTexture
                        , textureEntry 57 cloudDistanceHistoryTexture
                        , { binding = 58, resource = BindGroup.bufferRange { buffer = cloudResources.history, offset = 0, size = Nothing } }
                        , { binding = 59, resource = BindGroup.sampler fogResources.sampler }
                        ]

                ( compositePipeline, compositeGroup ) =
                    if multisampled then
                        ( cloudResources.multisampledPipeline
                        , explicitBindGroup "elm-3d-scene clouds over the scene"
                            cloudResources.multisampledLayout
                            [ textureEntry 61 depthTexture
                            , { binding = 59, resource = BindGroup.sampler fogResources.sampler }
                            , textureEntry 62 cloudsTexture
                            , textureEntry 63 cloudDistanceTexture
                            , { binding = 42, resource = BindGroup.textureView (arrayView froxelTexture) }
                            , { binding = 43, resource = BindGroup.sampler fogResources.sampler }
                            ]
                        )

                    else
                        ( cloudResources.pipeline
                        , explicitBindGroup "elm-3d-scene clouds over the scene"
                            cloudResources.layout
                            [ textureEntry 60 depthTexture
                            , { binding = 59, resource = BindGroup.sampler fogResources.sampler }
                            , textureEntry 62 cloudsTexture
                            , textureEntry 63 cloudDistanceTexture
                            , { binding = 42, resource = BindGroup.textureView (arrayView froxelTexture) }
                            , { binding = 43, resource = BindGroup.sampler fogResources.sampler }
                            ]
                        )

                wholeClouds =
                    { width = cloudWidth, height = cloudHeight, depthOrArrayLayers = 1 }
            in
            [ Command.computePass { label = "elm-3d-scene clouds", timestampWrites = Nothing }
                ([ ComputePass.setPipeline
                    (if cloudTemporal then
                        cloudResources.marchPipeline

                     else
                        cloudResources.marchWithoutHistoryPipeline
                    )
                 , ComputePass.setBindGroupWithOffsets 0 sceneBindGroup sceneOffset
                 , ComputePass.setBindGroup 1 marchGroup
                 , ComputePass.setBindGroup 2 fogResources.empty
                 , ComputePass.setBindGroup 3 (EnvironmentMap.environmentBindGroup context.environment scene.environment)
                 , ComputePass.dispatch { x = (cloudWidth + 7) // 8, y = (cloudHeight + 7) // 8, z = 1 }
                 ]
                    ++ (if cloudTemporal then
                            [ ComputePass.setPipeline cloudResources.rememberPipeline
                            , ComputePass.dispatch { x = 1, y = 1, z = 1 }
                            ]

                        else
                            []
                       )
                )
            ]
                ++ (if cloudTemporal then
                        [ Command.copyTextureToTexture
                            { source = Command.textureLocation cloudsTexture
                            , destination = Command.textureLocation cloudHistoryTexture
                            , size = wholeClouds
                            }
                        , Command.copyTextureToTexture
                            { source = Command.textureLocation cloudDistanceTexture
                            , destination = Command.textureLocation cloudDistanceHistoryTexture
                            , size = wholeClouds
                            }
                        ]

                    else
                        []
                   )
                ++ [ Command.renderPass
                        { label = "elm-3d-scene clouds over the scene"
                        , colorAttachments =
                            [ colorAttachment hdrTexture multisampledHdr RenderPass.Load True
                            , colorAttachment toneMapWeightTexture multisampledToneMapWeight RenderPass.Load True
                            ]
                        , depthStencilAttachment = Nothing
                        , occlusionQuerySet = Nothing
                        , timestampWrites = Nothing
                        }
                        [ RenderPass.setPipeline compositePipeline
                        , RenderPass.setBindGroupWithOffsets 0 sceneBindGroup sceneOffset
                        , RenderPass.setBindGroup 1 compositeGroup
                        , RenderPass.setBindGroup 2 fogResources.empty
                        , RenderPass.setBindGroup 3 (EnvironmentMap.environmentBindGroup context.environment scene.environment)
                        , RenderPass.draw { vertexCount = 3, instanceCount = 1, firstVertex = 0, firstInstance = 0 }
                        ]
                   ]

        transparentPass =
            Command.renderPass
                { label = "elm-3d-scene transparent objects"
                , colorAttachments =
                    [ colorAttachment accumulatedTexture multisampledTransparency.accumulated (RenderPass.Clear { r = 0, g = 0, b = 0, a = 0 }) False
                    , colorAttachment revealageTexture multisampledTransparency.revealage (RenderPass.Clear { r = 1, g = 1, b = 1, a = 1 }) False
                    , colorAttachment accumulatedToneMapWeightTexture multisampledTransparency.accumulatedToneMapWeight (RenderPass.Clear { r = 0, g = 0, b = 0, a = 0 }) False
                    ]
                , depthStencilAttachment =
                    Just
                        { view = viewOf depthTexture
                        , depth = RenderPass.ReadOnly
                        , stencil = RenderPass.Unused
                        }
                , occlusionQuerySet = Nothing
                , timestampWrites = Nothing
                }
                (startPass
                    (List.concatMap
                        (\scene ->
                            sceneCommands context sceneBindGroup multisampled scene <|
                                draws Accumulate (ForceCull RenderPipeline.CullNone) scene.transparentMeshes
                        )
                        slotted.scenes
                    )
                )

        transparencyCommands =
            if hasTransparent then
                [ transparentPass
                , Command.renderPass
                    { label = "elm-3d-scene transparency compositing"
                    , colorAttachments =
                        [ colorAttachment hdrTexture Nothing RenderPass.Load False
                        , colorAttachment toneMapWeightTexture Nothing RenderPass.Load False
                        ]
                    , depthStencilAttachment = Nothing
                    , occlusionQuerySet = Nothing
                    , timestampWrites = Nothing
                    }
                    [ RenderPass.setPipeline effectsResources.compositePipeline
                    , RenderPass.setBindGroup 0
                        (autoBindGroup "elm-3d-scene transparency compositing"
                            effectsResources.compositePipeline
                            [ textureEntry 10 accumulatedTexture
                            , textureEntry 11 revealageTexture
                            , textureEntry 12 accumulatedToneMapWeightTexture
                            ]
                        )
                    , RenderPass.draw { vertexCount = 3, instanceCount = 1, firstVertex = 0, firstInstance = 0 }
                    ]
                ]

            else
                []

        ( toneMapType, toneMapParam ) =
            toneMappingParameters toneMapping

        postBindGroup =
            BindGroup.lazy context.device
                { label = "elm-3d-scene post-processing"
                , layout = context.postLayout
                , entries =
                    [ effectsEntry
                    , textureEntry 1 finalHdrTexture
                    , textureEntry 2 finalToneMapWeightTexture
                    , { binding = 3
                      , resource =
                            BindGroup.textureView
                                (if useBloom then
                                    bloomMip 1

                                 else
                                    viewOf bloomTexture
                                )
                      }
                    , samplerEntry
                    , { binding = 5, resource = BindGroup.bufferRange { buffer = effectsResources.exposureBuffer, offset = 0, size = Nothing } }
                    ]
                }

        projection =
            Maybe.withDefault { xScale = 1, yScale = 1, projectionType = 0 } (Maybe.map .projection (List.head scenes))

        referenceLuminance =
            Maybe.withDefault 1 (Maybe.map .referenceLuminance (List.head scenes))

        effectUniforms =
            let
                ( bloomStrength, levels ) =
                    if useBloom then
                        ( Maybe.withDefault 0 effects.bloom, bloomLevels )

                    else
                        ( 0, 1 )

                ambientOcclusionSettings =
                    Maybe.withDefault { radius = 1, strength = 1 } effects.ambientOcclusion
            in
            case effects.automaticExposure of
                Just automatic ->
                    [ f32 toneMapType
                    , f32 toneMapParam
                    , f32 bloomStrength
                    , f32 (toFloat levels)
                    , f32 1
                    , f32 referenceLuminance
                    , f32 automatic.minimum
                    , f32 automatic.maximum
                    , f32 automatic.compensation
                    , padding 12
                    , f32 ambientOcclusionSettings.radius
                    , f32 ambientOcclusionSettings.strength
                    , f32 projection.xScale
                    , f32 projection.yScale
                    , f32 projection.projectionType
                    , padding 12
                    , depthOfFieldUniforms
                    , motionUniforms
                    ]

                Nothing ->
                    [ f32 toneMapType
                    , f32 toneMapParam
                    , f32 bloomStrength
                    , f32 (toFloat levels)
                    , padding 32
                    , f32 ambientOcclusionSettings.radius
                    , f32 ambientOcclusionSettings.strength
                    , f32 projection.xScale
                    , f32 projection.yScale
                    , f32 projection.projectionType
                    , padding 12
                    , depthOfFieldUniforms
                    , motionUniforms
                    ]

        motionUniforms =
            Encode.sequence [ f32 (Maybe.withDefault 0 effects.motionBlur), padding 12 ]

        depthOfFieldUniforms =
            case effects.depthOfField of
                Just settings ->
                    Encode.sequence [ f32 settings.focusDistance, f32 settings.focusRange, f32 settings.blur, f32 1 ]

                Nothing ->
                    padding 16

        writeBuffer buffer encoders =
            if List.isEmpty encoders then
                []

            else
                [ Command.writeBuffer { buffer = buffer, offset = 0, data = Encode.encode (Encode.sequence encoders) } ]
    in
    List.concat
        [ computeCommands scenes
        , writeBuffer context.sceneBuffer (Maybe.withDefault [] (Maybe.map List.singleton skyboxUniforms) ++ slotted.sceneUniforms ++ viewSkyboxUniforms)
        , writeBuffer context.drawBuffer (List.map encodeDrawUniforms slotted.draws)
        , if Bytes.width instanceBytes > 0 then
            [ Command.writeBuffer { buffer = context.instancing.instanceBuffer, offset = 0, data = instanceBytes } ]

          else
            []
        , writeBuffer context.instancing.cullJobBuffer slotted.cullJobs
        , writeBuffer context.instancing.drawCullJobBuffer slotted.drawCullJobs
        , writeBuffer context.shadows.passBuffer slotted.shadowPassUniforms
        , writeBuffer context.instancing.indirectBuffer slotted.indirectArguments
        , writeBuffer context.lightBuffer slotted.lights
        , writeBuffer context.shadows.viewBuffer slotted.shadowViews
        , writeBuffer context.postBuffer effectUniforms
        , jitterCommands
        , occlusionStartCommands
        , cullCommands
        , globalIlluminationCommands
        , cloudShadowCommands
        , waterWaveCommands
        , waterSkyCommands
        , List.map shadowPass slotted.shadowPasses
        , reflectionProbeCommands
        , viewCommands
        , ambientOcclusionCommands
        , reflectionCommands
        , opaqueCommands
        , transmissionCommands
        , motionCommands
        , fogCommands
        , cloudCommands
        , particleCommands
        , transparencyCommands
        , rememberReflectionCommands
        , resolveCommands
        , motionBlurCommands
        , depthOfFieldCommands
        , outlineCommands
        , bloomCommands
        , exposureCommands
        , [ Command.renderPass
                { label = "elm-3d-scene post-processing"
                , colorAttachments =
                    [ { view = viewOf attachments.swapchain
                      , resolveTarget = Nothing
                      , depthSlice = Nothing
                      , load = RenderPass.Clear { r = 0, g = 0, b = 0, a = 0 }
                      , store = RenderPass.Store
                      }
                    ]
                , depthStencilAttachment = Nothing
                , occlusionQuerySet = Nothing
                , timestampWrites = Nothing
                }
                [ RenderPass.setPipeline context.postPipeline
                , RenderPass.setBindGroup 0 postBindGroup
                , RenderPass.draw { vertexCount = 3, instanceCount = 1, firstVertex = 0, firstInstance = 0 }
                ]
          ]
        , rememberCommands
        ]


{-| Render a scene with custom lighting. In addition to camera, clip depth,
dimensions, background and entities as described above, you will need to
provide:

  - The [lights](#lights) used to render the scene.
  - The overall [exposure](#Exposure) level to use.
  - What kind of [tone mapping](#ToneMapping) to apply, if any.
  - The white balance to use: this the [chromaticity](Scene3d-Light#chromaticity)
    that will show up as white in the final rendered scene. It should generally
    be the same as the dominant light color in the scene.
  - What kind of [antialiasing](#Antialiasing) to use, if any.

-}
custom :
    Context
    ->
        { lights : Lights coordinates
        , camera : Camera3d Meters coordinates
        , clipDepth : Length
        , exposure : Exposure
        , toneMapping : ToneMapping
        , whiteBalance : Chromaticity
        , antialiasing : Antialiasing
        , dimensions : ( Quantity Int Pixels, Quantity Int Pixels )
        , background : Background coordinates
        , entities : List (Entity id coordinates)
        }
    -> Html msg
custom context arguments =
    customWithEffects context [] arguments


{-| Like [`custom`](#custom), with [effects](#Effect) applied to the rendered
image:

    Scene3d.customWithEffects context
        [ Scene3d.ambientOcclusion { radius = Length.meters 0.5, strength = 1 }
        , Scene3d.bloom { strength = 0.05 }
        ]
        { lights = lights
        , camera = camera
        , ...
        }

-}
customWithEffects :
    Context
    -> List Effect
    ->
        { lights : Lights coordinates
        , camera : Camera3d Meters coordinates
        , clipDepth : Length
        , exposure : Exposure
        , toneMapping : ToneMapping
        , whiteBalance : Chromaticity
        , antialiasing : Antialiasing
        , dimensions : ( Quantity Int Pixels, Quantity Int Pixels )
        , background : Background coordinates
        , entities : List (Entity id coordinates)
        }
    -> Html msg
customWithEffects context effects arguments =
    compositeWithEffects context
        effects
        { camera = arguments.camera
        , clipDepth = arguments.clipDepth
        , antialiasing = arguments.antialiasing
        , dimensions = arguments.dimensions
        , background = arguments.background
        }
        [ { lights = arguments.lights
          , exposure = arguments.exposure
          , toneMapping = arguments.toneMapping
          , whiteBalance = arguments.whiteBalance
          , entities = arguments.entities
          }
        ]


{-| Render a 'composite' scene where different subsets of entities in the scene
can use different lighting. This can let you do things like:

  - Work around the eight-light limitation by breaking a scene up into multiple
    sub-scenes that use different sets of lights.
  - Render very high dynamic range scenes such as an interior room with a window
    out to a bright sunny day, by rendering different parts of the scene with
    different exposure/tone mapping settings.

-}
composite :
    Context
    ->
        { camera : Camera3d Meters coordinates
        , clipDepth : Length
        , antialiasing : Antialiasing
        , dimensions : ( Quantity Int Pixels, Quantity Int Pixels )
        , background : Background coordinates
        }
    ->
        List
            { lights : Lights coordinates
            , exposure : Exposure
            , toneMapping : ToneMapping
            , whiteBalance : Chromaticity
            , entities : List (Entity id coordinates)
            }
    -> Html msg
composite context arguments scenes =
    compositeWithEffects context [] arguments scenes


{-| Like [`composite`](#composite), with [effects](#Effect) applied to the
rendered image. Automatic exposure meters the whole image, relative to the
exposure of the first sub-scene.
-}
compositeWithEffects :
    Context
    -> List Effect
    ->
        { camera : Camera3d Meters coordinates
        , clipDepth : Length
        , antialiasing : Antialiasing
        , dimensions : ( Quantity Int Pixels, Quantity Int Pixels )
        , background : Background coordinates
        }
    ->
        List
            { lights : Lights coordinates
            , exposure : Exposure
            , toneMapping : ToneMapping
            , whiteBalance : Chromaticity
            , entities : List (Entity id coordinates)
            }
    -> Html msg
compositeWithEffects (Types.Context context) effectList arguments scenes =
    let
        effects =
            List.foldl addEffect noEffects effectList

        ( width, height ) =
            arguments.dimensions

        widthInPixels =
            Pixels.toInt width

        heightInPixels =
            Pixels.toInt height

        -- Background colors are rendered (like constant colors: in linear
        -- color, not tone mapped), so that transmissive objects show them
        ( cssBackgroundColor, clearColor, skyboxEnvironment ) =
            case arguments.background of
                BackgroundColor color ->
                    let
                        alpha =
                            (Color.toRgba color).alpha

                        (LinearRgb linear) =
                            ColorConversions.colorToLinearRgb color
                    in
                    ( "transparent"
                    , { r = alpha * linear.x
                      , g = alpha * linear.y
                      , b = alpha * linear.z
                      , a = alpha
                      }
                    , Nothing
                    )

                SkyboxBackground environment ->
                    ( "black", { r = 0, g = 0, b = 0, a = 0 }, Just environment )

        ( multisampled, scalingFactor ) =
            case arguments.antialiasing of
                NoAntialiasing ->
                    ( False, 1 )

                Multisampling ->
                    ( True, 1 )

                Supersampling value ->
                    ( False, value )

                TemporalAntialiasing ->
                    ( False, 1 )

        withTemporalAntialiasing =
            arguments.antialiasing == TemporalAntialiasing

        aspectRatio =
            toFloat widthInPixels / toFloat heightInPixels

        canvasWidth =
            max 1 (round (toFloat widthInPixels * scalingFactor))

        canvasHeight =
            max 1 (round (toFloat heightInPixels * scalingFactor))

        -- Tone mapping normally happens when post-processing, but that can only
        -- apply one kind of tone mapping, so sub-scenes with differing tone
        -- mapping are tone mapped when rendering them instead
        ( toneMapInShader, postToneMapping ) =
            case scenes of
                first :: rest ->
                    if List.all (\scene -> scene.toneMapping == first.toneMapping) rest then
                        ( False, first.toneMapping )

                    else
                        ( True, NoToneMapping )

                [] ->
                    ( False, NoToneMapping )

        preparedScenes =
            List.map
                (prepareScene
                    { camera = arguments.camera
                    , clipDepth = arguments.clipDepth
                    , aspectRatio = aspectRatio
                    , supersampling = scalingFactor
                    , viewportWidth = canvasWidth
                    , viewportHeight = canvasHeight
                    , multisampled = multisampled
                    , dimensionsHeight = toFloat heightInPixels
                    , toneMapInShader = toneMapInShader
                    , screenAmbientOcclusion = effects.ambientOcclusion /= Nothing
                    , screenReflections = effects.screenSpaceReflections
                    , sharedShadows = False
                    , pickPixel = Nothing
                    , volumetricLight = effects.volumetricLight
                    , temporalAntialiasing = withTemporalAntialiasing
                    , inView = False
                    , viewClip = Nothing
                    , screenTexture = context.placeholderTexture
                    }
                )
                scenes

        temporal =
            { antialiasing = withTemporalAntialiasing
            , drawRows = previousDrawRows effects.occlusionCulling preparedScenes
            }
    in
    Canvas.viewWithAttachments
        ([ Html.Attributes.style "width" (String.fromInt widthInPixels ++ "px")
         , Html.Attributes.style "height" (String.fromInt heightInPixels ++ "px")
         , Html.Attributes.style "display" "block"
         , Html.Attributes.style "background-color" cssBackgroundColor
         ]
            ++ statisticsAttributes preparedScenes
            ++ settleAttributes withTemporalAntialiasing effects preparedScenes
        )
        { device = context.device
        , format = context.format
        , alphaMode = Canvas.Premultiplied
        , colorSpace = Canvas.Srgb
        , toneMapping = Canvas.Standard
        , usage = []
        , viewFormats = []
        , width = canvasWidth
        , height = canvasHeight
        , depthStencil = Nothing
        , sampleCount = Texture.Samples1
        , render =
            render context
                multisampled
                effects
                temporal
                postToneMapping
                clearColor
                skyboxEnvironment
                preparedScenes
                (renderTargets context
                    multisampled
                    effects
                    temporal
                    (List.any (\scene -> not (List.isEmpty scene.transmissiveMeshes) || scene.water /= Nothing) preparedScenes)
                    (List.any (\scene -> not (List.isEmpty scene.decals)) preparedScenes)
                    (shadowViewCount (preparedScenes ++ List.concatMap (viewsOf >> List.map .scene) preparedScenes))
                    (case effects.volumetricLight of
                        Just volumetric ->
                            if List.any (\scene -> not (List.isEmpty scene.fogs)) preparedScenes then
                                Just
                                    { width = (canvasWidth + volumetric.tileSize - 1) // volumetric.tileSize
                                    , height = (canvasHeight + volumetric.tileSize - 1) // volumetric.tileSize
                                    , slices = volumetric.slices
                                    }

                            else
                                Nothing

                        Nothing ->
                            Nothing
                    )
                    (if List.any (\scene -> scene.clouds /= Nothing) preparedScenes then
                        Just { width = (canvasWidth + 1) // 2, height = (canvasHeight + 1) // 2 }

                     else
                        Nothing
                    )
                    (List.any (\scene -> scene.clouds /= Nothing && scene.water /= Nothing) preparedScenes)
                    (List.head (List.filterMap .globalIllumination preparedScenes))
                    (if effects.occlusionCulling && List.length preparedScenes == 1 then
                        Just { width = canvasWidth, height = canvasHeight }

                     else
                        Nothing
                    )
                    { width = canvasWidth, height = canvasHeight }
                )
        }


{-| Enough rows for the last frame's draw uniforms (see `RenderTargets`): a
power of two, so that the texture doesn't change size with every draw added.
With occlusion culling, opaque meshes may also have a late draw slot.
-}
previousDrawRows : Bool -> List (PreparedScene id) -> Int
previousDrawRows withOcclusion scenes =
    let
        lateSlots scene =
            if withOcclusion then
                List.length scene.opaqueMeshes

            else
                0

        draws =
            List.sum
                (List.map
                    (\scene ->
                        List.length scene.opaqueMeshes
                            + lateSlots scene
                            + List.length scene.transmissiveMeshes
                            + List.length scene.transparentMeshes
                            + List.length scene.decals
                            + List.length scene.points
                            + List.length scene.shadows
                    )
                    scenes
                )

        powerOfTwo n =
            if n >= draws || n >= Types.maxDraws then
                n

            else
                powerOfTwo (n * 2)
    in
    min Types.maxDraws (powerOfTwo 64)


{-| Keep drawing a scene that stopped changing for a while, so that temporal
antialiasing and the temporal smoothing of volumetric light settle (see
`Canvas.settle`), unless something in it is simulated every frame.
-}
settleAttributes : Bool -> Effects -> List (PreparedScene id) -> List (Html.Attribute msg)
settleAttributes withTemporalAntialiasing effects scenes =
    let
        temporal =
            withTemporalAntialiasing
                || (effects.volumetricLight /= Nothing && List.any (\scene -> not (List.isEmpty scene.fogs)) scenes)
                || List.any (\scene -> scene.clouds /= Nothing) scenes

        simulated =
            List.any (\scene -> not (List.isEmpty scene.particles && List.isEmpty scene.computeJobs)) scenes
    in
    if List.any (\scene -> scene.globalIllumination /= Nothing) scenes && not simulated then
        -- the probes of global illumination keep 97% of each frame, and
        -- settle in about two seconds (see `kGiSettleFrames`)
        [ Canvas.settle 150 ]

    else if temporal && not simulated then
        -- clouds blend in 10% of each frame, and need about 64 frames to
        -- leave no trace of how they were
        if List.any (\scene -> scene.clouds /= Nothing) scenes then
            [ Canvas.settle 64 ]

        else
            [ Canvas.settle 32 ]

    else
        []


{-| The statistics panel, if a scene has `debugStatistics` in it, with what
was drawn after culling (instanced meshes count once).
-}
statisticsAttributes : List (PreparedScene id) -> List (Html.Attribute msg)
statisticsAttributes scenes =
    if List.any .statistics scenes then
        let
            total f =
                String.fromInt (List.sum (List.map (\scene -> List.length (f scene)) scenes))
        in
        [ Canvas.statistics
            [ ( "meshes", total .opaqueMeshes ++ " opaque, " ++ total .transparentMeshes ++ " transparent, " ++ total .transmissiveMeshes ++ " transmissive" )
            , ( "points", total .points ++ " (points, sprites, text and lines)" )
            , ( "lights", total .lights ++ " (" ++ total .shadowCasters ++ " cast shadows)" )
            , ( "shadows", total .shadows ++ " casters in " ++ String.fromInt (shadowViewCount scenes) ++ " shadow maps" )
            ]
        ]

    else
        []



----- EFFECTS -----


{-| An effect applied to the rendered image, for
[`customWithEffects`](#customWithEffects) and
[`compositeWithEffects`](#compositeWithEffects). Each kind of effect applies
once; if the list has several of the same kind, the last one wins.
-}
type Effect
    = AmbientOcclusionEffect { radius : Float, strength : Float }
    | BloomEffect Float
    | AutomaticExposureEffect { minimum : Float, maximum : Float, compensation : Float }
    | DepthOfFieldEffect DepthOfField
    | VolumetricLightEffect VolumetricLight
    | MotionBlurEffect Float
    | OcclusionCullingEffect
    | ScreenSpaceReflectionsEffect


type alias VolumetricLight =
    { range : Float
    , tileSize : Int
    , slices : Int
    }


type alias DepthOfField =
    { focusDistance : Float
    , focusRange : Float
    , blur : Float
    }


type alias Effects =
    { ambientOcclusion : Maybe { radius : Float, strength : Float }
    , bloom : Maybe Float
    , automaticExposure : Maybe { minimum : Float, maximum : Float, compensation : Float }
    , depthOfField : Maybe DepthOfField
    , volumetricLight : Maybe VolumetricLight
    , motionBlur : Maybe Float
    , occlusionCulling : Bool
    , screenSpaceReflections : Bool
    }


noEffects : Effects
noEffects =
    { ambientOcclusion = Nothing, bloom = Nothing, automaticExposure = Nothing, depthOfField = Nothing, volumetricLight = Nothing, motionBlur = Nothing, occlusionCulling = False, screenSpaceReflections = False }


addEffect : Effect -> Effects -> Effects
addEffect effect effects =
    case effect of
        AmbientOcclusionEffect settings ->
            { effects | ambientOcclusion = Just settings }

        BloomEffect strength ->
            { effects | bloom = Just strength }

        AutomaticExposureEffect settings ->
            { effects | automaticExposure = Just settings }

        DepthOfFieldEffect settings ->
            { effects | depthOfField = Just settings }

        VolumetricLightEffect settings ->
            { effects | volumetricLight = Just settings }

        MotionBlurEffect strength ->
            { effects | motionBlur = Just strength }

        OcclusionCullingEffect ->
            { effects | occlusionCulling = True }

        ScreenSpaceReflectionsEffect ->
            { effects | screenSpaceReflections = True }


{-| Screen space ambient occlusion: darken soft lighting and environment
lighting (but not direct light) where nearby geometry blocks part of the sky,
like in corners, creases and under objects. This is on top of any ambient
occlusion from materials.

  - `radius`: how far away geometry can be to block light; around the size of
    the details that should be darkened.
  - `strength`: 1 is physically plausible, higher values exaggerate the
    effect.

Only opaque objects block light and get darkened; transparent and transmissive
objects are unaffected.

-}
ambientOcclusion : { radius : Length, strength : Float } -> Effect
ambientOcclusion settings =
    AmbientOcclusionEffect
        { radius = max 1.0e-6 (Length.inMeters settings.radius)
        , strength = max 0 settings.strength
        }


{-| Depth of field: blur what's nearer or farther than the distance the camera
is focused at, like a real lens does, with round out-of-focus highlights
(bokeh).

  - `focusDistance`: how far from the camera (along its viewing direction)
    things are sharpest.
  - `focusRange`: how deep the sharp region around `focusDistance` is. Beyond
    it, the blur grows until it reaches `blur` another `focusRange` away.
  - `blur`: the largest blur radius in pixels of the rendered image (up to
    16 pixels).

A narrow focus range makes a scene look like a miniature photographed up
close (the 'tilt-shift' look of dioramas):

    Scene3d.depthOfField
        { focusDistance = Length.meters 20
        , focusRange = Length.meters 6
        , blur = Pixels.float 8
        }

Distances come from the opaque objects; transparent objects, particles and
the background are blurred as if they were as far away as what's behind them
(the background as if it were infinitely far away).

-}
depthOfField : { focusDistance : Length, focusRange : Length, blur : Quantity Float Pixels } -> Effect
depthOfField settings =
    DepthOfFieldEffect
        { focusDistance = max 0 (Length.inMeters settings.focusDistance)
        , focusRange = max 1.0e-6 (Length.inMeters settings.focusRange)
        , blur = clamp 0 16 (Pixels.toFloat settings.blur)
        }


{-| Volumetric light: light [fog](#fog) with every light, shadows included,
so that light shines through it in visible shafts and beams, and fog in shadow
stays dark. This works out the light in a grid of cells filling the view
(narrow in the distance, wider further away), so it costs about the same
however many objects there are; it's set by:

  - `range`: how far from the camera the grid reaches. Beyond it fog is lit as
    without volumetric light (by soft and environment lighting and directional
    lights, without shadows).
  - `tileSize`: the width and height of a cell, in pixels of the rendered
    image (at least 4).
  - `slices`: how many cells deep the grid is (from 8 to 256).

Smaller tiles and more slices give sharper shafts and shadows, at a cost:

    -- low end
    Scene3d.volumetricLight { range = Length.meters 50, tileSize = 16, slices = 32 }

    -- high end
    Scene3d.volumetricLight { range = Length.meters 100, tileSize = 8, slices = 128 }

Volumetric light only applies to scenes with fog, to opaque and transmissive
objects and the background; transparent objects and particles are fogged as
without it.

-}
volumetricLight : { range : Length, tileSize : Int, slices : Int } -> Effect
volumetricLight settings =
    VolumetricLightEffect
        { range = max 0.1 (Length.inMeters settings.range)
        , tileSize = max 4 settings.tileSize
        , slices = clamp 8 256 settings.slices
        }


{-| Motion blur: blur everything along the way it moves on screen, as a
camera does when things move while its shutter is open. `strength` is how
long the shutter is open, as a fraction of the time between frames (so it
looks the same at any frame rate): 0.5 is the usual look of film.

    Scene3d.motionBlur { strength = 0.5 }

This uses the motion vectors of [temporal antialiasing](#temporalAntialiasing)
(computed for it even without it). Each pixel is blurred along its own
motion, so the edges of moving objects don't smear over what's behind them,
and the blur is at most 48 pixels long.

-}
motionBlur : { strength : Float } -> Effect
motionBlur { strength } =
    MotionBlurEffect (clamp 0 2 strength)


{-| Don't draw meshes hidden behind other opaque meshes: the GPU checks each
mesh's (and each instance's) bounding sphere against the depth of what's
already drawn, so a scene with lots of things behind walls, hills or
buildings draws much less. It's not really an effect (nothing looks
different), but it's turned on like one.

Each frame first draws the opaque meshes that were visible in the last frame's
depth (as seen from where the camera was then), then makes a depth pyramid of
what it drew and draws the opaque meshes that turn out to be visible after all.
So nothing is ever missing, even when the camera jumps; it just takes more
work that frame. Transparent and transmissive meshes are culled against the
depth of the opaque ones.

This adds some fixed work every frame (a second culling pass and making the
depth pyramid, and splitting the drawing of opaque meshes in two), which only
pays off when much of the scene is hidden. It applies to scenes rendered on
their own (not to [`compositeWithEffects`](#compositeWithEffects) with more
than one scene), and not to the views of mirrors, portals and render targets.
Shadows aren't affected.

-}
occlusionCulling : Effect
occlusionCulling =
    OcclusionCullingEffect


{-| Reflect what's on the screen in shiny opaque surfaces: polished floors,
wet streets, metal and still water show the things around them, not just the
environment and soft lights. Each pixel's reflection is traced through the
depth of the opaque objects (which turns on the depth prepass, as
[`ambientOcclusion`](#ambientOcclusion) does) and its color taken from the
last frame's image, so reflected surfaces look the way they were drawn,
reflections in them included. Transparent objects aren't in that depth, so they
aren't reflected themselves.

Where a reflection is found, it replaces that much of the reflection of the
environment and of [soft lights](Scene3d-Light#soft) (which stay where it
isn't), with the material's usual Fresnel and roughness: smooth surfaces get
sharp reflections, rougher ones blurrier ones, and surfaces rougher than about
0.55 none at all.

Like all screen space effects, it can only reflect what's on the screen:
reflections fade out towards the edges of the screen, and things behind the
camera or hidden behind other things can't be reflected (it's best for
reflections at grazing angles, like of things standing on a floor). Things
that move show up in reflections a frame late. Only opaque meshes with
physically based materials get reflections (not the layered materials of
`Scene3d.Material`'s Enterprise PBR, nor decals), and the views of mirrors,
portals and render targets don't have them.

-}
screenSpaceReflections : Effect
screenSpaceReflections =
    ScreenSpaceReflectionsEffect


{-| Bloom: spread a fraction of all light into a soft glow around it, the way
real lenses and eyes scatter light, so that very bright lights, emissive
materials and reflections glow. `strength` is the fraction of light that
spreads; 0.02 to 0.1 looks natural.

    Scene3d.bloom { strength = 0.05 }

-}
bloom : { strength : Float } -> Effect
bloom { strength } =
    BloomEffect (clamp 0 1 strength)


{-| Choose the exposure automatically, like a camera's light meter: the image is
brightened or darkened so that its average luminance (of the middle 80% of lit
pixels, so that small very bright or dark areas don't throw it off) ends up as
middle grey, between the given `minimum` and `maximum` exposures. The scene's
own exposure still matters as the starting point that the image is rendered
with, so it should be in the right ballpark.

  - `compensation`: how many stops (factors of two) brighter (positive) or
    darker (negative) than middle grey the result should be.

Exposure adjusts instantly, every frame. Constant colors and the background
color are not metered or adjusted.

-}
automaticExposure : { minimum : Exposure, maximum : Exposure, compensation : Float } -> Effect
automaticExposure settings =
    let
        (Exposure minimumLuminance) =
            settings.minimum

        (Exposure maximumLuminance) =
            settings.maximum

        ( low, high ) =
            ( Luminance.inNits minimumLuminance, Luminance.inNits maximumLuminance )
    in
    AutomaticExposureEffect
        { minimum = max 1.0e-6 (min low high)
        , maximum = max 1.0e-6 (max low high)
        , compensation = settings.compensation
        }



----- EXPOSURE -----


{-| Exposure controls the overall brightness of a scene; just like a physical
camera, adjusting exposure can lead to a scene being under-exposed (very dark
everywhere) or over-exposed (very bright, potentially with some pure-white areas
where the scene has been 'blown out').
-}
type Exposure
    = Exposure Luminance


{-| Set exposure based on an [exposure value](https://en.wikipedia.org/wiki/Exposure_value)
for an ISO speed of 100. Typical exposure values range from 5 for home interiors
to 15 for sunny outdoor scenes; you can find some reference values [here](https://en.wikipedia.org/wiki/Exposure_value#Tabulated_exposure_values).
-}
exposureValue : Float -> Exposure
exposureValue ev100 =
    -- from https://media.contentapi.ea.com/content/dam/eacom/frostbite/files/course-notes-moving-frostbite-to-pbr-v2.pdf
    Exposure (Luminance.nits (1.2 * 2 ^ ev100))


{-| Set exposure based on the luminance of the brightest white that can be
displayed without overexposure. Scene luminance covers a large range of values;
some sample values can be found [here](https://en.wikipedia.org/wiki/Orders_of_magnitude_%28luminance%29).
-}
maxLuminance : Luminance -> Exposure
maxLuminance givenMaxLuminance =
    Exposure (Quantity.abs givenMaxLuminance)


{-| Set exposure based on photographic parameters: F-stop, shutter speed and
ISO film speed.
-}
photographicExposure : { fStop : Float, shutterSpeed : Duration, isoSpeed : Float } -> Exposure
photographicExposure { fStop, shutterSpeed, isoSpeed } =
    let
        t =
            Duration.inSeconds shutterSpeed
    in
    -- from https://media.contentapi.ea.com/content/dam/eacom/frostbite/files/course-notes-moving-frostbite-to-pbr-v2.pdf
    exposureValue (logBase 2 ((100 * fStop ^ 2) / (t * isoSpeed)))



----- TONE MAPPING -----


{-| Tone mapping is, roughly speaking, a way to render scenes that contain both
very dark and very bright areas. It works by mapping a large range of brightness
(luminance) values into a more limited set of values that can actually be
displayed on a computer monitor.
-}
type ToneMapping
    = NoToneMapping
    | ReinhardLuminanceToneMapping
    | ReinhardPerChannelToneMapping
    | ExtendedReinhardLuminanceToneMapping Float
    | ExtendedReinhardPerChannelToneMapping Float
    | HableFilmicToneMapping


{-| No tone mapping at all! In this case, the brightness of every point in the
scene will simply be scaled by the overall scene [exposure](#Exposure) setting
and the resulting color will be displayed on the screen. For scenes with bright
reflective highlights or a mix of dark and bright portions, this means that
some parts of the scene may be underexposed (nearly black) or overexposed
(pure white). For example, look at how this scene is in general fairly dim but
still has some overexposed lighting highlights such as at the top of the gold
sphere:

![No tone mapping](https://ianmackenzie.github.io/elm-3d-scene/images/1.0.0/no-tone-mapping.png)

That said, it's often best to start with `noToneMapping` for simplicity, and
only experiment with other tone mapping methods if you end up with very bright,
harsh highlights that need to be toned down.

-}
noToneMapping : ToneMapping
noToneMapping =
    NoToneMapping


{-| Apply [Reinhard](https://64.github.io/tonemapping/#reinhard) tone mapping
given the maximum allowed overexposure. This will apply a non-linear scaling to
scene luminance (brightness) values such that darker colors will not be affected
very much (meaning the brightness of the scene as a whole will not be changed
dramatically), but very bright colors will be toned down to avoid
'blowout'/overexposure.

In this example, note how the overall scene brightness is pretty similar to the
example above using no tone mapping, but the bright highlights on the gold and
white spheres have been softened considerably:

![Reinhard tone mapping](https://ianmackenzie.github.io/elm-3d-scene/images/1.0.0/reinhard-tone-mapping.png)

The given parameter specifies how much 'extra range' the tone mapping gives you;
for example,

    Scene3d.reinhardToneMapping 5

will mean that parts of the scene can be 5x brighter than normal before becoming
'overexposed' and pure white. (You could also accomplish that by changing the
overall `exposure` parameter to `Scene3d.custom`, but then the entire scene
would appear much darker.)

-}
reinhardToneMapping : Float -> ToneMapping
reinhardToneMapping maxOverexposure =
    if isInfinite maxOverexposure then
        ReinhardLuminanceToneMapping

    else
        ExtendedReinhardLuminanceToneMapping maxOverexposure


{-| A variant of `reinhardToneMapping` which applies the scaling operation to
red, green and blue channels separately instead of scaling overall luminance.
This will tend to desaturate bright colors, but this can end up being looking
realistic since very bright colored lights do in fact appear fairly white to our
eyes:

![Reinhard per channel tone mapping](https://ianmackenzie.github.io/elm-3d-scene/images/1.0.0/reinhard-per-channel-tone-mapping.png)

-}
reinhardPerChannelToneMapping : Float -> ToneMapping
reinhardPerChannelToneMapping maxOverexposure =
    if isInfinite maxOverexposure then
        ReinhardPerChannelToneMapping

    else
        ExtendedReinhardPerChannelToneMapping maxOverexposure


{-| A popular 'filmic' tone mapping method developed by John Hable for Uncharted
2 and documented [here](http://filmicworlds.com/blog/filmic-tonemapping-operators/).
This is a good default choice for realistic-looking scenes since it attempts to
approximately reproduce how real film reacts to light. The results are fairly
similar to `reinhardPerChannelToneMapping 5`, but will tend to have slightly
deeper blacks:

![Hable filmic tone mapping](https://ianmackenzie.github.io/elm-3d-scene/images/1.0.0/hable-filmic-tone-mapping.png)

Note that applying tone mapping can cause the scene to look slightly dark
(compare the above to the example using [no tone mapping](#noToneMapping)).
However, this can be compensated for by adjusting exposure (for example, by
reducing the [exposure value](#exposureValue) by 1 or 2):

![Hable filmic tone mapping, brightened](https://ianmackenzie.github.io/elm-3d-scene/images/1.0.0/hable-filmic-tone-mapping-bright.png)

Note how this version is brighter overall than the [non-tone-mapped](#noToneMapping)
image but doesn't suffer from the blown-out highlights.

-}
hableFilmicToneMapping : ToneMapping
hableFilmicToneMapping =
    HableFilmicToneMapping



----- ANTIALIASING -----


{-| An `Antialiasing` value defines what (if any) kind of [antialiasing](https://en.wikipedia.org/wiki/Spatial_anti-aliasing)
is used when rendering a scene. Different types of antialiasing have different
tradeoffs between quality and rendering speed. If you're not sure what to use,
[`Scene3d.multisampling`](#multisampling) is generally a good choice.
-}
type Antialiasing
    = NoAntialiasing
    | Multisampling
    | Supersampling Float
    | TemporalAntialiasing


{-| No antialiasing at all. This is the fastest to render, but often results in
very visible jagged/pixelated edges.
-}
noAntialiasing : Antialiasing
noAntialiasing =
    NoAntialiasing


{-| [Multisample](https://en.wikipedia.org/wiki/Multisample_anti-aliasing)
antialiasing. This is generally a decent tradeoff between performance and
image quality. Using multisampling means that _edges_ of objects will generally
be smooth, but jaggedness _inside_ objects resulting from lighting or texturing
may still occur.
-}
multisampling : Antialiasing
multisampling =
    Multisampling


{-| Supersampling refers to a brute-force version of antialiasing: render the
entire scene at a higher resolution, then scale down. For example, using
`Scene3d.supersampling 2` will render at 2x dimensions in both X and Y (so
four times the total number of pixels) and then scale back down to the given
dimensions; this means that every pixel in the final result will be the average
of a 2x2 block of rendered pixels.

This is generally the highest-quality antialiasing but also the highest cost.
For simple cases supersampling is often indistinguishable from multisampling,
but supersampling is also capable of handling cases like small bright lighting
highlights that multisampling does not address.

-}
supersampling : Float -> Antialiasing
supersampling factor =
    Supersampling factor


{-| [Temporal antialiasing](https://en.wikipedia.org/wiki/Temporal_anti-aliasing):
render each frame from a slightly different position within each pixel, and
blend it with the frames before, following everything that moves with motion
vectors. This smooths edges, and also the jaggedness _inside_ objects that
multisampling leaves (thin highlights, fine textures, shadow edges), for about
the cost of rendering the scene twice without lighting (for the motion
vectors) plus one full screen pass.

The image settles over several frames, so it's sharpest when things hold
still. A scene that stops changing keeps being drawn for a little while to
settle (see `WebGPU.Canvas.settle`), unless it has
[particles](#particles), [soft bodies](#softBody) or
[isosurfaces](Scene3d-Isosurface), whose simulations would move on.
Transparent objects, particles, sprites, text and lines have no motion
vectors of their own and move with what's behind them, so they can trail
slightly when they move quickly over a still background.

-}
temporalAntialiasing : Antialiasing
temporalAntialiasing =
    TemporalAntialiasing



----- PRESETS -----


{-| Render a simple scene without any lighting. This means all objects in the
scene should use [plain colors](Scene3d-Material#color) - without any lighting, other
material types will always be completely black!

![Unlit scene](https://ianmackenzie.github.io/elm-3d-scene/images/1.0.0/unlit-scene.png)

You will need to provide:

  - The overall dimensions in [pixels](https://package.elm-lang.org/packages/ianmackenzie/elm-units/latest/Pixels)
    of the scene (the dimensions of the resulting HTML element).
  - The [camera](https://package.elm-lang.org/packages/ianmackenzie/elm-3d-camera/latest/)
    to use when rendering.
  - A clip depth (anything closer to the camera than this value will be clipped
    and not shown).
  - What background color to use.
  - The list of [entities](#entities) to render!

The clip depth is necessary because of [how projection matrices are
constructed](http://www.songho.ca/opengl/gl_projectionmatrix.html). Generally,
try to choose the largest value you can without actually clipping visible
geometry. This will improve the accuracy of the [depth buffer](https://www.computerhope.com/jargon/z/zbuffering.htm)
which in turn reduces [Z-fighting](https://en.wikipedia.org/wiki/Z-fighting).

-}
unlit :
    Context
    ->
        { dimensions : ( Quantity Int Pixels, Quantity Int Pixels )
        , camera : Camera3d Meters coordinates
        , clipDepth : Length
        , background : Background coordinates
        , entities : List (Entity id coordinates)
        }
    -> Html msg
unlit context arguments =
    custom context
        { lights = noLights
        , camera = arguments.camera
        , clipDepth = arguments.clipDepth
        , exposure = maxLuminance (Luminance.nits 80) -- sRGB standard monitor brightness
        , whiteBalance = Light.daylight
        , antialiasing = multisampling
        , dimensions = arguments.dimensions
        , background = arguments.background
        , toneMapping = noToneMapping
        , entities = arguments.entities
        }


{-| Render an outdoors 'sunny day' scene. This adds some [directional](Scene3d-Light#directional)
sunlight to the scene, so you need to specify:

  - The direction of the incoming sunlight (e.g. `Direction3d.negativeZ` if
    positive Z is up and the sun is directly overhead).
  - Whether or not sunlight should cast shadows.

![Sunny scene](https://ianmackenzie.github.io/elm-3d-scene/images/1.0.0/sunny-scene.png)

-}
sunny :
    Context
    ->
        { upDirection : Direction3d coordinates
        , sunlightDirection : Direction3d coordinates
        , shadows : Bool
        , dimensions : ( Quantity Int Pixels, Quantity Int Pixels )
        , camera : Camera3d Meters coordinates
        , clipDepth : Length
        , background : Background coordinates
        , entities : List (Entity id coordinates)
        }
    -> Html msg
sunny context arguments =
    let
        sun =
            Light.directional (Light.castsShadows arguments.shadows)
                { direction = arguments.sunlightDirection
                , intensity = Illuminance.lux 80000
                , chromaticity = Light.sunlight
                }

        sky =
            Light.overhead
                { upDirection = arguments.upDirection
                , chromaticity = Light.skylight
                , intensity = Illuminance.lux 20000
                }

        environment =
            Light.overhead
                { upDirection = Direction3d.reverse arguments.upDirection
                , chromaticity = Light.daylight
                , intensity = Illuminance.lux 15000
                }

        sunnyLights =
            threeLights sun sky environment
    in
    custom context
        { lights = sunnyLights
        , camera = arguments.camera
        , clipDepth = arguments.clipDepth
        , exposure = exposureValue 15
        , toneMapping = noToneMapping
        , whiteBalance = Light.daylight
        , antialiasing = multisampling
        , dimensions = arguments.dimensions
        , background = arguments.background
        , entities = arguments.entities
        }


{-| Render an outdoors 'cloudy day' scene. This adds some [soft](Scene3d-Light#soft)
lighting to the scene (an approximation of the lighting on a cloudy day) so that
all surfaces are illuminated but upwards-facing surfaces are more brightly
illuminated than downwards-facing ones:

![Cloudy scene](https://ianmackenzie.github.io/elm-3d-scene/images/1.0.0/cloudy-scene.png)

Note how, for example, the top of the sphere is more brightly lit than the
bottom, and the sides of objects are not as brightly lit as their top. For this
to work, you must specify what the global 'up' direction is (usually
[`Direction3d.positiveZ` or `Direction3d.positiveY`](https://package.elm-lang.org/packages/ianmackenzie/elm-geometry/latest/Direction3d#constants)).
If the wrong up direction is given, the lighting will look pretty weird - here's
the same scene with the up direction reversed:

![Cloudy scene with reversed up direction](https://ianmackenzie.github.io/elm-3d-scene/images/1.0.0/cloudy-scene-reversed-up.png)

-}
cloudy :
    Context
    ->
        { dimensions : ( Quantity Int Pixels, Quantity Int Pixels )
        , upDirection : Direction3d coordinates
        , camera : Camera3d Meters coordinates
        , clipDepth : Length
        , background : Background coordinates
        , entities : List (Entity id coordinates)
        }
    -> Html msg
cloudy context arguments =
    custom context
        { lights =
            oneLight <|
                Light.soft
                    { upDirection = arguments.upDirection
                    , chromaticity = Light.daylight
                    , intensityAbove = Illuminance.lux 1000
                    , intensityBelow = Illuminance.lux 200
                    }
        , camera = arguments.camera
        , clipDepth = arguments.clipDepth
        , exposure = exposureValue 9
        , toneMapping = noToneMapping
        , whiteBalance = Light.daylight
        , antialiasing = multisampling
        , dimensions = arguments.dimensions
        , background = arguments.background
        , entities = arguments.entities
        }



----- DEBUGGING -----


{-| What the debugging functions take to make sure they're removed before
release: pass `Debug.todo`, which they never call.
-}
type alias Todo =
    String -> Never


{-| Draw the bounding box of every mesh, point, line and text of an entity
(green for opaque meshes, blue for transparent ones, orange for points, lines
and text), and of each set of [`instances`](#instances) (purple), as used for
culling. Skinned meshes have the boxes of every pose their joints allow.
-}
debugBoundingBoxes : Todo -> Entity id coordinates -> Entity id coordinates
debugBoundingBoxes _ entity =
    Entity.debugBoundingBoxes entity


{-| Draw the skeletons of the [skinned](#skin) meshes of an entity over
everything else: a line from each joint to its parent (for glTF models, see
`Scene3d.Gltf`) and the axes of each joint (X red, Y green, Z blue). Joints
made with [`jointFromMatrix`](#jointFromMatrix) don't say where they are, so
they're left out.
-}
debugSkeleton : Todo -> Entity id coordinates -> Entity id coordinates
debugSkeleton _ entity =
    Entity.debugSkeleton entity


{-| A drawing of a light, over everything else and in the light's color
(thicker if it casts shadows): a point light as a ball of circles, a spot light
as its cone (with an inner circle where it starts to fade out) and a
directional light as arrows pointing the way it shines, at the origin (use
[`translateBy`](#translateBy) to move them). `size` is the ball's radius and
the length of the cone's sides and of the arrows. Soft lighting isn't drawn.

    Scene3d.group
        [ scene
        , Scene3d.debugLight Debug.todo { size = Length.centimeters 20 } lamp
        ]

-}
debugLight : Todo -> { size : Length } -> Light coordinates castsShadows -> Entity id coordinates
debugLight _ { size } light =
    Entity.debugLight size light


{-| Color the meshes of an entity by their normals in world coordinates, as
used for lighting (including normal maps): X, Y and Z from -1 to 1 become red,
green and blue from 0 to 1.
-}
debugNormals : Todo -> Entity id coordinates -> Entity id coordinates
debugNormals _ entity =
    Entity.debugView 1 entity


{-| Color the meshes of an entity by their tangents in world coordinates (as
for [`debugNormals`](#debugNormals)), darker where the bitangent is flipped.
Meshes without tangents (which can't be normal mapped) are magenta.
-}
debugTangents : Todo -> Entity id coordinates -> Entity id coordinates
debugTangents _ entity =
    Entity.debugView 2 entity


{-| Color the meshes of an entity by their texture coordinates: U and V become
red and green, repeating every 1, over a faint checkerboard of 8 by 8 squares
per repeat.
-}
debugTextureCoordinates : Todo -> Entity id coordinates -> Entity id coordinates
debugTextureCoordinates _ entity =
    Entity.debugView 3 entity


{-| Show how the shadows of a scene fall on the meshes of an entity: bright
where every shadow casting light reaches, dark where none does. Where there is
a directional light that casts shadows, the shadow map it comes from is
tinted: red, green, blue and yellow from the nearest to the farthest.
-}
debugShadows : Todo -> Entity id coordinates -> Entity id coordinates
debugShadows _ entity =
    Entity.debugView 4 entity


{-| An entity that shows a panel of statistics over the scene it's in, updated
as it renders:

  - frames per second, and how long frames take: on the CPU (encoding the
    frame's GPU commands) and on the GPU (from submitting the commands until
    they're done)
  - draw calls, vertices drawn (not counting indirect draws, which instances
    use) and render passes per frame
  - the meshes, points, lights and shadow maps drawn
  - the memory used by GPU buffers and textures, and by JavaScript where the
    browser tells (Chrome)

It's drawn by the browser over the canvas, so it doesn't show up in pictures
of the scene.

-}
debugStatistics : Todo -> Entity id coordinates
debugStatistics _ =
    Entity.statistics


mat4Layout : Layout Math.Matrix4.Mat4
mat4Layout =
    Layout.storage [ Layout.mat4 identity ]


vec4Layout : Layout Math.Vector4.Vec4
vec4Layout =
    Layout.storage [ Layout.vec4 identity ]
