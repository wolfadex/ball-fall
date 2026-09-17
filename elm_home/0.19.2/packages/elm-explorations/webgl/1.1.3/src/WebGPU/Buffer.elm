module WebGPU.Buffer exposing
    ( Buffer, BufferInfo, BufferWithDataInfo, Usage(..)
    , create, createWithData, destroy
    , size, usage
    , read, write
    )

{-| Linear blocks of GPU memory: vertices, indices, uniforms, storage, and
indirect draw arguments.

Data is always passed as [`Bytes`](https://package.elm-lang.org/packages/elm/bytes/latest/),
so the layout is entirely up to you. WebGPU expects little endian values.
To write records (vertices, uniforms, arrays of structs) laid out the way
WGSL reads them, use [`WebGPU.Layout`](WebGPU-Layout); it's much faster
than `Bytes.Encode` for more than a few values.

    vertexData : Bytes
    vertexData =
        [ 0, 0.5, -0.5, -0.5, 0.5, -0.5 ]
            |> List.map (Bytes.Encode.float32 Bytes.LE)
            |> Bytes.Encode.sequence
            |> Bytes.Encode.encode

    Buffer.createWithData device
        { label = "triangle"
        , usage = [ Buffer.Vertex ]
        }
        vertexData


# Creating

@docs Buffer, BufferInfo, BufferWithDataInfo, Usage
@docs create, createWithData, destroy


# Querying

@docs size, usage


# Mapping

@docs read, write

-}

import Bytes exposing (Bytes)
import Elm.Kernel.WebGPU
import Task exposing (Task)
import WebGPU


{-| A block of GPU memory.
-}
type Buffer
    = Buffer


{-| Everything needed to create an empty buffer. `size` is in bytes, and the
contents start out zeroed.
-}
type alias BufferInfo =
    { label : String
    , size : Int
    , usage : List Usage
    }


{-| How a buffer is allowed to be used. A buffer may only be used in the ways
listed when it was created.

  - `Vertex`, `Index`, `Uniform`, `Storage`, `Indirect`: bindable in a pass.
  - `CopySource`, `CopyDestination`: usable with the copy and write commands
    in `WebGPU.Command`. `CopyDestination` is needed for `Command.writeBuffer`.
  - `MapRead`: readable from the CPU with [`read`](#read). May only be
    combined with `CopyDestination`.
  - `MapWrite`: writable from the CPU. May only be combined with `CopySource`.
  - `QueryResolve`: the destination of a query set resolve.

-}
type Usage
    = Vertex
    | Index
    | Uniform
    | Storage
    | Indirect
    | CopySource
    | CopyDestination
    | MapRead
    | MapWrite
    | QueryResolve


{-| Create a zero filled buffer.
-}
create : WebGPU.Device -> BufferInfo -> Task WebGPU.Error Buffer
create =
    Elm.Kernel.WebGPU.createBuffer


{-| What a buffer created with [`createWithData`](#createWithData) is for;
its size comes from its data.
-}
type alias BufferWithDataInfo =
    { label : String
    , usage : List Usage
    }


{-| Create a buffer whose size and initial contents come from the given bytes.
The buffer does not need `CopyDestination` usage for this.
-}
createWithData : WebGPU.Device -> BufferWithDataInfo -> Bytes -> Task WebGPU.Error Buffer
createWithData =
    Elm.Kernel.WebGPU.createBufferWithData


{-| Release the GPU memory right away instead of waiting for garbage collection.
Using the buffer afterwards is a validation error.
-}
destroy : Buffer -> Task Never ()
destroy =
    Elm.Kernel.WebGPU.destroy


{-| The size in bytes the buffer was created with.
-}
size : Buffer -> Int
size =
    Elm.Kernel.WebGPU.bufferSize


{-| The usages the buffer was created with.
-}
usage : Buffer -> List Usage
usage =
    Elm.Kernel.WebGPU.bufferUsage


{-| Read a range of a buffer back to the CPU (`size` `Nothing` reads to the end
of the buffer). The buffer must have been created with `MapRead` usage, so the common pattern is to copy the results of a compute
pass into a dedicated readback buffer first:

    Command.submit device
        [ Command.computePass { label = "", timestampWrites = Nothing } [ ... ]
        , Command.copyBufferToBuffer
            { source = results
            , sourceOffset = 0
            , destination = readback
            , destinationOffset = 0
            , size = Buffer.size results
            }
        ]
        |> Task.andThen (\() -> Buffer.read { buffer = readback, offset = 0, size = Nothing })

-}
read : { buffer : Buffer, offset : Int, size : Maybe Int } -> Task WebGPU.Error Bytes
read =
    Elm.Kernel.WebGPU.readBuffer


{-| Write a range of a buffer from the CPU by mapping it, the way to fill a
staging buffer that is reused instead of created again each time. The buffer
must have been created with `MapWrite` usage (so also only `CopySource`), and
the task finishes once the data is in it and it can be copied from:

    Buffer.write { buffer = staging, offset = 0, data = vertices }
        |> Task.andThen
            (\() ->
                Command.submit device
                    [ Command.copyBufferToBuffer
                        { source = staging
                        , sourceOffset = 0
                        , destination = vertexBuffer
                        , destinationOffset = 0
                        , size = Bytes.width vertices
                        }
                    ]
            )

The offset must be a multiple of 8, and the range is rounded up to a multiple
of 4 bytes. For data that changes every frame, [`Command.writeBuffer`](WebGPU-Command#writeBuffer)
is simpler and often just as fast.

-}
write : { buffer : Buffer, offset : Int, data : Bytes } -> Task WebGPU.Error ()
write =
    Elm.Kernel.WebGPU.writeMappedBuffer
