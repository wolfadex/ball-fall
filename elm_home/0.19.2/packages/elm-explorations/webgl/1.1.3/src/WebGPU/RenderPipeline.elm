module WebGPU.RenderPipeline exposing
    ( RenderPipeline, RenderPipelineInfo
    , create, bindGroupLayout
    , VertexState, VertexBufferLayout, VertexAttribute, StepMode(..), VertexFormat(..)
    , PrimitiveState, Topology(..), IndexFormat(..), FrontFace(..), CullMode(..), defaultPrimitive
    , DepthStencilState, StencilFaceState, StencilOperation(..), depthTest, defaultStencilFace
    , MultisampleState, defaultMultisample
    , FragmentState, ColorTargetState, ColorChannel(..), allChannels
    , BlendState, BlendComponent, BlendOperation(..), BlendFactor(..), alphaBlending, premultipliedAlphaBlending
    )

{-| Everything the GPU needs to know to turn vertices into pixels, baked into
a single immutable object up front.

    RenderPipeline.create device
        { label = "triangle"
        , layout = PipelineLayout.Auto
        , vertex =
            { shader = shader
            , entryPoint = "vs"
            , constants = []
            , buffers = []
            }
        , primitive = RenderPipeline.defaultPrimitive
        , depthStencil = Nothing
        , multisample = RenderPipeline.defaultMultisample
        , fragment =
            Just
                { shader = shader
                , entryPoint = "fs"
                , constants = []
                , targets =
                    [ { format = Canvas.preferredFormat device
                      , blend = Nothing
                      , writeMask = RenderPipeline.allChannels
                      }
                    ]
                }
        }

@docs RenderPipeline, RenderPipelineInfo
@docs create, bindGroupLayout


# Vertex

@docs VertexState, VertexBufferLayout, VertexAttribute, StepMode, VertexFormat


# Primitive assembly and rasterization

@docs PrimitiveState, Topology, IndexFormat, FrontFace, CullMode, defaultPrimitive


# Depth and stencil

@docs DepthStencilState, StencilFaceState, StencilOperation, depthTest, defaultStencilFace


# Multisampling

@docs MultisampleState, defaultMultisample


# Fragment

@docs FragmentState, ColorTargetState, ColorChannel, allChannels
@docs BlendState, BlendComponent, BlendOperation, BlendFactor, alphaBlending, premultipliedAlphaBlending

-}

import Elm.Kernel.WebGPU
import Task exposing (Task)
import WebGPU
import WebGPU.BindGroupLayout exposing (BindGroupLayout)
import WebGPU.PipelineLayout as PipelineLayout
import WebGPU.Shader exposing (Shader)
import WebGPU.Texture as Texture


{-| -}
type RenderPipeline
    = RenderPipeline


{-| Everything needed to create a render pipeline.

  - `depthStencil`: `Nothing` when the render pass has no depth/stencil attachment.
  - `fragment`: `Nothing` for depth only passes, such as shadow maps.

-}
type alias RenderPipelineInfo =
    { label : String
    , layout : PipelineLayout.Mode
    , vertex : VertexState
    , primitive : PrimitiveState
    , depthStencil : Maybe DepthStencilState
    , multisample : MultisampleState
    , fragment : Maybe FragmentState
    }


{-| Compile a render pipeline. This can take a while, so do it once up front
rather than every frame.
-}
create : WebGPU.Device -> RenderPipelineInfo -> Task WebGPU.Error RenderPipeline
create =
    Elm.Kernel.WebGPU.createRenderPipeline


{-| The bind group layout for `@group(n)` of a pipeline. Mostly useful for
pipelines created with `PipelineLayout.Auto`.
-}
bindGroupLayout : Int -> RenderPipeline -> BindGroupLayout
bindGroupLayout =
    Elm.Kernel.WebGPU.getBindGroupLayout



-- VERTEX


{-| The vertex shader and the layout of the vertex buffers it reads.

  - `entryPoint`: the name of the `@vertex` function in the shader.
  - `constants`: values for WGSL `override` declarations, by name or id.
  - `buffers`: entry `n` describes the buffer bound with `setVertexBuffer n`.

-}
type alias VertexState =
    { shader : Shader
    , entryPoint : String
    , constants : List ( String, Float )
    , buffers : List VertexBufferLayout
    }


{-| How one vertex buffer is laid out in memory.

  - `arrayStride`: bytes from the start of one element to the next.

-}
type alias VertexBufferLayout =
    { arrayStride : Int
    , stepMode : StepMode
    , attributes : List VertexAttribute
    }


{-| One attribute within a vertex buffer element.

  - `offset`: bytes from the start of the element.
  - `shaderLocation`: matches `@location(n)` in the vertex shader.

-}
type alias VertexAttribute =
    { format : VertexFormat
    , offset : Int
    , shaderLocation : Int
    }


{-| Whether a vertex buffer advances once per vertex or once per instance.
-}
type StepMode
    = PerVertex
    | PerInstance


{-| The type of a single vertex attribute as stored in the buffer.
-}
type VertexFormat
    = Uint8
    | Uint8x2
    | Uint8x4
    | Sint8
    | Sint8x2
    | Sint8x4
    | Unorm8
    | Unorm8x2
    | Unorm8x4
    | Snorm8
    | Snorm8x2
    | Snorm8x4
    | Uint16
    | Uint16x2
    | Uint16x4
    | Sint16
    | Sint16x2
    | Sint16x4
    | Unorm16
    | Unorm16x2
    | Unorm16x4
    | Snorm16
    | Snorm16x2
    | Snorm16x4
    | Float16
    | Float16x2
    | Float16x4
    | Float32
    | Float32x2
    | Float32x3
    | Float32x4
    | Uint32
    | Uint32x2
    | Uint32x3
    | Uint32x4
    | Sint32
    | Sint32x2
    | Sint32x3
    | Sint32x4
    | Unorm10_10_10_2
    | Unorm8x4Bgra



-- PRIMITIVE


{-| How vertices are assembled into primitives and which ones are culled.

  - `stripIndexFormat`: required for indexed drawing with a strip topology.
  - `unclippedDepth`: requires `WebGPU.DepthClipControl`.

-}
type alias PrimitiveState =
    { topology : Topology
    , stripIndexFormat : Maybe IndexFormat
    , frontFace : FrontFace
    , cullMode : CullMode
    , unclippedDepth : Bool
    }


{-| -}
type Topology
    = PointList
    | LineList
    | LineStrip
    | TriangleList
    | TriangleStrip


{-| -}
type IndexFormat
    = Uint16Index
    | Uint32Index


{-| Which winding order counts as facing the camera.
-}
type FrontFace
    = Ccw
    | Cw


{-| -}
type CullMode
    = CullNone
    | CullFront
    | CullBack


{-| Triangle list, counter clockwise front faces, no culling.
-}
defaultPrimitive : PrimitiveState
defaultPrimitive =
    { topology = TriangleList
    , stripIndexFormat = Nothing
    , frontFace = Ccw
    , cullMode = CullNone
    , unclippedDepth = False
    }



-- DEPTH STENCIL


{-| Depth testing, stencil testing, and depth bias.

  - `format`: must match the render pass's depth/stencil attachment.
  - `stencilReadMask` and `stencilWriteMask`: use `0xFF` for all bits.

-}
type alias DepthStencilState =
    { format : Texture.Format
    , depthWriteEnabled : Bool
    , depthCompare : WebGPU.CompareFunction
    , stencilFront : StencilFaceState
    , stencilBack : StencilFaceState
    , stencilReadMask : Int
    , stencilWriteMask : Int
    , depthBias : Int
    , depthBiasSlopeScale : Float
    , depthBiasClamp : Float
    }


{-| -}
type alias StencilFaceState =
    { compare : WebGPU.CompareFunction
    , failOp : StencilOperation
    , depthFailOp : StencilOperation
    , passOp : StencilOperation
    }


{-| -}
type StencilOperation
    = Keep
    | Zero
    | Replace
    | Invert
    | IncrementClamp
    | DecrementClamp
    | IncrementWrap
    | DecrementWrap


{-| The usual depth test: write depth, keep fragments that are closer, no stencil.

    depthStencil =
        Just (RenderPipeline.depthTest Texture.Depth24Plus)

-}
depthTest : Texture.Format -> DepthStencilState
depthTest depthFormat =
    { format = depthFormat
    , depthWriteEnabled = True
    , depthCompare = WebGPU.Less
    , stencilFront = defaultStencilFace
    , stencilBack = defaultStencilFace
    , stencilReadMask = 0xFF
    , stencilWriteMask = 0xFF
    , depthBias = 0
    , depthBiasSlopeScale = 0
    , depthBiasClamp = 0
    }


{-| Always pass, keep the existing stencil value.
-}
defaultStencilFace : StencilFaceState
defaultStencilFace =
    { compare = WebGPU.Always
    , failOp = Keep
    , depthFailOp = Keep
    , passOp = Keep
    }



-- MULTISAMPLE


{-| `sampleCount` must match the sample count of the render pass attachments.
`mask` selects which samples are written, use `0xFFFFFFFF` for all.
-}
type alias MultisampleState =
    { sampleCount : Texture.SampleCount
    , mask : Int
    , alphaToCoverageEnabled : Bool
    }


{-| One sample, all bits in the mask, no alpha to coverage.
-}
defaultMultisample : MultisampleState
defaultMultisample =
    { sampleCount = Texture.Samples1
    , mask = 0xFFFFFFFF
    , alphaToCoverageEnabled = False
    }



-- FRAGMENT


{-| The fragment shader and the color attachments it writes.

  - `targets`: entry `n` describes `@location(n)` of the fragment output and
    color attachment `n` of the render pass.

-}
type alias FragmentState =
    { shader : Shader
    , entryPoint : String
    , constants : List ( String, Float )
    , targets : List ColorTargetState
    }


{-| -}
type alias ColorTargetState =
    { format : Texture.Format
    , blend : Maybe BlendState
    , writeMask : List ColorChannel
    }


{-| -}
type ColorChannel
    = Red
    | Green
    | Blue
    | Alpha


{-| `[ Red, Green, Blue, Alpha ]`
-}
allChannels : List ColorChannel
allChannels =
    [ Red, Green, Blue, Alpha ]


{-| -}
type alias BlendState =
    { color : BlendComponent
    , alpha : BlendComponent
    }


{-| `result = operation (srcFactor * source) (dstFactor * destination)`
-}
type alias BlendComponent =
    { operation : BlendOperation
    , srcFactor : BlendFactor
    , dstFactor : BlendFactor
    }


{-| -}
type BlendOperation
    = Add
    | Subtract
    | ReverseSubtract
    | Min
    | Max


{-| The `Src1` factors require `WebGPU.DualSourceBlending`.
-}
type BlendFactor
    = FactorZero
    | FactorOne
    | Src
    | OneMinusSrc
    | SrcAlpha
    | OneMinusSrcAlpha
    | Dst
    | OneMinusDst
    | DstAlpha
    | OneMinusDstAlpha
    | SrcAlphaSaturated
    | Constant
    | OneMinusConstant
    | Src1
    | OneMinusSrc1
    | Src1Alpha
    | OneMinusSrc1Alpha


{-| Classic "over" blending for straight (non premultiplied) alpha.
-}
alphaBlending : BlendState
alphaBlending =
    { color = { operation = Add, srcFactor = SrcAlpha, dstFactor = OneMinusSrcAlpha }
    , alpha = { operation = Add, srcFactor = FactorOne, dstFactor = OneMinusSrcAlpha }
    }


{-| "Over" blending for premultiplied alpha.
-}
premultipliedAlphaBlending : BlendState
premultipliedAlphaBlending =
    { color = { operation = Add, srcFactor = FactorOne, dstFactor = OneMinusSrcAlpha }
    , alpha = { operation = Add, srcFactor = FactorOne, dstFactor = OneMinusSrcAlpha }
    }
