module Scene3d.MarchingCubes exposing (Field, create)

{-| The compute passes behind [`Scene3d.Isosurface`](Scene3d-Isosurface) and
[`Scene3d.Liquid`](Scene3d-Liquid): a field sampled on a grid, and the surface
where it crosses a threshold triangulated with [marching
cubes](https://paulbourke.net/geometry/polygonise/).

Large grids are made in chunks of up to 63 × 63 × 63 cells, one after the
other, so the memory they need on top of the surface itself stays the same
however large the grid is. Neighbouring triangles share their vertices, whose
normals come from the field itself.

-}

import BoundingBox3d exposing (BoundingBox3d)
import Length exposing (Meters)
import Point3d
import Quantity exposing (Quantity(..))
import Scene3d.MarchingCubesTables as Tables
import Scene3d.Types as Types
import Task exposing (Task)
import WebGPU
import WebGPU.BindGroup as BindGroup
import WebGPU.Buffer as Buffer exposing (Buffer)
import WebGPU.ComputePass as ComputePass
import WebGPU.ComputePipeline as ComputePipeline exposing (ComputePipeline)
import WebGPU.PipelineLayout as PipelineLayout
import WebGPU.Shader as Shader exposing (Shader)


{-| What a surface is made from:

  - `source` is WGSL defining `fn field(position : vec3f) -> f32` (and
    whatever it needs). It can read `parameter(i)` (numbers from
    `valueCount` numbers after the threshold in the parameters buffer, see
    `isosurfaceParameterBase`) and bindings of its own in group 0 from
    binding 11 on.
  - `bindings` are the buffers of those bindings, used by the passes that
    sample the field.
  - `valueCount` is how many numbers the parameters buffer holds after the
    threshold.
  - `occlusion` is whether vertices get ambient occlusion from the field
    (in their second texture coordinates; 1 otherwise).
  - `shape` is the field's structure, kept with the surface.

-}
type alias Field =
    { source : String
    , bindings : List ( Int, Buffer )
    , valueCount : Int
    , occlusion : Bool
    , shape : String
    }


{-| Create the compute pipelines and buffers for a surface on a grid with
points `step` apart within `bounds` (at most 4096 along each axis), with
room for `maxTriangles` triangles.
-}
create :
    WebGPU.Device
    ->
        { field : Field
        , bounds : BoundingBox3d Meters coordinates
        , step : Float
        , maxTriangles : Int
        }
    -> Task WebGPU.Error Types.IsosurfaceData
create device arguments =
    let
        field =
            arguments.field

        extrema =
            BoundingBox3d.extrema arguments.bounds

        ( Quantity sizeX, Quantity sizeY, Quantity sizeZ ) =
            BoundingBox3d.dimensions arguments.bounds

        step =
            max 1.0e-6 arguments.step

        points size =
            clamp 2 4096 (ceiling (size / step) + 1)

        grid =
            { width = points sizeX, depth = points sizeY, height = points sizeZ }

        -- cells along each side of a chunk
        chunkCells =
            min maxChunkCells (max (grid.width - 1) (max (grid.depth - 1) (grid.height - 1)))

        chunksAlong pointCount =
            (pointCount - 2) // chunkCells + 1

        chunks =
            { x = chunksAlong grid.width, y = chunksAlong grid.depth, z = chunksAlong grid.height }

        layout =
            { origin = { x = Length.inMeters extrema.minX, y = Length.inMeters extrema.minY, z = Length.inMeters extrema.minZ }
            , step = step
            , grid = grid
            , chunkCells = chunkCells
            , chunks = chunks
            , maxTriangles = max 1 arguments.maxTriangles
            , occlusion = field.occlusion
            }

        -- cells of a chunk, including the row past its end that only owns
        -- vertices
        cellsPerChunk =
            (chunkCells + 1) ^ 3

        storage label size usage =
            Buffer.create device { label = "elm-3d-scene isosurface " ++ label, size = size, usage = Buffer.Storage :: usage }

        maxIndices =
            3 * layout.maxTriangles
    in
    Task.map3
        (\shader ( parameters, counters, dispatch ) scratch ->
            { shader = shader, parameters = parameters, counters = counters, dispatch = dispatch, scratch = scratch }
        )
        (Shader.create device { label = "elm-3d-scene isosurface", code = source layout field.source })
        (Task.map3 (\a b c -> ( a, b, c ))
            (storage "parameters" (16 + 4 * max 1 field.valueCount) [ Buffer.CopyDestination ])
            (storage "counters" 16 [ Buffer.CopyDestination ])
            (storage "dispatches" 32 [ Buffer.Indirect ])
        )
        (Task.map4
            (\values cells verticesToGenerate vertexIndices ->
                { values = values, cells = cells, verticesToGenerate = verticesToGenerate, vertexIndices = vertexIndices }
            )
            (storage "values" (4 * (chunkCells + 2) ^ 3) [])
            (storage "cells" (4 * cellsPerChunk) [])
            (storage "vertices to generate" (3 * 4 * cellsPerChunk) [])
            (storage "vertex indices" (3 * 4 * cellsPerChunk) [])
        )
        |> Task.andThen
            (\created ->
                Task.map4
                    (\tables vertices indices indirect ->
                        { tables = tables, vertices = vertices, indices = indices, indirect = indirect }
                    )
                    (Buffer.createWithData device { label = "elm-3d-scene marching cubes tables", usage = [ Buffer.Storage ] } Tables.bytes)
                    (storage "vertices" (56 * layout.maxTriangles) [ Buffer.Vertex ])
                    (storage "indices" (4 * maxIndices) [ Buffer.Index ])
                    (storage "indirect" (Types.indirectArgumentsOffset + Types.indirectArgumentsSize) [ Buffer.Indirect, Buffer.CopyDestination ])
                    |> Task.andThen
                        (\output ->
                            let
                                buffers =
                                    { parameters = created.parameters
                                    , values = created.scratch.values
                                    , counters = created.counters
                                    , cells = created.scratch.cells
                                    , verticesToGenerate = created.scratch.verticesToGenerate
                                    , vertexIndices = created.scratch.vertexIndices
                                    , tables = output.tables
                                    , vertices = output.vertices
                                    , indices = output.indices
                                    , indirect = output.indirect
                                    , dispatch = created.dispatch
                                    }
                            in
                            createPasses device created.shader field.bindings buffers
                                |> Task.map
                                    (\passes ->
                                        { geometry =
                                            { vertexBuffer = output.vertices
                                            , indexBuffer = Just output.indices
                                            , count = 0
                                            , topology = Types.TriangleTopology
                                            , morph = Nothing
                                            , skin = Nothing
                                            , colors = Nothing
                                            , extras = Types.noExtras
                                            , indirect = Just output.indirect
                                            }
                                        , bounds =
                                            { centerPoint = Point3d.toMeters (BoundingBox3d.centerPoint arguments.bounds)
                                            , halfX = sizeX / 2
                                            , halfY = sizeY / 2
                                            , halfZ = sizeZ / 2
                                            }
                                        , grid = grid
                                        , shape = field.shape
                                        , parameters = created.parameters
                                        , counters = created.counters
                                        , indirect = output.indirect
                                        , scratch =
                                            [ created.dispatch
                                            , created.scratch.values
                                            , created.scratch.cells
                                            , created.scratch.verticesToGenerate
                                            , created.scratch.vertexIndices
                                            , output.tables
                                            ]
                                        , commands = commands layout passes created.dispatch
                                        }
                                    )
                        )
            )


{-| The most cells along each side of a chunk; with the row of cells past
the end, cell coordinates within a chunk fit in a byte.
-}
maxChunkCells : Int
maxChunkCells =
    63


type alias Layout =
    { origin : { x : Float, y : Float, z : Float }
    , step : Float
    , grid : { width : Int, depth : Int, height : Int }
    , chunkCells : Int
    , chunks : { x : Int, y : Int, z : Int }
    , maxTriangles : Int
    , occlusion : Bool
    }


type alias Buffers =
    { parameters : Buffer
    , values : Buffer
    , counters : Buffer
    , cells : Buffer
    , verticesToGenerate : Buffer
    , vertexIndices : Buffer
    , tables : Buffer
    , vertices : Buffer
    , indices : Buffer
    , indirect : Buffer
    , dispatch : Buffer
    }


{-| A pipeline and its bind group.
-}
type alias Pass =
    ( ComputePipeline, BindGroup.BindGroup )


type alias Passes =
    { sample : Pass
    , listCells : Pass
    , countCells : Pass
    , listVertices : Pass
    , countVertices : Pass
    , numberVertices : Pass
    , placeVertices : Pass
    , connectVertices : Pass
    , nextChunk : Pass
    , drawArguments : Pass
    }


{-| Each pass uses its own automatic layout, with the bindings (in
`bindingsSource`) its entry point uses.
-}
createPasses : WebGPU.Device -> Shader -> List ( Int, Buffer ) -> Buffers -> Task WebGPU.Error Passes
createPasses device shader fieldBindings buffers =
    let
        pass entryPoint bindings =
            ComputePipeline.create device
                { label = "elm-3d-scene isosurface " ++ entryPoint
                , layout = PipelineLayout.Auto
                , compute = { shader = shader, entryPoint = entryPoint, constants = [] }
                }
                |> Task.andThen
                    (\pipeline ->
                        BindGroup.create device
                            { label = "elm-3d-scene isosurface " ++ entryPoint
                            , layout = ComputePipeline.bindGroupLayout 0 pipeline
                            , entries = List.map (\( binding, buffer ) -> { binding = binding, resource = BindGroup.buffer buffer }) bindings
                            }
                            |> Task.map (\bindGroup -> ( pipeline, bindGroup ))
                    )

        b =
            buffers
    in
    Task.map3
        (\( sample, listCells, countCells ) ( listVertices, countVertices, numberVertices ) ( placeVertices, connectVertices, ( nextChunk, drawArguments ) ) ->
            { sample = sample
            , listCells = listCells
            , countCells = countCells
            , listVertices = listVertices
            , countVertices = countVertices
            , numberVertices = numberVertices
            , placeVertices = placeVertices
            , connectVertices = connectVertices
            , nextChunk = nextChunk
            , drawArguments = drawArguments
            }
        )
        (Task.map3 (\x y z -> ( x, y, z ))
            (pass "sampleField" ([ ( 0, b.parameters ), ( 1, b.values ), ( 2, b.counters ) ] ++ fieldBindings))
            (pass "listCells" [ ( 1, b.values ), ( 2, b.counters ), ( 3, b.cells ) ])
            (pass "countCells" [ ( 2, b.counters ), ( 10, b.dispatch ) ])
        )
        (Task.map3 (\x y z -> ( x, y, z ))
            (pass "listVertices" [ ( 2, b.counters ), ( 3, b.cells ), ( 4, b.verticesToGenerate ) ])
            (pass "countVertices" [ ( 2, b.counters ), ( 9, b.indirect ), ( 10, b.dispatch ) ])
            (pass "numberVertices" [ ( 2, b.counters ), ( 4, b.verticesToGenerate ), ( 5, b.vertexIndices ) ])
        )
        (Task.map3 (\x y z -> ( x, y, z ))
            (pass "placeVertices" ([ ( 0, b.parameters ), ( 1, b.values ), ( 2, b.counters ), ( 4, b.verticesToGenerate ), ( 7, b.vertices ) ] ++ fieldBindings))
            (pass "connectVertices" [ ( 2, b.counters ), ( 3, b.cells ), ( 5, b.vertexIndices ), ( 6, b.tables ), ( 8, b.indices ), ( 9, b.indirect ) ])
            (Task.map2 Tuple.pair
                (pass "nextChunk" [ ( 2, b.counters ) ])
                (pass "writeDrawArguments" [ ( 9, b.indirect ) ])
            )
        )


{-| The compute pass that makes the surface, given the parameters, a cleared
`counters` buffer and cleared counters in `indirect`: the passes of every
chunk, one chunk after the other, then the draw arguments. `dispatch` holds
the indirect dispatches that `countCells` and `countVertices` set up.
-}
commands : Layout -> Passes -> Buffer -> List ComputePass.Command
commands layout passes dispatch =
    let
        use ( pipeline, bindGroup ) =
            [ ComputePass.setPipeline pipeline, ComputePass.setBindGroup 0 bindGroup ]

        groups n size =
            (n + size - 1) // size

        cube n =
            { x = n, y = n, z = n }

        one =
            cube 1

        chunkCount =
            layout.chunks.x * layout.chunks.y * layout.chunks.z

        chunk =
            List.concat
                [ use passes.sample
                , [ ComputePass.dispatch (cube (groups (layout.chunkCells + 2) 4)) ]
                , use passes.listCells
                , [ ComputePass.dispatch (cube (groups (layout.chunkCells + 1) 4)) ]
                , use passes.countCells
                , [ ComputePass.dispatch one ]
                , use passes.listVertices
                , [ ComputePass.dispatchIndirect { buffer = dispatch, offset = 0 } ]
                , use passes.countVertices
                , [ ComputePass.dispatch one ]
                , use passes.numberVertices
                , [ ComputePass.dispatchIndirect { buffer = dispatch, offset = 16 } ]
                , use passes.placeVertices
                , [ ComputePass.dispatchIndirect { buffer = dispatch, offset = 16 } ]
                , use passes.connectVertices
                , [ ComputePass.dispatchIndirect { buffer = dispatch, offset = 0 } ]
                , use passes.nextChunk
                , [ ComputePass.dispatch one ]
                ]
    in
    List.concat
        [ List.concat (List.repeat chunkCount chunk)
        , use passes.drawArguments
        , [ ComputePass.dispatch one ]
        ]



-- SHADERS


{-| The passes, for each chunk (as in Ryan Geiss's "Generating Complex
Procedural Terrains Using the GPU", GPU Gems 3, and
<https://github.com/tcoppex/webgpu-marchingcubes>):

1.  `sampleField`: the field at the chunk's grid points, and one more row of
    points past its end, stored as the threshold minus the field (below zero
    inside),
2.  `listCells`: the cells the surface crosses (including the row past the
    chunk's end, which only owns vertices),
3.  `listVertices`: the vertices to make, on the 3 edges at the lowest corner
    of each cell,
4.  `numberVertices`: their indices in the vertex buffer, in a volume at
    their edges,
5.  `placeVertices`: each vertex on its edge, with a normal and ambient
    occlusion from the field,
6.  `connectVertices`: the triangles of each cell, from the indices of the
    vertices on its edges,
7.  `nextChunk`: counters reset for the next chunk.

`countCells` and `countVertices` set up the indirect dispatches of the passes
after them; `countVertices` also reserves room in the vertex buffer.

-}
source : Layout -> String -> String
source layout fieldSource =
    let
        float x =
            let
                text =
                    String.fromFloat x
            in
            if String.contains "." text || String.contains "e" text then
                text

            else
                text ++ ".0"

        uint n =
            String.fromInt n ++ "u"
    in
    String.join "\n"
        [ "const isosurfaceOrigin = vec3f(" ++ float layout.origin.x ++ ", " ++ float layout.origin.y ++ ", " ++ float layout.origin.z ++ ");"
        , "const isosurfaceStep : f32 = " ++ float layout.step ++ ";"
        , "const isosurfacePoints = vec3u(" ++ uint layout.grid.width ++ ", " ++ uint layout.grid.depth ++ ", " ++ uint layout.grid.height ++ ");"
        , "const isosurfaceChunks = vec3u(" ++ uint layout.chunks.x ++ ", " ++ uint layout.chunks.y ++ ", " ++ uint layout.chunks.z ++ ");"
        , "const isosurfaceChunkCells : u32 = " ++ uint layout.chunkCells ++ ";"
        , "const isosurfaceMaxVertices : u32 = " ++ uint layout.maxTriangles ++ ";"
        , "const isosurfaceMaxIndices : u32 = " ++ uint (3 * layout.maxTriangles) ++ ";"
        , "const isosurfaceUseOcclusion : bool = "
            ++ (if layout.occlusion then
                    "true"

                else
                    "false"
               )
            ++ ";"
        , bindingsSource
        , fieldSource
        , passesSource
        ]


bindingsSource : String
bindingsSource =
    """
struct IsosurfaceParameters {
  threshold : f32,
  count : u32,
  values : array<f32>,
}

struct IsosurfaceCounters {
  cells : atomic<u32>,
  vertices : atomic<u32>,
  // where the chunk's vertices start in the vertex buffer
  firstVertex : atomic<u32>,
  chunk : atomic<u32>,
}

struct IsosurfaceTables {
  edges : array<u32, 256>,
  triangles : array<i32, 4096>,
}

struct IsosurfaceDrawArguments {
  indexCount : u32,
  instanceCount : u32,
  firstIndex : u32,
  baseVertex : u32,
  firstInstance : u32,
}

// the counters of the whole surface, then the draw arguments (which every
// pass uses)
struct IsosurfaceIndirect {
  vertexCount : atomic<u32>,
  indexCount : atomic<u32>,
  padding0 : u32,
  padding1 : u32,
  arguments : array<IsosurfaceDrawArguments>,
}

@group(0) @binding(0) var<storage, read> isosurfaceParameters : IsosurfaceParameters;
@group(0) @binding(1) var<storage, read_write> isosurfaceValues : array<f32>;
@group(0) @binding(2) var<storage, read_write> isosurfaceCounters : IsosurfaceCounters;
@group(0) @binding(3) var<storage, read_write> isosurfaceCells : array<u32>;
@group(0) @binding(4) var<storage, read_write> isosurfaceVerticesToGenerate : array<u32>;
@group(0) @binding(5) var<storage, read_write> isosurfaceVertexIndices : array<u32>;
@group(0) @binding(6) var<storage, read> isosurfaceTables : IsosurfaceTables;
@group(0) @binding(7) var<storage, read_write> isosurfaceVertices : array<f32>;
@group(0) @binding(8) var<storage, read_write> isosurfaceIndices : array<u32>;
@group(0) @binding(9) var<storage, read_write> isosurfaceIndirect : IsosurfaceIndirect;
@group(0) @binding(10) var<storage, read_write> isosurfaceDispatch : array<u32, 8>;

fn isosurfaceFieldValue(i : u32) -> f32 {
  return isosurfaceParameters.values[i];
}

// where a custom field's parameters start
var<private> isosurfaceParameterBase : u32;

fn parameter(i : u32) -> f32 {
  return isosurfaceParameters.values[isosurfaceParameterBase + i];
}

"""


passesSource : String
passesSource =
    """
// Grid points sampled per chunk along each side
const isosurfaceChunkPoints : u32 = isosurfaceChunkCells + 2u;

// Corners and edges of a cell, in Paul Bourke's numbering
const isosurfaceCorners = array<vec3u, 8>(
  vec3u(0, 0, 0), vec3u(1, 0, 0), vec3u(1, 1, 0), vec3u(0, 1, 0),
  vec3u(0, 0, 1), vec3u(1, 0, 1), vec3u(1, 1, 1), vec3u(0, 1, 1),
);

const isosurfaceEdgeStart = array<vec3u, 12>(
  vec3u(0, 0, 0), vec3u(1, 0, 0), vec3u(0, 1, 0), vec3u(0, 0, 0),
  vec3u(0, 0, 1), vec3u(1, 0, 1), vec3u(0, 1, 1), vec3u(0, 0, 1),
  vec3u(0, 0, 0), vec3u(1, 0, 0), vec3u(1, 1, 0), vec3u(0, 1, 0),
);

const isosurfaceEdgeAxis = array<u32, 12>(0, 1, 0, 1, 0, 1, 0, 1, 2, 2, 2, 2);

const isosurfaceAxes = array<vec3u, 3>(vec3u(1, 0, 0), vec3u(0, 1, 0), vec3u(0, 0, 1));

// The table's triangles turn clockwise seen from outside when corners inside
// are the ones below zero; swapping the last two corners of each makes them
// counterclockwise.
const isosurfaceWinding = array<u32, 3>(0, 2, 1);

fn isosurfacePack(v : vec3u, w : u32) -> u32 {
  return v.x | (v.y << 8u) | (v.z << 16u) | (w << 24u);
}

fn isosurfaceUnpack(packed : u32) -> vec4u {
  return vec4u(packed & 0xffu, (packed >> 8u) & 0xffu, (packed >> 16u) & 0xffu, packed >> 24u);
}

// The grid point at the lowest corner of the current chunk
fn isosurfaceChunkOrigin() -> vec3u {
  let chunk = atomicLoad(&isosurfaceCounters.chunk);
  let coordinates = vec3u(
    chunk % isosurfaceChunks.x,
    (chunk / isosurfaceChunks.x) % isosurfaceChunks.y,
    chunk / (isosurfaceChunks.x * isosurfaceChunks.y)
  );
  return coordinates * isosurfaceChunkCells;
}

fn isosurfacePosition(point : vec3f) -> vec3f {
  return isosurfaceOrigin + isosurfaceStep * point;
}

// Below zero inside, like a signed distance
fn isosurfaceValueAt(position : vec3f) -> f32 {
  return isosurfaceParameters.threshold - field(position);
}

fn isosurfaceValue(point : vec3u) -> f32 {
  return isosurfaceValues[point.x + isosurfaceChunkPoints * (point.y + isosurfaceChunkPoints * point.z)];
}

fn isosurfaceVertexSlot(cell : vec3u, axis : u32) -> u32 {
  let side = isosurfaceChunkCells + 1u;
  return 3u * (cell.x + side * (cell.y + side * cell.z)) + axis;
}

@compute @workgroup_size(4, 4, 4)
fn sampleField(@builtin(global_invocation_id) id : vec3u) {
  if (any(id >= vec3u(isosurfaceChunkPoints))) {
    return;
  }
  let point = isosurfaceChunkOrigin() + id;
  isosurfaceValues[id.x + isosurfaceChunkPoints * (id.y + isosurfaceChunkPoints * id.z)] = isosurfaceValueAt(isosurfacePosition(vec3f(point)));
}

@compute @workgroup_size(4, 4, 4)
fn listCells(@builtin(global_invocation_id) cell : vec3u) {
  // cells up to the last grid point, which only own vertices
  if (any(cell > vec3u(isosurfaceChunkCells)) || any(isosurfaceChunkOrigin() + cell >= isosurfacePoints)) {
    return;
  }
  var cubeCase = 0u;
  for (var i = 0u; i < 8u; i++) {
    if (isosurfaceValue(cell + isosurfaceCorners[i]) < 0.0) {
      cubeCase |= 1u << i;
    }
  }
  if (cubeCase != 0u && cubeCase != 255u) {
    isosurfaceCells[atomicAdd(&isosurfaceCounters.cells, 1u)] = isosurfacePack(cell, cubeCase);
  }
}

fn isosurfaceSetDispatch(offset : u32, count : u32) {
  isosurfaceDispatch[offset] = (count + 63u) / 64u;
  isosurfaceDispatch[offset + 1u] = 1u;
  isosurfaceDispatch[offset + 2u] = 1u;
}

@compute @workgroup_size(1)
fn countCells() {
  isosurfaceSetDispatch(0u, atomicLoad(&isosurfaceCounters.cells));
}

// Each cell makes the vertices on the 3 edges at its lowest corner (edges 0,
// 3 and 8) that the surface crosses.
@compute @workgroup_size(64)
fn listVertices(@builtin(global_invocation_id) id : vec3u) {
  if (id.x >= atomicLoad(&isosurfaceCounters.cells)) {
    return;
  }
  let data = isosurfaceUnpack(isosurfaceCells[id.x]);
  let cubeCase = data.w;
  let inside = cubeCase & 1u;
  let crossed = vec3<bool>(
    ((cubeCase >> 1u) & 1u) != inside,
    ((cubeCase >> 3u) & 1u) != inside,
    ((cubeCase >> 4u) & 1u) != inside,
  );
  var index = atomicAdd(&isosurfaceCounters.vertices, u32(crossed.x) + u32(crossed.y) + u32(crossed.z));
  for (var axis = 0u; axis < 3u; axis++) {
    if (crossed[axis]) {
      isosurfaceVerticesToGenerate[index] = isosurfacePack(data.xyz, axis);
      index++;
    }
  }
}

@compute @workgroup_size(1)
fn countVertices() {
  let count = atomicLoad(&isosurfaceCounters.vertices);
  atomicStore(&isosurfaceCounters.firstVertex, atomicAdd(&isosurfaceIndirect.vertexCount, count));
  isosurfaceSetDispatch(4u, count);
}

@compute @workgroup_size(64)
fn numberVertices(@builtin(global_invocation_id) id : vec3u) {
  if (id.x >= atomicLoad(&isosurfaceCounters.vertices)) {
    return;
  }
  let data = isosurfaceUnpack(isosurfaceVerticesToGenerate[id.x]);
  isosurfaceVertexIndices[isosurfaceVertexSlot(data.xyz, data.w)] = atomicLoad(&isosurfaceCounters.firstVertex) + id.x;
}

""" ++ raysSource ++ """

// The fraction of directions around the normal that aren't blocked by the
// inside of the surface within 6 grid steps, weighted by how close the
// blocking is and by the cosine
fn isosurfaceOcclusion(position : vec3f, normal : vec3f) -> f32 {
  let radius = 6.0 * isosurfaceStep;
  let start = position + normal * (0.5 * isosurfaceStep);
  var occluded = 0.0;
  var total = 0.0;
  for (var i = 0u; i < 32u; i++) {
    var direction = isosurfaceRays[2u * i];
    let cosine = dot(direction, normal);
    if (cosine < 0.0) {
      direction = -direction;
    }
    let weight = abs(cosine);
    total += weight;
    // the crossing is interpolated between samples so that neighbouring
    // vertices get smoothly varying occlusion instead of steps
    var previous = isosurfaceValueAt(start);
    if (previous < 0.0) {
      occluded += weight;
      continue;
    }
    for (var j = 1u; j <= 8u; j++) {
      let value = isosurfaceValueAt(start + direction * (radius * f32(j) / 8.0));
      if (value < 0.0) {
        let hit = (f32(j - 1u) + previous / (previous - value)) / 8.0;
        occluded += weight * (1.0 - hit);
        break;
      }
      previous = value;
    }
  }
  return 1.0 - occluded / max(total, 1.0e-6);
}

fn isosurfaceNormal(position : vec3f) -> vec3f {
  let h = isosurfaceStep;
  let gradient = vec3f(
    isosurfaceValueAt(position + vec3f(h, 0.0, 0.0)) - isosurfaceValueAt(position - vec3f(h, 0.0, 0.0)),
    isosurfaceValueAt(position + vec3f(0.0, h, 0.0)) - isosurfaceValueAt(position - vec3f(0.0, h, 0.0)),
    isosurfaceValueAt(position + vec3f(0.0, 0.0, h)) - isosurfaceValueAt(position - vec3f(0.0, 0.0, h))
  );
  let size = length(gradient);
  return select(vec3f(0.0, 0.0, 1.0), gradient / size, size > 0.0);
}

// Vertices in the shared vertex layout (see `Mesh.encodeVertex`), with the
// ambient occlusion in the second texture coordinates
@compute @workgroup_size(64)
fn placeVertices(@builtin(global_invocation_id) id : vec3u) {
  let vertex = atomicLoad(&isosurfaceCounters.firstVertex) + id.x;
  if (id.x >= atomicLoad(&isosurfaceCounters.vertices) || vertex >= isosurfaceMaxVertices) {
    return;
  }
  let data = isosurfaceUnpack(isosurfaceVerticesToGenerate[id.x]);
  let cell = data.xyz;
  let axis = isosurfaceAxes[data.w];
  let start = isosurfaceValue(cell);
  let end = isosurfaceValue(cell + axis);
  let point = vec3f(isosurfaceChunkOrigin() + cell) + vec3f(axis) * clamp(start / (start - end), 0.0, 1.0);
  let position = isosurfacePosition(point);
  let normal = isosurfaceNormal(position);
  let helper = select(vec3f(1.0, 0.0, 0.0), vec3f(0.0, 1.0, 0.0), abs(normal.x) > 0.9);
  let tangent = normalize(cross(helper, normal));
  var occlusion = 1.0;
  if (isosurfaceUseOcclusion) {
    occlusion = isosurfaceOcclusion(position, normal);
  }
  let base = vertex * 14u;
  isosurfaceVertices[base] = position.x;
  isosurfaceVertices[base + 1u] = position.y;
  isosurfaceVertices[base + 2u] = position.z;
  isosurfaceVertices[base + 3u] = normal.x;
  isosurfaceVertices[base + 4u] = normal.y;
  isosurfaceVertices[base + 5u] = normal.z;
  isosurfaceVertices[base + 6u] = 0.0;
  isosurfaceVertices[base + 7u] = 0.0;
  isosurfaceVertices[base + 8u] = tangent.x;
  isosurfaceVertices[base + 9u] = tangent.y;
  isosurfaceVertices[base + 10u] = tangent.z;
  isosurfaceVertices[base + 11u] = 1.0;
  isosurfaceVertices[base + 12u] = occlusion;
  isosurfaceVertices[base + 13u] = 0.0;
}

@compute @workgroup_size(64)
fn connectVertices(@builtin(global_invocation_id) id : vec3u) {
  if (id.x >= atomicLoad(&isosurfaceCounters.cells)) {
    return;
  }
  let data = isosurfaceUnpack(isosurfaceCells[id.x]);
  let cell = data.xyz;
  // the row past the chunk's end, and the last grid points, only own
  // vertices
  if (any(cell >= vec3u(isosurfaceChunkCells)) || any(isosurfaceChunkOrigin() + cell + 1u >= isosurfacePoints)) {
    return;
  }
  let row = 16u * data.w;
  let count = u32(isosurfaceTables.triangles[row]);
  var vertices : array<u32, 15>;
  for (var i = 0u; i < count; i++) {
    let corner = i % 3u;
    let edge = u32(isosurfaceTables.triangles[row + 1u + i - corner + isosurfaceWinding[corner]]);
    let vertex = isosurfaceVertexIndices[isosurfaceVertexSlot(cell + isosurfaceEdgeStart[edge], isosurfaceEdgeAxis[edge])];
    if (vertex >= isosurfaceMaxVertices) {
      // left out with the vertices that didn't fit
      return;
    }
    vertices[i] = vertex;
  }
  let first = atomicAdd(&isosurfaceIndirect.indexCount, count);
  if (first + count > isosurfaceMaxIndices) {
    // the draw stops at the most indices; fill what's left of it with
    // nothing
    for (var i = first; i < isosurfaceMaxIndices; i++) {
      isosurfaceIndices[i] = 0u;
    }
    return;
  }
  for (var i = 0u; i < count; i++) {
    isosurfaceIndices[first + i] = vertices[i];
  }
}

@compute @workgroup_size(1)
fn nextChunk() {
  atomicStore(&isosurfaceCounters.cells, 0u);
  atomicStore(&isosurfaceCounters.vertices, 0u);
  atomicAdd(&isosurfaceCounters.chunk, 1u);
}

@compute @workgroup_size(64)
fn writeDrawArguments(@builtin(global_invocation_id) id : vec3u) {
  if (id.x >= arrayLength(&isosurfaceIndirect.arguments)) {
    return;
  }
  let indexCount = min(atomicLoad(&isosurfaceIndirect.indexCount), isosurfaceMaxIndices);
  isosurfaceIndirect.arguments[id.x] = IsosurfaceDrawArguments(indexCount, 1u, 0u, 0u, 0u);
}
"""


{-| A Hammersley distribution of 64 directions on the sphere, from
<https://github.com/tcoppex/webgpu-marchingcubes>.
-}
raysSource : String
raysSource =
    """
const isosurfaceRays = array<vec3f, 64>(
  vec3f(-0.176084807, 0.000000000, 0.984375000),
  vec3f(0.000000000, 0.302576824, 0.953125000),
  vec3f(-0.000000000, -0.387487399, 0.921875000),
  vec3f(0.321548682, 0.321548682, 0.890625000),
  vec3f(-0.361576140, -0.361576140, 0.859375000),
  vec3f(-0.396364090, 0.396364090, 0.828125000),
  vec3f(0.427194472, -0.427194472, 0.796875000),
  vec3f(0.594319833, 0.246175335, 0.765625000),
  vec3f(-0.627077650, -0.259744067, 0.734375000),
  vec3f(-0.272113279, 0.656939569, 0.703125000),
  vec3f(0.283440054, -0.684284824, 0.671875000),
  vec3f(0.293844965, 0.709404501, 0.640625000),
  vec3f(-0.303422864, -0.732527593, 0.609375000),
  vec3f(-0.753837852, 0.312249862, 0.578125000),
  vec3f(0.773485129, -0.320388031, 0.546875000),
  vec3f(0.840350919, 0.167156191, 0.515625000),
  vec3f(-0.858050281, -0.170676813, 0.484375000),
  vec3f(-0.173912680, 0.874318085, 0.453125000),
  vec3f(0.176879422, -0.889232902, 0.421875000),
  vec3f(0.511430120, 0.765409264, 0.390625000),
  vec3f(-0.518454382, -0.775921815, 0.359375000),
  vec3f(-0.785434726, 0.524810705, 0.328125000),
  vec3f(0.793983927, -0.530523099, 0.296875000),
  vec3f(0.801600254, 0.535612166, 0.265625000),
  vec3f(-0.808310078, -0.540095527, 0.234375000),
  vec3f(-0.543988157, 0.814135811, 0.203125000),
  vec3f(0.547302663, -0.819096319, 0.171875000),
  vec3f(0.193151696, 0.971039150, 0.140625000),
  vec3f(-0.193919889, -0.974901116, 0.109375000),
  vec3f(-0.977787580, 0.194494042, 0.078125000),
  vec3f(0.979707165, -0.194875872, 0.046875000),
  vec3f(0.995063237, 0.098005175, 0.015625000),
  vec3f(-0.995063237, -0.098005175, -0.015625000),
  vec3f(-0.097909396, 0.994090783, -0.046875000),
  vec3f(0.097717558, -0.992143016, -0.078125000),
  vec3f(0.630587278, 0.768372822, -0.109375000),
  vec3f(-0.628089275, -0.765328996, -0.140625000),
  vec3f(-0.761507104, 0.624952730, -0.171875000),
  vec3f(0.756895361, -0.621167970, -0.203125000),
  vec3f(0.857356463, 0.458266577, -0.234375000),
  vec3f(-0.850239502, -0.454462482, -0.265625000),
  vec3f(-0.450144451, 0.842161034, -0.296875000),
  vec3f(0.445297532, -0.833093087, -0.328125000),
  vec3f(0.270891696, 0.893010245, -0.359375000),
  vec3f(-0.267221529, -0.880911326, -0.390625000),
  vec3f(-0.867613788, 0.263187765, -0.421875000),
  vec3f(0.853061581, -0.258773402, -0.453125000),
  vec3f(0.837189281, 0.253958592, -0.484375000),
  vec3f(-0.819920228, -0.248720082, -0.515625000),
  vec3f(-0.243030474, 0.801164105, -0.546875000),
  vec3f(0.236857263, -0.780813756, -0.578125000),
  vec3f(0.373762060, 0.699259631, -0.609375000),
  vec3f(-0.361963822, -0.677186681, -0.640625000),
  vec3f(-0.653207822, 0.349146855, -0.671875000),
  vec3f(0.627104460, -0.335194317, -0.703125000),
  vec3f(0.524676174, 0.430590608, -0.734375000),
  vec3f(-0.497267693, -0.408097049, -0.765625000),
  vec3f(-0.383265034, 0.467009795, -0.796875000),
  vec3f(0.355605014, -0.433305964, -0.828125000),
  vec3f(0.050120661, 0.508883610, -0.859375000),
  vec3f(-0.044572168, -0.452548816, -0.890625000),
  vec3f(-0.385621541, 0.037980407, -0.921875000),
  vec3f(0.301119834, -0.029657715, -0.953125000),
  vec3f(0.175872705, 0.008640072, -0.984375000),
);
"""
