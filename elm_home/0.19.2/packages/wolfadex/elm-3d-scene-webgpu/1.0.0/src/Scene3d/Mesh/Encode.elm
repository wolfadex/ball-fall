module Scene3d.Mesh.Encode exposing (mesh, shadow)

{-| These functions let you encode [`Mesh`](Scene3d-Mesh#Mesh) and [`Shadow`](Scene3d-Mesh#Shadow)
values as JSON which can later be decoded using the functions in the
[`Mesh.Decode`](Scene3d-Mesh-Decode) module. This is useful mostly as an offline
pre-processing step to store meshes on a server in a form that can be
efficiently loaded and parsed at runtime.

See the [`Mesh.Decode`](Scene3d-Mesh-Decode) module for documentation on the
JSON format used by different mesh types.

Meshes can be encoded before or after they're [uploaded](Scene3d-Mesh#upload).
Indexed meshes keep their
[morph targets](Scene3d-Mesh#withMorphTargets), [joint weights](Scene3d-Mesh#withSkin),
[vertex colors](Scene3d-Mesh#withVertexColors), [second texture coordinates](Scene3d-Mesh#bumpyFacesWithSecondUvs)
and whether they [cull back faces](Scene3d-Mesh#cullBackFaces).

@docs mesh, shadow

-}

import Array
import Color
import Json.Encode as Encode exposing (Value)
import Length exposing (Meters)
import LineSegment3d exposing (LineSegment3d)
import Point3d exposing (Point3d)
import Polyline3d exposing (Polyline3d)
import Quantity exposing (Unitless)
import Scene3d.Mesh as Mesh exposing (Mesh)
import Scene3d.Types as Types
import Triangle3d exposing (Triangle3d)
import TriangularMesh exposing (TriangularMesh)
import Vector3d exposing (Vector3d)


encodePoint : Point3d Meters coordinates -> Value
encodePoint point =
    let
        { x, y, z } =
            Point3d.toMeters point
    in
    Encode.object
        [ ( "x", Encode.float x )
        , ( "y", Encode.float y )
        , ( "z", Encode.float z )
        ]


encodeLineSegment : LineSegment3d Meters coordinates -> Value
encodeLineSegment lineSegment =
    let
        ( p1, p2 ) =
            LineSegment3d.endpoints lineSegment
    in
    Encode.list encodePoint [ p1, p2 ]


encodeTriangle : Triangle3d Meters coordinates -> Value
encodeTriangle triangle =
    let
        ( p1, p2, p3 ) =
            Triangle3d.vertices triangle
    in
    Encode.list encodePoint [ p1, p2, p3 ]


encodePolyline : Polyline3d Meters coordinates -> Value
encodePolyline polyline =
    Encode.list encodePoint (Polyline3d.vertices polyline)


encodeMeshFace : ( Int, Int, Int ) -> Value
encodeMeshFace ( i, j, k ) =
    Encode.list Encode.int [ i, j, k ]


{-| The fields of a vertex: position, then whichever of normal, tangent and
texture coordinates it has.
-}
type alias Fields =
    List ( String, Value )


positionFields : Point3d Meters coordinates -> Fields
positionFields position =
    let
        p =
            Point3d.toMeters position
    in
    [ ( "x", Encode.float p.x ), ( "y", Encode.float p.y ), ( "z", Encode.float p.z ) ]


normalFields : Vector3d Unitless coordinates -> Fields
normalFields normal =
    let
        n =
            Vector3d.toUnitless normal
    in
    [ ( "nx", Encode.float n.x ), ( "ny", Encode.float n.y ), ( "nz", Encode.float n.z ) ]


uvFields : ( Float, Float ) -> Fields
uvFields ( u, v ) =
    [ ( "u", Encode.float u ), ( "v", Encode.float v ) ]


tangentFields : Vector3d Unitless coordinates -> Bool -> Fields
tangentFields tangent tangentBasisIsRightHanded =
    let
        t =
            Vector3d.toUnitless tangent
    in
    [ ( "tx", Encode.float t.x )
    , ( "ty", Encode.float t.y )
    , ( "tz", Encode.float t.z )
    , ( "tw"
      , Encode.float
            (if tangentBasisIsRightHanded then
                1

             else
                -1
            )
      )
    ]


{-| An indexed mesh, with its extras: the vertices are encoded by
`vertexFields`, given each vertex's second texture coordinates if it has them.
-}
encodeTriangularMesh : (vertex -> Maybe ( Float, Float ) -> Fields) -> Types.MeshExtras -> Types.BackFaceSetting -> TriangularMesh vertex -> Value
encodeTriangularMesh vertexFields extras backFaces triangularMesh =
    let
        secondUvs =
            Maybe.withDefault Array.empty extras.secondUvs

        vertices =
            Array.indexedMap
                (\index vertex -> Encode.object (vertexFields vertex (Array.get index secondUvs)))
                (TriangularMesh.vertices triangularMesh)
    in
    Encode.object
        ([ ( "vertices", Encode.array identity vertices )
         , ( "faces", Encode.list encodeMeshFace (TriangularMesh.faceIndices triangularMesh) )
         ]
            ++ extrasFields extras
            ++ (if backFaces == Types.CullBackFaces then
                    [ ( "cullBackFaces", Encode.bool True ) ]

                else
                    []
               )
        )


extrasFields : Types.MeshExtras -> Fields
extrasFields extras =
    let
        xyz prefix v =
            [ ( prefix ++ "x", Encode.float v.x ), ( prefix ++ "y", Encode.float v.y ), ( prefix ++ "z", Encode.float v.z ) ]

        delta d =
            Encode.object (xyz "" d.position ++ xyz "n" d.normal ++ xyz "t" d.tangent)

        morphTargets =
            case extras.morphTargets of
                [] ->
                    []

                targets ->
                    [ ( "morphTargets", Encode.list (Encode.array delta) targets ) ]

        jointWeight { joint, weight } =
            Encode.object [ ( "joint", Encode.int joint ), ( "weight", Encode.float weight ) ]

        joints =
            case extras.skin of
                Just skin ->
                    [ ( "joints", Encode.array (Encode.list jointWeight) skin ) ]

                Nothing ->
                    []

        color c =
            let
                { red, green, blue, alpha } =
                    Color.toRgba c
            in
            Encode.object
                [ ( "r", Encode.float red )
                , ( "g", Encode.float green )
                , ( "b", Encode.float blue )
                , ( "a", Encode.float alpha )
                ]

        colors =
            case extras.colors of
                Just vertexColors ->
                    [ ( "colors", Encode.array color vertexColors ) ]

                Nothing ->
                    []
    in
    morphTargets ++ joints ++ colors


secondUvFields : Maybe ( Float, Float ) -> Fields
secondUvFields secondUv =
    case secondUv of
        Just ( u, v ) ->
            [ ( "u2", Encode.float u ), ( "v2", Encode.float v ) ]

        Nothing ->
            []


{-| Encode a `Mesh` value as JSON.
-}
mesh : Mesh coordinates attributes -> Value
mesh givenMesh =
    let
        extras =
            extrasOf givenMesh
    in
    case givenMesh of
        Types.EmptyMesh ->
            Encode.null

        Types.Triangles _ triangles _ _ ->
            Encode.list encodeTriangle triangles

        Types.Facets _ triangles _ _ ->
            Encode.list encodeTriangle triangles

        Types.Indexed _ triangularMesh _ backFaces ->
            encodeTriangularMesh (\position _ -> positionFields position) extras backFaces triangularMesh

        Types.MeshWithNormals _ triangularMesh _ backFaces ->
            encodeTriangularMesh (\{ position, normal } _ -> positionFields position ++ normalFields normal) extras backFaces triangularMesh

        Types.MeshWithUvs _ triangularMesh _ backFaces ->
            encodeTriangularMesh (\{ position, uv } _ -> positionFields position ++ uvFields uv) extras backFaces triangularMesh

        Types.MeshWithNormalsAndUvs _ triangularMesh _ backFaces ->
            encodeTriangularMesh (\{ position, normal, uv } _ -> positionFields position ++ normalFields normal ++ uvFields uv) extras backFaces triangularMesh

        Types.MeshWithTangents _ triangularMesh _ backFaces ->
            encodeTriangularMesh
                (\{ position, normal, tangent, tangentBasisIsRightHanded, uv } secondUv ->
                    positionFields position
                        ++ normalFields normal
                        ++ tangentFields tangent tangentBasisIsRightHanded
                        ++ uvFields uv
                        ++ secondUvFields secondUv
                )
                extras
                backFaces
                triangularMesh

        Types.LineSegments _ lineSegments _ ->
            Encode.list encodeLineSegment lineSegments

        Types.Polyline _ polyline _ ->
            encodePolyline polyline

        Types.Points _ _ points _ ->
            Encode.list encodePoint points


extrasOf : Mesh coordinates attributes -> Types.MeshExtras
extrasOf givenMesh =
    let
        fromBuffers buffers =
            case buffers of
                Types.NotUploaded data ->
                    data.extras

                Types.Uploaded geometry ->
                    geometry.extras
    in
    case givenMesh of
        Types.EmptyMesh ->
            Types.noExtras

        Types.Triangles _ _ buffers _ ->
            fromBuffers buffers

        Types.Facets _ _ buffers _ ->
            fromBuffers buffers

        Types.Indexed _ _ buffers _ ->
            fromBuffers buffers

        Types.MeshWithNormals _ _ buffers _ ->
            fromBuffers buffers

        Types.MeshWithUvs _ _ buffers _ ->
            fromBuffers buffers

        Types.MeshWithNormalsAndUvs _ _ buffers _ ->
            fromBuffers buffers

        Types.MeshWithTangents _ _ buffers _ ->
            fromBuffers buffers

        Types.LineSegments _ _ buffers ->
            fromBuffers buffers

        Types.Polyline _ _ buffers ->
            fromBuffers buffers

        Types.Points _ _ _ buffers ->
            fromBuffers buffers


{-| Encode a `Shadow` value as JSON. The shadow of a mesh with morph targets
or joint weights is the mesh itself, drawn into shadow maps the same way, so
there's nothing to encode (it's encoded as `null`); encode the mesh instead, and
use [`Mesh.shadow`](Scene3d-Mesh#shadow) on the decoded mesh, which is quick
for such meshes.
-}
shadow : Mesh.Shadow coordinates -> Value
shadow givenShadow =
    case givenShadow of
        Types.EmptyShadow ->
            Encode.null

        Types.Shadow _ (Just shadowMesh) _ ->
            Encode.object
                [ ( "vertices"
                  , Encode.array
                        (\{ position, normal } ->
                            Encode.object
                                [ ( "x", Encode.float position.x )
                                , ( "y", Encode.float position.y )
                                , ( "z", Encode.float position.z )
                                , ( "nx", Encode.float normal.x )
                                , ( "ny", Encode.float normal.y )
                                , ( "nz", Encode.float normal.z )
                                ]
                        )
                        (TriangularMesh.vertices shadowMesh)
                  )
                , ( "faces", Encode.list encodeMeshFace (TriangularMesh.faceIndices shadowMesh) )
                ]

        Types.Shadow _ Nothing _ ->
            Encode.null
