module WebGPU.Command exposing
    ( Command, submit
    , createTexture, lazyTexture
    , renderPass, computePass
    , writeBuffer, writeTexture, copyImageToTexture
    , copyBufferToBuffer, copyBufferToTexture, copyTextureToBuffer, copyTextureToTexture, clearBuffer
    , BufferLocation, TextureLocation, Origin, DataLayout, textureLocation
    , resolveQuerySet
    , generateMipmaps, blit, BlitRegion, Flip(..)
    , batch, debugGroup
    )

{-| Work for the GPU, described as a list of commands.

In WebGPU terms a `List Command` covers creating a command encoder, recording
passes and copies, and submitting it to the queue, plus any `queue.writeBuffer`
style uploads. Commands always run in the order they appear in the list.

    Command.submit device
        [ Command.writeBuffer { buffer = uniforms, offset = 0, data = cameraBytes }
        , Command.computePass { label = "simulate", timestampWrites = Nothing }
            [ ComputePass.setPipeline simulate
            , ComputePass.setBindGroup 0 particleBindGroup
            , ComputePass.dispatch { x = 256, y = 1, z = 1 }
            ]
        ]

To draw to the screen, return a `List Command` from the `render` function of
[`WebGPU.Canvas`](WebGPU-Canvas) instead of submitting it yourself.

@docs Command, submit


# Textures filled in by commands

These create a texture together with its contents, so that the texture never
exists without them, see also [`Texture.fromImage`](WebGPU-Texture#fromImage)
and [`Texture.createWithData`](WebGPU-Texture#createWithData).

@docs createTexture, lazyTexture


# Passes

@docs renderPass, computePass


# Uploading data

These change the contents of a buffer or texture, for resources that are meant
to change, like per-frame uniforms. Commands run in order, so everything after
an upload in the list sees the new contents.

@docs writeBuffer, writeTexture, copyImageToTexture


# Copying on the GPU

@docs copyBufferToBuffer, copyBufferToTexture, copyTextureToBuffer, copyTextureToTexture, clearBuffer
@docs BufferLocation, TextureLocation, Origin, DataLayout, textureLocation


# Queries

@docs resolveQuerySet


# Texture utilities

WebGPU has no built in way to generate mipmaps or to copy between textures of
different sizes or formats. Like SDL, this package provides both, implemented
with render passes behind the scenes.

@docs generateMipmaps, blit, BlitRegion, Flip


# Organizing

@docs batch, debugGroup

-}

import Bytes exposing (Bytes)
import Elm.Kernel.WebGPU
import Task exposing (Task)
import WebGPU
import WebGPU.Buffer exposing (Buffer)
import WebGPU.ComputePass as ComputePass
import WebGPU.Image exposing (Image)
import WebGPU.QuerySet exposing (QuerySet)
import WebGPU.RenderPass as RenderPass
import WebGPU.Sampler as Sampler
import WebGPU.Texture as Texture exposing (Texture)


{-| A unit of GPU work.
-}
type Command
    = RenderPass RenderPass.RenderPassInfo (List RenderPass.Command)
    | ComputePass ComputePass.ComputePassInfo (List ComputePass.Command)
    | WriteBuffer { buffer : Buffer, offset : Int, data : Bytes }
    | WriteTexture { destination : TextureLocation, data : Bytes, layout : DataLayout, size : Texture.Size }
    | CopyImageToTexture { source : Image, flipY : Bool, destination : TextureLocation, premultipliedAlpha : Bool, size : Texture.Size }
    | CopyBufferToBuffer { source : Buffer, sourceOffset : Int, destination : Buffer, destinationOffset : Int, size : Int }
    | CopyBufferToTexture { source : BufferLocation, destination : TextureLocation, size : Texture.Size }
    | CopyTextureToBuffer { source : TextureLocation, destination : BufferLocation, size : Texture.Size }
    | CopyTextureToTexture { source : TextureLocation, destination : TextureLocation, size : Texture.Size }
    | ClearBuffer { buffer : Buffer, offset : Int, size : Maybe Int }
    | ResolveQuerySet { querySet : QuerySet, firstQuery : Int, queryCount : Int, destination : Buffer, destinationOffset : Int }
    | GenerateMipmaps Texture
    | Blit { source : BlitRegion, destination : BlitRegion, filter : Sampler.FilterMode, flip : Flip, load : RenderPass.LoadOp RenderPass.Color }
    | Batch (List Command)
    | DebugGroup String (List Command)


{-| Send commands to the GPU. The task completes once the work has been
submitted and fails with the first validation, out of memory, or internal
error it produced.

Use [`Buffer.read`](WebGPU-Buffer#read) afterwards to get results back.

-}
submit : WebGPU.Device -> List Command -> Task WebGPU.Error ()
submit =
    Elm.Kernel.WebGPU.submit



-- TEXTURES


{-| Create a texture and fill it in with commands before handing it over, for
example with a compute shader:

    Command.createTexture device
        { label = "noise", size = size, format = Texture.Rgba8Unorm, ... }
        (\texture ->
            [ Command.computePass { label = "noise", timestampWrites = Nothing }
                [ ComputePass.setPipeline noisePipeline
                , ComputePass.setBindGroup 0 (outputBindGroup texture)
                , ComputePass.dispatch { x = 32, y = 32, z = 1 }
                ]
            ]
        )

Since the commands are created from a pure function, bind groups that refer to
the new texture have to be [lazy](WebGPU-BindGroup#lazy).

-}
createTexture : WebGPU.Device -> Texture.TextureInfo -> (Texture -> List Command) -> Task WebGPU.Error Texture
createTexture device info initialize =
    Texture.create device info
        |> Task.andThen (\texture -> submit device (initialize texture) |> Task.map (\() -> texture))


{-| A texture described by a key: it is created and filled in by `initialize`
the first time it is used, then reused by every `lazyTexture` with the same
key. This makes textures that depend on values from your model, like a sky
that follows the time of day, pure values that can be built in `view`:

    skyTexture : WebGPU.Device -> Float -> Texture
    skyTexture device timeOfDay =
        Command.lazyTexture device
            { key = "sky " ++ String.fromFloat timeOfDay
            , texture = { label = "sky", size = size, format = Texture.Rgba16Float, ... }
            , initialize = \texture -> renderSky timeOfDay texture
            }

The key and the texture description together identify the texture, so the
same key must always come with the same contents: include everything they
depend on. Two lazy textures are `==` when their key and description are.
Bind groups using a lazy texture must be [lazy](WebGPU-BindGroup#lazy), and
render bundles can't use them, since the texture may be destroyed and
recreated.

Least recently used lazy textures are destroyed once there are more than 64
(never during a frame that uses them) and recreated if they are used again.
`initialize` runs in a submission of its own, before the commands that first
use the texture; it may use other lazy textures. If the submission it's part of
fails, the texture is thrown away, so the next use tries again.

-}
lazyTexture :
    WebGPU.Device
    ->
        { key : String
        , texture : Texture.TextureInfo
        , initialize : Texture -> List Command
        }
    -> Texture
lazyTexture =
    Elm.Kernel.WebGPU.lazyTexture



-- PASSES


{-| Draw into a set of attachments. See [`WebGPU.RenderPass`](WebGPU-RenderPass).
-}
renderPass : RenderPass.RenderPassInfo -> List RenderPass.Command -> Command
renderPass =
    RenderPass


{-| Run compute shaders. See [`WebGPU.ComputePass`](WebGPU-ComputePass).
-}
computePass : ComputePass.ComputePassInfo -> List ComputePass.Command -> Command
computePass =
    ComputePass



-- UPLOADING


{-| Copy bytes from the CPU into a buffer created with `CopyDestination` usage.
`offset` and the data length must be multiples of 4.
-}
writeBuffer : { buffer : Buffer, offset : Int, data : Bytes } -> Command
writeBuffer =
    WriteBuffer


{-| Copy texels from the CPU into a texture created with `CopyDestination` usage.
For a texture whose contents never change, use
[`Texture.createWithData`](WebGPU-Texture#createWithData) instead.
-}
writeTexture : { destination : TextureLocation, data : Bytes, layout : DataLayout, size : Texture.Size } -> Command
writeTexture =
    WriteTexture


{-| Copy a decoded [`Image`](WebGPU-Image) into a texture created with
`CopyDestination` and `RenderAttachment` usage.

  - `flipY`: flip the image vertically while copying.
  - `premultipliedAlpha`: multiply color by alpha while copying.

-}
copyImageToTexture : { source : Image, flipY : Bool, destination : TextureLocation, premultipliedAlpha : Bool, size : Texture.Size } -> Command
copyImageToTexture =
    CopyImageToTexture



-- COPYING


{-| Copy `size` bytes between buffers. The source needs `CopySource` usage and
the destination `CopyDestination`. Offsets and size must be multiples of 4.
-}
copyBufferToBuffer : { source : Buffer, sourceOffset : Int, destination : Buffer, destinationOffset : Int, size : Int } -> Command
copyBufferToBuffer =
    CopyBufferToBuffer


{-| -}
copyBufferToTexture : { source : BufferLocation, destination : TextureLocation, size : Texture.Size } -> Command
copyBufferToTexture =
    CopyBufferToTexture


{-| -}
copyTextureToBuffer : { source : TextureLocation, destination : BufferLocation, size : Texture.Size } -> Command
copyTextureToBuffer =
    CopyTextureToBuffer


{-| Copy texels between textures of the same format and sample count.
Use [`blit`](#blit) to scale or convert between formats.
-}
copyTextureToTexture : { source : TextureLocation, destination : TextureLocation, size : Texture.Size } -> Command
copyTextureToTexture =
    CopyTextureToTexture


{-| Fill a range of a buffer with zeros. `size = Nothing` means "until the end of
the buffer".
-}
clearBuffer : { buffer : Buffer, offset : Int, size : Maybe Int } -> Command
clearBuffer =
    ClearBuffer


{-| Where texel data lives in a buffer.
-}
type alias BufferLocation =
    { buffer : Buffer
    , layout : DataLayout
    }


{-| How texel data is laid out in linear memory.

  - `offset`: bytes from the start of the data to the first texel.
  - `bytesPerRow`: bytes from the start of one row of texels to the next.
    Must be a multiple of 256 for buffer copies.
  - `rowsPerImage`: rows from the start of one image to the next. Only needed,
    and only allowed to be `Just`, for copies of more than one array layer or
    depth slice.

-}
type alias DataLayout =
    { offset : Int
    , bytesPerRow : Int
    , rowsPerImage : Maybe Int
    }


{-| A mip level, origin, and aspect within a texture.
-}
type alias TextureLocation =
    { texture : Texture
    , mipLevel : Int
    , origin : Origin
    , aspect : Texture.Aspect
    }


{-| A texel coordinate. `z` is the array layer for 2D textures.
-}
type alias Origin =
    { x : Int
    , y : Int
    , z : Int
    }


{-| Mip level 0, origin `(0, 0, 0)`, all aspects.
-}
textureLocation : Texture -> TextureLocation
textureLocation texture =
    { texture = texture
    , mipLevel = 0
    , origin = { x = 0, y = 0, z = 0 }
    , aspect = Texture.All
    }



-- QUERIES


{-| Copy query results into a buffer created with `QueryResolve` usage.
`destinationOffset` must be a multiple of 256, and each result takes 8 bytes.
-}
resolveQuerySet : { querySet : QuerySet, firstQuery : Int, queryCount : Int, destination : Buffer, destinationOffset : Int } -> Command
resolveQuerySet =
    ResolveQuerySet



-- TEXTURE UTILITIES


{-| Fill mip levels 1 and up of every array layer by repeatedly downsampling
the level above with a linear filter. The texture must be 2D, have a color
format that supports rendering and filtering, and be created with
`TextureBinding` and `RenderAttachment` usage.
-}
generateMipmaps : Texture -> Command
generateMipmaps =
    GenerateMipmaps


{-| Copy a region of one texture to a region of another, scaling, filtering,
and converting formats as needed. The source needs `TextureBinding` usage and
the destination `RenderAttachment`. Neither may be multisampled, and the
source must have a float (not integer) format.

  - `load`: what happens to the part of the destination outside its region.

-}
blit :
    { source : BlitRegion
    , destination : BlitRegion
    , filter : Sampler.FilterMode
    , flip : Flip
    , load : RenderPass.LoadOp RenderPass.Color
    }
    -> Command
blit =
    Blit


{-| A rectangle of one mip level and array layer of a 2D texture, from its
`origin` (where `z` is the array layer, as in a
[`TextureLocation`](#TextureLocation)). 3D textures are not supported yet.
-}
type alias BlitRegion =
    { texture : Texture
    , mipLevel : Int
    , origin : Origin
    , width : Int
    , height : Int
    }


{-| -}
type Flip
    = NoFlip
    | FlipHorizontal
    | FlipVertical
    | FlipBoth



-- ORGANIZING


{-| Group commands without any effect on the GPU.
-}
batch : List Command -> Command
batch =
    Batch


{-| Group commands under a label shown in browser and GPU debugging tools.
-}
debugGroup : String -> List Command -> Command
debugGroup =
    DebugGroup
