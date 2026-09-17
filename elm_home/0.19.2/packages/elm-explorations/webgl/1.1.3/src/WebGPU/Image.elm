module WebGPU.Image exposing
    ( Image
    , load, fromBytes
    , width, height
    )

{-| Decoded images on the CPU side, ready to become textures with
[`Texture.fromImage`](WebGPU-Texture#fromImage):

    Image.load "assets/crate.png"
        |> Task.andThen
            (Texture.fromImage device
                { label = "crate"
                , format = Texture.Rgba8UnormSrgb
                , usage = [ Texture.TextureBinding ]
                , mipmaps = True
                , flipY = False
                , premultipliedAlpha = False
                }
            )

To update a texture that changes over time, use
[`Command.copyImageToTexture`](WebGPU-Command#copyImageToTexture).

@docs Image
@docs load, fromBytes
@docs width, height

-}

import Bytes exposing (Bytes)
import Elm.Kernel.WebGPU
import Task exposing (Task)
import WebGPU


{-| A decoded image (an `ImageBitmap` under the hood).
-}
type Image
    = Image


{-| Fetch and decode an image from a URL.
-}
load : String -> Task WebGPU.Error Image
load =
    Elm.Kernel.WebGPU.loadImage


{-| Decode an image you already have the bytes for, for example from an
`Http.bytesResolver`. The MIME type is something like `"image/png"`.
-}
fromBytes : { mimeType : String } -> Bytes -> Task WebGPU.Error Image
fromBytes =
    Elm.Kernel.WebGPU.imageFromBytes


{-| -}
width : Image -> Int
width =
    Elm.Kernel.WebGPU.imageWidth


{-| -}
height : Image -> Int
height =
    Elm.Kernel.WebGPU.imageHeight
