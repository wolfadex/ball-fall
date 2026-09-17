module WebGPU.PipelineLayout exposing
    ( PipelineLayout, PipelineLayoutInfo
    , create
    , Mode(..)
    )

{-| The ordered list of bind group layouts a pipeline uses: entry `n` describes
`@group(n)` in WGSL.

@docs PipelineLayout, PipelineLayoutInfo
@docs create
@docs Mode

-}

import Elm.Kernel.WebGPU
import Task exposing (Task)
import WebGPU
import WebGPU.BindGroupLayout exposing (BindGroupLayout)


{-| -}
type PipelineLayout
    = PipelineLayout


{-| -}
type alias PipelineLayoutInfo =
    { label : String
    , bindGroupLayouts : List BindGroupLayout
    }


{-| -}
create : WebGPU.Device -> PipelineLayoutInfo -> Task WebGPU.Error PipelineLayout
create =
    Elm.Kernel.WebGPU.createPipelineLayout


{-| How a pipeline gets its layout.

  - `Auto`: derive the layout from the shaders. Bind groups for it must be made
    from [`RenderPipeline.bindGroupLayout`](WebGPU-RenderPipeline#bindGroupLayout)
    and only work with that one pipeline.
  - `Explicit`: use a layout you created, so bind groups can be shared between
    pipelines.

-}
type Mode
    = Auto
    | Explicit PipelineLayout
