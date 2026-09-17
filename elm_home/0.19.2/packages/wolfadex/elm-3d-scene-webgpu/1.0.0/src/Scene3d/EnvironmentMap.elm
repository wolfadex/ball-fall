module Scene3d.EnvironmentMap exposing
    ( createResources
    , environmentBindGroup
    , filterProbe
    , fromHdr
    , loadCubeMap
    , rotationFor
    , skyParameters
    , sunIlluminance
    , sunTransmittance
    , uniforms
    )

{-| Creating and filtering environment maps on the GPU, see
`Shaders.environmentSource`.

Every environment ends up as three cube maps plus a shared lookup table, bound
as bind group 3:

  - the source radiance, with a full mip chain (used for the skybox and as the
    input to filtering)
  - the radiance prefiltered for specular reflections, one roughness per mip
    level
  - the diffuse irradiance (divided by pi)

Each texture is created together with its contents: loaded cube maps with
`Command.createTexture`, and procedural skies as lazy textures keyed by their
parameters (`Command.lazyTexture`), so that a sky value fully determines what
it looks like and is only rendered and filtered the first time it is used.

-}

import Bytes
import Bytes.Encode as Encode
import Direction3d exposing (Direction3d)
import Math.Matrix4 exposing (Mat4)
import Scene3d.Hdr as Hdr
import Scene3d.LtcTable as LtcTable
import Scene3d.Shaders as Shaders
import Scene3d.Types as Types exposing (EnvironmentPipelines, EnvironmentResources, SkyParameters)
import Task exposing (Task)
import WebGPU
import WebGPU.BindGroup as BindGroup exposing (BindGroup)
import WebGPU.BindGroupLayout as BindGroupLayout exposing (BindGroupLayout)
import WebGPU.Buffer as Buffer
import WebGPU.Command as Command exposing (Command)
import WebGPU.ComputePass as ComputePass
import WebGPU.ComputePipeline as ComputePipeline
import WebGPU.Image as Image
import WebGPU.PipelineLayout as PipelineLayout
import WebGPU.Sampler as Sampler exposing (Sampler)
import WebGPU.Shader as Shader
import WebGPU.Texture as Texture exposing (Texture)



-- RESOURCES


{-| Size of the procedural sky's source cube map faces.
-}
skySize : Int
skySize =
    128


{-| Number of roughness levels in prefiltered cube maps.
-}
prefilteredLevels : Int
prefilteredLevels =
    6


irradianceSize : Int
irradianceSize =
    32


brdfLookupSize : Int
brdfLookupSize =
    64


{-| Bytes per prefiltered level in the filter parameters buffer, the minimum
alignment of uniform buffer offsets.
-}
parameterSlot : Int
parameterSlot =
    256


createResources : WebGPU.Device -> Task WebGPU.Error EnvironmentResources
createResources device =
    Shader.create device { label = "elm-3d-scene environment maps", code = Shaders.environmentSource }
        |> Task.andThen
            (\shader ->
                let
                    pipeline entryPoint =
                        ComputePipeline.create device
                            { label = "elm-3d-scene " ++ entryPoint
                            , layout = PipelineLayout.Auto
                            , compute = { shader = shader, entryPoint = entryPoint, constants = [] }
                            }
                in
                Task.map5
                    (\pipelines brdfLookupPipeline layout sampler placeholder ->
                        { pipelines = pipelines, brdfLookupPipeline = brdfLookupPipeline, layout = layout, sampler = sampler, placeholder = placeholder }
                    )
                    (Task.map5 (\skyPipeline convertPipeline ( rgbePipeline, rgbePlanarPipeline ) downsamplePipeline ( prefilterPipeline, irradiancePipeline, probeFacesPipeline ) -> EnvironmentPipelines skyPipeline convertPipeline rgbePipeline rgbePlanarPipeline downsamplePipeline prefilterPipeline irradiancePipeline probeFacesPipeline)
                        (pipeline "csSky")
                        (pipeline "csConvert")
                        (Task.map2 Tuple.pair (pipeline "csConvertRgbe") (pipeline "csConvertRgbePlanar"))
                        (pipeline "csDownsample")
                        (Task.map3 (\a b c -> ( a, b, c )) (pipeline "csPrefilter") (pipeline "csIrradiance") (pipeline "csProbeFaces"))
                    )
                    (pipeline "csBrdfLookup")
                    (createLayout device)
                    (Sampler.create device
                        { label = "elm-3d-scene environment maps"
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
                    )
                    (createPlaceholderCube device)
            )
        |> Task.andThen
            (\resources ->
                Task.map3
                    (\brdfLookup filterParametersBuffer skyParametersBuffer ->
                        { brdfLookup = brdfLookup
                        , filterParameters = filterParametersBuffer
                        , skyParameters = skyParametersBuffer
                        }
                    )
                    (Command.createTexture device
                        { label = "elm-3d-scene BRDF lookup"
                        , size = { width = brdfLookupSize, height = brdfLookupSize, depthOrArrayLayers = 3 }
                        , format = Texture.Rgba16Float
                        , dimension = Texture.D2
                        , mipLevelCount = 1
                        , sampleCount = Texture.Samples1
                        , usage = [ Texture.TextureBinding, Texture.StorageBinding, Texture.CopyDestination ]
                        , viewFormats = []
                        }
                        (\texture ->
                            [ Command.writeTexture
                                { destination =
                                    let
                                        location =
                                            Command.textureLocation texture
                                    in
                                    { location | origin = { x = 0, y = 0, z = 1 } }
                                , data = Encode.encode (Encode.sequence (List.map (Encode.unsignedInt32 Bytes.LE) LtcTable.words))
                                , layout = { offset = 0, bytesPerRow = LtcTable.size * 8, rowsPerImage = Just LtcTable.size }
                                , size = { width = LtcTable.size, height = LtcTable.size, depthOrArrayLayers = 2 }
                                }
                            , Command.computePass { label = "elm-3d-scene BRDF lookup", timestampWrites = Nothing }
                                [ ComputePass.setPipeline resources.brdfLookupPipeline
                                , ComputePass.setBindGroup 0
                                    (BindGroup.lazy device
                                        { label = "elm-3d-scene BRDF lookup"
                                        , layout = ComputePipeline.bindGroupLayout 0 resources.brdfLookupPipeline
                                        , entries = [ { binding = 0, resource = BindGroup.textureView (layerView 0 texture) } ]
                                        }
                                    )
                                , ComputePass.dispatch { x = brdfLookupSize // 8, y = brdfLookupSize // 8, z = 1 }
                                ]
                            ]
                        )
                        |> Task.map arrayView
                    )
                    (Buffer.createWithData device
                        { label = "elm-3d-scene environment filtering parameters", usage = [ Buffer.Uniform ] }
                        -- 256 samples per texel for environments, then 64
                        -- for reflection probes (filtered every frame, see
                        -- `filterProbe`)
                        (Encode.encode
                            (Encode.sequence
                                (List.map (filterParameters 256) (List.range 0 (prefilteredLevels - 1))
                                    ++ List.map (filterParameters 64) (List.range 0 (prefilteredLevels - 1))
                                )
                            )
                        )
                    )
                    (Buffer.create device
                        { label = "elm-3d-scene sky parameters"
                        , size = 32
                        , usage = [ Buffer.Uniform, Buffer.CopyDestination ]
                        }
                    )
                    |> Task.andThen
                        (\created ->
                            BindGroup.create device
                                { label = "elm-3d-scene no environment"
                                , layout = resources.layout
                                , entries =
                                    environmentEntries
                                        { prefiltered = resources.placeholder
                                        , irradiance = resources.placeholder
                                        , source = resources.placeholder
                                        , sampler = resources.sampler
                                        , brdfLookup = created.brdfLookup
                                        }
                                }
                                |> Task.map
                                    (\none ->
                                        { device = device
                                        , layout = resources.layout
                                        , sampler = resources.sampler
                                        , brdfLookup = created.brdfLookup
                                        , none = none
                                        , pipelines = resources.pipelines
                                        , filterParameters = created.filterParameters
                                        , skyParameters = created.skyParameters
                                        }
                                    )
                        )
            )


{-| Filter parameters for one prefiltered level with a number of samples per
texel, padded to a slot.
-}
filterParameters : Int -> Int -> Encode.Encoder
filterParameters samples level =
    Encode.sequence
        [ f32 (toFloat level / toFloat (prefilteredLevels - 1))
        , f32 0
        , f32 (toFloat samples)
        , f32 0
        , Encode.sequence (List.repeat ((parameterSlot - 16) // 4) (Encode.unsignedInt32 Bytes.LE 0))
        ]


{-| The layout of bind group 3 (also visible to vertex shaders, for lit
particles, see `Shaders.particleSource`, and compute shaders, for volumetric
light).
-}
createLayout : WebGPU.Device -> Task WebGPU.Error BindGroupLayout
createLayout device =
    let
        cube binding =
            { binding = binding
            , visibility = [ BindGroupLayout.Vertex, BindGroupLayout.Fragment, BindGroupLayout.Compute ]
            , resource = BindGroupLayout.Texture { sampleType = BindGroupLayout.FloatSample, viewDimension = Texture.ViewCube, multisampled = False }
            }
    in
    BindGroupLayout.create device
        { label = "elm-3d-scene environment"
        , entries =
            [ cube 0
            , cube 1
            , { binding = 2
              , visibility = [ BindGroupLayout.Vertex, BindGroupLayout.Fragment, BindGroupLayout.Compute ]
              , resource = BindGroupLayout.Sampler BindGroupLayout.Filtering
              }
            , { binding = 3
              , visibility = [ BindGroupLayout.Vertex, BindGroupLayout.Fragment, BindGroupLayout.Compute ]
              , resource = BindGroupLayout.Texture { sampleType = BindGroupLayout.FloatSample, viewDimension = Texture.View2DArray, multisampled = False }
              }
            , cube 4
            ]
        }


environmentEntries :
    { prefiltered : Texture.View
    , irradiance : Texture.View
    , source : Texture.View
    , sampler : Sampler
    , brdfLookup : Texture.View
    }
    -> List BindGroup.Entry
environmentEntries views =
    [ { binding = 0, resource = BindGroup.textureView views.prefiltered }
    , { binding = 1, resource = BindGroup.textureView views.irradiance }
    , { binding = 2, resource = BindGroup.sampler views.sampler }
    , { binding = 3, resource = BindGroup.textureView views.brdfLookup }
    , { binding = 4, resource = BindGroup.textureView views.source }
    ]


{-| One layer of a 2D array texture, as a 2D texture.
-}
layerView : Int -> Texture -> Texture.View
layerView layer texture =
    let
        info =
            Texture.defaultViewInfo
    in
    Texture.view
        { info
            | dimension = Just Texture.View2D
            , baseArrayLayer = layer
            , arrayLayerCount = Just 1
        }
        texture


arrayView : Texture -> Texture.View
arrayView texture =
    let
        info =
            Texture.defaultViewInfo
    in
    Texture.view { info | dimension = Just Texture.View2DArray } texture


{-| A black 1x1 cube map, bound when a scene has no environment.
-}
createPlaceholderCube : WebGPU.Device -> Task WebGPU.Error Texture.View
createPlaceholderCube device =
    Texture.createWithData device
        { label = "elm-3d-scene no environment"
        , size = { width = 1, height = 1, depthOrArrayLayers = 6 }
        , format = Texture.Rgba8Unorm
        , dimension = Texture.D2
        , mipLevelCount = 1
        , sampleCount = Texture.Samples1
        , usage = [ Texture.TextureBinding ]
        , viewFormats = []
        }
        (Encode.encode (Encode.sequence (List.repeat 24 (Encode.unsignedInt8 0))))
        |> Task.map cubeView



-- FILTERING


levelsFor : Int -> Int
levelsFor size =
    if size <= 1 then
        1

    else
        1 + levelsFor (size // 2)


cubeInfo : String -> Int -> Int -> Texture.TextureInfo
cubeInfo label size levels =
    { label = label
    , size = { width = size, height = size, depthOrArrayLayers = 6 }
    , format = Texture.Rgba16Float
    , dimension = Texture.D2
    , mipLevelCount = levels
    , sampleCount = Texture.Samples1
    , usage = [ Texture.TextureBinding, Texture.StorageBinding ]
    , viewFormats = []
    }


cubeView : Texture -> Texture.View
cubeView texture =
    let
        info =
            Texture.defaultViewInfo
    in
    Texture.view { info | dimension = Just Texture.ViewCube } texture


{-| One mip level of a cube map, as a 2D array with a layer per face.
-}
levelView : Int -> Texture -> Texture.View
levelView level texture =
    let
        info =
            Texture.defaultViewInfo
    in
    Texture.view
        { info
            | dimension = Just Texture.View2DArray
            , baseMipLevel = level
            , mipLevelCount = Just 1
        }
        texture


dispatchSize : Int -> { x : Int, y : Int, z : Int }
dispatchSize size =
    { x = (size + 7) // 8, y = (size + 7) // 8, z = 6 }


{-| Run a compute shader over every texel of a cube map level of the given
size, with the given bind group entries.
-}
dispatch : EnvironmentResources -> ComputePipeline.ComputePipeline -> List BindGroup.Entry -> Int -> List ComputePass.Command
dispatch resources pipeline entries size =
    [ ComputePass.setPipeline pipeline
    , ComputePass.setBindGroup 0
        (BindGroup.lazy resources.device
            { label = "elm-3d-scene environment"
            , layout = ComputePipeline.bindGroupLayout 0 pipeline
            , entries = entries
            }
        )
    , ComputePass.dispatch (dispatchSize size)
    ]


{-| Fill in the mip levels of a cube map after the first one.
-}
downsample : EnvironmentResources -> Texture -> Int -> List ComputePass.Command
downsample resources texture size =
    List.range 1 (levelsFor size - 1)
        |> List.concatMap
            (\level ->
                dispatch resources
                    resources.pipelines.downsample
                    [ { binding = 0, resource = BindGroup.textureView (levelView (level - 1) texture) }
                    , { binding = 1, resource = BindGroup.textureView (levelView level texture) }
                    ]
                    (max 1 (size // (2 ^ level)))
            )


{-| Fill in a prefiltered cube map of the given size from a source cube map.
-}
prefilter : EnvironmentResources -> Texture -> Int -> Texture -> List Command
prefilter resources source size texture =
    [ Command.computePass { label = "elm-3d-scene environment prefiltering", timestampWrites = Nothing }
        (List.range 0 (prefilteredLevels - 1)
            |> List.concatMap
                (\level ->
                    dispatch resources
                        resources.pipelines.prefilter
                        [ { binding = 0, resource = BindGroup.textureView (cubeView source) }
                        , { binding = 1, resource = BindGroup.sampler resources.sampler }
                        , { binding = 2, resource = BindGroup.textureView (levelView level texture) }
                        , { binding = 3
                          , resource =
                                BindGroup.bufferRange
                                    { buffer = resources.filterParameters
                                    , offset = level * parameterSlot
                                    , size = Just 16
                                    }
                          }
                        ]
                        (max 1 (size // (2 ^ level)))
                )
        )
    ]


{-| Fill in an irradiance cube map from a source cube map.
-}
irradiance : EnvironmentResources -> Texture -> Texture -> List Command
irradiance resources source texture =
    [ Command.computePass { label = "elm-3d-scene environment irradiance", timestampWrites = Nothing }
        (dispatch resources
            resources.pipelines.irradiance
            [ { binding = 0, resource = BindGroup.textureView (cubeView source) }
            , { binding = 1, resource = BindGroup.sampler resources.sampler }
            , { binding = 2, resource = BindGroup.textureView (levelView 0 texture) }
            ]
            irradianceSize
        )
    ]


{-| Filter the views of reflection probe number `index` (six layers of
`capture` from layer `6 * index`, see `csProbeFaces`) into the probe's
prefiltered cube map: its six layers of `probes` (a cube map array with
`prefilteredLevels` or more levels), going through `source` (a cube map with
a full mip chain), all `size` texels wide.
-}
filterProbe : EnvironmentResources -> { capture : Texture, source : Texture, probes : Texture, index : Int, size : Int } -> List Command
filterProbe resources { capture, source, probes, index, size } =
    let
        info =
            Texture.defaultViewInfo

        layers level texture =
            Texture.view
                { info
                    | dimension = Just Texture.View2DArray
                    , baseMipLevel = level
                    , mipLevelCount = Just 1
                    , baseArrayLayer = 6 * index
                    , arrayLayerCount = Just 6
                }
                texture
    in
    Command.computePass { label = "elm-3d-scene reflection probe faces", timestampWrites = Nothing }
        (dispatch resources
            resources.pipelines.probeFaces
            [ { binding = 0, resource = BindGroup.textureView (layers 0 capture) }
            , { binding = 1, resource = BindGroup.textureView (levelView 0 source) }
            ]
            size
            ++ downsample resources source size
        )
        :: [ Command.computePass { label = "elm-3d-scene reflection probe prefiltering", timestampWrites = Nothing }
                (List.range 0 (prefilteredLevels - 1)
                    |> List.concatMap
                        (\level ->
                            dispatch resources
                                resources.pipelines.prefilter
                                [ { binding = 0, resource = BindGroup.textureView (cubeView source) }
                                , { binding = 1, resource = BindGroup.sampler resources.sampler }
                                , { binding = 2, resource = BindGroup.textureView (layers level probes) }
                                , { binding = 3
                                  , resource =
                                        BindGroup.bufferRange
                                            { buffer = resources.filterParameters
                                            , offset = (prefilteredLevels + level) * parameterSlot
                                            , size = Just 16
                                            }
                                  }
                                ]
                                (max 1 (size // (2 ^ level)))
                        )
                )
           ]


environmentBindGroupFor : EnvironmentResources -> { source : Texture, prefiltered : Texture, irradiance : Texture } -> BindGroup
environmentBindGroupFor resources textures =
    BindGroup.lazy resources.device
        { label = "elm-3d-scene environment"
        , layout = resources.layout
        , entries =
            environmentEntries
                { prefiltered = cubeView textures.prefiltered
                , irradiance = cubeView textures.irradiance
                , source = cubeView textures.source
                , sampler = resources.sampler
                , brdfLookup = resources.brdfLookup
                }
        }


f32 : Float -> Encode.Encoder
f32 value =
    Encode.float32 Bytes.LE value



-- LOADING


{-| Load a cube map from six sRGB images (in the usual +X, -X, +Y, -Y, +Z, -Z
orientation, with +Y up), and filter it.
-}
loadCubeMap :
    Types.ContextData
    ->
        { upDirection : Direction3d coordinates
        , luminance : Float
        , faces : List String
        }
    -> Task WebGPU.Error Types.EnvironmentData
loadCubeMap context { upDirection, luminance, faces } =
    let
        device =
            context.device

        resources =
            context.environment
    in
    Task.sequence (List.map Image.load faces)
        |> Task.andThen
            (Texture.fromImages device
                { label = "elm-3d-scene environment images"
                , format = Texture.Rgba8Unorm
                , usage = [ Texture.TextureBinding ]
                , mipmaps = False
                , flipY = False
                , premultipliedAlpha = False
                }
            )
        |> Task.andThen
            (\images ->
                let
                    size =
                        Texture.width images
                in
                Command.createTexture device
                    (cubeInfo "elm-3d-scene environment" size (levelsFor size))
                    (\source ->
                        [ Command.computePass { label = "elm-3d-scene environment conversion", timestampWrites = Nothing }
                            (dispatch resources
                                resources.pipelines.convert
                                [ { binding = 0, resource = BindGroup.textureView (levelView 0 images) }
                                , { binding = 1, resource = BindGroup.textureView (levelView 0 source) }
                                ]
                                size
                                ++ downsample resources source size
                            )
                        ]
                    )
                    |> Task.andThen (filterSource resources upDirection luminance size)
            )


{-| Make an environment from a decoded equirectangular HDR image, with cube
faces a quarter of its width.
-}
fromHdr :
    Types.ContextData
    ->
        { upDirection : Direction3d coordinates
        , luminance : Float
        }
    -> Hdr.Image
    -> Task WebGPU.Error Types.EnvironmentData
fromHdr context { upDirection, luminance } image =
    let
        device =
            context.device

        resources =
            context.environment

        size =
            max 1 (image.width // 4)
    in
    Texture.createWithData device
        { label = "elm-3d-scene HDR environment image"
        , size =
            if image.planar then
                { width = image.width, height = 4 * image.height, depthOrArrayLayers = 1 }

            else
                { width = image.width, height = image.height, depthOrArrayLayers = 1 }
        , format =
            if image.planar then
                Texture.R8Uint

            else
                Texture.Rgba8Uint
        , dimension = Texture.D2
        , mipLevelCount = 1
        , sampleCount = Texture.Samples1
        , usage = [ Texture.TextureBinding ]
        , viewFormats = []
        }
        image.data
        |> Task.andThen
            (\rgbe ->
                Command.createTexture device
                    (cubeInfo "elm-3d-scene environment" size (levelsFor size))
                    (\source ->
                        [ Command.computePass { label = "elm-3d-scene environment conversion", timestampWrites = Nothing }
                            (dispatch resources
                                (if image.planar then
                                    resources.pipelines.convertRgbePlanar

                                 else
                                    resources.pipelines.convertRgbe
                                )
                                [ { binding = 0, resource = BindGroup.textureView (Texture.defaultView rgbe) }
                                , { binding = 1, resource = BindGroup.textureView (levelView 0 source) }
                                ]
                                size
                                ++ downsample resources source size
                            )
                        ]
                    )
            )
        |> Task.andThen (filterSource resources upDirection luminance size)


{-| The prefiltered and irradiance cube maps for a source cube map, and the
environment made of them.
-}
filterSource : EnvironmentResources -> Direction3d coordinates -> Float -> Int -> Texture -> Task WebGPU.Error Types.EnvironmentData
filterSource resources upDirection luminance size source =
    let
        device =
            resources.device

        prefilteredSize =
            min 256 size
    in
    Task.map2
        (\prefiltered irradianceTexture ->
            { source =
                Types.LoadedCubeMap
                    { bindGroup =
                        environmentBindGroupFor resources
                            { source = source, prefiltered = prefiltered, irradiance = irradianceTexture }
                    , levels = prefilteredLevels
                    , textures = [ source, prefiltered, irradianceTexture ]
                    }
            , rotation = rotationFor upDirection
            , scale = luminance
            }
        )
        (Command.createTexture device
            (cubeInfo "elm-3d-scene environment prefiltered" prefilteredSize prefilteredLevels)
            (prefilter resources source prefilteredSize)
        )
        (Command.createTexture device
            (cubeInfo "elm-3d-scene environment irradiance" irradianceSize 1)
            (irradiance resources source)
        )



-- SKY


{-| Bind group 3 for a procedural sky: lazy cube maps keyed by the sky's
parameters, rendered and filtered the first time they are used.
-}
skyBindGroup : EnvironmentResources -> SkyParameters -> BindGroup
skyBindGroup resources sky =
    let
        key =
            String.join " "
                (List.map String.fromFloat
                    [ sky.sunDirection.x, sky.sunDirection.y, sky.sunDirection.z, sky.mieScale, sky.sunIlluminance ]
                )

        lazyCube name size levels initialize =
            Command.lazyTexture resources.device
                { key = "elm-3d-scene sky " ++ name ++ " " ++ key
                , texture = cubeInfo ("elm-3d-scene sky " ++ name) size levels
                , initialize = initialize
                }

        source =
            lazyCube "source" skySize (levelsFor skySize) <|
                \texture ->
                    -- The parameters buffer is scratch space, only read by the
                    -- dispatch right after writing it
                    [ Command.writeBuffer
                        { buffer = resources.skyParameters
                        , offset = 0
                        , data =
                            Encode.encode
                                (Encode.sequence
                                    (List.map f32
                                        [ sky.sunDirection.x, sky.sunDirection.y, sky.sunDirection.z, sky.mieScale, sky.sunIlluminance, 0, 0, 0 ]
                                    )
                                )
                        }
                    , Command.computePass { label = "elm-3d-scene sky", timestampWrites = Nothing }
                        (dispatch resources
                            resources.pipelines.sky
                            [ { binding = 0, resource = BindGroup.textureView (levelView 0 texture) }
                            , { binding = 1, resource = BindGroup.bufferRange { buffer = resources.skyParameters, offset = 0, size = Nothing } }
                            ]
                            skySize
                            ++ downsample resources texture skySize
                        )
                    ]
    in
    environmentBindGroupFor resources
        { source = source
        , prefiltered = lazyCube "prefiltered" skySize prefilteredLevels (prefilter resources source skySize)
        , irradiance = lazyCube "irradiance" irradianceSize 1 (irradiance resources source)
        }


{-| Turns world directions into cube map directions: the up direction becomes
+Y.
-}
rotationFor : Direction3d coordinates -> Mat4
rotationFor upDirection =
    let
        u =
            Direction3d.unwrap upDirection

        x =
            Direction3d.unwrap (Direction3d.perpendicularTo upDirection)

        -- z = x cross u, for a right-handed frame
        z =
            { x = x.y * u.z - x.z * u.y
            , y = x.z * u.x - x.x * u.z
            , z = x.x * u.y - x.y * u.x
            }
    in
    { m11 = x.x
    , m12 = x.y
    , m13 = x.z
    , m14 = 0
    , m21 = u.x
    , m22 = u.y
    , m23 = u.z
    , m24 = 0
    , m31 = z.x
    , m32 = z.y
    , m33 = z.z
    , m34 = 0
    , m41 = 0
    , m42 = 0
    , m43 = 0
    , m44 = 1
    }


{-| Sun illuminance at the top of the atmosphere, in lux.
-}
sunIlluminance : Float
sunIlluminance =
    120000


{-| Angular radius of the sun, in radians.
-}
sunAngularRadius : Float
sunAngularRadius =
    0.00465


{-| The parameters of a procedural sky, from world directions.
-}
skyParameters : { upDirection : Direction3d coordinates, sunlightDirection : Direction3d coordinates, haze : Float } -> ( Mat4, SkyParameters )
skyParameters { upDirection, sunlightDirection, haze } =
    let
        rotation =
            rotationFor upDirection

        toSun =
            Direction3d.unwrap (Direction3d.reverse sunlightDirection)

        m =
            rotation

        sunDirection =
            { x = m.m11 * toSun.x + m.m12 * toSun.y + m.m13 * toSun.z
            , y = m.m21 * toSun.x + m.m22 * toSun.y + m.m23 * toSun.z
            , z = m.m31 * toSun.x + m.m32 * toSun.y + m.m33 * toSun.z
            }

        mieScale =
            0.2 + 3 * clamp 0 1 haze

        transmittance =
            sunTransmittance sunDirection mieScale

        solidAngle =
            pi * sunAngularRadius * sunAngularRadius
    in
    ( rotation
    , { sunDirection = sunDirection
      , mieScale = mieScale
      , sunIlluminance = sunIlluminance
      , sunRadiance =
            { r = sunIlluminance * transmittance.r / solidAngle
            , g = sunIlluminance * transmittance.g / solidAngle
            , b = sunIlluminance * transmittance.b / solidAngle
            }
      }
    )


{-| How much sunlight makes it through the atmosphere to the ground, per color
channel (the same model as `csSky`, see `Shaders`).
-}
sunTransmittance : { x : Float, y : Float, z : Float } -> Float -> { r : Float, g : Float, b : Float }
sunTransmittance sunDirection mieScale =
    let
        earthRadius =
            6.36e6

        atmosphereRadius =
            6.42e6

        originY =
            earthRadius + 2

        -- ray from (0, originY, 0) in direction sunDirection
        b =
            originY * sunDirection.y

        c =
            originY * originY - earthRadius * earthRadius

        groundDiscriminant =
            b * b - c

        hitsGround =
            groundDiscriminant >= 0 && (-b - sqrt groundDiscriminant) > 0
    in
    if hitsGround then
        { r = 0, g = 0, b = 0 }

    else
        let
            exitDistance =
                -b + sqrt (max 0 (b * b - (originY * originY - atmosphereRadius * atmosphereRadius)))

            steps =
                32

            stepLength =
                exitDistance / steps

            ( rayleighDepth, mieDepth ) =
                List.range 0 (steps - 1)
                    |> List.foldl
                        (\i ( rayleigh, mie ) ->
                            let
                                t =
                                    (toFloat i + 0.5) * stepLength

                                px =
                                    sunDirection.x * t

                                py =
                                    originY + sunDirection.y * t

                                pz =
                                    sunDirection.z * t

                                height =
                                    sqrt (px * px + py * py + pz * pz) - earthRadius
                            in
                            ( rayleigh + e ^ (-height / 7994) * stepLength
                            , mie + e ^ (-height / 1200) * stepLength
                            )
                        )
                        ( 0, 0 )

            mieExtinction =
                4.44e-6 * mieScale * mieDepth
        in
        { r = e ^ -(5.802e-6 * rayleighDepth + mieExtinction)
        , g = e ^ -(1.3558e-5 * rayleighDepth + mieExtinction)
        , b = e ^ -(3.31e-5 * rayleighDepth + mieExtinction)
        }



-- RENDERING


{-| Bind group 3 for a scene with the given environment.
-}
environmentBindGroup : EnvironmentResources -> Maybe Types.EnvironmentData -> BindGroup
environmentBindGroup resources maybeEnvironment =
    case Maybe.map .source maybeEnvironment of
        Just (Types.ProceduralSky sky) ->
            skyBindGroup resources sky

        Just (Types.LoadedCubeMap loaded) ->
            loaded.bindGroup

        Nothing ->
            resources.none


{-| The environment part of the `Scene` uniforms in the shader.
-}
uniforms : Maybe Types.EnvironmentData -> Encode.Encoder
uniforms maybeEnvironment =
    case maybeEnvironment of
        Nothing ->
            Encode.sequence (Encode.sequence (List.map f32 [ 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1 ]) :: List.repeat 12 (f32 0))

        Just environment ->
            let
                m =
                    environment.rotation

                ( levels, sun ) =
                    case environment.source of
                        Types.ProceduralSky sky ->
                            ( prefilteredLevels
                            , [ sky.sunDirection.x
                              , sky.sunDirection.y
                              , sky.sunDirection.z
                              , cos sunAngularRadius
                              , sky.sunRadiance.r
                              , sky.sunRadiance.g
                              , sky.sunRadiance.b
                              , 0
                              ]
                            )

                        Types.LoadedCubeMap loaded ->
                            ( loaded.levels, List.repeat 8 0 )
            in
            -- column-major
            List.map f32
                ([ m.m11, m.m21, m.m31, m.m41, m.m12, m.m22, m.m32, m.m42, m.m13, m.m23, m.m33, m.m43, m.m14, m.m24, m.m34, m.m44 ]
                    ++ [ 1, environment.scale, toFloat (levels - 1), 0 ]
                    ++ sun
                )
                |> Encode.sequence
