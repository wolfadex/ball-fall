module WebGPU.Texture exposing
    ( Texture, TextureInfo, Dimension(..), Usage(..), SampleCount(..), Size
    , create, destroy
    , createWithData, fromImage, fromImages, FromImageInfo
    , width, height, depthOrArrayLayers, format
    , View, ViewInfo, ViewDimension(..), Aspect(..)
    , view, defaultView, defaultViewInfo
    , Format(..), formatToString, formatFromString
    )

{-| Images that live on the GPU, and the views through which they are used.

Textures for things like render targets start out empty and are filled by the
GPU each frame:

    Texture.create device
        { label = "depth"
        , size = { width = 800, height = 600, depthOrArrayLayers = 1 }
        , format = Texture.Depth24Plus
        , dimension = Texture.D2
        , mipLevelCount = 1
        , sampleCount = Texture.Samples1
        , usage = [ Texture.RenderAttachment ]
        , viewFormats = []
        }


# Creating

@docs Texture, TextureInfo, Dimension, Usage, SampleCount, Size
@docs create, destroy


## Creating textures with their contents

Textures whose contents don't change should be created together with their
contents, so that the texture never exists without them:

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

See also [`Command.createTexture`](WebGPU-Command#createTexture) for textures
filled in by the GPU, and [`Command.lazyTexture`](WebGPU-Command#lazyTexture)
for textures that depend on values from your model.

@docs createWithData, fromImage, fromImages, FromImageInfo


# Querying

@docs width, height, depthOrArrayLayers, format


# Views

A texture is never bound directly. Render passes and bind groups take a `View`,
which selects a format, dimension, aspect, and range of mip levels and array
layers to look at.

@docs View, ViewInfo, ViewDimension, Aspect
@docs view, defaultView, defaultViewInfo


# Formats

@docs Format, formatToString, formatFromString

-}

import Bytes exposing (Bytes)
import Elm.Kernel.WebGPU
import Task exposing (Task)
import WebGPU
import WebGPU.Image exposing (Image)



-- TEXTURE


{-| An image on the GPU, possibly with mip levels and array layers.
-}
type Texture
    = Texture


{-| Everything needed to create a texture.

  - `size`: in texels. For `D2` textures `depthOrArrayLayers` is the number of
    array layers (6 for a cube map), for `D3` textures it is the depth.
  - `viewFormats`: other formats views of this texture are allowed to use,
    only srgb and non srgb variants of the same format are permitted.

-}
type alias TextureInfo =
    { label : String
    , size : Size
    , format : Format
    , dimension : Dimension
    , mipLevelCount : Int
    , sampleCount : SampleCount
    , usage : List Usage
    , viewFormats : List Format
    }


{-| A size in texels.
-}
type alias Size =
    { width : Int
    , height : Int
    , depthOrArrayLayers : Int
    }


{-| -}
type Dimension
    = D1
    | D2
    | D3


{-| How a texture is allowed to be used.

  - `CopySource`, `CopyDestination`: usable with the copy and write commands.
  - `TextureBinding`: sampled in a shader.
  - `StorageBinding`: read or written as a storage texture in a shader.
  - `RenderAttachment`: rendered to as a color or depth/stencil attachment.

-}
type Usage
    = CopySource
    | CopyDestination
    | TextureBinding
    | StorageBinding
    | RenderAttachment


{-| Samples per texel. WebGPU only supports 1 (no multisampling) and 4.
-}
type SampleCount
    = Samples1
    | Samples4


{-| -}
create : WebGPU.Device -> TextureInfo -> Task WebGPU.Error Texture
create =
    Elm.Kernel.WebGPU.createTexture


{-| Create a texture with the given contents for its first mip level: rows of
texels, tightly packed, for every array layer (or depth slice) in turn. Further
mip levels, if any, are generated from the first one, which needs a format that
can be rendered to.

The texture gets `CopyDestination` usage (and `RenderAttachment` for generating
mip levels) as needed. Only formats with one texel per block work; fill in
compressed textures with [`Command.createTexture`](WebGPU-Command#createTexture)
instead.

-}
createWithData : WebGPU.Device -> TextureInfo -> Bytes -> Task WebGPU.Error Texture
createWithData =
    Elm.Kernel.WebGPU.createTextureWithData


{-| How to create a texture from images.

  - `mipmaps`: give the texture a full chain of mip levels, generated from the
    images.
  - `flipY`: flip the images upside down.
  - `premultipliedAlpha`: multiply color by alpha.

The texture also gets the `CopyDestination` and `RenderAttachment` usages needed
to copy the images into it.

-}
type alias FromImageInfo =
    { label : String
    , format : Format
    , usage : List Usage
    , mipmaps : Bool
    , flipY : Bool
    , premultipliedAlpha : Bool
    }


{-| Create a 2D texture the size of the image, with the image as its contents.
-}
fromImage : WebGPU.Device -> FromImageInfo -> Image -> Task WebGPU.Error Texture
fromImage device info image =
    fromImages device info [ image ]


{-| Create a 2D texture with an array layer per image, for example the six faces
of a cube map (+X, -X, +Y, -Y, +Z, -Z). The images must all be the same size.
-}
fromImages : WebGPU.Device -> FromImageInfo -> List Image -> Task WebGPU.Error Texture
fromImages =
    Elm.Kernel.WebGPU.textureFromImages


{-| Release the GPU memory right away instead of waiting for garbage collection.

This has no effect on textures that aren't yours to destroy: lazy textures
(see [`Command.lazyTexture`](WebGPU-Command#lazyTexture)), and a canvas's
texture and attachments, which are reused from frame to frame.

-}
destroy : Texture -> Task Never ()
destroy =
    Elm.Kernel.WebGPU.destroy


{-| -}
width : Texture -> Int
width =
    Elm.Kernel.WebGPU.textureWidth


{-| -}
height : Texture -> Int
height =
    Elm.Kernel.WebGPU.textureHeight


{-| -}
depthOrArrayLayers : Texture -> Int
depthOrArrayLayers =
    Elm.Kernel.WebGPU.textureDepthOrArrayLayers


{-| -}
format : Texture -> Format
format =
    Elm.Kernel.WebGPU.textureFormat



-- VIEW


{-| A way of looking at (part of) a texture.
-}
type View
    = View


{-| Describes a view. Fields set to `Nothing` are inherited from the texture.

  - `mipLevelCount` and `arrayLayerCount`: `Nothing` means "all remaining".

-}
type alias ViewInfo =
    { label : String
    , format : Maybe Format
    , dimension : Maybe ViewDimension
    , aspect : Aspect
    , baseMipLevel : Int
    , mipLevelCount : Maybe Int
    , baseArrayLayer : Int
    , arrayLayerCount : Maybe Int
    }


{-| -}
type ViewDimension
    = View1D
    | View2D
    | View2DArray
    | ViewCube
    | ViewCubeArray
    | View3D


{-| Which parts of a depth/stencil texture a view sees. Color textures always use `All`.
-}
type Aspect
    = All
    | DepthOnly
    | StencilOnly


{-| Describe a view of a texture.

Views are cheap and cannot fail on their own, so this is a plain function
rather than a task. An invalid view is reported when it is used.

    skyboxView =
        Texture.view
            { label = "skybox"
            , format = Nothing
            , dimension = Just Texture.ViewCube
            , aspect = Texture.All
            , baseMipLevel = 0
            , mipLevelCount = Nothing
            , baseArrayLayer = 0
            , arrayLayerCount = Nothing
            }
            skybox

-}
view : ViewInfo -> Texture -> View
view =
    Elm.Kernel.WebGPU.createView


{-| A view of the whole texture, same as `view defaultViewInfo`.
-}
defaultView : Texture -> View
defaultView =
    view defaultViewInfo


{-| Inherit everything from the texture.
-}
defaultViewInfo : ViewInfo
defaultViewInfo =
    { label = ""
    , format = Nothing
    , dimension = Nothing
    , aspect = All
    , baseMipLevel = 0
    , mipLevelCount = Nothing
    , baseArrayLayer = 0
    , arrayLayerCount = Nothing
    }



-- FORMAT


{-| Every texture format WebGPU knows about. Some are only available when the
matching [`Feature`](WebGPU#Feature) was enabled on the device:

  - `Depth32FloatStencil8` needs `WebGPU.Depth32FloatStencil8`
  - `Bc...` needs `WebGPU.TextureCompressionBc`
  - `Etc2...` and `Eac...` need `WebGPU.TextureCompressionEtc2`
  - `Astc...` needs `WebGPU.TextureCompressionAstc`
  - `R16Unorm`, `R16Snorm`, `Rg16Unorm`, `Rg16Snorm`, `Rgba16Unorm`, `Rgba16Snorm`
    need `WebGPU.TextureFormatsTier1`

-}
type Format
    = -- 8 bit
      R8Unorm
    | R8Snorm
    | R8Uint
    | R8Sint
      -- 16 bit
    | R16Unorm
    | R16Snorm
    | R16Uint
    | R16Sint
    | R16Float
    | Rg8Unorm
    | Rg8Snorm
    | Rg8Uint
    | Rg8Sint
      -- 32 bit
    | R32Uint
    | R32Sint
    | R32Float
    | Rg16Unorm
    | Rg16Snorm
    | Rg16Uint
    | Rg16Sint
    | Rg16Float
    | Rgba8Unorm
    | Rgba8UnormSrgb
    | Rgba8Snorm
    | Rgba8Uint
    | Rgba8Sint
    | Bgra8Unorm
    | Bgra8UnormSrgb
      -- packed 32 bit
    | Rgb9e5Ufloat
    | Rgb10a2Uint
    | Rgb10a2Unorm
    | Rg11b10Ufloat
      -- 64 bit
    | Rg32Uint
    | Rg32Sint
    | Rg32Float
    | Rgba16Unorm
    | Rgba16Snorm
    | Rgba16Uint
    | Rgba16Sint
    | Rgba16Float
      -- 128 bit
    | Rgba32Uint
    | Rgba32Sint
    | Rgba32Float
      -- depth and stencil
    | Stencil8
    | Depth16Unorm
    | Depth24Plus
    | Depth24PlusStencil8
    | Depth32Float
    | Depth32FloatStencil8
      -- BC compressed
    | Bc1RgbaUnorm
    | Bc1RgbaUnormSrgb
    | Bc2RgbaUnorm
    | Bc2RgbaUnormSrgb
    | Bc3RgbaUnorm
    | Bc3RgbaUnormSrgb
    | Bc4RUnorm
    | Bc4RSnorm
    | Bc5RgUnorm
    | Bc5RgSnorm
    | Bc6hRgbUfloat
    | Bc6hRgbFloat
    | Bc7RgbaUnorm
    | Bc7RgbaUnormSrgb
      -- ETC2 compressed
    | Etc2Rgb8Unorm
    | Etc2Rgb8UnormSrgb
    | Etc2Rgb8a1Unorm
    | Etc2Rgb8a1UnormSrgb
    | Etc2Rgba8Unorm
    | Etc2Rgba8UnormSrgb
    | EacR11Unorm
    | EacR11Snorm
    | EacRg11Unorm
    | EacRg11Snorm
      -- ASTC compressed
    | Astc4x4Unorm
    | Astc4x4UnormSrgb
    | Astc5x4Unorm
    | Astc5x4UnormSrgb
    | Astc5x5Unorm
    | Astc5x5UnormSrgb
    | Astc6x5Unorm
    | Astc6x5UnormSrgb
    | Astc6x6Unorm
    | Astc6x6UnormSrgb
    | Astc8x5Unorm
    | Astc8x5UnormSrgb
    | Astc8x6Unorm
    | Astc8x6UnormSrgb
    | Astc8x8Unorm
    | Astc8x8UnormSrgb
    | Astc10x5Unorm
    | Astc10x5UnormSrgb
    | Astc10x6Unorm
    | Astc10x6UnormSrgb
    | Astc10x8Unorm
    | Astc10x8UnormSrgb
    | Astc10x10Unorm
    | Astc10x10UnormSrgb
    | Astc12x10Unorm
    | Astc12x10UnormSrgb
    | Astc12x12Unorm
    | Astc12x12UnormSrgb


{-| The name WebGPU and WGSL use for a format, for example `"rgba8unorm-srgb"`.
Handy when generating the format of a `texture_storage_2d` in WGSL.
-}
formatToString : Format -> String
formatToString =
    Elm.Kernel.WebGPU.formatToString


{-| The inverse of [`formatToString`](#formatToString).
-}
formatFromString : String -> Maybe Format
formatFromString =
    Elm.Kernel.WebGPU.formatFromString
