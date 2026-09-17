module WebGPU.ComputePipeline exposing
    ( ComputePipeline, ComputePipelineInfo, ComputeState
    , create, bindGroupLayout
    )

{-| A compute shader baked into a pipeline, ready to be dispatched with
[`ComputePass.dispatch`](WebGPU-ComputePass#dispatch).

    ComputePipeline.create device
        { label = "simulate"
        , layout = PipelineLayout.Auto
        , compute =
            { shader = particles
            , entryPoint = "simulate"
            , constants = [ ( "workgroupSize", 64 ) ]
            }
        }

@docs ComputePipeline, ComputePipelineInfo, ComputeState
@docs create, bindGroupLayout

-}

import Elm.Kernel.WebGPU
import Task exposing (Task)
import WebGPU
import WebGPU.BindGroupLayout exposing (BindGroupLayout)
import WebGPU.PipelineLayout as PipelineLayout
import WebGPU.Shader exposing (Shader)


{-| -}
type ComputePipeline
    = ComputePipeline


{-| -}
type alias ComputePipelineInfo =
    { label : String
    , layout : PipelineLayout.Mode
    , compute : ComputeState
    }


{-| The compute shader to run.

  - `entryPoint`: the name of the `@compute` function in the shader.
  - `constants`: values for WGSL `override` declarations, by name or id.

-}
type alias ComputeState =
    { shader : Shader
    , entryPoint : String
    , constants : List ( String, Float )
    }


{-| -}
create : WebGPU.Device -> ComputePipelineInfo -> Task WebGPU.Error ComputePipeline
create =
    Elm.Kernel.WebGPU.createComputePipeline


{-| The bind group layout for `@group(n)` of a pipeline. Mostly useful for
pipelines created with `PipelineLayout.Auto`.
-}
bindGroupLayout : Int -> ComputePipeline -> BindGroupLayout
bindGroupLayout =
    Elm.Kernel.WebGPU.getBindGroupLayout
