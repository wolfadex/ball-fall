module Scene3d.Mesh exposing
    ( Mesh
    , Plain, Uniform, Unlit, Textured, Bumpy
    , points, lineSegments, polyline, triangles, facets
    , indexedTriangles, indexedFacets, indexedFaces
    , texturedTriangles, texturedFacets, texturedFaces
    , bumpyFaces, bumpyFacesWithSecondUvs
    , Shadow, shadow
    , cullBackFaces
    , MorphDelta, withMorphTargets
    , withVertexColors
    , JointWeights, withSkin
    , upload, isUploaded, uploadShadow, destroy, destroyShadow
    )

{-| This module lets you create object shapes which you can later render with
[`Scene3d.mesh`](Scene3d#mesh) by applying a desired [material](Scene3d-Material).

Creating a mesh only computes its vertex data. Before it can be drawn it has to
be copied to the GPU with [`upload`](#upload), which is a `Task`:

    init : ( Model, Cmd Msg )
    init =
        ( Loading
        , Scene3d.init
            |> Task.andThen
                (\context ->
                    Mesh.upload context myMesh
                        |> Task.map (\uploaded -> { context = context, mesh = uploaded })
                )
            |> Task.attempt Loaded
        )

A mesh that has not been uploaded is drawn as nothing. Meshes should be created and uploaded once, stored in your
model and reused from frame to frame; materials and transformations can still
change every frame. (The built-in shapes like [`Scene3d.sphere`](Scene3d#sphere)
are uploaded by [`Scene3d.init`](Scene3d#init), so they need no upload at all.)

@docs Mesh


## Type aliases

@docs Plain, Uniform, Unlit, Textured, Bumpy


# Constructors

@docs points, lineSegments, polyline, triangles, facets


## Indexed meshes

@docs indexedTriangles, indexedFacets, indexedFaces


## Textured meshes

@docs texturedTriangles, texturedFacets, texturedFaces


## Bumpy meshes

@docs bumpyFaces, bumpyFacesWithSecondUvs


# Shadows

@docs Shadow, shadow


# Optimizations

@docs cullBackFaces


# Morph targets

@docs MorphDelta, withMorphTargets


# Vertex colors

@docs withVertexColors


# Skinning

@docs JointWeights, withSkin


# Uploading

@docs upload, isUploaded, uploadShadow, destroy, destroyShadow

-}

import Array
import BoundingBox3d exposing (BoundingBox3d)
import Bytes exposing (Endianness(..))
import Bytes.Encode as Encode
import Color exposing (Color)
import Dict exposing (Dict)
import Length exposing (Meters)
import LineSegment3d exposing (LineSegment3d)
import Pixels exposing (Pixels)
import Point3d exposing (Point3d)
import Polyline3d exposing (Polyline3d)
import Quantity exposing (Quantity(..), Unitless)
import Scene3d.Context exposing (Context)
import Scene3d.Types as Types
    exposing
        ( BackFaceSetting(..)
        , MeshBuffers(..)
        , MeshData
        , Topology(..)
        )
import Task exposing (Task)
import Triangle3d exposing (Triangle3d)
import TriangularMesh exposing (TriangularMesh)
import Vector3d exposing (Vector3d)
import WebGPU
import WebGPU.Buffer as Buffer


{-| A `Mesh` defines the shape of an object. It consists of a number of
_vertices_ (points that may have additional associated data like normal vectors
and texture coordinates) joined together into triangles or line segments.

The two type parameters of the `Mesh` type define what coordinate system a mesh
is defined in, and what attributes (in addition to position) are present on each
vertex. For example, a

    Mesh WorldCoordinates { normals = () }

refers to a mesh defined in `WorldCoordinates` (a type you would typically
define yourself) that has position and normal vector defined at each vertex.

-}
type alias Mesh coordinates attributes =
    Types.Mesh coordinates attributes


{-| A mesh containing vertex positions only.
-}
type alias Plain coordinates =
    Mesh coordinates {}


{-| A mesh with normal vectors at each vertex but no UV (texture) coordinates,
meaning that surface appearance will be uniform across the mesh.
-}
type alias Uniform coordinates =
    Mesh coordinates { normals : () }


{-| A mesh with UV coordinates at each vertex but no normal vectors (normal
vectors are required for any kind of lighting calculation).
-}
type alias Unlit coordinates =
    Mesh coordinates { uvs : () }


{-| A mesh with both normal vectors and UV coordinates at each vertex, allowing
for general-purpose texturing of lit objects.
-}
type alias Textured coordinates =
    Mesh coordinates { normals : (), uvs : () }


{-| A mesh with normal vectors, UV coordinates and tangent vectors at each
vertex, allowing for full texturing including normal maps.
-}
type alias Bumpy coordinates =
    Mesh coordinates { normals : (), uvs : (), tangents : () }



-- VERTEX ENCODING


type alias Xyz =
    { x : Float, y : Float, z : Float }


zero : Xyz
zero =
    { x = 0, y = 0, z = 0 }


{-| One vertex in the shared 56 byte layout: position, normal, uv, tangent
(with the bitangent sign in `w`), and the second set of texture coordinates
(the same as the first for meshes that only have one).
-}
encodeVertex : Xyz -> Xyz -> ( Float, Float ) -> Xyz -> Float -> Encode.Encoder
encodeVertex position normal uv tangent bitangentSign =
    encodeVertexWithSecondUv position normal uv uv tangent bitangentSign


encodeVertexWithSecondUv : Xyz -> Xyz -> ( Float, Float ) -> ( Float, Float ) -> Xyz -> Float -> Encode.Encoder
encodeVertexWithSecondUv position normal ( u, v ) ( u1, v1 ) tangent bitangentSign =
    Encode.sequence
        [ f32 position.x
        , f32 position.y
        , f32 position.z
        , f32 normal.x
        , f32 normal.y
        , f32 normal.z
        , f32 u
        , f32 v
        , f32 tangent.x
        , f32 tangent.y
        , f32 tangent.z
        , f32 bitangentSign
        , f32 u1
        , f32 v1
        ]


f32 : Float -> Encode.Encoder
f32 value =
    Encode.float32 LE value


encodeIndices : List ( Int, Int, Int ) -> Bytes.Bytes
encodeIndices faces =
    faces
        |> List.concatMap (\( a, b, c ) -> [ Encode.unsignedInt32 LE a, Encode.unsignedInt32 LE b, Encode.unsignedInt32 LE c ])
        |> Encode.sequence
        |> Encode.encode


plainVertex : Point3d Meters coordinates -> Encode.Encoder
plainVertex point =
    encodeVertex (Point3d.toMeters point) zero ( 0, 0 ) zero 0


facetVertices : Triangle3d Meters coordinates -> List Encode.Encoder
facetVertices triangle =
    let
        ( p1, p2, p3 ) =
            Triangle3d.vertices triangle

        normal =
            Vector3d.toUnitless (triangleNormal p1 p2 p3)

        vertex point =
            encodeVertex (Point3d.toMeters point) normal ( 0, 0 ) zero 0
    in
    [ vertex p1, vertex p2, vertex p3 ]


nonIndexed : Topology -> List Encode.Encoder -> MeshBuffers
nonIndexed topology vertices =
    NotUploaded
        { vertices = Encode.encode (Encode.sequence vertices)
        , indices = Nothing
        , count = List.length vertices
        , topology = topology
        , morph = Nothing
        , skin = Nothing
        , colors = Nothing
        , extras = Types.noExtras
        }


indexed : List Encode.Encoder -> List ( Int, Int, Int ) -> MeshBuffers
indexed vertices faces =
    NotUploaded
        { vertices = Encode.encode (Encode.sequence vertices)
        , indices = Just (encodeIndices faces)
        , count = 3 * List.length faces
        , topology = TriangleTopology
        , morph = Nothing
        , skin = Nothing
        , colors = Nothing
        , extras = Types.noExtras
        }


triangleNormal :
    Point3d Meters coordinates
    -> Point3d Meters coordinates
    -> Point3d Meters coordinates
    -> Vector3d Unitless coordinates
triangleNormal p1 p2 p3 =
    let
        v1 =
            Vector3d.from p1 p2

        v2 =
            Vector3d.from p2 p3
    in
    Vector3d.normalize (v1 |> Vector3d.cross v2)



-- CONSTRUCTORS


{-| Construct a plain mesh from a list of triangles.
-}
triangles : List (Triangle3d Meters coordinates) -> Plain coordinates
triangles givenTriangles =
    case givenTriangles of
        [] ->
            Types.EmptyMesh

        first :: rest ->
            let
                bounds =
                    BoundingBox3d.aggregateOf Triangle3d.boundingBox first rest

                buffers =
                    givenTriangles
                        |> List.concatMap
                            (\triangle ->
                                let
                                    ( p1, p2, p3 ) =
                                        Triangle3d.vertices triangle
                                in
                                [ plainVertex p1, plainVertex p2, plainVertex p3 ]
                            )
                        |> nonIndexed TriangleTopology
            in
            Types.Triangles bounds givenTriangles buffers KeepBackFaces


{-| Construct a mesh from a list of triangles, but generate a normal vector for
each triangle so that [`matte`](Scene3d-Material#matte) and [`pbr`](Scene3d-Material#pbr)
(materials that react to light) can be used. Note that normal vectors will _not_
be smoothed, so the resulting mesh will appear to have flat [facets](https://en.wikipedia.org/wiki/Facet),
hence the name.
-}
facets : List (Triangle3d Meters coordinates) -> Uniform coordinates
facets givenTriangles =
    case givenTriangles of
        [] ->
            Types.EmptyMesh

        first :: rest ->
            let
                bounds =
                    BoundingBox3d.aggregateOf Triangle3d.boundingBox first rest

                buffers =
                    nonIndexed TriangleTopology (List.concatMap facetVertices givenTriangles)
            in
            Types.Facets bounds givenTriangles buffers KeepBackFaces


pointBounds : List (Point3d Meters coordinates) -> Maybe (BoundingBox3d Meters coordinates)
pointBounds givenPoints =
    case givenPoints of
        [] ->
            Nothing

        first :: rest ->
            Just (BoundingBox3d.hull first rest)


{-| Construct a mesh from a `TriangularMesh` of plain positions.
-}
indexedTriangles : TriangularMesh (Point3d Meters coordinates) -> Plain coordinates
indexedTriangles givenMesh =
    let
        positions =
            Array.toList (TriangularMesh.vertices givenMesh)
    in
    case pointBounds positions of
        Nothing ->
            Types.EmptyMesh

        Just bounds ->
            Types.Indexed bounds
                givenMesh
                (indexed (List.map plainVertex positions) (TriangularMesh.faceIndices givenMesh))
                KeepBackFaces


{-| Construct a mesh from a `TriangularMesh` of plain positions, but also
compute a normal vector for each triangle just like with [`facets`](#facets).
-}
indexedFacets : TriangularMesh (Point3d Meters coordinates) -> Uniform coordinates
indexedFacets givenMesh =
    facets (List.map Triangle3d.fromVertices (TriangularMesh.faceVertices givenMesh))


{-| Construct a mesh from a `TriangularMesh` of vertices with positions and
normal vectors.
-}
indexedFaces :
    TriangularMesh { position : Point3d Meters coordinates, normal : Vector3d Unitless coordinates }
    -> Uniform coordinates
indexedFaces givenMesh =
    let
        vertices =
            Array.toList (TriangularMesh.vertices givenMesh)
    in
    case pointBounds (List.map .position vertices) of
        Nothing ->
            Types.EmptyMesh

        Just bounds ->
            let
                encode { position, normal } =
                    encodeVertex (Point3d.toMeters position) (Vector3d.toUnitless normal) ( 0, 0 ) zero 0
            in
            Types.MeshWithNormals bounds
                givenMesh
                (indexed (List.map encode vertices) (TriangularMesh.faceIndices givenMesh))
                KeepBackFaces


{-| Construct a mesh from a `TriangularMesh` of vertices with positions and
texture coordinates.
-}
texturedTriangles :
    TriangularMesh { position : Point3d Meters coordinates, uv : ( Float, Float ) }
    -> Unlit coordinates
texturedTriangles givenMesh =
    let
        vertices =
            Array.toList (TriangularMesh.vertices givenMesh)
    in
    case pointBounds (List.map .position vertices) of
        Nothing ->
            Types.EmptyMesh

        Just bounds ->
            let
                encode { position, uv } =
                    encodeVertex (Point3d.toMeters position) zero uv zero 0
            in
            Types.MeshWithUvs bounds
                givenMesh
                (indexed (List.map encode vertices) (TriangularMesh.faceIndices givenMesh))
                KeepBackFaces


{-| Construct a mesh from a `TriangularMesh` of vertices with positions and
texture coordinates, but additionally compute a normal vector for each triangle.
-}
texturedFacets :
    TriangularMesh { position : Point3d Meters coordinates, uv : ( Float, Float ) }
    -> Textured coordinates
texturedFacets givenMesh =
    let
        facetVertex normal { position, uv } =
            { position = position, uv = uv, normal = normal }

        collectedVertices =
            TriangularMesh.faceVertices givenMesh
                |> List.concatMap
                    (\( v1, v2, v3 ) ->
                        let
                            normal =
                                triangleNormal v1.position v2.position v3.position
                        in
                        [ facetVertex normal v1, facetVertex normal v2, facetVertex normal v3 ]
                    )

        faceIndices =
            List.range 0 (List.length collectedVertices // 3 - 1)
                |> List.map (\i -> ( 3 * i, 3 * i + 1, 3 * i + 2 ))
    in
    texturedFaces (TriangularMesh.indexed (Array.fromList collectedVertices) faceIndices)


{-| Construct a mesh from a `TriangularMesh` of vertices with positions, normal
vectors and texture coordinates.
-}
texturedFaces :
    TriangularMesh
        { position : Point3d Meters coordinates
        , normal : Vector3d Unitless coordinates
        , uv : ( Float, Float )
        }
    -> Textured coordinates
texturedFaces givenMesh =
    let
        vertices =
            Array.toList (TriangularMesh.vertices givenMesh)
    in
    case pointBounds (List.map .position vertices) of
        Nothing ->
            Types.EmptyMesh

        Just bounds ->
            let
                encode { position, normal, uv } =
                    encodeVertex (Point3d.toMeters position) (Vector3d.toUnitless normal) uv zero 0
            in
            Types.MeshWithNormalsAndUvs bounds
                givenMesh
                (indexed (List.map encode vertices) (TriangularMesh.faceIndices givenMesh))
                KeepBackFaces


{-| Construct a mesh from a `TriangularMesh` of vertices with positions, normal
vectors, texture coordinates and tangent vectors.
-}
bumpyFaces :
    TriangularMesh
        { position : Point3d Meters coordinates
        , normal : Vector3d Unitless coordinates
        , uv : ( Float, Float )
        , tangent : Vector3d Unitless coordinates
        , tangentBasisIsRightHanded : Bool
        }
    -> Bumpy coordinates
bumpyFaces givenMesh =
    let
        vertices =
            Array.toList (TriangularMesh.vertices givenMesh)
    in
    case pointBounds (List.map .position vertices) of
        Nothing ->
            Types.EmptyMesh

        Just bounds ->
            let
                encode { position, normal, uv, tangent, tangentBasisIsRightHanded } =
                    encodeVertex (Point3d.toMeters position)
                        (Vector3d.toUnitless normal)
                        uv
                        (Vector3d.toUnitless tangent)
                        (if tangentBasisIsRightHanded then
                            -1

                         else
                            1
                        )
            in
            Types.MeshWithTangents bounds
                givenMesh
                (indexed (List.map encode vertices) (TriangularMesh.faceIndices givenMesh))
                KeepBackFaces


{-| Like [`bumpyFaces`](#bumpyFaces), with a second set of texture coordinates
at each vertex, for textures that use them (see
[`Material.useSecondUvs`](Scene3d-Material#useSecondUvs)). Models often use a
second set for ambient occlusion or light maps, which can't repeat across the
surface like a detailed color texture can.
-}
bumpyFacesWithSecondUvs :
    TriangularMesh
        { position : Point3d Meters coordinates
        , normal : Vector3d Unitless coordinates
        , uv : ( Float, Float )
        , secondUv : ( Float, Float )
        , tangent : Vector3d Unitless coordinates
        , tangentBasisIsRightHanded : Bool
        }
    -> Bumpy coordinates
bumpyFacesWithSecondUvs givenMesh =
    let
        vertices =
            Array.toList (TriangularMesh.vertices givenMesh)
    in
    case pointBounds (List.map .position vertices) of
        Nothing ->
            Types.EmptyMesh

        Just bounds ->
            let
                encode { position, normal, uv, secondUv, tangent, tangentBasisIsRightHanded } =
                    encodeVertexWithSecondUv (Point3d.toMeters position)
                        (Vector3d.toUnitless normal)
                        uv
                        secondUv
                        (Vector3d.toUnitless tangent)
                        (if tangentBasisIsRightHanded then
                            -1

                         else
                            1
                        )

                withoutSecondUv { position, normal, uv, tangent, tangentBasisIsRightHanded } =
                    { position = position
                    , normal = normal
                    , uv = uv
                    , tangent = tangent
                    , tangentBasisIsRightHanded = tangentBasisIsRightHanded
                    }
            in
            Types.MeshWithTangents bounds
                (TriangularMesh.mapVertices withoutSecondUv givenMesh)
                (case indexed (List.map encode vertices) (TriangularMesh.faceIndices givenMesh) of
                    NotUploaded data ->
                        NotUploaded
                            (let
                                extras =
                                    data.extras
                             in
                             { data | extras = { extras | secondUvs = Just (Array.fromList (List.map .secondUv vertices)) } }
                            )

                    uploaded ->
                        uploaded
                )
                KeepBackFaces


{-| Construct a mesh from a list of points that will be displayed as
separate circular dots, given a particular dot radius in pixels.

![Points mesh](https://ianmackenzie.github.io/elm-3d-scene/images/1.0.0/points.png)

Note that the dot radius will be the same regardless of how far away the points
are from the camera; they will not get smaller with distance.

-}
points : { radius : Quantity Float Pixels } -> List (Point3d Meters coordinates) -> Plain coordinates
points { radius } givenPoints =
    case givenPoints of
        [] ->
            Types.EmptyMesh

        first :: rest ->
            Types.Points (BoundingBox3d.hull first rest)
                (Pixels.toFloat radius)
                givenPoints
                (nonIndexed PointTopology (List.map plainVertex givenPoints))


{-| Construct a mesh from a list of line segments.
-}
lineSegments : List (LineSegment3d Meters coordinates) -> Plain coordinates
lineSegments givenSegments =
    case givenSegments of
        [] ->
            Types.EmptyMesh

        first :: rest ->
            let
                bounds =
                    BoundingBox3d.aggregateOf LineSegment3d.boundingBox first rest

                buffers =
                    givenSegments
                        |> List.concatMap
                            (\segment ->
                                let
                                    ( p1, p2 ) =
                                        LineSegment3d.endpoints segment
                                in
                                [ plainVertex p1, plainVertex p2 ]
                            )
                        |> nonIndexed LineListTopology
            in
            Types.LineSegments bounds givenSegments buffers


{-| Construct a mesh from a single polyline.
-}
polyline : Polyline3d Meters coordinates -> Plain coordinates
polyline givenPolyline =
    let
        vertices =
            Polyline3d.vertices givenPolyline
    in
    case pointBounds vertices of
        Nothing ->
            Types.EmptyMesh

        Just bounds ->
            Types.Polyline bounds
                givenPolyline
                (nonIndexed LineStripTopology (List.map plainVertex vertices))


{-| [Back face culling](https://en.wikipedia.org/wiki/Back-face_culling) is an
optimization that skips drawing triangles that face away from the camera. It
only works for closed meshes whose triangles are all counterclockwise when
viewed from outside.
-}
cullBackFaces : Mesh coordinates attributes -> Mesh coordinates attributes
cullBackFaces mesh =
    case mesh of
        Types.EmptyMesh ->
            mesh

        Types.Triangles boundingBox meshTriangles buffers _ ->
            Types.Triangles boundingBox meshTriangles buffers CullBackFaces

        Types.Facets boundingBox meshTriangles buffers _ ->
            Types.Facets boundingBox meshTriangles buffers CullBackFaces

        Types.Indexed boundingBox triangularMesh buffers _ ->
            Types.Indexed boundingBox triangularMesh buffers CullBackFaces

        Types.MeshWithNormals boundingBox triangularMesh buffers _ ->
            Types.MeshWithNormals boundingBox triangularMesh buffers CullBackFaces

        Types.MeshWithUvs boundingBox triangularMesh buffers _ ->
            Types.MeshWithUvs boundingBox triangularMesh buffers CullBackFaces

        Types.MeshWithNormalsAndUvs boundingBox triangularMesh buffers _ ->
            Types.MeshWithNormalsAndUvs boundingBox triangularMesh buffers CullBackFaces

        Types.MeshWithTangents boundingBox triangularMesh buffers _ ->
            Types.MeshWithTangents boundingBox triangularMesh buffers CullBackFaces

        Types.LineSegments _ _ _ ->
            mesh

        Types.Polyline _ _ _ ->
            mesh

        Types.Points _ _ _ _ ->
            mesh



-- MORPH TARGETS


{-| How a morph target moves one vertex: offsets added to its position, normal
and tangent, multiplied by the target's weight.
-}
type alias MorphDelta coordinates =
    { position : Vector3d Meters coordinates
    , normal : Vector3d Unitless coordinates
    , tangent : Vector3d Unitless coordinates
    }


{-| Give a mesh morph targets (blend shapes, as in glTF): alternative shapes,
each given as one delta per vertex of the mesh (in the order of its
`TriangularMesh` vertices). Entities drawn with the mesh blend the targets in
with [`Scene3d.morph`](Scene3d#morph), which is done on the GPU, so the weights
can change every frame.

This only works for indexed meshes ([`indexedTriangles`](#indexedTriangles),
[`indexedFaces`](#indexedFaces), [`texturedFaces`](#texturedFaces),
[`bumpyFaces`](#bumpyFaces) and so on) whose vertex count matches every target,
and has to be done before uploading; other meshes are returned unchanged. The
mesh's bounding box is grown to contain any blend of the targets with weights
between -1 and 1.

A morphing mesh's [shadow](#shadow) is the mesh itself (morphed the same way),
instead of separate shadow geometry.

-}
withMorphTargets : List (Array.Array (MorphDelta coordinates)) -> Mesh coordinates attributes -> Mesh coordinates attributes
withMorphTargets targets mesh =
    let
        morphed vertexCount boundingBox buffers toMesh =
            case buffers of
                NotUploaded data ->
                    if not (List.isEmpty targets) && List.all (\target -> Array.length target == vertexCount) targets then
                        toMesh (growBounds targets boundingBox)
                            (NotUploaded
                                { data
                                    | morph = Just (encodeMorphTargets vertexCount targets)
                                    , extras = setMorphTargets targets data.extras
                                }
                            )

                    else
                        mesh

                Uploaded _ ->
                    mesh
    in
    case mesh of
        Types.Indexed boundingBox triangularMesh buffers backFaces ->
            morphed (TriangularMesh.vertices triangularMesh |> Array.length) boundingBox buffers (\box b -> Types.Indexed box triangularMesh b backFaces)

        Types.MeshWithNormals boundingBox triangularMesh buffers backFaces ->
            morphed (TriangularMesh.vertices triangularMesh |> Array.length) boundingBox buffers (\box b -> Types.MeshWithNormals box triangularMesh b backFaces)

        Types.MeshWithUvs boundingBox triangularMesh buffers backFaces ->
            morphed (TriangularMesh.vertices triangularMesh |> Array.length) boundingBox buffers (\box b -> Types.MeshWithUvs box triangularMesh b backFaces)

        Types.MeshWithNormalsAndUvs boundingBox triangularMesh buffers backFaces ->
            morphed (TriangularMesh.vertices triangularMesh |> Array.length) boundingBox buffers (\box b -> Types.MeshWithNormalsAndUvs box triangularMesh b backFaces)

        Types.MeshWithTangents boundingBox triangularMesh buffers backFaces ->
            morphed (TriangularMesh.vertices triangularMesh |> Array.length) boundingBox buffers (\box b -> Types.MeshWithTangents box triangularMesh b backFaces)

        _ ->
            mesh


setMorphTargets : List (Array.Array (MorphDelta coordinates)) -> Types.MeshExtras -> Types.MeshExtras
setMorphTargets targets extras =
    { extras
        | morphTargets =
            List.map
                (Array.map
                    (\d ->
                        { position = Vector3d.unwrap d.position
                        , normal = Vector3d.unwrap d.normal
                        , tangent = Vector3d.unwrap d.tangent
                        }
                    )
                )
                targets
    }


setSkin : Array.Array JointWeights -> Types.MeshExtras -> Types.MeshExtras
setSkin skin extras =
    { extras | skin = Just skin }


setColors : Array.Array Color -> Types.MeshExtras -> Types.MeshExtras
setColors colors extras =
    { extras | colors = Just colors }


{-| For each vertex, for each target: position, normal and tangent deltas as
`vec4f`s (see `morph` in the shaders).
-}
encodeMorphTargets : Int -> List (Array.Array (MorphDelta coordinates)) -> Types.MorphData
encodeMorphTargets vertexCount targets =
    let
        vector v =
            let
                { x, y, z } =
                    Vector3d.unwrap v
            in
            Encode.sequence [ Encode.float32 LE x, Encode.float32 LE y, Encode.float32 LE z, Encode.float32 LE 0 ]

        delta maybeDelta =
            case maybeDelta of
                Just d ->
                    Encode.sequence [ vector d.position, vector d.normal, vector d.tangent ]

                Nothing ->
                    Encode.sequence (List.repeat 12 (Encode.float32 LE 0))
    in
    { targets = List.length targets
    , deltas =
        Encode.encode
            (Encode.sequence
                (List.concatMap (\index -> List.map (\target -> delta (Array.get index target)) targets)
                    (List.range 0 (vertexCount - 1))
                )
            )
    }


{-| The bounding box grown by the largest offset of each target along each
axis.
-}
growBounds : List (Array.Array (MorphDelta coordinates)) -> BoundingBox3d Meters coordinates -> BoundingBox3d Meters coordinates
growBounds targets boundingBox =
    let
        largest target =
            Array.foldl
                (\d ( mx, my, mz ) ->
                    let
                        { x, y, z } =
                            Vector3d.unwrap d.position
                    in
                    ( max mx (abs x), max my (abs y), max mz (abs z) )
                )
                ( 0, 0, 0 )
                target

        ( gx, gy, gz ) =
            List.foldl
                (\target ( ax, ay, az ) ->
                    let
                        ( x, y, z ) =
                            largest target
                    in
                    ( ax + x, ay + y, az + z )
                )
                ( 0, 0, 0 )
                targets

        extrema =
            BoundingBox3d.extrema boundingBox
    in
    BoundingBox3d.fromExtrema
        { minX = extrema.minX |> Quantity.minus (Length.meters gx)
        , maxX = extrema.maxX |> Quantity.plus (Length.meters gx)
        , minY = extrema.minY |> Quantity.minus (Length.meters gy)
        , maxY = extrema.maxY |> Quantity.plus (Length.meters gy)
        , minZ = extrema.minZ |> Quantity.minus (Length.meters gz)
        , maxZ = extrema.maxZ |> Quantity.plus (Length.meters gz)
        }


{-| Whether a mesh is deformed on the GPU, by morph targets or skinning.
-}
isDeformed : MeshBuffers -> Bool
isDeformed buffers =
    case buffers of
        NotUploaded data ->
            data.morph /= Nothing || data.skin /= Nothing

        Uploaded geometry ->
            geometry.morph /= Nothing || geometry.skin /= Nothing



-- SKINNING


{-| Which joints move a vertex (as indices into the list of joints given to
[`Scene3d.skin`](Scene3d#skin)), and how much each of them does. Up to eight
joints count (the ones with the largest weights), and their weights are scaled
to add up to 1.
-}
type alias JointWeights =
    List { joint : Int, weight : Float }


{-| Make a mesh skinned (as in glTF): each vertex (in the order of its
`TriangularMesh` vertices) follows up to eight joints of a skeleton, which
entities drawn with the mesh position with [`Scene3d.skin`](Scene3d#skin). This
is done on the GPU, so a skeleton can move every frame.

Like [`withMorphTargets`](#withMorphTargets), this only works for indexed meshes
whose vertex count matches, before uploading; other meshes are returned
unchanged. A skinned mesh's [shadow](#shadow) is the mesh itself (skinned the
same way).

-}
withSkin : Array.Array JointWeights -> Mesh coordinates attributes -> Mesh coordinates attributes
withSkin skin mesh =
    let
        skinned vertexCount buffers toMesh =
            case buffers of
                NotUploaded data ->
                    if Array.length skin == vertexCount then
                        toMesh (NotUploaded { data | skin = Just (encodeSkin skin), extras = setSkin skin data.extras })

                    else
                        mesh

                Uploaded _ ->
                    mesh

        count triangularMesh =
            Array.length (TriangularMesh.vertices triangularMesh)
    in
    case mesh of
        Types.Indexed boundingBox triangularMesh buffers backFaces ->
            skinned (count triangularMesh) buffers (\b -> Types.Indexed boundingBox triangularMesh b backFaces)

        Types.MeshWithNormals boundingBox triangularMesh buffers backFaces ->
            skinned (count triangularMesh) buffers (\b -> Types.MeshWithNormals boundingBox triangularMesh b backFaces)

        Types.MeshWithUvs boundingBox triangularMesh buffers backFaces ->
            skinned (count triangularMesh) buffers (\b -> Types.MeshWithUvs boundingBox triangularMesh b backFaces)

        Types.MeshWithNormalsAndUvs boundingBox triangularMesh buffers backFaces ->
            skinned (count triangularMesh) buffers (\b -> Types.MeshWithNormalsAndUvs boundingBox triangularMesh b backFaces)

        Types.MeshWithTangents boundingBox triangularMesh buffers backFaces ->
            skinned (count triangularMesh) buffers (\b -> Types.MeshWithTangents boundingBox triangularMesh b backFaces)

        _ ->
            mesh


{-| A header `vec4f` with the number of joints per vertex (4, or 8 if any
vertex has more than four), then for each vertex, for each group of four
joints, their indices (as floats) and weights as two `vec4f`s (see `skin` in
the shaders). Each vertex keeps its strongest joints, with their weights
scaled to add up to 1.
-}
encodeSkin : Array.Array JointWeights -> Bytes.Bytes
encodeSkin skin =
    let
        strongest influences =
            let
                kept =
                    influences
                        |> List.filter (\influence -> influence.weight > 0)
                        |> List.sortBy (\influence -> -influence.weight)
                        |> List.take 8

                total =
                    List.foldl (\influence sum -> sum + influence.weight) 0 kept
            in
            if total > 0 then
                List.map (\influence -> { influence | weight = influence.weight / total }) kept

            else
                []

        normalized =
            Array.map strongest skin

        perVertex =
            if Array.foldl (\influences most -> max most (List.length influences)) 0 normalized > 4 then
                8

            else
                4

        encodeGroup group =
            Encode.sequence
                (List.map (Encode.float32 LE)
                    (List.map (.joint >> toFloat) group ++ List.map .weight group)
                )

        encodeInfluences influences =
            let
                padded =
                    influences ++ List.repeat (perVertex - List.length influences) { joint = 0, weight = 0 }
            in
            if perVertex == 8 then
                Encode.sequence [ encodeGroup (List.take 4 padded), encodeGroup (List.drop 4 padded) ]

            else
                encodeGroup padded
    in
    Encode.encode
        (Encode.sequence
            (Encode.sequence (List.map (Encode.float32 LE) [ toFloat perVertex, 0, 0, 0 ])
                :: Array.foldr (\influences acc -> encodeInfluences influences :: acc) [] normalized
            )
        )



-- VERTEX COLORS


{-| Give each vertex of a mesh a color (in the order of its `TriangularMesh`
vertices), which multiplies the color of its material (base color, or the
color of [constant](Scene3d-Material#color) and emissive materials), blended
across faces. The colors' alpha multiplies the material's too.

Like [`withMorphTargets`](#withMorphTargets), this only works for indexed meshes
whose vertex count matches, before uploading; other meshes are returned
unchanged.

-}
withVertexColors : Array.Array Color -> Mesh coordinates attributes -> Mesh coordinates attributes
withVertexColors colors mesh =
    let
        colored vertexCount buffers toMesh =
            case buffers of
                NotUploaded data ->
                    if Array.length colors == vertexCount then
                        toMesh (NotUploaded { data | colors = Just (encodeColors colors), extras = setColors colors data.extras })

                    else
                        mesh

                Uploaded _ ->
                    mesh

        count triangularMesh =
            Array.length (TriangularMesh.vertices triangularMesh)
    in
    case mesh of
        Types.Indexed boundingBox triangularMesh buffers backFaces ->
            colored (count triangularMesh) buffers (\b -> Types.Indexed boundingBox triangularMesh b backFaces)

        Types.MeshWithNormals boundingBox triangularMesh buffers backFaces ->
            colored (count triangularMesh) buffers (\b -> Types.MeshWithNormals boundingBox triangularMesh b backFaces)

        Types.MeshWithUvs boundingBox triangularMesh buffers backFaces ->
            colored (count triangularMesh) buffers (\b -> Types.MeshWithUvs boundingBox triangularMesh b backFaces)

        Types.MeshWithNormalsAndUvs boundingBox triangularMesh buffers backFaces ->
            colored (count triangularMesh) buffers (\b -> Types.MeshWithNormalsAndUvs boundingBox triangularMesh b backFaces)

        Types.MeshWithTangents boundingBox triangularMesh buffers backFaces ->
            colored (count triangularMesh) buffers (\b -> Types.MeshWithTangents boundingBox triangularMesh b backFaces)

        _ ->
            mesh


{-| Linear RGBA, a `vec4f` per vertex (see `vsMesh` in the shaders).
-}
encodeColors : Array.Array Color -> Bytes.Bytes
encodeColors colors =
    let
        linear u =
            if u <= 0.04045 then
                u / 12.92

            else
                ((u + 0.055) / 1.055) ^ 2.4
    in
    Encode.encode
        (Encode.sequence
            (Array.foldr
                (\color acc ->
                    let
                        { red, green, blue, alpha } =
                            Color.toRgba color
                    in
                    Encode.sequence [ Encode.float32 LE (linear red), Encode.float32 LE (linear green), Encode.float32 LE (linear blue), Encode.float32 LE alpha ]
                        :: acc
                )
                []
                colors
            )
        )



-- SHADOWS


{-| A `Shadow` value represents the shadow of a mesh, which can be rendered
with [`Scene3d.meshWithShadow`](Scene3d#meshWithShadow) or
[`Scene3d.meshShadow`](Scene3d#meshShadow). Like meshes, shadows have to be
uploaded (with [`uploadShadow`](#uploadShadow)) before they are drawn.
-}
type alias Shadow coordinates =
    Types.Shadow coordinates


{-| Construct a `Shadow` value from a given mesh. This is an expensive
operation, so `Shadow` values (like `Mesh` values) should be stored in your
model (or as top-level constants) instead of constructed dynamically in your
`view` function.

Shadows only work properly for closed meshes (ones without holes or gaps).
Points, line segments and polylines cast no shadows.

-}
shadow : Mesh coordinates attributes -> Shadow coordinates
shadow mesh =
    case mesh of
        Types.EmptyMesh ->
            Types.EmptyShadow

        Types.Triangles boundingBox meshTriangles _ _ ->
            shadowImpl boundingBox identity (List.map Triangle3d.vertices meshTriangles)

        Types.Facets boundingBox meshTriangles _ _ ->
            shadowImpl boundingBox identity (List.map Triangle3d.vertices meshTriangles)

        Types.Indexed boundingBox triangularMesh buffers _ ->
            if isDeformed buffers then
                Types.Shadow boundingBox Nothing buffers

            else
                shadowImpl boundingBox identity (TriangularMesh.faceVertices triangularMesh)

        Types.MeshWithNormals boundingBox triangularMesh buffers _ ->
            if isDeformed buffers then
                Types.Shadow boundingBox Nothing buffers

            else
                shadowImpl boundingBox .position (TriangularMesh.faceVertices triangularMesh)

        Types.MeshWithUvs boundingBox triangularMesh buffers _ ->
            if isDeformed buffers then
                Types.Shadow boundingBox Nothing buffers

            else
                shadowImpl boundingBox .position (TriangularMesh.faceVertices triangularMesh)

        Types.MeshWithNormalsAndUvs boundingBox triangularMesh buffers _ ->
            if isDeformed buffers then
                Types.Shadow boundingBox Nothing buffers

            else
                shadowImpl boundingBox .position (TriangularMesh.faceVertices triangularMesh)

        Types.MeshWithTangents boundingBox triangularMesh buffers _ ->
            if isDeformed buffers then
                Types.Shadow boundingBox Nothing buffers

            else
                shadowImpl boundingBox .position (TriangularMesh.faceVertices triangularMesh)

        Types.LineSegments _ _ _ ->
            Types.EmptyShadow

        Types.Polyline _ _ _ ->
            Types.EmptyShadow

        Types.Points _ _ _ _ ->
            Types.EmptyShadow


type alias ShadowVertex =
    { position : Xyz
    , normal : Xyz
    }


{-| Ported from the original `shadowImpl`: one shadow vertex per face corner
(with the face normal), plus degenerate quads joining the faces on either side
of each edge. Edges with no neighboring face (holes) get extra zero-normal
vertices.
-}
shadowImpl : BoundingBox3d Meters coordinates -> (a -> Point3d Meters coordinates) -> List ( a, a, a ) -> Shadow coordinates
shadowImpl meshBounds getPosition meshFaceVertices =
    let
        initialShadowVertices =
            List.foldr (collectShadowVertices getPosition) [] meshFaceVertices

        ( initialShadowFaceIndices, neighborDict, nextShadowVertexIndex ) =
            visitFaces getPosition meshFaceVertices 0 [] Dict.empty

        ( allShadowFaceIndices, extraShadowVertices ) =
            ( initialShadowFaceIndices, [], nextShadowVertexIndex )
                |> joinEdges getPosition neighborDict meshFaceVertices 0

        allShadowVertices =
            initialShadowVertices ++ extraShadowVertices
    in
    Types.shadowFromMesh meshBounds (TriangularMesh.indexed (Array.fromList allShadowVertices) allShadowFaceIndices)


collectShadowVertices : (a -> Point3d Meters coordinates) -> ( a, a, a ) -> List ShadowVertex -> List ShadowVertex
collectShadowVertices getPosition ( mv1, mv2, mv3 ) accumulated =
    let
        p1 =
            getPosition mv1

        p2 =
            getPosition mv2

        p3 =
            getPosition mv3

        faceNormal =
            Vector3d.toUnitless (triangleNormal p1 p2 p3)
    in
    { position = Point3d.toMeters p1, normal = faceNormal }
        :: { position = Point3d.toMeters p2, normal = faceNormal }
        :: { position = Point3d.toMeters p3, normal = faceNormal }
        :: accumulated


type alias EdgeKey =
    ( ( Float, Float, Float ), ( Float, Float, Float ) )


edgeKey : Point3d Meters coordinates -> Point3d Meters coordinates -> EdgeKey
edgeKey firstPoint secondPoint =
    let
        p1 =
            Point3d.toMeters firstPoint

        p2 =
            Point3d.toMeters secondPoint
    in
    ( ( p1.x, p1.y, p1.z ), ( p2.x, p2.y, p2.z ) )


visitFaces :
    (a -> Point3d Meters coordinates)
    -> List ( a, a, a )
    -> Int
    -> List ( Int, Int, Int )
    -> Dict EdgeKey Int
    -> ( List ( Int, Int, Int ), Dict EdgeKey Int, Int )
visitFaces getPosition meshFaceVertices nextShadowVertexIndex shadowFaceIndices neighborDict =
    case meshFaceVertices of
        ( mv1, mv2, mv3 ) :: remainingMeshFaceVertices ->
            let
                p1 =
                    getPosition mv1

                p2 =
                    getPosition mv2

                p3 =
                    getPosition mv3

                a =
                    nextShadowVertexIndex

                b =
                    nextShadowVertexIndex + 1

                c =
                    nextShadowVertexIndex + 2
            in
            visitFaces
                getPosition
                remainingMeshFaceVertices
                (nextShadowVertexIndex + 3)
                (( a, b, c ) :: shadowFaceIndices)
                (neighborDict
                    |> Dict.insert (edgeKey p2 p1) a
                    |> Dict.insert (edgeKey p3 p2) b
                    |> Dict.insert (edgeKey p1 p3) c
                )

        [] ->
            ( shadowFaceIndices, neighborDict, nextShadowVertexIndex )


joinEdges :
    (a -> Point3d Meters coordinates)
    -> Dict EdgeKey Int
    -> List ( a, a, a )
    -> Int
    -> ( List ( Int, Int, Int ), List ShadowVertex, Int )
    -> ( List ( Int, Int, Int ), List ShadowVertex )
joinEdges getPosition neighborDict meshFaceVertices nextShadowVertexIndex state =
    case meshFaceVertices of
        ( mv1, mv2, mv3 ) :: remainingMeshFaceVertices ->
            let
                p1 =
                    getPosition mv1

                p2 =
                    getPosition mv2

                p3 =
                    getPosition mv3

                a =
                    nextShadowVertexIndex

                b =
                    nextShadowVertexIndex + 1

                c =
                    nextShadowVertexIndex + 2
            in
            joinEdges
                getPosition
                neighborDict
                remainingMeshFaceVertices
                (nextShadowVertexIndex + 3)
                (state
                    |> joinEdge p1 p2 a b neighborDict
                    |> joinEdge p2 p3 b c neighborDict
                    |> joinEdge p3 p1 c a neighborDict
                )

        [] ->
            let
                ( shadowFaceIndices, extraShadowVertices, _ ) =
                    state
            in
            ( shadowFaceIndices, List.reverse extraShadowVertices )


joinEdge :
    Point3d Meters coordinates
    -> Point3d Meters coordinates
    -> Int
    -> Int
    -> Dict EdgeKey Int
    -> ( List ( Int, Int, Int ), List ShadowVertex, Int )
    -> ( List ( Int, Int, Int ), List ShadowVertex, Int )
joinEdge p1 p2 start end neighborDict ( shadowFaceIndices, extraShadowVertices, nextShadowVertexIndex ) =
    case Dict.get (edgeKey p1 p2) neighborDict of
        Just opposite ->
            ( ( start, opposite, end ) :: shadowFaceIndices
            , extraShadowVertices
            , nextShadowVertexIndex
            )

        Nothing ->
            let
                v1 =
                    { position = Point3d.toMeters p1, normal = zero }

                v2 =
                    { position = Point3d.toMeters p2, normal = zero }

                a =
                    nextShadowVertexIndex

                b =
                    nextShadowVertexIndex + 1
            in
            ( ( start, a, b ) :: ( start, b, end ) :: shadowFaceIndices
            , v2 :: v1 :: extraShadowVertices
            , nextShadowVertexIndex + 2
            )


{-| Copy a shadow's vertex data to the GPU, like [`upload`](#upload) for
meshes. A shadow that hasn't been uploaded is not drawn.
-}
uploadShadow : Context -> Shadow coordinates -> Task WebGPU.Error (Shadow coordinates)
uploadShadow (Types.Context context) givenShadow =
    case givenShadow of
        Types.EmptyShadow ->
            Task.succeed givenShadow

        Types.Shadow boundingBox shadowMesh buffers ->
            uploadBuffers context.device buffers |> Task.map (Types.Shadow boundingBox shadowMesh)



-- UPLOADING


{-| Copy a mesh's vertex data to the GPU so that it can be drawn. Uploading a
mesh that is already uploaded does nothing.
-}
upload : Context -> Mesh coordinates attributes -> Task WebGPU.Error (Mesh coordinates attributes)
upload (Types.Context context) mesh =
    let
        withBuffers toMesh buffers =
            uploadBuffers context.device buffers |> Task.map toMesh
    in
    case mesh of
        Types.EmptyMesh ->
            Task.succeed mesh

        Types.Triangles boundingBox meshTriangles buffers backFaces ->
            withBuffers (\uploaded -> Types.Triangles boundingBox meshTriangles uploaded backFaces) buffers

        Types.Facets boundingBox meshTriangles buffers backFaces ->
            withBuffers (\uploaded -> Types.Facets boundingBox meshTriangles uploaded backFaces) buffers

        Types.Indexed boundingBox triangularMesh buffers backFaces ->
            withBuffers (\uploaded -> Types.Indexed boundingBox triangularMesh uploaded backFaces) buffers

        Types.MeshWithNormals boundingBox triangularMesh buffers backFaces ->
            withBuffers (\uploaded -> Types.MeshWithNormals boundingBox triangularMesh uploaded backFaces) buffers

        Types.MeshWithUvs boundingBox triangularMesh buffers backFaces ->
            withBuffers (\uploaded -> Types.MeshWithUvs boundingBox triangularMesh uploaded backFaces) buffers

        Types.MeshWithNormalsAndUvs boundingBox triangularMesh buffers backFaces ->
            withBuffers (\uploaded -> Types.MeshWithNormalsAndUvs boundingBox triangularMesh uploaded backFaces) buffers

        Types.MeshWithTangents boundingBox triangularMesh buffers backFaces ->
            withBuffers (\uploaded -> Types.MeshWithTangents boundingBox triangularMesh uploaded backFaces) buffers

        Types.LineSegments boundingBox segments buffers ->
            withBuffers (Types.LineSegments boundingBox segments) buffers

        Types.Polyline boundingBox givenPolyline buffers ->
            withBuffers (Types.Polyline boundingBox givenPolyline) buffers

        Types.Points boundingBox radius givenPoints buffers ->
            withBuffers (Types.Points boundingBox radius givenPoints) buffers


uploadBuffers : WebGPU.Device -> MeshBuffers -> Task WebGPU.Error MeshBuffers
uploadBuffers device buffers =
    case buffers of
        Uploaded _ ->
            Task.succeed buffers

        NotUploaded data ->
            Types.uploadMeshData device data |> Task.map Uploaded


{-| Free a mesh's GPU memory right away, instead of whenever the browser gets
around to garbage collecting it. This is optional: a mesh that is no longer
used is cleaned up eventually anyway. After destroying a mesh, make sure that
nothing draws it any more (it would be drawn as nothing, or cause a WebGPU
validation error). Destroying a mesh that hasn't been uploaded does nothing.
-}
destroy : Mesh coordinates attributes -> Task Never ()
destroy mesh =
    case mesh of
        Types.EmptyMesh ->
            Task.succeed ()

        Types.Triangles _ _ buffers _ ->
            Types.destroyMeshBuffers buffers

        Types.Facets _ _ buffers _ ->
            Types.destroyMeshBuffers buffers

        Types.Indexed _ _ buffers _ ->
            Types.destroyMeshBuffers buffers

        Types.MeshWithNormals _ _ buffers _ ->
            Types.destroyMeshBuffers buffers

        Types.MeshWithUvs _ _ buffers _ ->
            Types.destroyMeshBuffers buffers

        Types.MeshWithNormalsAndUvs _ _ buffers _ ->
            Types.destroyMeshBuffers buffers

        Types.MeshWithTangents _ _ buffers _ ->
            Types.destroyMeshBuffers buffers

        Types.LineSegments _ _ buffers ->
            Types.destroyMeshBuffers buffers

        Types.Polyline _ _ buffers ->
            Types.destroyMeshBuffers buffers

        Types.Points _ _ _ buffers ->
            Types.destroyMeshBuffers buffers


{-| Like [`destroy`](#destroy), for shadows. The shadow of a mesh with morph
targets or a skin shares the mesh's buffers, so destroying it destroys the
mesh too.
-}
destroyShadow : Shadow coordinates -> Task Never ()
destroyShadow givenShadow =
    case givenShadow of
        Types.EmptyShadow ->
            Task.succeed ()

        Types.Shadow _ _ buffers ->
            Types.destroyMeshBuffers buffers


{-| Check whether a mesh has been uploaded (empty meshes count as uploaded).
-}
isUploaded : Mesh coordinates attributes -> Bool
isUploaded mesh =
    let
        check buffers =
            case buffers of
                Uploaded _ ->
                    True

                NotUploaded _ ->
                    False
    in
    case mesh of
        Types.EmptyMesh ->
            True

        Types.Triangles _ _ buffers _ ->
            check buffers

        Types.Facets _ _ buffers _ ->
            check buffers

        Types.Indexed _ _ buffers _ ->
            check buffers

        Types.MeshWithNormals _ _ buffers _ ->
            check buffers

        Types.MeshWithUvs _ _ buffers _ ->
            check buffers

        Types.MeshWithNormalsAndUvs _ _ buffers _ ->
            check buffers

        Types.MeshWithTangents _ _ buffers _ ->
            check buffers

        Types.LineSegments _ _ buffers ->
            check buffers

        Types.Polyline _ _ buffers ->
            check buffers

        Types.Points _ _ _ buffers ->
            check buffers
