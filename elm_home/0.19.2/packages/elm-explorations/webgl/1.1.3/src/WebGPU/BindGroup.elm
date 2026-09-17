module WebGPU.BindGroup exposing
    ( BindGroup, BindGroupInfo, Entry
    , create, lazy
    , Resource, buffer, bufferRange, sampler, textureView, externalTexture
    )

{-| A concrete set of resources (buffers, samplers, texture views) that fills
in a [`BindGroupLayout`](WebGPU-BindGroupLayout), bound with
[`RenderPass.setBindGroup`](WebGPU-RenderPass#setBindGroup) or
[`ComputePass.setBindGroup`](WebGPU-ComputePass#setBindGroup).

    BindGroup.create device
        { label = "cube"
        , layout = RenderPipeline.bindGroupLayout 0 pipeline
        , entries =
            [ { binding = 0, resource = BindGroup.buffer uniforms }
            , { binding = 1, resource = BindGroup.sampler linearSampler }
            , { binding = 2, resource = BindGroup.textureView (Texture.defaultView crate) }
            ]
        }

@docs BindGroup, BindGroupInfo, Entry
@docs create, lazy
@docs Resource, buffer, bufferRange, sampler, textureView, externalTexture

-}

import Elm.Kernel.WebGPU
import Task exposing (Task)
import WebGPU
import WebGPU.BindGroupLayout exposing (BindGroupLayout)
import WebGPU.Buffer exposing (Buffer)
import WebGPU.Sampler exposing (Sampler)
import WebGPU.Texture as Texture


{-| -}
type BindGroup
    = BindGroup


{-| -}
type alias BindGroupInfo =
    { label : String
    , layout : BindGroupLayout
    , entries : List Entry
    }


{-| `binding` matches `@binding(n)` in WGSL.
-}
type alias Entry =
    { binding : Int
    , resource : Resource
    }


{-| Create a bind group. It can't use views of
[lazy textures](WebGPU-Command#lazyTexture), which may be destroyed and
recreated while it's still around: that fails with a validation error. Use
[`lazy`](#lazy) for those.
-}
create : WebGPU.Device -> BindGroupInfo -> Task WebGPU.Error BindGroup
create =
    Elm.Kernel.WebGPU.createBindGroup


{-| Describe a bind group without creating it yet. The real bind group is
created the first time it's used in a submitted command list, and is reused
whenever a bind group with the same layout and resources is used again, so
it's fine to call this in `view` every frame.

This is useful when the combination of resources is only known while
rendering, for example the textures of whichever material an object uses:

    RenderPass.setBindGroup 2
        (BindGroup.lazy device
            { label = "material"
            , layout = materialLayout
            , entries =
                [ { binding = 0, resource = BindGroup.textureView material.colorView }
                , { binding = 1, resource = BindGroup.sampler material.sampler }
                ]
            }
        )

Buffers and samplers are compared by identity, and texture views by their
texture and description, so calling [`Texture.view`](WebGPU-Texture#view)
every frame finds the same bind group. Mistakes in the
description are reported as validation errors when the commands are submitted,
instead of as a failed `Task`.

-}
lazy : WebGPU.Device -> BindGroupInfo -> BindGroup
lazy =
    Elm.Kernel.WebGPU.lazyBindGroup



-- RESOURCES


{-| A resource placed in a bind group slot.
-}
type Resource
    = BufferResource { buffer : Buffer, offset : Int, size : Maybe Int }
    | SamplerResource Sampler
    | TextureViewResource Texture.View
    | ExternalTextureResource String


{-| Bind a whole buffer.
-}
buffer : Buffer -> Resource
buffer b =
    BufferResource { buffer = b, offset = 0, size = Nothing }


{-| Bind part of a buffer. `size = Nothing` means "until the end of the buffer".
`offset` must be a multiple of the device's `minUniformBufferOffsetAlignment`
or `minStorageBufferOffsetAlignment`.
-}
bufferRange : { buffer : Buffer, offset : Int, size : Maybe Int } -> Resource
bufferRange =
    BufferResource


{-| -}
sampler : Sampler -> Resource
sampler =
    SamplerResource


{-| -}
textureView : Texture.View -> Resource
textureView =
    TextureViewResource


{-| The current frame of a `<video>` element, found by its `id`, sampled in WGSL
as a `texture_external`.

In WebGPU an external texture expires as soon as the current task ends, so it
has to be imported again every frame. This package does that for you: a bind
group with an external texture re-imports the video frame every time it is
used in a submitted command list, and it can be created once like any other
bind group.

    BindGroup.create device
        { label = "video"
        , layout = RenderPipeline.bindGroupLayout 0 pipeline
        , entries =
            [ { binding = 0, resource = BindGroup.sampler linearSampler }
            , { binding = 1, resource = BindGroup.externalTexture { videoElementId = "player" } }
            ]
        }

-}
externalTexture : { videoElementId : String } -> Resource
externalTexture { videoElementId } =
    ExternalTextureResource videoElementId
