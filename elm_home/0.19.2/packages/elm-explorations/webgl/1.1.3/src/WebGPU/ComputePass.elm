module WebGPU.ComputePass exposing
    ( ComputePassInfo
    , Command
    , setPipeline, setBindGroup, setBindGroupWithOffsets
    , dispatch, dispatchIndirect
    , batch, debugGroup, debugMarker
    )

{-| Commands that run compute shaders. A compute pass is started with
[`Command.computePass`](WebGPU-Command#computePass):

    Command.computePass { label = "physics", timestampWrites = Nothing }
        [ ComputePass.setPipeline simulate
        , ComputePass.setBindGroup 0 particles
        , ComputePass.dispatch { x = particleCount // 64, y = 1, z = 1 }
        ]

@docs ComputePassInfo
@docs Command
@docs setPipeline, setBindGroup, setBindGroupWithOffsets
@docs dispatch, dispatchIndirect
@docs batch, debugGroup, debugMarker

-}

import WebGPU.BindGroup exposing (BindGroup)
import WebGPU.Buffer exposing (Buffer)
import WebGPU.ComputePipeline exposing (ComputePipeline)
import WebGPU.QuerySet as QuerySet


{-| `timestampWrites`: record GPU timestamps at the start and end of the pass.
-}
type alias ComputePassInfo =
    { label : String
    , timestampWrites : Maybe QuerySet.TimestampWrites
    }


{-| A command that is valid inside a compute pass.
-}
type Command
    = SetPipeline ComputePipeline
    | SetBindGroup Int BindGroup (List Int)
    | Dispatch { x : Int, y : Int, z : Int }
    | DispatchIndirect Buffer Int
    | Batch (List Command)
    | DebugGroup String (List Command)
    | DebugMarker String


{-| -}
setPipeline : ComputePipeline -> Command
setPipeline =
    SetPipeline


{-| Bind a bind group to `@group(index)`.
-}
setBindGroup : Int -> BindGroup -> Command
setBindGroup index bindGroup =
    SetBindGroup index bindGroup []


{-| Bind a bind group with dynamic offsets, one per dynamic buffer in binding order.
-}
setBindGroupWithOffsets : Int -> BindGroup -> List Int -> Command
setBindGroupWithOffsets =
    SetBindGroup


{-| Run the bound pipeline on a grid of workgroups. The total number of
invocations is the workgroup count times the `@workgroup_size` in the shader.
-}
dispatch : { x : Int, y : Int, z : Int } -> Command
dispatch =
    Dispatch


{-| Like `dispatch`, with the workgroup counts read from a buffer created with
`Indirect` usage at the byte offset `offset`: three `u32`s, `x, y, z`.
-}
dispatchIndirect : { buffer : Buffer, offset : Int } -> Command
dispatchIndirect { buffer, offset } =
    DispatchIndirect buffer offset


{-| Group commands without any effect on the GPU, handy for building a pass
out of helper functions.
-}
batch : List Command -> Command
batch =
    Batch


{-| Group commands under a label shown in browser and GPU debugging tools.
-}
debugGroup : String -> List Command -> Command
debugGroup =
    DebugGroup


{-| A single labelled point in the command stream for debugging tools.
-}
debugMarker : String -> Command
debugMarker =
    DebugMarker
