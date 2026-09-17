module Scene3d.Environment exposing
    ( Environment
    , Sky, sky, sun
    , loadCubeMap
    , loadHdr, fromHdrBytes, HdrError(..)
    , destroy
    )

{-| Environments surround a scene: they can light it with
[`Scene3d.withEnvironment`](Scene3d#withEnvironment), so that shiny materials
reflect them and matte materials are lit by them from every direction, and be
shown behind it with [`Scene3d.skybox`](Scene3d#skybox).

Environment maps are filtered on the GPU with compute shaders: for each roughness level, a blurred
copy of the environment for specular reflections, and the diffuse irradiance
coming from every direction.

@docs Environment


# Procedural sky

@docs Sky, sky, sun


# Cube maps

@docs loadCubeMap


# HDR images

@docs loadHdr, fromHdrBytes, HdrError


# Freeing GPU memory

@docs destroy

-}

import Bytes exposing (Bytes)
import Direction3d exposing (Direction3d)
import Http
import Illuminance
import Luminance exposing (Luminance)
import Scene3d.Context exposing (Context)
import Scene3d.EnvironmentMap as EnvironmentMap
import Scene3d.Hdr as Hdr
import Scene3d.Light as Light exposing (CastsShadows, Light)
import Scene3d.Types as Types
import Task exposing (Task)
import WebGPU
import WebGPU.Texture


{-| An environment in a particular coordinate system.
-}
type alias Environment coordinates =
    Types.Environment coordinates


{-| A physically based clear sky, from single scattering in the atmosphere
(blue from Rayleigh scattering by air molecules, white haze around the sun from
Mie scattering by aerosols), above a gray ground:

    Environment.sky
        { upDirection = Direction3d.positiveZ
        , sunlightDirection = Direction3d.xyZ (Angle.degrees 45) (Angle.degrees -30)
        , haze = 0.2
        }

  - `sunlightDirection` is the direction the sunlight travels in, like for
    [`Light.directional`](Scene3d-Light#directional): pointing down when the
    sun is up. When the sun is close to the horizon, the sky turns orange and
    then dark.
  - `haze` goes from 0 (very clear) to 1 (very hazy).

The sky is in absolute units (nits), so the exposure for a sunny day (EV 14
to EV 16) works well. It is rendered and filtered on the GPU the first time a
sky with particular parameters is used, and cached for as long as it keeps
being used, so changing the parameters every frame (to animate the time of
day, say) costs a little each frame, and an unchanging sky costs nothing. The
sun itself only shows up in [skyboxes](Scene3d#skybox); to light a scene by it,
add the [`sun`](#sun).

-}
sky : Sky coordinates -> Environment coordinates
sky parameters =
    let
        ( rotation, skyParameters ) =
            EnvironmentMap.skyParameters parameters
    in
    Types.Environment
        { source = Types.ProceduralSky skyParameters
        , rotation = rotation
        , scale = 1
        }


{-| The parameters of a [`sky`](#sky) and its [`sun`](#sun).
-}
type alias Sky coordinates =
    { upDirection : Direction3d coordinates
    , sunlightDirection : Direction3d coordinates
    , haze : Float
    }


{-| The directional light of the sun in a [`sky`](#sky) with the same
parameters, dimmed and reddened by the atmosphere the way the sky is:

    sunParameters =
        { upDirection = Direction3d.positiveZ
        , sunlightDirection = sunlightDirection
        , haze = 0.2
        }

    lights =
        Scene3d.oneLight (Environment.sun (Light.castsShadows True) sunParameters)
            |> Scene3d.withEnvironment (Environment.sky sunParameters)

-}
sun : CastsShadows castsShadows -> Sky coordinates -> Light coordinates castsShadows
sun castsShadows parameters =
    let
        ( _, skyParameters ) =
            EnvironmentMap.skyParameters parameters

        transmittance =
            EnvironmentMap.sunTransmittance skyParameters.sunDirection skyParameters.mieScale

        (Types.Light light) =
            Light.directional castsShadows
                { chromaticity = Light.daylight
                , intensity = Illuminance.lux 1
                , direction = parameters.sunlightDirection
                }
    in
    Types.Light
        { light
            | r = EnvironmentMap.sunIlluminance * transmittance.r
            , g = EnvironmentMap.sunIlluminance * transmittance.g
            , b = EnvironmentMap.sunIlluminance * transmittance.b
        }


{-| Load a cube map from six images, one per face, for example a photo of
real surroundings. The faces are in the usual orientation for cube maps (the
one used by WebGL, WebGPU and most cube map downloads), with +Y as the up
direction; `upDirection` gives the direction in your scene's coordinates that
the cube map's +Y should point in.

    Environment.loadCubeMap context
        { upDirection = Direction3d.positiveZ
        , luminance = Luminance.nits 5000
        , positiveX = "assets/cubemap/posx.jpg"
        , negativeX = "assets/cubemap/negx.jpg"
        , positiveY = "assets/cubemap/posy.jpg"
        , negativeY = "assets/cubemap/negy.jpg"
        , positiveZ = "assets/cubemap/posz.jpg"
        , negativeZ = "assets/cubemap/negz.jpg"
        }

The images are in sRGB, so they can't represent the actual brightness of the
surroundings; `luminance` gives the luminance that white pixels should have.
The images must be square and all the same size.

-}
loadCubeMap :
    Context
    ->
        { upDirection : Direction3d coordinates
        , luminance : Luminance
        , positiveX : String
        , negativeX : String
        , positiveY : String
        , negativeY : String
        , positiveZ : String
        , negativeZ : String
        }
    -> Task WebGPU.Error (Environment coordinates)
loadCubeMap (Types.Context context) arguments =
    EnvironmentMap.loadCubeMap context
        { upDirection = arguments.upDirection
        , luminance = Luminance.inNits arguments.luminance
        , faces =
            [ arguments.positiveX
            , arguments.negativeX
            , arguments.positiveY
            , arguments.negativeY
            , arguments.positiveZ
            , arguments.negativeZ
            ]
        }
        |> Task.map Types.Environment


{-| Load an environment from an equirectangular (latitude-longitude) high
dynamic range image in the Radiance HDR format (`.hdr`), the usual format for
photos of real surroundings that light a scene (like those from
[Poly Haven](https://polyhaven.com/hdris)):

    Environment.loadHdr context
        { url = "assets/park.hdr"
        , upDirection = Direction3d.positiveZ
        , luminance = Luminance.nits 1
        }

The top of the image is `upDirection`. For an up direction of
`Direction3d.positiveY` or `positiveZ`, the center of the image is in the -X
direction (and the left edge of the image in the +X direction), the same as in
the renderer of the [Enterprise PBR validation suite](https://github.com/DassaultSystemes-Technology/EnterprisePBRShadingModel/tree/master/validation).
Unlike sRGB images, HDR images hold how bright their
surroundings actually are (up to a scale): `luminance` is the luminance of a
pixel value of 1. The cube map faces are a quarter of the image's width.

-}
loadHdr :
    Context
    ->
        { url : String
        , upDirection : Direction3d coordinates
        , luminance : Luminance
        }
    -> Task HdrError (Environment coordinates)
loadHdr context { url, upDirection, luminance } =
    Http.task
        { method = "GET"
        , headers = []
        , url = url
        , body = Http.emptyBody
        , resolver =
            Http.bytesResolver
                (\response ->
                    case response of
                        Http.GoodStatus_ _ body ->
                            Ok body

                        Http.BadStatus_ metadata _ ->
                            Err (HdrNotLoaded (Http.BadStatus metadata.statusCode))

                        Http.BadUrl_ badUrl ->
                            Err (HdrNotLoaded (Http.BadUrl badUrl))

                        Http.Timeout_ ->
                            Err (HdrNotLoaded Http.Timeout)

                        Http.NetworkError_ ->
                            Err (HdrNotLoaded Http.NetworkError)
                )
        , timeout = Nothing
        }
        |> Task.andThen (fromHdrBytes context { upDirection = upDirection, luminance = luminance })


{-| Like [`loadHdr`](#loadHdr), for the bytes of a `.hdr` file.
-}
fromHdrBytes :
    Context
    -> { upDirection : Direction3d coordinates, luminance : Luminance }
    -> Bytes
    -> Task HdrError (Environment coordinates)
fromHdrBytes (Types.Context context) { upDirection, luminance } bytes =
    case Hdr.decode bytes of
        Ok image ->
            EnvironmentMap.fromHdr context { upDirection = upDirection, luminance = Luminance.inNits luminance } image
                |> Task.map Types.Environment
                |> Task.mapError HdrNotUploaded

        Err message ->
            Task.fail (InvalidHdr message)


{-| What can go wrong when loading an HDR image: it can't be downloaded, isn't
a valid (or supported) Radiance HDR file, or can't be uploaded to the GPU.
-}
type HdrError
    = HdrNotLoaded Http.Error
    | InvalidHdr String
    | HdrNotUploaded WebGPU.Error


{-| Free a loaded environment's cube maps right away, instead of whenever the
browser gets around to garbage collecting them. This is optional: an
environment that is no longer used is cleaned up eventually anyway. After
destroying an environment, make sure that no scene uses it. Destroying a
[`sky`](#sky) does nothing (skies are cached by [`Scene3d.Context`](Scene3d#Context)).
-}
destroy : Environment coordinates -> Task Never ()
destroy (Types.Environment environment) =
    case environment.source of
        Types.ProceduralSky _ ->
            Task.succeed ()

        Types.LoadedCubeMap { textures } ->
            textures
                |> List.map WebGPU.Texture.destroy
                |> Task.sequence
                |> Task.map (\_ -> ())
