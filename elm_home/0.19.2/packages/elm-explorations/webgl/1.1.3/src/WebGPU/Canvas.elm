module WebGPU.Canvas exposing
    ( Canvas, AlphaMode(..), ColorSpace(..), ToneMapping(..)
    , view
    , CanvasWithAttachments, Attachments, Target, viewWithAttachments
    , preferredFormat
    , onError, settle
    , statistics
    )

{-| Present rendering to an HTML `<canvas>`.

Rendering happens in `view`: describe a frame as a `List Command`, and it is
submitted whenever the canvas is drawn. The `render` function receives the
canvas's current texture (the "swapchain texture" in SDL terms) to use as a
color attachment, or as the source or destination of a copy.

    view : Model -> Html Msg
    view model =
        Canvas.view
            [ Html.Attributes.style "width" "800px" ]
            { device = model.device
            , format = Canvas.preferredFormat model.device
            , alphaMode = Canvas.Opaque
            , colorSpace = Canvas.Srgb
            , toneMapping = Canvas.Standard
            , usage = []
            , viewFormats = []
            , width = 800
            , height = 600
            , render =
                \swapchain ->
                    [ Command.writeBuffer { buffer = model.uniforms, offset = 0, data = camera model.time }
                    , Command.renderPass
                        { label = "scene"
                        , colorAttachments =
                            [ { view = Texture.defaultView swapchain
                              , resolveTarget = Nothing
                              , depthSlice = Nothing
                              , load = RenderPass.Clear { r = 0, g = 0, b = 0, a = 1 }
                              , store = RenderPass.Store
                              }
                            ]
                        , depthStencilAttachment = Nothing
                        , occlusionQuerySet = Nothing
                        , timestampWrites = Nothing
                        }
                        [ RenderPass.setPipeline model.pipeline
                        , RenderPass.draw { vertexCount = 3, instanceCount = 1, firstVertex = 0, firstInstance = 0 }
                        ]
                    ]
            }

@docs Canvas, AlphaMode, ColorSpace, ToneMapping
@docs view


# Depth and multisampling

@docs CanvasWithAttachments, Attachments, Target, viewWithAttachments


# Other

@docs preferredFormat
@docs onError, settle


# Debugging

@docs statistics

-}

import Elm.Kernel.WebGPU
import Html exposing (Html)
import Html.Attributes
import Html.Events
import Json.Decode as Decode
import Json.Encode as Encode
import WebGPU
import WebGPU.Command exposing (Command)
import WebGPU.Texture as Texture exposing (Texture)


{-| How the canvas is configured and what to draw on it.

  - `format`: the format of the swapchain texture, usually [`preferredFormat`](#preferredFormat).
  - `colorSpace` and `toneMapping`: how the colors in the swapchain texture are
    displayed. For high dynamic range output, use the `Rgba16Float` format with
    `Extended` tone mapping.
  - `usage`: extra usages of the swapchain texture besides `RenderAttachment`,
    such as `CopySource` for taking screenshots.
  - `viewFormats`: other formats that views of the swapchain texture may use,
    such as `Bgra8UnormSrgb` for a `Bgra8Unorm` canvas, to write linear colors
    and have them encoded as sRGB.
  - `width` and `height`: the size of the drawing buffer in pixels. Size the
    element itself with CSS, multiply by `devicePixelRatio` for crisp output.
  - `render`: called with the swapchain texture every time the canvas is drawn.

-}
type alias Canvas =
    { device : WebGPU.Device
    , format : Texture.Format
    , alphaMode : AlphaMode
    , colorSpace : ColorSpace
    , toneMapping : ToneMapping
    , usage : List Texture.Usage
    , viewFormats : List Texture.Format
    , width : Int
    , height : Int
    , render : Texture -> List Command
    }


{-| How the canvas is composited with the rest of the page.

  - `Opaque`: alpha is ignored.
  - `Premultiplied`: color values must already be multiplied by alpha.

-}
type AlphaMode
    = Opaque
    | Premultiplied


{-| The color space the swapchain texture's colors are in.

  - `Srgb`: the usual color space of the web.
  - `DisplayP3`: a wider gamut, with more saturated colors on displays that
    support it.

-}
type ColorSpace
    = Srgb
    | DisplayP3


{-| How colors outside the range a display can show are handled.

  - `Standard`: they are clamped to the range of a standard display.
  - `Extended`: on high dynamic range displays, values above 1 in a
    `Rgba16Float` canvas are shown brighter than white, up to what the display
    supports. Elsewhere this is the same as `Standard`.

-}
type ToneMapping
    = Standard
    | Extended


{-| Render a canvas.
-}
view : List (Html.Attribute msg) -> Canvas -> Html msg
view =
    Elm.Kernel.WebGPU.canvas


{-| Like [`Canvas`](#Canvas), but the canvas also provides a depth/stencil
texture and a multisampled color texture that always match its size, like the
`depth`, `stencil` and `antialias` options of a WebGL context.

  - `depthStencil`: the format of the depth/stencil texture, if any.
  - `sampleCount`: with `Samples4`, render into `multisampled` and resolve
    into `swapchain`. The depth/stencil texture uses the same sample count.

Other textures to render into, such as a high dynamic range texture to
post-process into the swapchain texture, come from
[`Attachments`](#Attachments)' `target`.

-}
type alias CanvasWithAttachments =
    { device : WebGPU.Device
    , format : Texture.Format
    , alphaMode : AlphaMode
    , colorSpace : ColorSpace
    , toneMapping : ToneMapping
    , usage : List Texture.Usage
    , viewFormats : List Texture.Format
    , width : Int
    , height : Int
    , depthStencil : Maybe Texture.Format
    , sampleCount : Texture.SampleCount
    , render : Attachments -> List Command
    }


{-| An extra texture to render into each frame (see
[`Attachments`](#Attachments)). Each `label` names one texture of the canvas,
so give different textures different labels. It can always be used as a
`RenderAttachment`; `usage` lists any other usages, such as `TextureBinding` to
read it in a later pass. `size` is `Nothing` for a texture the size of the
canvas, or a fixed size (with any number of array layers), for example for
shadow maps. Textures with `mipmaps` have a full chain of mip levels (fill
them with [`Command.generateMipmaps`](WebGPU-Command#generateMipmaps), say),
for example for a blurry copy of the scene behind frosted glass:

    hdr : Canvas.Target
    hdr =
        { label = "hdr"
        , format = Texture.Rgba16Float
        , sampleCount = Texture.Samples1
        , usage = [ Texture.TextureBinding ]
        , size = Nothing
        , mipmaps = False
        }

-}
type alias Target =
    { label : String
    , format : Texture.Format
    , sampleCount : Texture.SampleCount
    , usage : List Texture.Usage
    , size : Maybe Texture.Size
    , mipmaps : Bool
    }


{-| The textures to render a frame into. `multisampled` is `Nothing` unless
the sample count is `Samples4`. `target` gives the canvas's texture for a
[`Target`](#Target), made the first time a frame asks for it:

    render attachments =
        let
            hdrTexture =
                attachments.target hdr
        in
        ...

Each canvas has its own textures, which are replaced when its size or a
texture's description changes, and released after a frame that doesn't use
them, so only use them in the frame they were passed to `render` in. A texture
that every frame uses keeps its contents from one frame to the next, for
example to add frames up, until it is replaced; a new texture is all zeros.

-}
type alias Attachments =
    { swapchain : Texture
    , depthStencil : Maybe Texture
    , multisampled : Maybe Texture
    , target : Target -> Texture
    }


{-| Render a canvas whose depth/stencil and multisampled textures are
managed for you, so that changing its size never needs a `Task`.

    Canvas.viewWithAttachments []
        { device = device
        , format = Canvas.preferredFormat device
        , alphaMode = Canvas.Opaque
        , colorSpace = Canvas.Srgb
        , toneMapping = Canvas.Standard
        , usage = []
        , viewFormats = []
        , width = 800
        , height = 600
        , depthStencil = Just Texture.Depth24Plus
        , sampleCount = Texture.Samples4
        , render =
            \{ swapchain, depthStencil, multisampled } -> [ ... ]
        }

-}
viewWithAttachments : List (Html.Attribute msg) -> CanvasWithAttachments -> Html msg
viewWithAttachments attributes config =
    view attributes
        { device = config.device
        , format = config.format
        , alphaMode = config.alphaMode
        , colorSpace = config.colorSpace
        , toneMapping = config.toneMapping
        , usage = config.usage
        , viewFormats = config.viewFormats
        , width = config.width
        , height = config.height
        , render = Elm.Kernel.WebGPU.canvasAttachments config
        }


{-| The format that displays most efficiently on this system, either
`Bgra8Unorm` or `Rgba8Unorm`. It takes a `Device` only to guarantee WebGPU is
available.
-}
preferredFormat : WebGPU.Device -> Texture.Format
preferredFormat =
    Elm.Kernel.WebGPU.preferredCanvasFormat


{-| Errors from rendering in `view` have no task to fail, so they are reported
through this event instead.

    Canvas.view [ Canvas.onError GotRenderError ] { ... }

A broken frame usually fails the same way every frame, so each error is
reported once, and again only after a frame succeeds.

-}
onError : (WebGPU.Error -> msg) -> Html.Attribute msg
onError toMsg =
    Html.Events.on "webgpuerror"
        (Decode.field "detail" Decode.value
            |> Decode.map (Elm.Kernel.WebGPU.errorFromEventDetail >> toMsg)
        )


{-| Keep drawing the latest frame for this many more animation frames after
it changes, while `view` doesn't draw a new one. For rendering that gets
better over several frames (like temporal antialiasing, which blends each
frame with the ones before): without it, a scene that stops changing is left
as it was in the first frame after the change. The commands should give the
same result drawn twice, apart from such smoothing (so not ones that step a
simulation forward). While `view` keeps drawing every frame, nothing extra is
drawn.

    Canvas.view [ Canvas.settle 32 ] { ... }

-}
settle : Int -> Html.Attribute msg
settle frames =
    Html.Attributes.property "elmWebGPUSettle" (Encode.int frames)


{-| Show a panel of statistics over the canvas, updated every time it's drawn:

  - frames per second (how often the canvas is drawn) and the time between
    frames
  - how long frames take on the CPU (the `render` function and encoding its
    commands) and on the GPU (from submitting the commands until the GPU is
    done with them)
  - draw calls, vertices drawn (not counting indirect draws, whose counts are
    on the GPU) and render passes per frame
  - the memory used by every live GPU buffer and texture made through this
    package (counted from their sizes, so it's an estimate), and by JavaScript
    where the browser tells (Chrome)

The panel follows the canvas around the page and is drawn by the browser on top
of it, so it doesn't show up in screenshots taken with `CopySource`. The rows
given here are added at the bottom, for statistics of your own:

    Canvas.view
        [ Canvas.statistics [ ( "objects", String.fromInt (List.length model.objects) ) ] ]
        { ... }

-}
statistics : List ( String, String ) -> Html.Attribute msg
statistics rows =
    Html.Attributes.property "elmWebGPUStatistics"
        (Encode.list (\( name, value ) -> Encode.list Encode.string [ name, value ]) rows)
