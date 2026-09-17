module Scene3d.SoftBody exposing
    ( SoftBody, cloth, blob, restart, destroy
    , Settings
    , Collider, sphere, block, halfSpace
    , particleCount
    )

{-| Cloth and squishy blobs, simulated on the GPU and drawn with
[`Scene3d.softBody`](Scene3d#softBody) like any other mesh, with any material
and shadows.

A curtain hanging from its top edge:

    SoftBody.cloth context
        { rectangle = Rectangle3d.centeredOn (SketchPlane3d.xz |> SketchPlane3d.moveTo (Point3d.meters 0 0 2)) ( Length.meters 2, Length.meters 2 )
        , particles = { columns = 48, rows = 48 }
        , pinned = \{ v } -> v == 1
        , mass = Mass.kilograms 0.5
        , bounds = BoundingBox3d.from (Point3d.meters -3 -3 0) (Point3d.meters 3 3 3)
        }

and every frame:

    Scene3d.softBodyWithShadow (Material.matte Color.red)
        curtain
        { deltaTime = Duration.seconds (1 / 60)
        , gravity = Vector3d.metersPerSecondSquared 0 0 -9.81
        , wind = Vector3d.metersPerSecond 2 0 0
        , ...
        }

A soft body is a set of particles held together by distance constraints,
solved with position based dynamics in many small steps every frame
(Macklin and others, "Small Steps in Physics Simulation", 2019). Each
particle gathers the corrections of its own constraints, so the GPU never has
two invocations writing the same particle. Cloth has constraints between
neighbours (stretching), diagonal neighbours (shearing) and neighbours two
apart (bending); a blob has its edges, constraints across each pair of
triangles (bending), and keeps its volume like a balloon.

Constraints stretched too far can tear, and the triangles across them stop
being drawn. Soft bodies collide with [colliders](#Collider) given every frame,
but not with each other or themselves.

@docs SoftBody, cloth, blob, restart, destroy


# Simulating

@docs Settings


# Colliders

@docs Collider, sphere, block, halfSpace


# Properties

@docs particleCount

-}

import Acceleration exposing (MetersPerSecondSquared)
import Array exposing (Array)
import Block3d exposing (Block3d)
import BoundingBox3d exposing (BoundingBox3d)
import Bytes exposing (Bytes, Endianness(..))
import Bytes.Encode as Encode
import Density exposing (Density)
import Dict exposing (Dict)
import Direction3d
import Duration exposing (Duration)
import Frame3d
import Length exposing (Meters)
import Mass exposing (Mass)
import Plane3d exposing (Plane3d)
import Point3d exposing (Point3d)
import Quantity exposing (Quantity(..))
import Rectangle3d exposing (Rectangle3d)
import Scene3d.Context exposing (Context)
import Scene3d.Types as Types
import Speed exposing (MetersPerSecond)
import Sphere3d exposing (Sphere3d)
import Task exposing (Task)
import Vector3d exposing (Vector3d)
import WebGPU
import WebGPU.BindGroup as BindGroup
import WebGPU.Buffer as Buffer exposing (Buffer)
import WebGPU.Command as Command
import WebGPU.ComputePass as ComputePass
import WebGPU.ComputePipeline as ComputePipeline exposing (ComputePipeline)
import WebGPU.PipelineLayout as PipelineLayout
import WebGPU.Shader as Shader exposing (Shader)


{-| A soft body on the GPU, with the buffers and pipelines that simulate it.
Keep it in your model, like an uploaded [`Mesh`](Scene3d-Mesh).
-}
type alias SoftBody coordinates =
    Types.SoftBody coordinates


{-| Something solid that soft bodies can't go into, given in the soft body's
coordinates every frame (so colliders can move).
-}
type alias Collider coordinates =
    Types.SoftBodyCollider coordinates


{-| A solid sphere.
-}
sphere : Sphere3d Meters coordinates -> Collider coordinates
sphere givenSphere =
    let
        center =
            Point3d.toMeters (Sphere3d.centerPoint givenSphere)
    in
    Types.SoftBodyCollider
        [ center.x, center.y, center.z, 0, 0, 0, 0, Length.inMeters (Sphere3d.radius givenSphere), 0, 0, 0, 0, 0, 0, 0, 0 ]


{-| A solid block (it can be rotated).
-}
block : Block3d Meters coordinates -> Collider coordinates
block givenBlock =
    let
        frame =
            Block3d.axes givenBlock

        center =
            Point3d.toMeters (Frame3d.originPoint frame)

        ( Quantity sizeX, Quantity sizeY, Quantity sizeZ ) =
            Block3d.dimensions givenBlock

        axis direction half =
            let
                d =
                    Direction3d.unwrap direction
            in
            [ d.x, d.y, d.z, half ]
    in
    Types.SoftBodyCollider
        (List.concat
            [ [ center.x, center.y, center.z, 1 ]
            , axis (Frame3d.xDirection frame) (sizeX / 2)
            , axis (Frame3d.yDirection frame) (sizeY / 2)
            , axis (Frame3d.zDirection frame) (sizeZ / 2)
            ]
        )


{-| Everything on the back of a plane (opposite its normal) is solid: a floor,
with `Plane3d.xy`.
-}
halfSpace : Plane3d Meters coordinates -> Collider coordinates
halfSpace plane =
    let
        origin =
            Point3d.toMeters (Plane3d.originPoint plane)

        normal =
            Direction3d.unwrap (Plane3d.normalDirection plane)
    in
    Types.SoftBodyCollider
        [ origin.x, origin.y, origin.z, 2, normal.x, normal.y, normal.z, 0, 0, 0, 0, 0, 0, 0, 0, 0 ]


{-| The number of particles of a soft body.
-}
particleCount : SoftBody coordinates -> Int
particleCount (Types.SoftBody body) =
    body.particleCount



-- SHAPES


{-| The particles, constraints and triangles of a soft body, before they're
uploaded.

  - `neighbours` holds `maxNeighbours` constraints for every particle (to
    another particle, with a rest length and a kind: 0 stretching, 1
    shearing, 2 bending), `Nothing` where it has fewer.
  - `triangleEdges` holds, for each corner of each triangle, the index of the
    constraint along the edge from that corner to the next (in either
    particle's constraints): when it tears, the triangle is no longer drawn.

-}
type alias Shape =
    { positions : Array { x : Float, y : Float, z : Float }
    , pinned : Array Bool
    , uvs : Array ( Float, Float )
    , triangles : List ( Int, Int, Int )
    , maxNeighbours : Int
    , neighbours : List (Maybe { index : Int, kind : Int })
    , triangleEdges : List Int
    , restVolume : Maybe Float
    , thickness : Float
    }


{-| How a soft body is simulated each frame (see
[`Scene3d.softBody`](Scene3d#softBody)):

  - `deltaTime` is how much time passes (at most a twentieth of a second; 0
    pauses it).
  - `gravity` is the acceleration of every particle, like
    `Vector3d.xyz Quantity.zero Quantity.zero (Acceleration.metersPerSecondSquared -9.81)`
    when Z is up.
  - `wind` is how the air moves. `air` is its density
    (`Density.kilogramsPerCubicMeter 1.2` at sea level; zero for no air at
    all): the air pushes on the surface where the two move differently, so it
    blows cloth around and slows it down.
  - `stretching` and `bending` are how stiff the body is, from 0 (not at all)
    to 1 (as stiff as it gets).
  - `pressure` is the volume a blob keeps, relative to its volume when it was
    created (cloth ignores it).
  - `tearing`: with `Just factor`, constraints stretched to more than `factor`
    times their rest length tear for good (until [`restart`](#restart)).
  - `colliders` are what the body can't go into (at most 16).
  - `grab`: with `Just { from, to }`, the particles around `from` (a point on
    the body when the grab started, as found by
    [`Scene3d.pick`](Scene3d#pick)) are held at `to`. Keep `from` the same for
    as long as the grab lasts; a new `from` grabs again.

Everything is in the soft body's coordinates.

-}
type alias Settings coordinates =
    { deltaTime : Duration
    , gravity : Vector3d MetersPerSecondSquared coordinates
    , wind : Vector3d MetersPerSecond coordinates
    , air : Density
    , stretching : Float
    , bending : Float
    , pressure : Float
    , tearing : Maybe Float
    , colliders : List (Collider coordinates)
    , grab : Maybe { from : Point3d Meters coordinates, to : Point3d Meters coordinates }
    }


{-| Create a rectangle of cloth:

  - `rectangle` is where it starts, flat. The front of the cloth faces the
    way of the rectangle's normal (its triangles turn counterclockwise seen
    from there).
  - `particles` is how many particles go along the rectangle's x axis
    (`columns`) and y axis (`rows`), at least 2 each. Texture coordinates go from 0 to 1 along them.
  - `pinned` says which particles stay where they are (unless they're
    grabbed), from where they are in the rectangle: `u` along its x axis and
    `v` along its y axis, both from 0 to 1 (exactly 0 and 1 on the edges).
  - `mass` is the mass of the whole cloth, which matters for how it's blown
    around by the wind.
  - `bounds` is the space the cloth stays in, used to fit shadows and to cull
    it when it's out of view.

-}
cloth :
    Context
    ->
        { rectangle : Rectangle3d Meters coordinates
        , particles : { columns : Int, rows : Int }
        , pinned : { u : Float, v : Float } -> Bool
        , mass : Mass
        , bounds : BoundingBox3d Meters coordinates
        }
    -> Task WebGPU.Error (SoftBody coordinates)
cloth context arguments =
    create context arguments.mass arguments.bounds (clothShape arguments)


clothShape :
    { a
        | rectangle : Rectangle3d Meters coordinates
        , particles : { columns : Int, rows : Int }
        , pinned : { u : Float, v : Float } -> Bool
    }
    -> Shape
clothShape arguments =
    let
        ( columns, rows ) =
            ( max 2 arguments.particles.columns, max 2 arguments.particles.rows )

        ( p0, p1, p3 ) =
            case List.map Point3d.toMeters (Rectangle3d.vertices arguments.rectangle) of
                [ a, b, _, d ] ->
                    ( a, b, d )

                _ ->
                    ( { x = 0, y = 0, z = 0 }, { x = 1, y = 0, z = 0 }, { x = 0, y = 1, z = 0 } )

        uvAt i =
            ( toFloat (modBy columns i) / toFloat (columns - 1)
            , toFloat (i // columns) / toFloat (rows - 1)
            )

        count =
            columns * rows

        uvs =
            Array.initialize count uvAt

        positions =
            Array.map
                (\( u, v ) ->
                    { x = p0.x + u * (p1.x - p0.x) + v * (p3.x - p0.x)
                    , y = p0.y + u * (p1.y - p0.y) + v * (p3.y - p0.y)
                    , z = p0.z + u * (p1.z - p0.z) + v * (p3.z - p0.z)
                    }
                )
                uvs

        -- the 12 constraints of each particle, in this order (see
        -- `triangleEdges`)
        offsets =
            [ ( 1, 0, 0 )
            , ( -1, 0, 0 )
            , ( 0, 1, 0 )
            , ( 0, -1, 0 )
            , ( 1, 1, 1 )
            , ( -1, -1, 1 )
            , ( 1, -1, 1 )
            , ( -1, 1, 1 )
            , ( 2, 0, 2 )
            , ( -2, 0, 2 )
            , ( 0, 2, 2 )
            , ( 0, -2, 2 )
            ]

        neighbours =
            List.concatMap
                (\i ->
                    let
                        column =
                            modBy columns i

                        row =
                            i // columns
                    in
                    List.map
                        (\( dx, dy, kind ) ->
                            if column + dx >= 0 && column + dx < columns && row + dy >= 0 && row + dy < rows then
                                Just { index = i + dx + dy * columns, kind = kind }

                            else
                                Nothing
                        )
                        offsets
                )
                (List.range 0 (count - 1))

        cells =
            List.concatMap (\row -> List.map (\column -> column + row * columns) (List.range 0 (columns - 2))) (List.range 0 (rows - 2))

        slot particle k =
            12 * particle + k
    in
    { positions = positions
    , pinned = Array.map (\( u, v ) -> arguments.pinned { u = u, v = v }) uvs
    , uvs = uvs
    , triangles =
        List.concatMap
            (\a ->
                [ ( a, a + 1, a + 1 + columns ), ( a, a + 1 + columns, a + columns ) ]
            )
            cells
    , maxNeighbours = 12
    , neighbours = neighbours
    , triangleEdges =
        List.concatMap
            (\a ->
                let
                    b =
                        a + 1

                    d =
                        a + columns
                in
                -- a → b, b → c, c → a; then a → c, c → d, d → a
                [ slot a 0, slot b 2, slot a 4, slot a 4, slot d 0, slot a 2 ]
            )
            cells
    , restVolume = Nothing
    , thickness =
        let
            spacing =
                distance p0 p1 / toFloat (columns - 1)
        in
        0.5 * spacing
    }


{-| Create a blob: a sphere made of an [icosphere](https://en.wikipedia.org/wiki/Geodesic_polyhedron)'s
triangles, that squishes and bounces and tries to keep its volume (see
`pressure` in [`Scene3d.softBody`](Scene3d#softBody)).

  - `subdivisions` is how many times the 20 triangles of an icosahedron are
    split in 4 (from 0 to 5): 3 gives 642 particles and 1280 triangles.
  - `mass` is the mass of the whole blob.
  - `bounds` is the space the blob stays in, used to fit shadows and to cull
    it when it's out of view.

Texture coordinates wrap around the sphere's z axis (u) and go from its bottom
to its top (v).

-}
blob :
    Context
    ->
        { sphere : Sphere3d Meters coordinates
        , subdivisions : Int
        , mass : Mass
        , bounds : BoundingBox3d Meters coordinates
        }
    -> Task WebGPU.Error (SoftBody coordinates)
blob context arguments =
    create context arguments.mass arguments.bounds (blobShape arguments)


blobShape : { a | sphere : Sphere3d Meters coordinates, subdivisions : Int } -> Shape
blobShape arguments =
    let
        ( unitPoints, triangles ) =
            icosphere (clamp 0 5 arguments.subdivisions)

        center =
            Point3d.toMeters (Sphere3d.centerPoint arguments.sphere)

        radius =
            Length.inMeters (Sphere3d.radius arguments.sphere)

        count =
            Array.length unitPoints

        -- neighbours along the edges, then across each edge to the corner
        -- opposite it in the other triangle
        edgeOpposites =
            List.foldl
                (\( a, b, c ) dict ->
                    dict
                        |> Dict.update (edgeKey a b) (addOpposite c)
                        |> Dict.update (edgeKey b c) (addOpposite a)
                        |> Dict.update (edgeKey c a) (addOpposite b)
                )
                Dict.empty
                triangles

        addOpposite corner existing =
            Just (corner :: Maybe.withDefault [] existing)

        constraints =
            Dict.foldl
                (\( a, b ) opposites list ->
                    case opposites of
                        [ c, d ] ->
                            ( a, b, 0 ) :: ( min c d, max c d, 2 ) :: list

                        _ ->
                            ( a, b, 0 ) :: list
                )
                []
                edgeOpposites

        lists =
            List.foldl
                (\( a, b, kind ) array ->
                    array
                        |> Array.set a ({ index = b, kind = kind } :: Maybe.withDefault [] (Array.get a array))
                        |> Array.set b ({ index = a, kind = kind } :: Maybe.withDefault [] (Array.get b array))
                )
                (Array.repeat count [])
                constraints
                |> Array.map List.reverse

        maxNeighbours =
            Array.foldl (\list m -> max m (List.length list)) 1 lists

        slots =
            Array.toIndexedList lists
                |> List.concatMap
                    (\( particle, list ) ->
                        List.indexedMap (\k neighbour -> ( ( particle, neighbour.index ), maxNeighbours * particle + k )) list
                    )
                |> Dict.fromList

        slotOf a b =
            Maybe.withDefault 0 (Dict.get ( a, b ) slots)

        positions =
            Array.map (\p -> { x = center.x + radius * p.x, y = center.y + radius * p.y, z = center.z + radius * p.z }) unitPoints
    in
    { positions = positions
    , pinned = Array.repeat count False
    , uvs =
        Array.map
            (\p -> ( atan2 p.y p.x / (2 * pi) + 0.5, 1 - acos (clamp -1 1 p.z) / pi ))
            unitPoints
    , triangles = triangles
    , maxNeighbours = maxNeighbours
    , neighbours =
        Array.toList lists
            |> List.concatMap
                (\list ->
                    List.map Just list ++ List.repeat (maxNeighbours - List.length list) Nothing
                )
    , triangleEdges = List.concatMap (\( a, b, c ) -> [ slotOf a b, slotOf b c, slotOf c a ]) triangles
    , restVolume =
        Just
            (List.foldl
                (\( a, b, c ) sum ->
                    case ( Array.get a positions, Array.get b positions, Array.get c positions ) of
                        ( Just pa, Just pb, Just pc ) ->
                            sum + dot pa (cross pb pc) / 6

                        _ ->
                            sum
                )
                0
                triangles
            )
    , thickness = 0
    }


edgeKey : Int -> Int -> ( Int, Int )
edgeKey a b =
    ( min a b, max a b )


{-| The points (on the unit sphere) and counterclockwise triangles of an
icosphere.
-}
icosphere : Int -> ( Array { x : Float, y : Float, z : Float }, List ( Int, Int, Int ) )
icosphere subdivisions =
    let
        t =
            (1 + sqrt 5) / 2

        start =
            [ ( -1, t, 0 )
            , ( 1, t, 0 )
            , ( -1, -t, 0 )
            , ( 1, -t, 0 )
            , ( 0, -1, t )
            , ( 0, 1, t )
            , ( 0, -1, -t )
            , ( 0, 1, -t )
            , ( t, 0, -1 )
            , ( t, 0, 1 )
            , ( -t, 0, -1 )
            , ( -t, 0, 1 )
            ]
                |> List.map (\( x, y, z ) -> normalize { x = x, y = y, z = z })
                |> Array.fromList

        faces =
            [ ( 0, 11, 5 )
            , ( 0, 5, 1 )
            , ( 0, 1, 7 )
            , ( 0, 7, 10 )
            , ( 0, 10, 11 )
            , ( 1, 5, 9 )
            , ( 5, 11, 4 )
            , ( 11, 10, 2 )
            , ( 10, 7, 6 )
            , ( 7, 1, 8 )
            , ( 3, 9, 4 )
            , ( 3, 4, 2 )
            , ( 3, 2, 6 )
            , ( 3, 6, 8 )
            , ( 3, 8, 9 )
            , ( 4, 9, 5 )
            , ( 2, 4, 11 )
            , ( 6, 2, 10 )
            , ( 8, 6, 7 )
            , ( 9, 8, 1 )
            ]

        subdivide ( points, triangles ) =
            let
                midpoint a b ( currentPoints, cache ) =
                    case Dict.get (edgeKey a b) cache of
                        Just index ->
                            ( index, ( currentPoints, cache ) )

                        Nothing ->
                            let
                                pa =
                                    Maybe.withDefault zero (Array.get a currentPoints)

                                pb =
                                    Maybe.withDefault zero (Array.get b currentPoints)

                                index =
                                    Array.length currentPoints
                            in
                            ( index
                            , ( Array.push (normalize { x = pa.x + pb.x, y = pa.y + pb.y, z = pa.z + pb.z }) currentPoints
                              , Dict.insert (edgeKey a b) index cache
                              )
                            )

                ( newTriangles, ( newPoints, _ ) ) =
                    List.foldl
                        (\( a, b, c ) ( list, state ) ->
                            let
                                ( ab, state1 ) =
                                    midpoint a b state

                                ( bc, state2 ) =
                                    midpoint b c state1

                                ( ca, state3 ) =
                                    midpoint c a state2
                            in
                            ( ( a, ab, ca ) :: ( b, bc, ab ) :: ( c, ca, bc ) :: ( ab, bc, ca ) :: list, state3 )
                        )
                        ( [], ( points, Dict.empty ) )
                        triangles
            in
            ( newPoints, newTriangles )

        repeat n f x =
            if n <= 0 then
                x

            else
                repeat (n - 1) f (f x)
    in
    repeat subdivisions subdivide ( start, faces )


zero : { x : Float, y : Float, z : Float }
zero =
    { x = 0, y = 0, z = 0 }


normalize : { x : Float, y : Float, z : Float } -> { x : Float, y : Float, z : Float }
normalize p =
    let
        size =
            sqrt (p.x * p.x + p.y * p.y + p.z * p.z)
    in
    { x = p.x / size, y = p.y / size, z = p.z / size }


dot : { x : Float, y : Float, z : Float } -> { x : Float, y : Float, z : Float } -> Float
dot a b =
    a.x * b.x + a.y * b.y + a.z * b.z


cross : { x : Float, y : Float, z : Float } -> { x : Float, y : Float, z : Float } -> { x : Float, y : Float, z : Float }
cross a b =
    { x = a.y * b.z - a.z * b.y
    , y = a.z * b.x - a.x * b.z
    , z = a.x * b.y - a.y * b.x
    }


subtract : { x : Float, y : Float, z : Float } -> { x : Float, y : Float, z : Float } -> { x : Float, y : Float, z : Float }
subtract a b =
    { x = a.x - b.x, y = a.y - b.y, z = a.z - b.z }


distance : { x : Float, y : Float, z : Float } -> { x : Float, y : Float, z : Float } -> Float
distance a b =
    sqrt ((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2 + (a.z - b.z) ^ 2)



-- CREATING


{-| The most colliders a frame can have.
-}
maxColliders : Int
maxColliders =
    16


{-| The most triangles around a particle (more are left out of its normal
and volume).
-}
maxIncident : Int
maxIncident =
    8


{-| Steps each frame is simulated in, each with two rounds of constraints.
-}
substeps : Int
substeps =
    16


noIndex : Int
noIndex =
    0xFFFFFFFF


create : Context -> Mass -> BoundingBox3d Meters coordinates -> Shape -> Task WebGPU.Error (SoftBody coordinates)
create (Types.Context context) mass bounds shape =
    let
        device =
            context.device

        count =
            Array.length shape.positions

        triangleCount =
            List.length shape.triangles

        inverseMass =
            toFloat count / max 1.0e-9 (Mass.inKilograms mass)

        f32 =
            Encode.float32 LE

        u32 =
            Encode.unsignedInt32 LE

        encode encoders =
            Encode.encode (Encode.sequence encoders)

        positionBytes =
            encode
                (List.map2
                    (\p pinned ->
                        Encode.sequence
                            [ f32 p.x
                            , f32 p.y
                            , f32 p.z
                            , f32
                                (if pinned then
                                    0

                                 else
                                    inverseMass
                                )
                            ]
                    )
                    (Array.toList shape.positions)
                    (Array.toList shape.pinned)
                )

        neighbourBytes =
            encode
                (List.indexedMap
                    (\slot neighbour ->
                        case neighbour of
                            Just { index, kind } ->
                                let
                                    particle =
                                        slot // shape.maxNeighbours

                                    rest =
                                        Maybe.map2 distance (Array.get particle shape.positions) (Array.get index shape.positions)
                                            |> Maybe.withDefault 0
                                in
                                Encode.sequence [ u32 index, f32 rest, u32 kind, u32 0 ]

                            Nothing ->
                                -- never used, as if torn
                                Encode.sequence [ u32 0, f32 0, u32 0, u32 2 ]
                    )
                    shape.neighbours
                )

        triangleBytes =
            encode (List.concatMap (\( a, b, c ) -> [ u32 a, u32 b, u32 c ]) shape.triangles)

        incident =
            List.foldl
                (\( index, ( a, b, c ) ) array ->
                    List.foldl
                        (\corner current ->
                            Array.set corner (index :: Maybe.withDefault [] (Array.get corner current)) current
                        )
                        array
                        [ a, b, c ]
                )
                (Array.repeat count [])
                (List.indexedMap Tuple.pair shape.triangles)

        incidentBytes =
            encode
                (List.concatMap
                    (\list ->
                        let
                            kept =
                                List.take maxIncident (List.reverse list)
                        in
                        List.map u32 (kept ++ List.repeat (maxIncident - List.length kept) noIndex)
                    )
                    (Array.toList incident)
                )

        uvBytes =
            encode (List.concatMap (\( u, v ) -> [ f32 u, f32 v ]) (Array.toList shape.uvs))

        storage label size usage =
            Buffer.create device { label = "elm-3d-scene soft body " ++ label, size = size, usage = Buffer.Storage :: usage }

        withData label usage bytes =
            Buffer.createWithData device { label = "elm-3d-scene soft body " ++ label, usage = usage } bytes

        area =
            List.foldl
                (\( a, b, c ) sum ->
                    case ( Array.get a shape.positions, Array.get b shape.positions, Array.get c shape.positions ) of
                        ( Just pa, Just pb, Just pc ) ->
                            let
                                n =
                                    cross (subtract pb pa) (subtract pc pa)
                            in
                            sum + 0.5 * sqrt (dot n n)

                        _ ->
                            sum
                )
                0
                shape.triangles

        constants =
            { particles = count
            , triangles = triangleCount
            , maxNeighbours = shape.maxNeighbours
            , restVolume = shape.restVolume
            , thickness = shape.thickness
            , areaPerParticle = area / toFloat (max 1 count)
            , grabRadius =
                let
                    edges =
                        List.filterMap
                            (\( slot, neighbour ) ->
                                case neighbour of
                                    Just { index, kind } ->
                                        if kind == 0 then
                                            Maybe.map2 distance (Array.get (slot // shape.maxNeighbours) shape.positions) (Array.get index shape.positions)

                                        else
                                            Nothing

                                    Nothing ->
                                        Nothing
                            )
                            (List.indexedMap Tuple.pair shape.neighbours)
                in
                1.6 * List.sum edges / toFloat (max 1 (List.length edges))
            }

        ( Quantity sizeX, Quantity sizeY, Quantity sizeZ ) =
            BoundingBox3d.dimensions bounds
    in
    Task.map4
        (\shader ( parameters, positions, positionsB ) ( previous, normals, ( gradients, held ) ) ( state, vertices, indices ) ->
            { shader = shader
            , parameters = parameters
            , positions = positions
            , positionsB = positionsB
            , previous = previous
            , normals = normals
            , gradients = gradients
            , held = held
            , state = state
            , vertices = vertices
            , indices = indices
            }
        )
        (Shader.create device { label = "elm-3d-scene soft body", code = source constants })
        (Task.map3 (\a b c -> ( a, b, c ))
            (storage "parameters" (80 + 64 * maxColliders) [ Buffer.CopyDestination ])
            (withData "positions" [ Buffer.Storage, Buffer.CopyDestination ] positionBytes)
            (storage "positions B" (16 * count) [])
        )
        (Task.map3 (\a b c -> ( a, b, c ))
            (withData "previous positions" [ Buffer.Storage, Buffer.CopyDestination ] positionBytes)
            (storage "normals" (16 * count) [])
            (Task.map2 Tuple.pair (storage "gradients" (16 * count) []) (storage "held" (16 * count) []))
        )
        (Task.map3 (\a b c -> ( a, b, c ))
            (withData "state" [ Buffer.Storage ] (encode (List.repeat 8 (u32 0))))
            (storage "vertices" (56 * count) [ Buffer.Vertex ])
            (storage "indices" (12 * triangleCount) [ Buffer.Index ])
        )
        |> Task.andThen
            (\made ->
                Task.map5
                    (\neighbours ( initialPositions, initialNeighbours ) triangles ( triangleEdges, incidentBuffer ) uvs ->
                        { neighbours = neighbours
                        , initialPositions = initialPositions
                        , initialNeighbours = initialNeighbours
                        , triangles = triangles
                        , triangleEdges = triangleEdges
                        , incident = incidentBuffer
                        , uvs = uvs
                        }
                    )
                    (withData "constraints" [ Buffer.Storage, Buffer.CopyDestination ] neighbourBytes)
                    (Task.map2 Tuple.pair
                        (withData "initial positions" [ Buffer.CopySource ] positionBytes)
                        (withData "initial constraints" [ Buffer.CopySource ] neighbourBytes)
                    )
                    (withData "triangles" [ Buffer.Storage ] triangleBytes)
                    (Task.map2 Tuple.pair
                        (withData "triangle edges" [ Buffer.Storage ] (encode (List.map u32 shape.triangleEdges)))
                        (withData "incident triangles" [ Buffer.Storage ] incidentBytes)
                    )
                    (withData "uvs" [ Buffer.Storage ] uvBytes)
                    |> Task.andThen
                        (\uploaded ->
                            createPasses device made.shader made uploaded
                                |> Task.map
                                    (\passes ->
                                        Types.SoftBody
                                            { device = device
                                            , geometry =
                                                { vertexBuffer = made.vertices
                                                , indexBuffer = Just made.indices
                                                , count = 3 * triangleCount
                                                , topology = Types.TriangleTopology
                                                , morph = Nothing
                                                , skin = Nothing
                                                , colors = Nothing
                                                , extras = Types.noExtras
                                                , indirect = Nothing
                                                }
                                            , bounds =
                                                { centerPoint = Point3d.toMeters (BoundingBox3d.centerPoint bounds)
                                                , halfX = sizeX / 2
                                                , halfY = sizeY / 2
                                                , halfZ = sizeZ / 2
                                                }
                                            , particleCount = count
                                            , triangleCount = triangleCount
                                            , parameters = made.parameters
                                            , maxColliders = maxColliders
                                            , resets =
                                                [ { source = uploaded.initialPositions, destination = made.positions }
                                                , { source = uploaded.initialPositions, destination = made.previous }
                                                , { source = uploaded.initialNeighbours, destination = uploaded.neighbours }
                                                ]
                                            , buffers =
                                                [ made.parameters
                                                , made.positions
                                                , made.positionsB
                                                , made.previous
                                                , made.normals
                                                , made.gradients
                                                , made.held
                                                , made.state
                                                , made.vertices
                                                , made.indices
                                                , uploaded.neighbours
                                                , uploaded.initialPositions
                                                , uploaded.initialNeighbours
                                                , uploaded.triangles
                                                , uploaded.triangleEdges
                                                , uploaded.incident
                                                , uploaded.uvs
                                                ]
                                            , commands = commands constants passes
                                            }
                                    )
                        )
            )


type alias Pass =
    ( ComputePipeline, BindGroup.BindGroup )


type alias Passes =
    { grabStart : Pass
    , grabHold : Pass
    , integrate : Pass
    , solveForward : Pass
    , solveBackward : Pass
    , volumeB : Pass
    , volumeA : Pass
    , tear : Pass
    , surface : Pass
    }


createPasses :
    WebGPU.Device
    -> Shader
    ->
        { a
            | parameters : Buffer
            , positions : Buffer
            , positionsB : Buffer
            , previous : Buffer
            , normals : Buffer
            , gradients : Buffer
            , held : Buffer
            , state : Buffer
            , vertices : Buffer
            , indices : Buffer
        }
    ->
        { b
            | neighbours : Buffer
            , triangles : Buffer
            , triangleEdges : Buffer
            , incident : Buffer
            , uvs : Buffer
        }
    -> Task WebGPU.Error Passes
createPasses device shader made uploaded =
    let
        pipeline entryPoint =
            ComputePipeline.create device
                { label = "elm-3d-scene soft body " ++ entryPoint
                , layout = PipelineLayout.Auto
                , compute = { shader = shader, entryPoint = entryPoint, constants = [] }
                }

        bindGroup entryPoint bindings computePipeline =
            BindGroup.create device
                { label = "elm-3d-scene soft body " ++ entryPoint
                , layout = ComputePipeline.bindGroupLayout 0 computePipeline
                , entries = List.map (\( binding, buffer ) -> { binding = binding, resource = BindGroup.buffer buffer }) bindings
                }
                |> Task.map (Tuple.pair computePipeline)

        pass entryPoint bindings =
            pipeline entryPoint |> Task.andThen (bindGroup entryPoint bindings)

        -- the same pipeline with two bind groups, A to B and B to A
        twoWays entryPoint forward backward =
            pipeline entryPoint
                |> Task.andThen
                    (\computePipeline ->
                        Task.map2 Tuple.pair
                            (bindGroup entryPoint forward computePipeline)
                            (bindGroup entryPoint backward computePipeline)
                    )

        p =
            made.parameters

        s =
            made.state
    in
    Task.map4
        (\( grabStart, grabHold ) ( integrate, ( solveForward, solveBackward ) ) ( volumeB, volumeA ) ( tear, surface ) ->
            { grabStart = grabStart
            , grabHold = grabHold
            , integrate = integrate
            , solveForward = solveForward
            , solveBackward = solveBackward
            , volumeB = volumeB
            , volumeA = volumeA
            , tear = tear
            , surface = surface
            }
        )
        (Task.map2 Tuple.pair
            (pass "grabStart" [ ( 0, p ), ( 1, s ) ])
            (pass "grabHold" [ ( 0, p ), ( 1, s ), ( 2, made.positions ), ( 16, made.held ) ])
        )
        (Task.map2 Tuple.pair
            (pass "integrate" [ ( 0, p ), ( 1, s ), ( 2, made.positions ), ( 5, made.previous ), ( 6, made.normals ), ( 16, made.held ) ])
            (twoWays "solve"
                [ ( 0, p ), ( 1, s ), ( 3, made.positions ), ( 4, made.positionsB ), ( 5, made.previous ), ( 7, uploaded.neighbours ), ( 16, made.held ) ]
                [ ( 0, p ), ( 1, s ), ( 3, made.positionsB ), ( 4, made.positions ), ( 5, made.previous ), ( 7, uploaded.neighbours ), ( 16, made.held ) ]
            )
        )
        (twoWays "preserveVolume"
            [ ( 0, p ), ( 1, s ), ( 2, made.positionsB ), ( 8, uploaded.triangles ), ( 9, uploaded.incident ), ( 10, made.gradients ), ( 16, made.held ) ]
            [ ( 0, p ), ( 1, s ), ( 2, made.positions ), ( 8, uploaded.triangles ), ( 9, uploaded.incident ), ( 10, made.gradients ), ( 16, made.held ) ]
        )
        (Task.map2 Tuple.pair
            (pass "tear" [ ( 7, uploaded.neighbours ), ( 8, uploaded.triangles ), ( 11, uploaded.triangleEdges ), ( 12, made.indices ) ])
            (pass "surface" [ ( 2, made.positions ), ( 6, made.normals ), ( 9, uploaded.incident ), ( 13, made.indices ), ( 14, uploaded.uvs ), ( 15, made.vertices ) ])
        )


{-| A frame: picking the grabbed particle if the grab moved on, then each
step (moving the particles, then two rounds of constraints, positions going
from A to B and back), then the triangles that are left and the vertices.
-}
commands :
    { a | particles : Int, triangles : Int, restVolume : Maybe Float }
    -> Passes
    -> List ComputePass.Command
commands constants passes =
    let
        use ( pipeline, bindGroup ) groups =
            [ ComputePass.setPipeline pipeline
            , ComputePass.setBindGroup 0 bindGroup
            , ComputePass.dispatch { x = groups, y = 1, z = 1 }
            ]

        overParticles =
            (constants.particles + 63) // 64

        overTriangles =
            (constants.triangles + 63) // 64

        volume pass =
            case constants.restVolume of
                Just _ ->
                    use pass 1

                Nothing ->
                    []

        step =
            List.concat
                [ use passes.integrate overParticles
                , use passes.solveForward overParticles
                , volume passes.volumeB
                , use passes.solveBackward overParticles
                , volume passes.volumeA
                ]
    in
    List.concat
        [ use passes.grabStart 1
        , use passes.grabHold overParticles
        , List.concat (List.repeat substeps step)
        , use passes.tear overTriangles
        , use passes.surface overParticles
        ]


{-| Start over: put a soft body back the way it was created, where it started,
at rest, with nothing torn.
-}
restart : SoftBody coordinates -> Task WebGPU.Error ()
restart (Types.SoftBody body) =
    Command.submit body.device
        (List.map
            (\copy ->
                Command.copyBufferToBuffer
                    { source = copy.source
                    , sourceOffset = 0
                    , destination = copy.destination
                    , destinationOffset = 0
                    , size = Buffer.size copy.source
                    }
            )
            body.resets
        )


{-| Free the GPU memory of a soft body. It can't be drawn afterwards.
-}
destroy : SoftBody coordinates -> Task Never ()
destroy (Types.SoftBody body) =
    Task.sequence (List.map Buffer.destroy body.buffers)
        |> Task.map (\_ -> ())



-- SHADERS


source : { particles : Int, triangles : Int, maxNeighbours : Int, restVolume : Maybe Float, thickness : Float, areaPerParticle : Float, grabRadius : Float } -> String
source constants =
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
        [ "const softBodyParticles : u32 = " ++ uint constants.particles ++ ";"
        , "const softBodyTriangles : u32 = " ++ uint constants.triangles ++ ";"
        , "const softBodyMaxNeighbours : u32 = " ++ uint constants.maxNeighbours ++ ";"
        , "const softBodyMaxIncident : u32 = " ++ uint maxIncident ++ ";"
        , "const softBodyRestVolume : f32 = " ++ float (Maybe.withDefault 0 constants.restVolume) ++ ";"
        , "const softBodyThickness : f32 = " ++ float constants.thickness ++ ";"
        , "const softBodyAreaPerParticle : f32 = " ++ float constants.areaPerParticle ++ ";"
        , "const softBodyGrabRadius : f32 = " ++ float constants.grabRadius ++ ";"
        , shaderSource
        ]


shaderSource : String
shaderSource =
    """
const softBodyNone : u32 = 0xffffffffu;
const softBodyFriction : f32 = 0.5;
// the fraction of its speed a particle keeps each second, besides air
const softBodyDamping : f32 = 0.6;

struct SoftBodyCollider {
  // w: 0 sphere, 1 block, 2 half space
  origin : vec4f,
  // sphere: radius in w; block: axes with half sizes in w; half space: normal
  x : vec4f,
  y : vec4f,
  z : vec4f,
}

struct SoftBodyParameters {
  gravity : vec3f,
  stepTime : f32,
  wind : vec3f,
  air : f32,
  grabTo : vec3f,
  grabbing : u32,
  grabFrom : vec3f,
  stretching : f32,
  bending : f32,
  pressure : f32,
  // constraints longer than their rest length times this tear (0: never)
  tearAt : f32,
  colliderCount : u32,
  colliders : array<SoftBodyCollider>,
}

struct SoftBodyConstraint {
  other : u32,
  rest : f32,
  // 0 stretching, 1 shearing, 2 bending
  kind : u32,
  // 1 torn, 2 not there
  broken : u32,
}

@group(0) @binding(0) var<storage, read> parameters : SoftBodyParameters;
// whether there's a grab, unused, where it started (bits of 3 floats), and
// whether it started this frame
@group(0) @binding(1) var<storage, read_write> state : array<atomic<u32>, 8>;
// xyz, and the inverse mass in w (0 for pinned particles)
@group(0) @binding(2) var<storage, read_write> positions : array<vec4f>;
@group(0) @binding(3) var<storage, read> positionsIn : array<vec4f>;
@group(0) @binding(4) var<storage, read_write> positionsOut : array<vec4f>;
@group(0) @binding(5) var<storage, read_write> previous : array<vec4f>;
@group(0) @binding(6) var<storage, read_write> normals : array<vec4f>;
@group(0) @binding(7) var<storage, read_write> constraints : array<SoftBodyConstraint>;
@group(0) @binding(8) var<storage, read> triangles : array<u32>;
@group(0) @binding(9) var<storage, read> incident : array<u32>;
@group(0) @binding(10) var<storage, read_write> gradients : array<vec4f>;
@group(0) @binding(11) var<storage, read> triangleEdges : array<u32>;
@group(0) @binding(12) var<storage, read_write> indicesOut : array<u32>;
@group(0) @binding(13) var<storage, read> indices : array<u32>;
@group(0) @binding(14) var<storage, read> uvs : array<vec2f>;
@group(0) @binding(15) var<storage, read_write> vertices : array<f32>;
// where each particle is relative to the grab, and in w whether it's held
@group(0) @binding(16) var<storage, read_write> held : array<vec4f>;

fn isHeld(i : u32) -> bool {
  return atomicLoad(&state[0]) != 0u && held[i].w > 0.0;
}

// GRABBING

@compute @workgroup_size(1)
fn grabStart() {
  if (parameters.grabbing == 0u) {
    atomicStore(&state[0], 0u);
    atomicStore(&state[5], 0u);
    return;
  }
  let start = bitcast<vec3u>(parameters.grabFrom);
  let same = atomicLoad(&state[0]) != 0u
    && atomicLoad(&state[2]) == start.x
    && atomicLoad(&state[3]) == start.y
    && atomicLoad(&state[4]) == start.z;
  atomicStore(&state[0], 1u);
  atomicStore(&state[5], select(1u, 0u, same));
  atomicStore(&state[2], start.x);
  atomicStore(&state[3], start.y);
  atomicStore(&state[4], start.z);
}

// A new grab holds the particles around where it starts, as they are.
@compute @workgroup_size(64)
fn grabHold(@builtin(global_invocation_id) id : vec3u) {
  if (id.x >= softBodyParticles || atomicLoad(&state[5]) == 0u) {
    return;
  }
  let offset = positions[id.x].xyz - parameters.grabFrom;
  held[id.x] = vec4f(offset, select(0.0, 1.0, length(offset) < softBodyGrabRadius));
}

// STEPPING

@compute @workgroup_size(64)
fn integrate(@builtin(global_invocation_id) id : vec3u) {
  let i = id.x;
  if (i >= softBodyParticles) {
    return;
  }
  let p = positions[i];
  if (isHeld(i)) {
    let goal = parameters.grabTo + held[i].xyz;
    positions[i] = vec4f(goal, p.w);
    previous[i] = vec4f(goal, 0.0);
    return;
  }
  if (p.w == 0.0) {
    previous[i] = p;
    return;
  }
  let dt = parameters.stepTime;
  var velocity = (p.xyz - previous[i].xyz) / dt * pow(softBodyDamping, dt);
  // the air pushes on the surface where it moves through it
  let normal = normals[i].xyz;
  let relative = parameters.wind - velocity;
  // (drag: ½ × air density × area × speed², with a drag coefficient of 1,
  // is a force; the inverse mass makes it an acceleration)
  // Cloth is pushed on whichever side the air comes from; a closed surface
  // only where the air runs into it.
  var along = dot(relative, normal);
  if (softBodyRestVolume > 0.0) {
    along = min(along, 0.0);
  }
  let acceleration = parameters.gravity + 0.5 * parameters.air * softBodyAreaPerParticle * p.w * abs(along) * along * normal;
  velocity += acceleration * dt;
  previous[i] = vec4f(p.xyz, 0.0);
  positions[i] = vec4f(p.xyz + velocity * dt, p.w);
}

fn collide(start : vec3f, before : vec3f) -> vec3f {
  var position = start;
  for (var c = 0u; c < parameters.colliderCount; c++) {
    let collider = parameters.colliders[c];
    let kind = u32(collider.origin.w + 0.5);
    var normal = vec3f(0.0);
    var hit = false;
    if (kind == 0u) {
      let offset = position - collider.origin.xyz;
      let radius = collider.x.w + softBodyThickness;
      let size = length(offset);
      if (size < radius && size > 0.0) {
        normal = offset / size;
        position = collider.origin.xyz + normal * radius;
        hit = true;
      }
    } else if (kind == 1u) {
      let offset = position - collider.origin.xyz;
      let local = vec3f(dot(offset, collider.x.xyz), dot(offset, collider.y.xyz), dot(offset, collider.z.xyz));
      let depth = vec3f(collider.x.w, collider.y.w, collider.z.w) + softBodyThickness - abs(local);
      if (all(depth > vec3f(0.0))) {
        // out through the nearest face
        if (depth.x <= depth.y && depth.x <= depth.z) {
          normal = collider.x.xyz * sign(local.x);
          position += normal * depth.x;
        } else if (depth.y <= depth.z) {
          normal = collider.y.xyz * sign(local.y);
          position += normal * depth.y;
        } else {
          normal = collider.z.xyz * sign(local.z);
          position += normal * depth.z;
        }
        hit = true;
      }
    } else {
      normal = collider.x.xyz;
      let height = dot(position - collider.origin.xyz, normal) - softBodyThickness;
      if (height < 0.0) {
        position -= normal * height;
        hit = true;
      }
    }
    if (hit) {
      let moved = position - before;
      position -= (moved - dot(moved, normal) * normal) * softBodyFriction;
    }
  }
  return position;
}

// Each particle moves by the average of what its constraints ask of it, a
// little more (over-relaxed Jacobi iterations).
@compute @workgroup_size(64)
fn solve(@builtin(global_invocation_id) id : vec3u) {
  let i = id.x;
  if (i >= softBodyParticles) {
    return;
  }
  let p = positionsIn[i];
  // pinned and held particles stay where they are, but their constraints can
  // still tear
  let fixed = p.w == 0.0 || isHeld(i);
  var correction = vec3f(0.0);
  var count = 0.0;
  for (var k = 0u; k < softBodyMaxNeighbours; k++) {
    let slot = i * softBodyMaxNeighbours + k;
    let constraint = constraints[slot];
    if (constraint.broken != 0u) {
      continue;
    }
    let q = positionsIn[constraint.other];
    let otherWeight = select(q.w, 0.0, isHeld(constraint.other));
    let offset = p.xyz - q.xyz;
    let size = length(offset);
    if (size < 1e-9) {
      continue;
    }
    // both particles see the same length, so they tear it together
    if (parameters.tearAt > 0.0 && size > constraint.rest * parameters.tearAt) {
      constraints[slot].broken = 1u;
      continue;
    }
    if (fixed) {
      continue;
    }
    let stiffness = select(parameters.stretching, parameters.bending, constraint.kind == 2u);
    correction -= stiffness * p.w / (p.w + otherWeight) * (size - constraint.rest) * offset / size;
    count += 1.0;
  }
  if (fixed) {
    positionsOut[i] = p;
    return;
  }
  let moved = p.xyz + correction * (1.5 / max(count, 1.0));
  positionsOut[i] = vec4f(collide(moved, previous[i].xyz), p.w);
}

var<workgroup> softBodySums : array<f32, 256>;

fn softBodySum(t : u32, value : f32) -> f32 {
  softBodySums[t] = value;
  workgroupBarrier();
  for (var stride = 128u; stride > 0u; stride = stride / 2u) {
    if (t < stride) {
      softBodySums[t] += softBodySums[t + stride];
    }
    workgroupBarrier();
  }
  let total = softBodySums[0];
  workgroupBarrier();
  return total;
}

// One workgroup moves every particle along the gradient of the volume, so
// that the volume is the rest volume times the pressure.
@compute @workgroup_size(256)
fn preserveVolume(@builtin(local_invocation_index) t : u32) {
  var partial = 0.0;
  for (var triangle = t; triangle < softBodyTriangles; triangle += 256u) {
    let a = positions[triangles[3u * triangle]].xyz;
    let b = positions[triangles[3u * triangle + 1u]].xyz;
    let c = positions[triangles[3u * triangle + 2u]].xyz;
    partial += dot(a, cross(b, c));
  }
  let volume = softBodySum(t, partial) / 6.0;
  partial = 0.0;
  for (var i = t; i < softBodyParticles; i += 256u) {
    var gradient = vec3f(0.0);
    for (var k = 0u; k < softBodyMaxIncident; k++) {
      let triangle = incident[i * softBodyMaxIncident + k];
      if (triangle == softBodyNone) {
        break;
      }
      let a = triangles[3u * triangle];
      let b = triangles[3u * triangle + 1u];
      let c = triangles[3u * triangle + 2u];
      let pa = positions[a].xyz;
      let pb = positions[b].xyz;
      let pc = positions[c].xyz;
      if (i == a) {
        gradient += cross(pb, pc);
      } else if (i == b) {
        gradient += cross(pc, pa);
      } else {
        gradient += cross(pa, pb);
      }
    }
    gradient /= 6.0;
    let weight = select(positions[i].w, 0.0, isHeld(i));
    gradients[i] = vec4f(gradient, weight);
    partial += weight * dot(gradient, gradient);
  }
  let total = softBodySum(t, partial);
  if (total <= 0.0) {
    return;
  }
  let lambda = -(volume - parameters.pressure * softBodyRestVolume) / total;
  for (var i = t; i < softBodyParticles; i += 256u) {
    let gradient = gradients[i];
    positions[i] += vec4f(gradient.xyz * (gradient.w * lambda), 0.0);
  }
}

// DRAWING

// Triangles across a torn constraint collapse to a point.
@compute @workgroup_size(64)
fn tear(@builtin(global_invocation_id) id : vec3u) {
  let triangle = id.x;
  if (triangle >= softBodyTriangles) {
    return;
  }
  let base = 3u * triangle;
  let torn = constraints[triangleEdges[base]].broken != 0u
    || constraints[triangleEdges[base + 1u]].broken != 0u
    || constraints[triangleEdges[base + 2u]].broken != 0u;
  let a = triangles[base];
  indicesOut[base] = a;
  indicesOut[base + 1u] = select(triangles[base + 1u], a, torn);
  indicesOut[base + 2u] = select(triangles[base + 2u], a, torn);
}

// Normals and tangents from the triangles around each particle that are
// still there, and the vertices in the shared layout (see
// `Mesh.encodeVertex`).
@compute @workgroup_size(64)
fn surface(@builtin(global_invocation_id) id : vec3u) {
  let i = id.x;
  if (i >= softBodyParticles) {
    return;
  }
  let position = positions[i].xyz;
  var normal = vec3f(0.0);
  var tangent = vec3f(0.0);
  for (var k = 0u; k < softBodyMaxIncident; k++) {
    let triangle = incident[i * softBodyMaxIncident + k];
    if (triangle == softBodyNone) {
      break;
    }
    let a = indices[3u * triangle];
    let b = indices[3u * triangle + 1u];
    let c = indices[3u * triangle + 2u];
    if (a == b) {
      continue;
    }
    let pa = positions[a].xyz;
    let edge1 = positions[b].xyz - pa;
    let edge2 = positions[c].xyz - pa;
    let faceNormal = cross(edge1, edge2);
    normal += faceNormal;
    let uv1 = uvs[b] - uvs[a];
    let uv2 = uvs[c] - uvs[a];
    let determinant = uv1.x * uv2.y - uv1.y * uv2.x;
    if (abs(determinant) > 1e-12) {
      tangent += (edge1 * uv2.y - edge2 * uv1.y) * (length(faceNormal) / determinant);
    }
  }
  let size = length(normal);
  normal = select(vec3f(0.0, 0.0, 1.0), normal / size, size > 1e-12);
  tangent = tangent - normal * dot(normal, tangent);
  if (length(tangent) < 1e-12) {
    tangent = cross(select(vec3f(1.0, 0.0, 0.0), vec3f(0.0, 1.0, 0.0), abs(normal.x) > 0.9), normal);
  }
  tangent = normalize(tangent);
  normals[i] = vec4f(normal, 0.0);
  let uv = uvs[i];
  let base = 14u * i;
  vertices[base] = position.x;
  vertices[base + 1u] = position.y;
  vertices[base + 2u] = position.z;
  vertices[base + 3u] = normal.x;
  vertices[base + 4u] = normal.y;
  vertices[base + 5u] = normal.z;
  vertices[base + 6u] = uv.x;
  vertices[base + 7u] = uv.y;
  vertices[base + 8u] = tangent.x;
  vertices[base + 9u] = tangent.y;
  vertices[base + 10u] = tangent.z;
  vertices[base + 11u] = 1.0;
  vertices[base + 12u] = 0.0;
  vertices[base + 13u] = 0.0;
}
"""
