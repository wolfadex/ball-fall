module WebGPU.RenderBundle exposing
    ( RenderBundle, RenderBundleInfo
    , create
    , Command
    , setPipeline, setBindGroup, setBindGroupWithOffsets
    , setVertexBuffer, setVertexBufferRange, setIndexBuffer, setIndexBufferRange
    , draw, drawIndexed, drawIndirect, drawIndexedIndirect
    , batch, debugGroup, debugMarker
    )

{-| Render commands recorded once and replayed in many render passes with
[`RenderPass.executeBundles`](WebGPU-RenderPass#executeBundles).

Recording happens up front, so replaying a bundle costs far less than describing
the same draws every frame. That is useful for static parts of a scene with
lots of draw calls. Only binding and drawing commands can be recorded, fixed
function state such as the viewport comes from the render pass.

    RenderBundle.create device
        { label = "trees"
        , colorFormats = [ Canvas.preferredFormat device ]
        , depthStencilFormat = Just Texture.Depth24Plus
        , sampleCount = Texture.Samples1
        , depthReadOnly = False
        , stencilReadOnly = False
        }
        [ RenderBundle.setPipeline treePipeline
        , RenderBundle.setBindGroup 0 forest
        , RenderBundle.setVertexBuffer 0 treeMesh
        , RenderBundle.draw { vertexCount = 1200, instanceCount = 5000, firstVertex = 0, firstInstance = 0 }
        ]

@docs RenderBundle, RenderBundleInfo
@docs create


# Commands

@docs Command
@docs setPipeline, setBindGroup, setBindGroupWithOffsets
@docs setVertexBuffer, setVertexBufferRange, setIndexBuffer, setIndexBufferRange
@docs draw, drawIndexed, drawIndirect, drawIndexedIndirect
@docs batch, debugGroup, debugMarker

-}

import Elm.Kernel.WebGPU
import Task exposing (Task)
import WebGPU
import WebGPU.BindGroup exposing (BindGroup)
import WebGPU.Buffer exposing (Buffer)
import WebGPU.RenderPipeline as RenderPipeline exposing (RenderPipeline)
import WebGPU.Texture as Texture


{-| -}
type RenderBundle
    = RenderBundle


{-| The attachments a bundle can be replayed into. They must match the render
pass exactly.

  - `depthReadOnly` and `stencilReadOnly`: the bundle may be executed in passes
    that use the matching aspect as [`ReadOnly`](WebGPU-RenderPass#Access).

-}
type alias RenderBundleInfo =
    { label : String
    , colorFormats : List Texture.Format
    , depthStencilFormat : Maybe Texture.Format
    , sampleCount : Texture.SampleCount
    , depthReadOnly : Bool
    , stencilReadOnly : Bool
    }


{-| Record a bundle. Its bind groups can't use views of
[lazy textures](WebGPU-Command#lazyTexture), which may be destroyed and
recreated while the bundle is still around: that fails with a validation error.
-}
create : WebGPU.Device -> RenderBundleInfo -> List Command -> Task WebGPU.Error RenderBundle
create =
    Elm.Kernel.WebGPU.createRenderBundle



-- COMMANDS


{-| A command that can be recorded into a render bundle.
-}
type Command
    = SetPipeline RenderPipeline
    | SetBindGroup Int BindGroup (List Int)
    | SetVertexBuffer Int Buffer Int (Maybe Int)
    | SetIndexBuffer RenderPipeline.IndexFormat Buffer Int (Maybe Int)
    | Draw { vertexCount : Int, instanceCount : Int, firstVertex : Int, firstInstance : Int }
    | DrawIndexed { indexCount : Int, instanceCount : Int, firstIndex : Int, baseVertex : Int, firstInstance : Int }
    | DrawIndirect Buffer Int
    | DrawIndexedIndirect Buffer Int
    | Batch (List Command)
    | DebugGroup String (List Command)
    | DebugMarker String


{-| -}
setPipeline : RenderPipeline -> Command
setPipeline =
    SetPipeline


{-| Bind a bind group to `@group(index)`.
-}
setBindGroup : Int -> BindGroup -> Command
setBindGroup index bindGroup =
    SetBindGroup index bindGroup []


{-| Bind a bind group whose layout has buffers with `hasDynamicOffset = True`,
giving one offset per dynamic buffer in binding order.
-}
setBindGroupWithOffsets : Int -> BindGroup -> List Int -> Command
setBindGroupWithOffsets =
    SetBindGroup


{-| Bind a whole buffer to vertex buffer slot `slot`.
-}
setVertexBuffer : Int -> Buffer -> Command
setVertexBuffer slot buffer =
    SetVertexBuffer slot buffer 0 Nothing


{-| Bind part of a buffer. `size = Nothing` means "until the end of the buffer".
-}
setVertexBufferRange : { slot : Int, buffer : Buffer, offset : Int, size : Maybe Int } -> Command
setVertexBufferRange { slot, buffer, offset, size } =
    SetVertexBuffer slot buffer offset size


{-| Bind a whole buffer as the index buffer.
-}
setIndexBuffer : RenderPipeline.IndexFormat -> Buffer -> Command
setIndexBuffer format buffer =
    SetIndexBuffer format buffer 0 Nothing


{-| Bind part of a buffer as the index buffer.
-}
setIndexBufferRange : { format : RenderPipeline.IndexFormat, buffer : Buffer, offset : Int, size : Maybe Int } -> Command
setIndexBufferRange { format, buffer, offset, size } =
    SetIndexBuffer format buffer offset size


{-| Draw primitives from the bound vertex buffers.
-}
draw : { vertexCount : Int, instanceCount : Int, firstVertex : Int, firstInstance : Int } -> Command
draw =
    Draw


{-| Draw primitives using the bound index buffer.
-}
drawIndexed : { indexCount : Int, instanceCount : Int, firstIndex : Int, baseVertex : Int, firstInstance : Int } -> Command
drawIndexed =
    DrawIndexed


{-| Like `draw`, with the arguments read from a buffer created with `Indirect`
usage at the byte offset `offset`: four `u32`s,
`vertexCount, instanceCount, firstVertex, firstInstance`.
-}
drawIndirect : { buffer : Buffer, offset : Int } -> Command
drawIndirect { buffer, offset } =
    DrawIndirect buffer offset


{-| Like `drawIndexed`, with the arguments read from a buffer created with
`Indirect` usage at the byte offset `offset`: five 32 bit values,
`indexCount, instanceCount, firstIndex, baseVertex, firstInstance`.
-}
drawIndexedIndirect : { buffer : Buffer, offset : Int } -> Command
drawIndexedIndirect { buffer, offset } =
    DrawIndexedIndirect buffer offset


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
