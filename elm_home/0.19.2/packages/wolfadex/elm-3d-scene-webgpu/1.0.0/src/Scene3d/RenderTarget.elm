module Scene3d.RenderTarget exposing
    ( RenderTarget, create, texture, destroy
    , width, height
    )

{-| A texture that a scene is rendered into every frame, for screens (a TV
showing a security camera, a rear-view mirror, a minimap...): render a scene
into it with [`Scene3d.renderToTexture`](Scene3d#renderToTexture), and use
its [`texture`](#texture) in any textured material.

    type alias Model =
        { context : Scene3d.Context
        , screen : RenderTarget
        }

    init : Scene3d.Context -> Task WebGPU.Error RenderTarget
    init context =
        RenderTarget.create context { width = 512, height = 288 }

    tv : Model -> Entity WorldCoordinates
    tv model =
        Scene3d.group
            [ Scene3d.renderToTexture model.screen
                { camera = securityCamera
                , clipDepth = Length.centimeters 10
                , lights = Scene3d.oneLight ceilingLight
                , exposure = Scene3d.exposureValue 6
                , toneMapping = Scene3d.noToneMapping
                , whiteBalance = Light.fluorescent
                , background = Scene3d.backgroundColor Color.black
                , entities = room
                }
            , Scene3d.quad (Material.texturedEmissive (RenderTarget.texture model.screen) (Luminance.nits 200))
                p1
                p2
                p3
                p4
            ]

@docs RenderTarget, create, texture, destroy
@docs width, height

-}

import Scene3d.Context exposing (Context)
import Scene3d.Material as Material
import Scene3d.Types as Types
import Task exposing (Task)
import WebGPU
import WebGPU.Sampler as Sampler
import WebGPU.Texture


{-| A texture to render a scene into.
-}
type alias RenderTarget =
    Types.RenderTarget


{-| Create a render target of the given size in pixels, with mip levels so that
it isn't noisy when seen from far away.
-}
create : Context -> { width : Int, height : Int } -> Task WebGPU.Error RenderTarget
create (Types.Context context) size =
    let
        targetWidth =
            max 1 size.width

        targetHeight =
            max 1 size.height

        mipLevelCount =
            1 + floor (logBase 2 (toFloat (max targetWidth targetHeight)))
    in
    Task.map2
        (\createdTexture sampler ->
            Types.RenderTarget
                { texture = createdTexture
                , view = WebGPU.Texture.defaultView createdTexture
                , sampler = sampler
                , width = targetWidth
                , height = targetHeight
                }
        )
        (WebGPU.Texture.create context.device
            { label = "elm-3d-scene render target"
            , size = { width = targetWidth, height = targetHeight, depthOrArrayLayers = 1 }
            , format = context.format
            , dimension = WebGPU.Texture.D2
            , mipLevelCount = mipLevelCount
            , sampleCount = WebGPU.Texture.Samples1
            , usage = [ WebGPU.Texture.RenderAttachment, WebGPU.Texture.TextureBinding ]
            , viewFormats = []
            }
        )
        (Sampler.create context.device
            { label = "elm-3d-scene render target"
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


{-| The image rendered into a render target, as a color texture (like one
[loaded](Scene3d-Material#load) from an image), with texture coordinates from
(0, 0) at its bottom left to (1, 1) at its top right. It's what was rendered
into it this frame, or the frame before when the scene rendered into it shows
the texture itself (a camera filming its own screen).
-}
texture : RenderTarget -> Material.Texture value
texture (Types.RenderTarget target) =
    let
        data =
            Types.textureData target.texture target.sampler
    in
    -- the first row of the texture is the top of the image
    Types.Texture
        { url = ""
        , data =
            { data
                | view = target.view
                , uvTransform = { m11 = 1, m12 = 0, m13 = 0, m21 = 0, m22 = -1, m23 = 1 }
            }
        }


{-| The width of a render target, in pixels.
-}
width : RenderTarget -> Int
width (Types.RenderTarget target) =
    target.width


{-| The height of a render target, in pixels.
-}
height : RenderTarget -> Int
height (Types.RenderTarget target) =
    target.height


{-| Free the GPU memory of a render target that won't be used again.
-}
destroy : RenderTarget -> Task Never ()
destroy (Types.RenderTarget target) =
    WebGPU.Texture.destroy target.texture
