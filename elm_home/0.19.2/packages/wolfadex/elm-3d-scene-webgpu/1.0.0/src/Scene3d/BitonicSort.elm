module Scene3d.BitonicSort exposing (commands, maxSize, source, stepStride, stepsBytes)

{-| Sorting key and value pairs on the GPU with a bitonic sorting network
(<https://en.wikipedia.org/wiki/Bitonic_sorter>): `keys : array<f32>` go into
ascending order, and `values : array<u32>` move with them. The number of pairs
has to be a power of two, at least 256.

Each step of the network is a dispatch that compares every pair `i` and `i ^ j`
(in ascending or descending order depending on `i & k`). The `k` and `j` of
every step are in a uniform buffer, one step every `stepStride` bytes, bound
with a dynamic offset. The steps of a smaller sort are the first steps of a
larger one, so one buffer of steps serves every size up to `maxSize`.

-}

import Bitwise
import Bytes exposing (Bytes, Endianness(..))
import Bytes.Encode as Encode
import WebGPU.BindGroup exposing (BindGroup)
import WebGPU.ComputePass as ComputePass
import WebGPU.ComputePipeline exposing (ComputePipeline)


{-| The most pairs that can be sorted: 2²².
-}
maxSize : Int
maxSize =
    4194304


{-| Bytes between the uniforms of two steps (the minimum alignment of dynamic
offsets).
-}
stepStride : Int
stepStride =
    256


{-| Bind group 0: the step (a uniform with a dynamic offset), the keys and the
values.
-}
source : String
source =
    """
struct Step {
  k : u32,
  j : u32,
}
@group(0) @binding(0) var<uniform> step : Step;
@group(0) @binding(1) var<storage, read_write> keys : array<f32>;
@group(0) @binding(2) var<storage, read_write> values : array<u32>;

@compute @workgroup_size(256)
fn main(@builtin(global_invocation_id) id : vec3u) {
  let i = id.x;
  let l = i ^ step.j;
  if (l <= i || l >= arrayLength(&keys)) { return; }
  let ascending = (i & step.k) == 0u;
  let a = keys[i];
  let b = keys[l];
  if ((a > b) == ascending) {
    keys[i] = b;
    keys[l] = a;
    let value = values[i];
    values[i] = values[l];
    values[l] = value;
  }
}
"""


{-| The `k` and `j` of each step for `size` pairs.
-}
steps : Int -> List ( Int, Int )
steps size =
    let
        forK k =
            if k > size then
                []

            else
                forJ k (k // 2) ++ forK (2 * k)

        forJ k j =
            if j < 1 then
                []

            else
                ( k, j ) :: forJ k (j // 2)
    in
    forK 2


stepsBytes : Bytes
stepsBytes =
    Encode.encode
        (Encode.sequence
            (List.map
                (\( k, j ) ->
                    Encode.sequence
                        [ Encode.unsignedInt32 LE k
                        , Encode.unsignedInt32 LE j
                        , Encode.sequence (List.repeat ((stepStride - 8) // 4) (Encode.unsignedInt32 LE 0))
                        ]
                )
                (steps maxSize)
            )
        )


{-| Sort `size` pairs (a power of two, at least 256) with a bind group of the
steps, keys and values.
-}
commands : ComputePipeline -> BindGroup -> Int -> List ComputePass.Command
commands pipeline bindGroup size =
    ComputePass.setPipeline pipeline
        :: List.concat
            (List.indexedMap
                (\index _ ->
                    [ ComputePass.setBindGroupWithOffsets 0 bindGroup [ index * stepStride ]
                    , ComputePass.dispatch { x = Bitwise.shiftRightZfBy 8 size, y = 1, z = 1 }
                    ]
                )
                (steps size)
            )
