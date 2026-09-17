module WebGPU exposing
    ( Adapter, AdapterOptions, PowerPreference(..), requestAdapter, defaultAdapterOptions
    , AdapterInfo, adapterInfo, adapterFeatures, adapterLimits
    , Device, DeviceOptions, requestDevice, deviceFeatures, deviceLimits
    , DeviceLost, DeviceLostReason(..), lost
    , Feature(..)
    , Limits, defaultLimits
    , Error(..), CompilationMessage, Severity(..), errorToString, compilationMessageToString, uncapturedError
    , CompareFunction(..)
    )

{-| WebGPU for Elm.

This API is modeled after the [SDL3 GPU API](https://wiki.libsdl.org/SDL3/CategoryGPU):
every GPU object is created from a plain, fully spelled-out description record,
every option is a closed custom type, and drawing is described as data that is
handed off to the GPU in one go.


## How the API is organized

There is one module per kind of GPU object, mirroring the WebGPU interfaces:

| Module | Purpose |
| --------------------------- | ------------------------------------------------------ |
| `WebGPU` | Adapters, devices, features, limits, and errors |
| `WebGPU.Buffer` | Linear GPU memory (vertex, index, uniform, storage) |
| `WebGPU.Texture` | Images on the GPU, texture views, and texture formats |
| `WebGPU.Sampler` | How textures are filtered and addressed |
| `WebGPU.Image` | Decoding images on the CPU side for upload |
| `WebGPU.Shader` | WGSL shader modules |
| `WebGPU.BindGroupLayout` | The shape of the resources a shader expects |
| `WebGPU.BindGroup` | A concrete set of resources matching a layout |
| `WebGPU.PipelineLayout` | The set of bind group layouts a pipeline uses |
| `WebGPU.RenderPipeline` | All fixed-function and shader state for drawing |
| `WebGPU.ComputePipeline` | Shader state for dispatching compute work |
| `WebGPU.RenderBundle` | Draw commands recorded once and replayed many times |
| `WebGPU.QuerySet` | Occlusion and timestamp queries |
| `WebGPU.Command` | Recording and submitting work to the GPU |
| `WebGPU.RenderPass` | Commands that are valid inside a render pass |
| `WebGPU.ComputePass` | Commands that are valid inside a compute pass |
| `WebGPU.Canvas` | Presenting to an HTML `<canvas>` |


## Conventions

  - **Creating** a GPU object is always a `Task WebGPU.Error a` named `create`,
    taking the `Device` first and a description record second:
    `Buffer.create device { label = "vertices", size = 1024, usage = [ Buffer.Vertex ] }`.
  - **Describing** something that is cheap and cannot fail on its own (a texture
    view, a pipeline's implicit bind group layout) is a plain function. A
    description is only checked where it's used, so an invalid one fails the
    task (or the canvas frame) that uses it.
  - **Errors** are reported by the task or canvas frame that caused them. The
    rare errors that neither can report go to
    [`uncapturedError`](#uncapturedError).
  - **Destroying** a resource is `destroy : a -> Task Never ()`. Resources are also
    released by the browser's garbage collector, `destroy` just makes it immediate.
  - **Equality**: `==` on a GPU object (a buffer, texture, pipeline, ...) tells
    whether it's the same object, even if two objects have the same
    description. Pure descriptions ([lazy textures](WebGPU-Command#lazyTexture),
    [lazy bind groups](WebGPU-BindGroup#lazy)) are equal when their
    descriptions are.
  - **Labels** are always a `String`, use `""` for no label.
  - **Bit flags** (usages, visibility, color write masks) are a `List` of a custom type.
  - **Every field is required.** Where WebGPU has a default, the owning module
    provides a `default...` value.


## Lifecycle

    1. requestAdapter  ->  requestDevice            (once)
    2. create buffers, textures, shaders, pipelines (once, or on resize)
    3. every frame, describe a `List Command` in `view` via `WebGPU.Canvas`,
       or submit one from `update` via `WebGPU.Command.submit`


# Adapters

@docs Adapter, AdapterOptions, PowerPreference, requestAdapter, defaultAdapterOptions
@docs AdapterInfo, adapterInfo, adapterFeatures, adapterLimits


# Devices

@docs Device, DeviceOptions, requestDevice, deviceFeatures, deviceLimits
@docs DeviceLost, DeviceLostReason, lost


# Features and Limits

@docs Feature
@docs Limits, defaultLimits


# Errors

@docs Error, CompilationMessage, Severity, errorToString, compilationMessageToString, uncapturedError


# Shared Enumerations

@docs CompareFunction

-}

import Elm.Kernel.WebGPU
import Task exposing (Task)



-- ADAPTER


{-| A handle to a physical GPU (or a software fallback). Used to request a [`Device`](#Device).
-}
type Adapter
    = Adapter


{-| Options for choosing an adapter.
-}
type alias AdapterOptions =
    { powerPreference : PowerPreference
    , forceFallbackAdapter : Bool
    }


{-| A hint about which GPU to pick on systems with more than one.
-}
type PowerPreference
    = NoPreference
    | LowPower
    | HighPerformance


{-| `{ powerPreference = NoPreference, forceFallbackAdapter = False }`
-}
defaultAdapterOptions : AdapterOptions
defaultAdapterOptions =
    { powerPreference = NoPreference
    , forceFallbackAdapter = False
    }


{-| Ask the browser for an adapter.

Fails with [`NotSupported`](#Error) when the browser has no WebGPU, or
[`AdapterUnavailable`](#Error) when no adapter matches the options.

-}
requestAdapter : AdapterOptions -> Task Error Adapter
requestAdapter =
    Elm.Kernel.WebGPU.requestAdapter


{-| Descriptive information about an adapter. Values may be empty strings when
the browser chooses not to reveal them.
-}
type alias AdapterInfo =
    { vendor : String
    , architecture : String
    , device : String
    , description : String
    , subgroupMinSize : Int
    , subgroupMaxSize : Int
    , isFallbackAdapter : Bool
    }


{-| -}
adapterInfo : Adapter -> AdapterInfo
adapterInfo =
    Elm.Kernel.WebGPU.adapterInfo


{-| The optional features this adapter is able to enable on a device.
-}
adapterFeatures : Adapter -> List Feature
adapterFeatures =
    Elm.Kernel.WebGPU.adapterFeatures


{-| The best limits this adapter is able to provide to a device.
-}
adapterLimits : Adapter -> Limits
adapterLimits =
    Elm.Kernel.WebGPU.adapterLimits



-- DEVICE


{-| A logical connection to the GPU. Every GPU object is created from a device.
-}
type Device
    = Device


{-| What to ask for when requesting a device.

    { label = "main"
    , requiredFeatures = []
    , requiredLimits = WebGPU.defaultLimits
    }

Ask for `adapterLimits adapter` to get everything the hardware supports.

-}
type alias DeviceOptions =
    { label : String
    , requiredFeatures : List Feature
    , requiredLimits : Limits
    }


{-| Request a device from an adapter.

    WebGPU.requestAdapter WebGPU.defaultAdapterOptions
        |> Task.andThen
            (WebGPU.requestDevice
                { label = "main"
                , requiredFeatures = []
                , requiredLimits = WebGPU.defaultLimits
                }
            )

-}
requestDevice : DeviceOptions -> Adapter -> Task Error Device
requestDevice =
    Elm.Kernel.WebGPU.requestDevice


{-| The features that were enabled on this device.
-}
deviceFeatures : Device -> List Feature
deviceFeatures =
    Elm.Kernel.WebGPU.deviceFeatures


{-| The limits that were granted to this device.
-}
deviceLimits : Device -> Limits
deviceLimits =
    Elm.Kernel.WebGPU.deviceLimits


{-| Information about why a device stopped working.
-}
type alias DeviceLost =
    { reason : DeviceLostReason
    , message : String
    }


{-| -}
type DeviceLostReason
    = Destroyed
    | Unknown


{-| A task that completes once the device is lost, for example after a driver
crash or the GPU being unplugged. Every resource created from the device is
unusable afterwards, so the usual reaction is to start over from `requestAdapter`.

    Task.perform DeviceWasLost (WebGPU.lost device)

Canvases drawing with a lost device stop drawing until they're given a new one.

-}
lost : Device -> Task Never DeviceLost
lost =
    Elm.Kernel.WebGPU.lost



-- FEATURES


{-| Optional capabilities that have to be requested when creating a device.

`UnknownFeature` holds feature names this package does not know about yet.

-}
type Feature
    = CoreFeaturesAndLimits
    | DepthClipControl
    | Depth32FloatStencil8
    | TextureCompressionBc
    | TextureCompressionBcSliced3d
    | TextureCompressionEtc2
    | TextureCompressionAstc
    | TextureCompressionAstcSliced3d
    | TimestampQuery
    | IndirectFirstInstance
    | ShaderF16
    | Rg11b10UfloatRenderable
    | Bgra8UnormStorage
    | Float32Filterable
    | Float32Blendable
    | ClipDistances
    | DualSourceBlending
    | Subgroups
    | TextureFormatsTier1
    | TextureFormatsTier2
    | PrimitiveIndex
    | UnknownFeature String



-- LIMITS


{-| Numeric limits of a device.
-}
type alias Limits =
    { maxTextureDimension1D : Int
    , maxTextureDimension2D : Int
    , maxTextureDimension3D : Int
    , maxTextureArrayLayers : Int
    , maxBindGroups : Int
    , maxBindGroupsPlusVertexBuffers : Int
    , maxBindingsPerBindGroup : Int
    , maxDynamicUniformBuffersPerPipelineLayout : Int
    , maxDynamicStorageBuffersPerPipelineLayout : Int
    , maxSampledTexturesPerShaderStage : Int
    , maxSamplersPerShaderStage : Int
    , maxStorageBuffersPerShaderStage : Int
    , maxStorageBuffersInVertexStage : Int
    , maxStorageBuffersInFragmentStage : Int
    , maxStorageTexturesPerShaderStage : Int
    , maxStorageTexturesInVertexStage : Int
    , maxStorageTexturesInFragmentStage : Int
    , maxUniformBuffersPerShaderStage : Int
    , maxUniformBufferBindingSize : Int
    , maxStorageBufferBindingSize : Int
    , minUniformBufferOffsetAlignment : Int
    , minStorageBufferOffsetAlignment : Int
    , maxVertexBuffers : Int
    , maxBufferSize : Int
    , maxVertexAttributes : Int
    , maxVertexBufferArrayStride : Int
    , maxInterStageShaderVariables : Int
    , maxColorAttachments : Int
    , maxColorAttachmentBytesPerSample : Int
    , maxComputeWorkgroupStorageSize : Int
    , maxComputeInvocationsPerWorkgroup : Int
    , maxComputeWorkgroupSizeX : Int
    , maxComputeWorkgroupSizeY : Int
    , maxComputeWorkgroupSizeZ : Int
    , maxComputeWorkgroupsPerDimension : Int
    }


{-| The limits every WebGPU implementation is guaranteed to support.
-}
defaultLimits : Limits
defaultLimits =
    { maxTextureDimension1D = 8192
    , maxTextureDimension2D = 8192
    , maxTextureDimension3D = 2048
    , maxTextureArrayLayers = 256
    , maxBindGroups = 4
    , maxBindGroupsPlusVertexBuffers = 24
    , maxBindingsPerBindGroup = 1000
    , maxDynamicUniformBuffersPerPipelineLayout = 8
    , maxDynamicStorageBuffersPerPipelineLayout = 4
    , maxSampledTexturesPerShaderStage = 16
    , maxSamplersPerShaderStage = 16
    , maxStorageBuffersPerShaderStage = 8
    , maxStorageBuffersInVertexStage = 8
    , maxStorageBuffersInFragmentStage = 8
    , maxStorageTexturesPerShaderStage = 4
    , maxStorageTexturesInVertexStage = 4
    , maxStorageTexturesInFragmentStage = 4
    , maxUniformBuffersPerShaderStage = 12
    , maxUniformBufferBindingSize = 65536
    , maxStorageBufferBindingSize = 134217728
    , minUniformBufferOffsetAlignment = 256
    , minStorageBufferOffsetAlignment = 256
    , maxVertexBuffers = 8
    , maxBufferSize = 268435456
    , maxVertexAttributes = 16
    , maxVertexBufferArrayStride = 2048
    , maxInterStageShaderVariables = 16
    , maxColorAttachments = 8
    , maxColorAttachmentBytesPerSample = 32
    , maxComputeWorkgroupStorageSize = 16384
    , maxComputeInvocationsPerWorkgroup = 256
    , maxComputeWorkgroupSizeX = 256
    , maxComputeWorkgroupSizeY = 256
    , maxComputeWorkgroupSizeZ = 64
    , maxComputeWorkgroupsPerDimension = 65535
    }



-- ERRORS


{-| Everything that can go wrong. One error type is shared by every task in
this package so they chain with `Task.andThen` without `Task.mapError`.

  - `NotSupported`: the browser does not implement WebGPU.
  - `AdapterUnavailable`: no adapter matched the requested options.
  - `DeviceUnavailable`: the adapter refused to create a device, usually
    because a feature or limit was requested that it does not support.
  - `Validation`: the call was invalid, the message comes from the browser.
  - `OutOfMemory`: the GPU ran out of memory.
  - `Internal`: the implementation failed for a reason that is not your fault.
  - `ShaderCompilation`: a WGSL module failed to compile.
  - `BufferMapFailed`: mapping a buffer to read or write it from the CPU failed.
  - `ImageDecodeFailed`: an image could not be loaded or decoded.

-}
type Error
    = NotSupported
    | AdapterUnavailable
    | DeviceUnavailable String
    | Validation String
    | OutOfMemory String
    | Internal String
    | ShaderCompilation (List CompilationMessage)
    | BufferMapFailed String
    | ImageDecodeFailed String


{-| A single diagnostic from the WGSL compiler. Lines and columns are 1 based;
`offset` and `length` are in UTF-16 code units from the start of the code.
-}
type alias CompilationMessage =
    { severity : Severity
    , message : String
    , line : Int
    , column : Int
    , offset : Int
    , length : Int
    }


{-| -}
type Severity
    = ErrorMessage
    | WarningMessage
    | InfoMessage


{-| A task that completes with the next error that no task or canvas
reported. Every task in this package reports its own errors, and canvases
report theirs through [`Canvas.onError`](WebGPU-Canvas#onError), so these are
rare: mostly errors the GPU only finds later, such as running out of memory
while the work runs. Errors are kept (up to 100) until read, so none are missed
between one task completing and the next starting:

    -- once the device is ready
    Task.perform GotUncapturedError (WebGPU.uncapturedError device)

    -- in update, keep the error and wait for the next one
    GotUncapturedError error ->
        ( { model | errors = error :: model.errors }
        , Task.perform GotUncapturedError (WebGPU.uncapturedError model.device)
        )

-}
uncapturedError : Device -> Task Never Error
uncapturedError =
    Elm.Kernel.WebGPU.uncapturedError


{-| A human readable description of an error, handy for debugging.
-}
errorToString : Error -> String
errorToString error =
    case error of
        NotSupported ->
            "WebGPU is not supported by this browser"

        AdapterUnavailable ->
            "No suitable GPU adapter was found"

        DeviceUnavailable message ->
            "Failed to create a device: " ++ message

        Validation message ->
            "Validation error: " ++ message

        OutOfMemory message ->
            "Out of memory: " ++ message

        Internal message ->
            "Internal error: " ++ message

        ShaderCompilation messages ->
            "Shader compilation failed:\n"
                ++ String.join "\n" (List.map compilationMessageToString messages)

        BufferMapFailed message ->
            "Failed to map buffer: " ++ message

        ImageDecodeFailed message ->
            "Failed to decode image: " ++ message


{-| A compiler message as `line:column severity: message`.
-}
compilationMessageToString : CompilationMessage -> String
compilationMessageToString msg =
    let
        kind =
            case msg.severity of
                ErrorMessage ->
                    "error"

                WarningMessage ->
                    "warning"

                InfoMessage ->
                    "info"
    in
    String.fromInt msg.line ++ ":" ++ String.fromInt msg.column ++ " " ++ kind ++ ": " ++ msg.message



-- SHARED ENUMERATIONS


{-| How two values are compared. Used by depth testing, stencil testing, and
comparison samplers.
-}
type CompareFunction
    = Never
    | Less
    | Equal
    | LessEqual
    | Greater
    | NotEqual
    | GreaterEqual
    | Always
