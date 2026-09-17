module WebGPU.BindGroupLayout exposing
    ( BindGroupLayout, BindGroupLayoutInfo, Entry, ShaderStage(..)
    , create
    , Binding(..)
    , BufferBindingType(..), SamplerBindingType(..), TextureSampleType(..), StorageTextureAccess(..)
    )

{-| The shape of a group of resources that shaders expect, without the actual
resources. A [`BindGroup`](WebGPU-BindGroup) fills a layout in.

You often do not need to write layouts by hand: a pipeline created with
[`PipelineLayout.Auto`](WebGPU-PipelineLayout#Mode) derives them from its
shaders. Write them explicitly to share a bind group between pipelines.

    BindGroupLayout.create device
        { label = "camera"
        , entries =
            [ { binding = 0
              , visibility = [ BindGroupLayout.Vertex ]
              , resource =
                    BindGroupLayout.Buffer
                        { bufferType = BindGroupLayout.Uniform
                        , hasDynamicOffset = False
                        , minBindingSize = 64
                        }
              }
            , { binding = 1
              , visibility = [ BindGroupLayout.Fragment ]
              , resource = BindGroupLayout.Sampler BindGroupLayout.Filtering
              }
            , { binding = 2
              , visibility = [ BindGroupLayout.Fragment ]
              , resource =
                    BindGroupLayout.Texture
                        { sampleType = BindGroupLayout.FloatSample
                        , viewDimension = Texture.View2D
                        , multisampled = False
                        }
              }
            ]
        }

@docs BindGroupLayout, BindGroupLayoutInfo, Entry, ShaderStage
@docs create


# Binding types

@docs Binding
@docs BufferBindingType, SamplerBindingType, TextureSampleType, StorageTextureAccess

-}

import Elm.Kernel.WebGPU
import Task exposing (Task)
import WebGPU
import WebGPU.Texture as Texture


{-| -}
type BindGroupLayout
    = BindGroupLayout


{-| -}
type alias BindGroupLayoutInfo =
    { label : String
    , entries : List Entry
    }


{-| One slot in the layout.

  - `binding`: matches `@binding(n)` in WGSL.
  - `visibility`: which shader stages can see the resource.

-}
type alias Entry =
    { binding : Int
    , visibility : List ShaderStage
    , resource : Binding
    }


{-| -}
type ShaderStage
    = Vertex
    | Fragment
    | Compute


{-| -}
create : WebGPU.Device -> BindGroupLayoutInfo -> Task WebGPU.Error BindGroupLayout
create =
    Elm.Kernel.WebGPU.createBindGroupLayout



-- BINDINGS


{-| What kind of resource goes in a slot.

  - `Buffer`: `minBindingSize` of 0 means "no minimum".
  - `StorageTexture`: `format` must support storage usage.
  - `ExternalTexture`: a `texture_external` in WGSL, filled with
    [`BindGroup.externalTexture`](WebGPU-BindGroup#externalTexture).

-}
type Binding
    = Buffer
        { bufferType : BufferBindingType
        , hasDynamicOffset : Bool
        , minBindingSize : Int
        }
    | Sampler SamplerBindingType
    | Texture
        { sampleType : TextureSampleType
        , viewDimension : Texture.ViewDimension
        , multisampled : Bool
        }
    | StorageTexture
        { access : StorageTextureAccess
        , format : Texture.Format
        , viewDimension : Texture.ViewDimension
        }
    | ExternalTexture


{-| `var<uniform>`, `var<storage, read_write>`, or `var<storage, read>`.
-}
type BufferBindingType
    = Uniform
    | Storage
    | ReadOnlyStorage


{-| -}
type SamplerBindingType
    = Filtering
    | NonFiltering
    | Comparison


{-| -}
type TextureSampleType
    = FloatSample
    | UnfilterableFloatSample
    | DepthSample
    | SintSample
    | UintSample


{-| -}
type StorageTextureAccess
    = WriteOnly
    | ReadOnly
    | ReadWrite
