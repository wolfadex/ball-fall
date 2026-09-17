module Scene3d.Voxels exposing
    ( Voxels, empty, fromFunction, set, get, dimensions
    , Block, block, seeThroughBlock
    , mesh
    )

{-| Worlds made of blocks, like a Minecraft landscape or a voxel diorama: a
grid of cells that are either empty or hold a [`Block`](#Block), turned into a
regular [textured mesh](Scene3d-Mesh#Textured) that you upload with
[`Mesh.upload`](Scene3d-Mesh#upload) and draw with [`Scene3d.mesh`](Scene3d#mesh)
(and its shadow with [`Mesh.shadow`](Scene3d-Mesh#shadow)).

Every block type takes its textures from tiles of one texture atlas, so the
whole world is a single mesh with a single material:

    grass =
        Voxels.block { top = 0, sides = 1, bottom = 2 }

    world =
        Voxels.fromFunction { width = 16, depth = 16, height = 8 }
            (\x y z ->
                if z == 0 then
                    Just grass

                else
                    Nothing
            )

    worldMesh =
        Voxels.mesh
            { blockSize = Length.meters 1
            , atlas = { columns = 4, rows = 4, margin = 0.25 }
            }
            world

Only the faces between a block and an empty cell (or a see-through block) are
part of the mesh, and corners where blocks meet are darkened by ambient
occlusion, so that the edges of the blocks stand out.

@docs Voxels, empty, fromFunction, set, get, dimensions

@docs Block, block, seeThroughBlock

@docs mesh

-}

import Array exposing (Array)
import BoundingBox3d
import Bytes exposing (Endianness(..))
import Bytes.Encode as Encode
import Length exposing (Length)
import Point3d exposing (Point3d)
import Quantity exposing (Unitless)
import Scene3d.Mesh as Mesh
import Scene3d.Types as Types
import TriangularMesh
import Vector3d exposing (Vector3d)


{-| A grid of `width` × `depth` × `height` cells (along the X, Y and Z axes),
each empty or holding a block. Cell (0, 0, 0) is the block between the origin
and (`blockSize`, `blockSize`, `blockSize`).
-}
type Voxels coordinates
    = Voxels
        { width : Int
        , depth : Int
        , height : Int
        , blocks : Array (Maybe Block)
        }


{-| A type of block: which tiles of the texture atlas its faces use. Blocks are
equal (`==`) if they use the same tiles in the same way.
-}
type Block
    = Block
        { top : Int
        , sides : Int
        , bottom : Int
        , seeThrough : Bool
        }


{-| A solid block with the given tiles of the texture atlas (numbered from 0
in the top left corner, left to right and then top to bottom) on its top face,
its four side faces and its bottom face. Side faces have the top of their tile
facing up.
-}
block : { top : Int, sides : Int, bottom : Int } -> Block
block tiles =
    Block { top = tiles.top, sides = tiles.sides, bottom = tiles.bottom, seeThrough = False }


{-| A block that you can see through in places, like leaves or glass (use a
material with an [alpha cutoff](Scene3d-Material#withAlphaCutoff) for the
see-through parts of its tiles): the faces of blocks next to it are kept, and
faces between two blocks of the same see-through type are left out.
-}
seeThroughBlock : { top : Int, sides : Int, bottom : Int } -> Block
seeThroughBlock tiles =
    Block { top = tiles.top, sides = tiles.sides, bottom = tiles.bottom, seeThrough = True }


{-| A grid of empty cells.
-}
empty : { width : Int, depth : Int, height : Int } -> Voxels coordinates
empty size =
    fromFunction size (\_ _ _ -> Nothing)


{-| A grid with the block (if any) in each cell given by a function of the
cell's X, Y and Z index.
-}
fromFunction : { width : Int, depth : Int, height : Int } -> (Int -> Int -> Int -> Maybe Block) -> Voxels coordinates
fromFunction size blockAt =
    let
        width =
            max 0 size.width

        depth =
            max 0 size.depth

        height =
            max 0 size.height
    in
    Voxels
        { width = width
        , depth = depth
        , height = height
        , blocks =
            Array.initialize (width * depth * height)
                (\index ->
                    blockAt (modBy width index) (modBy depth (index // width)) (index // (width * depth))
                )
        }


{-| Put a block into a cell (or empty it, with `Nothing`). Cells outside the
grid are ignored.
-}
set : Int -> Int -> Int -> Maybe Block -> Voxels coordinates -> Voxels coordinates
set x y z maybeBlock (Voxels voxels) =
    if inside voxels x y z then
        Voxels { voxels | blocks = Array.set (x + voxels.width * (y + voxels.depth * z)) maybeBlock voxels.blocks }

    else
        Voxels voxels


{-| The block in a cell, if any (`Nothing` outside the grid).
-}
get : Int -> Int -> Int -> Voxels coordinates -> Maybe Block
get x y z (Voxels voxels) =
    blockIn voxels x y z


{-| The number of cells along X, Y and Z.
-}
dimensions : Voxels coordinates -> { width : Int, depth : Int, height : Int }
dimensions (Voxels voxels) =
    { width = voxels.width, depth = voxels.depth, height = voxels.height }


inside : { a | width : Int, depth : Int, height : Int } -> Int -> Int -> Int -> Bool
inside voxels x y z =
    x >= 0 && y >= 0 && z >= 0 && x < voxels.width && y < voxels.depth && z < voxels.height


blockIn : { a | width : Int, depth : Int, height : Int, blocks : Array (Maybe Block) } -> Int -> Int -> Int -> Maybe Block
blockIn voxels x y z =
    if inside voxels x y z then
        Array.get (x + voxels.width * (y + voxels.depth * z)) voxels.blocks
            |> Maybe.withDefault Nothing

    else
        Nothing



-- MESHING


type alias Ivec =
    { x : Int, y : Int, z : Int }


{-| One of the six directions a face can face: its normal, and the directions
of its texture's u and v axes (with u × v = normal, so that its corners in
the order (-u, -v), (+u, -v), (+u, +v), (-u, +v) are counterclockwise seen
from outside).
-}
type alias Direction =
    { normal : Ivec, u : Ivec, v : Ivec, tile : { top : Int, sides : Int, bottom : Int, seeThrough : Bool } -> Int }


directions : List Direction
directions =
    [ { normal = Ivec 0 0 1, u = Ivec 1 0 0, v = Ivec 0 1 0, tile = .top }
    , { normal = Ivec 0 0 -1, u = Ivec 1 0 0, v = Ivec 0 -1 0, tile = .bottom }
    , { normal = Ivec 1 0 0, u = Ivec 0 1 0, v = Ivec 0 0 1, tile = .sides }
    , { normal = Ivec -1 0 0, u = Ivec 0 -1 0, v = Ivec 0 0 1, tile = .sides }
    , { normal = Ivec 0 1 0, u = Ivec -1 0 0, v = Ivec 0 0 1, tile = .sides }
    , { normal = Ivec 0 -1 0, u = Ivec 1 0 0, v = Ivec 0 0 1, tile = .sides }
    ]


type alias Vertex coordinates =
    { position : Point3d Length.Meters coordinates
    , normal : Vector3d Unitless coordinates
    , uv : ( Float, Float )
    }


type alias Accumulated coordinates =
    { vertices : List (Vertex coordinates)
    , encoded : List Encode.Encoder
    , faces : List ( Int, Int, Int )
    , count : Int
    }


{-| The mesh of a voxel world: every face of a block that isn't hidden by a
neighbouring block, `blockSize` on a side, textured with the block's tiles of
a texture atlas that has `columns` × `rows` cells. `margin` is how much of each
cell, on each side, is a border around the tile itself (0.25 for 16 pixel tiles
in 32 pixel cells), which should repeat the tile's edge pixels so that texture
filtering and mipmaps don't blend neighbouring tiles together.

Where blocks meet, the faces are darkened by ambient occlusion (only the
ambient light, like the sky's [soft lighting](Scene3d-Light#soft), not direct
light). [`Mesh.Encode`](Scene3d-Mesh-Encode) doesn't keep the ambient
occlusion.

-}
mesh : { blockSize : Length, atlas : { columns : Int, rows : Int, margin : Float } } -> Voxels coordinates -> Mesh.Textured coordinates
mesh { blockSize, atlas } (Voxels voxels) =
    let
        size =
            Length.inMeters blockSize

        columns =
            max 1 atlas.columns

        rows =
            max 1 atlas.rows

        margin =
            clamp 0 0.49 atlas.margin

        occupied x y z =
            blockIn voxels x y z /= Nothing

        -- whether the face of `this` towards the cell with `neighbour` shows
        hasFace this neighbour =
            case neighbour of
                Nothing ->
                    True

                Just (Block other) ->
                    other.seeThrough && Block other /= this

        atlasUv tile ( s, t ) =
            let
                column =
                    toFloat (modBy columns tile)

                row =
                    toFloat (modBy rows (tile // columns))
            in
            ( (column + margin + (1 - 2 * margin) * s) / toFloat columns
            , 1 - (row + margin + (1 - 2 * margin) * (1 - t)) / toFloat rows
            )

        addFace x y z (Block tiles) direction acc =
            let
                n =
                    direction.normal

                u =
                    direction.u

                v =
                    direction.v

                -- the cell in front of the face
                fx =
                    x + n.x

                fy =
                    y + n.y

                fz =
                    z + n.z

                corner ( su, sv ) =
                    let
                        side1 =
                            occupied (fx + su * u.x) (fy + su * u.y) (fz + su * u.z)

                        side2 =
                            occupied (fx + sv * v.x) (fy + sv * v.y) (fz + sv * v.z)

                        diagonal =
                            occupied (fx + su * u.x + sv * v.x) (fy + su * u.y + sv * v.y) (fz + su * u.z + sv * v.z)

                        level =
                            if side1 && side2 then
                                0

                            else
                                3 - count side1 - count side2 - count diagonal

                        half value =
                            0.5 * toFloat value

                        px =
                            (toFloat x + 0.5 + half n.x + half (su * u.x + sv * v.x)) * size

                        py =
                            (toFloat y + 0.5 + half n.y + half (su * u.y + sv * v.y)) * size

                        pz =
                            (toFloat z + 0.5 + half n.z + half (su * u.z + sv * v.z)) * size

                        uv =
                            atlasUv (direction.tile tiles) ( toFloat (su + 1) / 2, toFloat (sv + 1) / 2 )
                    in
                    { level = level
                    , vertex =
                        { position = Point3d.meters px py pz
                        , normal = Vector3d.unitless (toFloat n.x) (toFloat n.y) (toFloat n.z)
                        , uv = uv
                        }
                    , encoded = encodeVertex px py pz n u uv (occlusion level)
                    }

                c0 =
                    corner ( -1, -1 )

                c1 =
                    corner ( 1, -1 )

                c2 =
                    corner ( 1, 1 )

                c3 =
                    corner ( -1, 1 )

                i =
                    acc.count

                -- split the quad along the diagonal whose ends are more alike,
                -- so that the occlusion is interpolated without streaks
                faces =
                    if c0.level + c2.level < c1.level + c3.level then
                        ( i + 1, i + 2, i + 3 ) :: ( i + 1, i + 3, i ) :: acc.faces

                    else
                        ( i, i + 1, i + 2 ) :: ( i, i + 2, i + 3 ) :: acc.faces
            in
            { vertices = c3.vertex :: c2.vertex :: c1.vertex :: c0.vertex :: acc.vertices
            , encoded = c3.encoded :: c2.encoded :: c1.encoded :: c0.encoded :: acc.encoded
            , faces = faces
            , count = i + 4
            }

        addCell index acc =
            let
                x =
                    modBy voxels.width index

                y =
                    modBy voxels.depth (index // voxels.width)

                z =
                    index // (voxels.width * voxels.depth)
            in
            case blockIn voxels x y z of
                Nothing ->
                    acc

                Just this ->
                    List.foldl
                        (\direction faceAcc ->
                            if hasFace this (blockIn voxels (x + direction.normal.x) (y + direction.normal.y) (z + direction.normal.z)) then
                                addFace x y z this direction faceAcc

                            else
                                faceAcc
                        )
                        acc
                        directions

        result =
            if voxels.width == 0 then
                { vertices = [], encoded = [], faces = [], count = 0 }

            else
                List.foldl addCell
                    { vertices = [], encoded = [], faces = [], count = 0 }
                    (List.range 0 (Array.length voxels.blocks - 1))
    in
    case BoundingBox3d.hullN (List.map .position result.vertices) of
        Nothing ->
            Types.EmptyMesh

        Just bounds ->
            let
                faces =
                    List.reverse result.faces
            in
            Types.MeshWithNormalsAndUvs bounds
                (TriangularMesh.indexed (Array.fromList (List.reverse result.vertices)) faces)
                (Types.NotUploaded
                    { vertices = Encode.encode (Encode.sequence (List.reverse result.encoded))
                    , indices = Just (encodeIndices faces)
                    , count = 3 * List.length faces
                    , topology = Types.TriangleTopology
                    , morph = Nothing
                    , skin = Nothing
                    , colors = Nothing
                    , extras = noExtrasWithOcclusion
                    }
                )
                Types.KeepBackFaces


noExtrasWithOcclusion : Types.MeshExtras
noExtrasWithOcclusion =
    let
        extras =
            Types.noExtras
    in
    { extras | occlusionInSecondUvs = True }


count : Bool -> Int
count value =
    if value then
        1

    else
        0


{-| How much ambient light reaches a corner with the given number (0 to 3) of
the cells around it free.
-}
occlusion : Int -> Float
occlusion level =
    case level of
        0 ->
            0.35

        1 ->
            0.55

        2 ->
            0.78

        _ ->
            1


{-| A vertex in the shared vertex layout (see `Mesh.encodeVertex`), with the
ambient occlusion as the first of the second texture coordinates.
-}
encodeVertex : Float -> Float -> Float -> Ivec -> Ivec -> ( Float, Float ) -> Float -> Encode.Encoder
encodeVertex px py pz n u ( s, t ) ambientOcclusion =
    Encode.sequence
        (List.map (Encode.float32 LE)
            [ px
            , py
            , pz
            , toFloat n.x
            , toFloat n.y
            , toFloat n.z
            , s
            , t
            , toFloat u.x
            , toFloat u.y
            , toFloat u.z
            , 1
            , ambientOcclusion
            , 0
            ]
        )


encodeIndices : List ( Int, Int, Int ) -> Bytes.Bytes
encodeIndices faces =
    faces
        |> List.concatMap (\( a, b, c ) -> [ Encode.unsignedInt32 LE a, Encode.unsignedInt32 LE b, Encode.unsignedInt32 LE c ])
        |> Encode.sequence
        |> Encode.encode
