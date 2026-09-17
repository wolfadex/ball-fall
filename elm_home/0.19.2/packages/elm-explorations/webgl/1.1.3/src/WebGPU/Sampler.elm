module WebGPU.Sampler exposing
    ( Sampler, SamplerInfo, AddressMode(..), FilterMode(..)
    , create, defaultInfo
    )

{-| How a shader reads texels from a texture: filtering, wrapping, and level of
detail.

    Sampler.create device
        { label = "linear"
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

@docs Sampler, SamplerInfo, AddressMode, FilterMode
@docs create, defaultInfo

-}

import Elm.Kernel.WebGPU
import Task exposing (Task)
import WebGPU


{-| -}
type Sampler
    = Sampler


{-| Everything needed to create a sampler.

  - `compare`: `Just` makes this a comparison sampler, for shadow maps.
  - `maxAnisotropy`: between 1 and 16. Anything above 1 requires all filters
    to be `Linear`.

-}
type alias SamplerInfo =
    { label : String
    , addressModeU : AddressMode
    , addressModeV : AddressMode
    , addressModeW : AddressMode
    , magFilter : FilterMode
    , minFilter : FilterMode
    , mipmapFilter : FilterMode
    , lodMinClamp : Float
    , lodMaxClamp : Float
    , compare : Maybe WebGPU.CompareFunction
    , maxAnisotropy : Int
    }


{-| What happens when texture coordinates fall outside of 0 to 1.
-}
type AddressMode
    = ClampToEdge
    | Repeat
    | MirrorRepeat


{-| -}
type FilterMode
    = Nearest
    | Linear


{-| -}
create : WebGPU.Device -> SamplerInfo -> Task WebGPU.Error Sampler
create =
    Elm.Kernel.WebGPU.createSampler


{-| WebGPU's defaults: clamp to edge, nearest filtering everywhere, no comparison.
-}
defaultInfo : SamplerInfo
defaultInfo =
    { label = ""
    , addressModeU = ClampToEdge
    , addressModeV = ClampToEdge
    , addressModeW = ClampToEdge
    , magFilter = Nearest
    , minFilter = Nearest
    , mipmapFilter = Nearest
    , lodMinClamp = 0
    , lodMaxClamp = 32
    , compare = Nothing
    , maxAnisotropy = 1
    }
