module WebGPU.QuerySet exposing
    ( QuerySet, QuerySetInfo, QueryType(..)
    , create, destroy
    , count
    , TimestampWrites
    )

{-| A fixed size array of query results, written by the GPU.

  - **Occlusion** queries count how many samples passed the depth and stencil
    tests between [`RenderPass.occlusionQuery`](WebGPU-RenderPass#occlusionQuery)
    boundaries. A result of zero means everything drawn was hidden.
  - **Timestamp** queries record GPU time in nanoseconds at the start and end of
    passes, through the `timestampWrites` field of
    [`RenderPassInfo`](WebGPU-RenderPass#RenderPassInfo) and
    [`ComputePassInfo`](WebGPU-ComputePass#ComputePassInfo). They require the
    [`TimestampQuery`](WebGPU#Feature) feature.

Results are 64 bit unsigned integers. Get them to the CPU by resolving them into
a buffer with `QueryResolve` usage, copying that into a `MapRead` buffer, and
reading it:

    Command.submit device
        [ Command.renderPass { scene | timestampWrites = Just { querySet = timings, beginningOfPassWriteIndex = Just 0, endOfPassWriteIndex = Just 1 } }
            [ ... ]
        , Command.resolveQuerySet
            { querySet = timings
            , firstQuery = 0
            , queryCount = 2
            , destination = resolveBuffer
            , destinationOffset = 0
            }
        , Command.copyBufferToBuffer
            { source = resolveBuffer
            , sourceOffset = 0
            , destination = readbackBuffer
            , destinationOffset = 0
            , size = 16
            }
        ]
        |> Task.andThen (\() -> Buffer.read { buffer = readbackBuffer, offset = 0, size = Just 16 })

Elm's `Bytes.Decode` has no 64 bit integers, decode each result as two
little endian `unsignedInt32`s (low word first).

@docs QuerySet, QuerySetInfo, QueryType
@docs create, destroy
@docs count
@docs TimestampWrites

-}

import Elm.Kernel.WebGPU
import Task exposing (Task)
import WebGPU


{-| -}
type QuerySet
    = QuerySet


{-| `count` is the number of queries, at most 4096.
-}
type alias QuerySetInfo =
    { label : String
    , queryType : QueryType
    , count : Int
    }


{-| -}
type QueryType
    = Occlusion
    | Timestamp


{-| -}
create : WebGPU.Device -> QuerySetInfo -> Task WebGPU.Error QuerySet
create =
    Elm.Kernel.WebGPU.createQuerySet


{-| -}
destroy : QuerySet -> Task Never ()
destroy =
    Elm.Kernel.WebGPU.destroy


{-| The number of queries the set was created with.
-}
count : QuerySet -> Int
count =
    Elm.Kernel.WebGPU.querySetCount


{-| Where a pass writes its start and end timestamps, as indices into a
`Timestamp` query set. Either index may be left out.
-}
type alias TimestampWrites =
    { querySet : QuerySet
    , beginningOfPassWriteIndex : Maybe Int
    , endOfPassWriteIndex : Maybe Int
    }
