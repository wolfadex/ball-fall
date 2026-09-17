module WebGPU.RenderPass exposing
    ( RenderPassInfo, ColorAttachment, DepthStencilAttachment
    , Color, LoadOp(..), StoreOp(..), Access(..)
    , Command
    , setPipeline, setBindGroup, setBindGroupWithOffsets
    , setVertexBuffer, setVertexBufferRange, setIndexBuffer, setIndexBufferRange
    , setViewport, setScissorRect, setBlendConstant, setStencilReference
    , draw, drawIndexed, drawIndirect, drawIndexedIndirect
    , executeBundles, occlusionQuery
    , batch, debugGroup, debugMarker
    )

{-| Commands that draw into a set of attachments. A render pass is started
with [`Command.renderPass`](WebGPU-Command#renderPass):

    Command.renderPass
        { label = "scene"
        , colorAttachments =
            [ { view = Texture.defaultView swapchain
              , resolveTarget = Nothing
              , depthSlice = Nothing
              , load = RenderPass.Clear { r = 0, g = 0, b = 0, a = 1 }
              , store = RenderPass.Store
              }
            ]
        , depthStencilAttachment =
            Just
                { view = Texture.defaultView depthTexture
                , depth = RenderPass.ReadWrite { load = RenderPass.Clear 1, store = RenderPass.Store }
                , stencil = RenderPass.Unused
                }
        , occlusionQuerySet = Nothing
        , timestampWrites = Nothing
        }
        [ RenderPass.setPipeline pipeline
        , RenderPass.setBindGroup 0 uniforms
        , RenderPass.setVertexBuffer 0 vertices
        , RenderPass.draw { vertexCount = 36, instanceCount = 1, firstVertex = 0, firstInstance = 0 }
        ]

All state (pipeline, bind groups, buffers, viewport, ...) is reset at the start
of every render pass.


# Attachments

@docs RenderPassInfo, ColorAttachment, DepthStencilAttachment
@docs Color, LoadOp, StoreOp, Access


# Commands

@docs Command


## Binding

@docs setPipeline, setBindGroup, setBindGroupWithOffsets
@docs setVertexBuffer, setVertexBufferRange, setIndexBuffer, setIndexBufferRange


## Fixed function state

@docs setViewport, setScissorRect, setBlendConstant, setStencilReference


## Drawing

@docs draw, drawIndexed, drawIndirect, drawIndexedIndirect


## Bundles and queries

@docs executeBundles, occlusionQuery


## Organizing

@docs batch, debugGroup, debugMarker

-}

import WebGPU.BindGroup exposing (BindGroup)
import WebGPU.Buffer exposing (Buffer)
import WebGPU.QuerySet as QuerySet exposing (QuerySet)
import WebGPU.RenderBundle exposing (RenderBundle)
import WebGPU.RenderPipeline as RenderPipeline exposing (RenderPipeline)
import WebGPU.Texture as Texture



-- ATTACHMENTS


{-| The attachments a render pass draws into. Every attachment must have the
same size and sample count.

  - `occlusionQuerySet`: the `Occlusion` query set that
    [`occlusionQuery`](#occlusionQuery) writes into.
  - `timestampWrites`: record GPU timestamps at the start and end of the pass.

-}
type alias RenderPassInfo =
    { label : String
    , colorAttachments : List ColorAttachment
    , depthStencilAttachment : Maybe DepthStencilAttachment
    , occlusionQuerySet : Maybe QuerySet
    , timestampWrites : Maybe QuerySet.TimestampWrites
    }


{-| A color target, matching an entry of the pipeline's fragment `targets`.

  - `resolveTarget`: when `view` is multisampled, the single sampled view
    the result is resolved into at the end of the pass.
  - `depthSlice`: which slice to render to when `view` is a 3D texture.

-}
type alias ColorAttachment =
    { view : Texture.View
    , resolveTarget : Maybe Texture.View
    , depthSlice : Maybe Int
    , load : LoadOp Color
    , store : StoreOp
    }


{-| The depth and stencil target. Each aspect states how it is accessed.
-}
type alias DepthStencilAttachment =
    { view : Texture.View
    , depth : Access Float
    , stencil : Access Int
    }


{-| Linear color, each channel usually from 0 to 1.
-}
type alias Color =
    { r : Float
    , g : Float
    , b : Float
    , a : Float
    }


{-| What an attachment contains at the start of the pass: cleared to a value,
or the existing contents.
-}
type LoadOp a
    = Clear a
    | Load


{-| What happens to an attachment at the end of the pass. `Discard` is useful for
depth buffers and multisampled textures that are only needed during the pass.
-}
type StoreOp
    = Store
    | Discard


{-| How the depth or stencil aspect of a depth/stencil attachment is used.

  - `ReadWrite`: the pass may write to it.
  - `ReadOnly`: the pass only tests against it, which also allows sampling the
    same texture in a shader during the pass.
  - `Unused`: the format has no such aspect, for example the stencil of `Depth24Plus`.

-}
type Access a
    = ReadWrite { load : LoadOp a, store : StoreOp }
    | ReadOnly
    | Unused



-- COMMANDS


{-| A command that is valid inside a render pass.
-}
type Command
    = SetPipeline RenderPipeline
    | SetBindGroup Int BindGroup (List Int)
    | SetVertexBuffer Int Buffer Int (Maybe Int)
    | SetIndexBuffer RenderPipeline.IndexFormat Buffer Int (Maybe Int)
    | SetViewport { x : Float, y : Float, width : Float, height : Float, minDepth : Float, maxDepth : Float }
    | SetScissorRect { x : Int, y : Int, width : Int, height : Int }
    | SetBlendConstant Color
    | SetStencilReference Int
    | Draw { vertexCount : Int, instanceCount : Int, firstVertex : Int, firstInstance : Int }
    | DrawIndexed { indexCount : Int, instanceCount : Int, firstIndex : Int, baseVertex : Int, firstInstance : Int }
    | DrawIndirect Buffer Int
    | DrawIndexedIndirect Buffer Int
    | ExecuteBundles (List RenderBundle)
    | OcclusionQuery Int (List Command)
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


{-| The area of the attachments that normalized device coordinates map to.
Defaults to the full attachment with depth 0 to 1.
-}
setViewport : { x : Float, y : Float, width : Float, height : Float, minDepth : Float, maxDepth : Float } -> Command
setViewport =
    SetViewport


{-| Discard fragments outside this rectangle. Defaults to the full attachment.
-}
setScissorRect : { x : Int, y : Int, width : Int, height : Int } -> Command
setScissorRect =
    SetScissorRect


{-| The color used by the `Constant` and `OneMinusConstant` blend factors.
-}
setBlendConstant : Color -> Command
setBlendConstant =
    SetBlendConstant


{-| The reference value used by stencil tests and the `Replace` stencil operation.
-}
setStencilReference : Int -> Command
setStencilReference =
    SetStencilReference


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


{-| Replay pre-recorded [`RenderBundle`](WebGPU-RenderBundle)s. Afterwards the
pipeline, bind groups, and vertex and index buffers are unset, so bind them
again before drawing anything else.
-}
executeBundles : List RenderBundle -> Command
executeBundles =
    ExecuteBundles


{-| Count the samples drawn by the given commands that pass the depth and
stencil tests, writing the result to query `index` of the pass's
`occlusionQuerySet`. Occlusion queries cannot be nested.

    RenderPass.occlusionQuery 3
        [ RenderPass.draw boundingBoxOfEnemy ]

-}
occlusionQuery : Int -> List Command -> Command
occlusionQuery =
    OcclusionQuery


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
