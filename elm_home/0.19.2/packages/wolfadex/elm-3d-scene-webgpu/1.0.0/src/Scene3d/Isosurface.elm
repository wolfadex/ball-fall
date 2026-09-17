module Scene3d.Isosurface exposing
    ( Isosurface, create, destroy
    , gridSize
    )

{-| Surfaces made on the GPU every frame: a [field](Scene3d-Isosurface-Field)
is sampled on a grid, and the surface where it crosses a threshold is
triangulated with [marching cubes](https://paulbourke.net/geometry/polygonise/),
all in compute shaders. Draw one with [`Scene3d.isosurface`](Scene3d#isosurface), with any
uniform material (including [triplanar](Scene3d-Material#triplanar) textured
ones) and (with [`isosurfaceWithShadow`](Scene3d#isosurfaceWithShadow))
shadows.

Metaballs, for example:

    metaballs : List (Point3d Meters WorldCoordinates) -> Field WorldCoordinates
    metaballs centers =
        Field.sum
            (List.map
                (\center ->
                    Field.metaball
                        { center = center, radius = Length.centimeters 60, strength = 1 }
                )
                centers
            )

Create the isosurface once, which compiles the field to a compute shader:

    Isosurface.create context
        { field = metaballs initialCenters
        , bounds = BoundingBox3d.from (Point3d.meters -1 -1 0) (Point3d.meters 1 1 2)
        , resolution = Length.centimeters 5
        , maxTriangles = 100000
        }

and draw it every frame, with the field as it is then:

    Scene3d.isosurfaceWithShadow (Material.metal { baseColor = Color.orange, roughness = 0.3 })
        surface
        { threshold = 0.125, field = metaballs centers }

Large grids are made in chunks of up to 63 × 63 × 63 cells, one after the
other, so the memory they need on top of the surface itself stays the same
however large the grid is. Neighbouring triangles share their vertices, whose
normals come from the field itself, and the surface is darkened by ambient
occlusion where the field closes in around it (within 6 grid steps).

@docs Isosurface, create, destroy

@docs gridSize

-}

import BoundingBox3d exposing (BoundingBox3d)
import Dict
import Length exposing (Length, Meters)
import Scene3d.Context exposing (Context)
import Scene3d.Isosurface.Field exposing (Field)
import Scene3d.MarchingCubes as MarchingCubes
import Scene3d.Types as Types
import Task exposing (Task)
import WebGPU
import WebGPU.Buffer as Buffer


{-| A surface made on the GPU, with the buffers and pipelines that make it.
Keep it in your model, like an uploaded [`Mesh`](Scene3d-Mesh).
-}
type alias Isosurface coordinates =
    Types.Isosurface coordinates


{-| Create the compute pipelines and buffers for an isosurface:

  - `field` is the field it's made from, whose structure it's compiled for
    (see [`Field`](Scene3d-Isosurface-Field)). Creating it fails if a
    [custom](Scene3d-Isosurface-Field#custom) field's WGSL doesn't compile.
  - `bounds` is where the field is sampled. The surface is open where it
    reaches them, so make the field fall below the threshold before the edges
    to close it.
  - `resolution` is the distance between grid points (the grid is at most
    4096 points along each axis).
  - `maxTriangles` is room for the surface. Triangles beyond it are left out.

The surface is where the field equals the threshold, facing away from where
it's above.

-}
create :
    Context
    ->
        { field : Field coordinates
        , bounds : BoundingBox3d Meters coordinates
        , resolution : Length
        , maxTriangles : Int
        }
    -> Task WebGPU.Error (Isosurface coordinates)
create (Types.Context context) arguments =
    let
        (Types.IsosurfaceField field) =
            arguments.field
    in
    MarchingCubes.create context.device
        { field =
            { source = fieldSource field
            , bindings = []
            , valueCount = List.length field.values
            , occlusion = True
            , shape = field.shape
            }
        , bounds = arguments.bounds
        , step = Length.inMeters arguments.resolution
        , maxTriangles = arguments.maxTriangles
        }
        |> Task.map Types.Isosurface


{-| Free the GPU memory of an isosurface. It can't be drawn afterwards.
-}
destroy : Isosurface coordinates -> Task Never ()
destroy (Types.Isosurface surface) =
    Task.sequence
        (List.map Buffer.destroy
            ([ surface.parameters
             , surface.counters
             , surface.indirect
             , surface.geometry.vertexBuffer
             ]
                ++ surface.scratch
                ++ List.filterMap identity [ surface.geometry.indexBuffer ]
            )
        )
        |> Task.map (\_ -> ())


{-| The number of grid points along each axis of an isosurface (X, Y and Z,
like [voxels](Scene3d-Voxels)), which it samples the field at every frame.
-}
gridSize : Isosurface coordinates -> { width : Int, depth : Int, height : Int }
gridSize (Types.Isosurface surface) =
    surface.grid



-- SHADERS


{-| The field's WGSL: the functions of the built-in fields, the definitions
the field needs (each once, in order) and `field` itself.
-}
fieldSource : Types.IsosurfaceFieldData -> String
fieldSource field =
    let
        compiled =
            field.compile 0

        definitions =
            List.foldl
                (\definition ( seen, kept ) ->
                    if Dict.member definition seen then
                        ( seen, kept )

                    else
                        ( Dict.insert definition () seen, kept ++ [ definition ] )
                )
                ( Dict.empty, [] )
                compiled.definitions
                |> Tuple.second
    in
    String.join "\n"
        [ fieldFunctionsSource
        , String.join "\n" definitions
        , "fn field(position : vec3f) -> f32 {\n  return " ++ compiled.expression ++ ";\n}\n"
        ]


{-| The functions of the built-in fields (see `Scene3d.Isosurface.Field`).
-}
fieldFunctionsSource : String
fieldFunctionsSource =
    """
fn isosurfaceMetaball(position : vec3f, center : vec3f, radius : f32, strength : f32) -> f32 {
  let offset = position - center;
  let q = dot(offset, offset) / max(radius * radius, 1e-12);
  if (q >= 1.0) {
    return 0.0;
  }
  let t = 1.0 - q;
  return strength * t * t * t;
}

fn isosurfaceSphere(position : vec3f, center : vec3f, radius : f32) -> f32 {
  return radius - distance(position, center);
}

fn isosurfaceCapsule(position : vec3f, start : vec3f, end : vec3f, radius : f32) -> f32 {
  let along = end - start;
  let t = clamp(dot(position - start, along) / max(dot(along, along), 1e-12), 0.0, 1.0);
  return radius - distance(position, start + t * along);
}

// signed distance to a box, positive inside
fn isosurfaceBox(local : vec3f, halfSize : vec3f) -> f32 {
  let q = abs(local) - halfSize;
  return -(length(max(q, vec3f(0.0))) + min(max(q.x, max(q.y, q.z)), 0.0));
}

fn isosurfaceBlock(position : vec3f, center : vec3f, x : vec3f, y : vec3f, z : vec3f, halfSize : vec3f) -> f32 {
  let offset = position - center;
  return isosurfaceBox(vec3f(dot(offset, x), dot(offset, y), dot(offset, z)), halfSize);
}

fn isosurfaceCylinder(position : vec3f, center : vec3f, axis : vec3f, radius : f32, halfLength : f32) -> f32 {
  let offset = position - center;
  let along = dot(offset, axis);
  let across = length(offset - along * axis);
  let d = vec2f(across - radius, abs(along) - halfLength);
  return -(min(max(d.x, d.y), 0.0) + length(max(d, vec2f(0.0))));
}

fn isosurfaceHalfSpace(position : vec3f, origin : vec3f, normal : vec3f) -> f32 {
  return dot(origin - position, normal);
}

fn isosurfaceSmoothMax(a : f32, b : f32, k : f32) -> f32 {
  let h = clamp(0.5 + 0.5 * (a - b) / k, 0.0, 1.0);
  return mix(b, a, h) + k * h * (1.0 - h);
}

fn isosurfaceHash(p : vec3f) -> f32 {
  let q = fract(p * 0.3183099 + vec3f(0.71, 0.113, 0.419)) * 17.0;
  return 2.0 * fract(q.x * q.y * q.z * (q.x + q.y + q.z)) - 1.0;
}

fn isosurfaceValueNoise(p : vec3f) -> f32 {
  let i = floor(p);
  let f = fract(p);
  let u = f * f * (3.0 - 2.0 * f);
  return mix(
    mix(
      mix(isosurfaceHash(i), isosurfaceHash(i + vec3f(1.0, 0.0, 0.0)), u.x),
      mix(isosurfaceHash(i + vec3f(0.0, 1.0, 0.0)), isosurfaceHash(i + vec3f(1.0, 1.0, 0.0)), u.x),
      u.y
    ),
    mix(
      mix(isosurfaceHash(i + vec3f(0.0, 0.0, 1.0)), isosurfaceHash(i + vec3f(1.0, 0.0, 1.0)), u.x),
      mix(isosurfaceHash(i + vec3f(0.0, 1.0, 1.0)), isosurfaceHash(i + vec3f(1.0, 1.0, 1.0)), u.x),
      u.y
    ),
    u.z
  );
}

fn isosurfaceNoise(position : vec3f, frequency : f32, octaves : f32, seed : f32) -> f32 {
  var sum = 0.0;
  var amplitude = 0.5;
  var total = 0.0;
  var q = position * frequency + vec3f(seed * 17.31, seed * 5.77, seed * 11.13);
  for (var octave = 0u; octave < u32(octaves); octave++) {
    sum += amplitude * isosurfaceValueNoise(q);
    total += amplitude;
    q = q * 2.03 + vec3f(1.7, 9.2, 3.1);
    amplitude *= 0.5;
  }
  return sum / max(total, 1e-6);
}
"""
