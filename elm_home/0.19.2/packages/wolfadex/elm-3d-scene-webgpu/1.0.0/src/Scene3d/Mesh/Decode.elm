module Scene3d.Mesh.Decode exposing
    ( points, lineSegments, polyline, triangles, facets
    , indexedTriangles, indexedFacets, indexedFaces
    , texturedTriangles, texturedFacets, texturedFaces
    , bumpyFaces
    , shadow
    )

{-| These JSON decoders allow you to decode meshes that have been saved as JSON
using [`Encode.mesh`](Scene3d-Mesh-Encode#mesh) or [`Encode.shadow`](Scene3d-Mesh-Encode#shadow)
(or from JSON that you generate yourself; read on!). All the decoders correspond
to particular functions in the [`Mesh`](Scene3d-Mesh) module. For example, if
you had

    facetsMesh =
        Scene3d.Mesh.facets listOfTriangles

which you then encoded as

    meshJson =
        Scene3d.Mesh.Encode.mesh facetsMesh

you could then decode it with something like

    decodeResult =
        Json.Decode.decodeValue
            Scene3d.Mesh.Decode.facets
            meshJson

where `decodeResult` should be `Ok decodedMesh`, with `decodedMesh` being
equal to the `facetsMesh` that was encoded (within numerical roundoff). Like any other
mesh, a decoded mesh has to be [uploaded](Scene3d-Mesh#upload) before it's
drawn.

Each function documents what JSON format it expects, so if you have some
existing 3D models then it should be possible to write a small script (in
whatever language you prefer) that converts those models into JSON that
`elm-3d-scene` can decode. For example, you might write a command-line tool
using [Assimp](https://www.assimp.org/) that reads in data from one of [Assimp's
supported file formats](https://github.com/assimp/assimp) and writes out JSON,
or write a [Blender script](https://docs.blender.org/manual/en/latest/advanced/scripting/introduction.html)
that exports the currently selected Blender object as JSON. (For glTF files,
the `Gltf` module of this package reads them directly.)

@docs points, lineSegments, polyline, triangles, facets


## Indexed meshes

The following functions all decode indexed meshes of the form

    { "vertices" :
        [ <vertex>
        , <vertex>
        , <vertex>
        ],
    , "faces":
        [ [ i, j, k ]
        , [ l, m, n ]
        , ...
        ]
    }

where the type of entries in the `"vertices"` list depends on the type of mesh
being decoded, but the entries in the `"faces"` list are always lists of three
zero-based indices into the list of vertices (the format used by
[`TriangularMesh.indexed`](https://package.elm-lang.org/packages/ianmackenzie/elm-triangular-mesh/latest/TriangularMesh#indexed)).

Indexed meshes can also have these optional fields,
with one entry per vertex (in the same order as `"vertices"`):

  - `"morphTargets"`: a list of [morph targets](Scene3d-Mesh#withMorphTargets),
    each a list of deltas of the form
    `{ "x" : x, "y" : y, "z" : z, "nx" : nx, "ny" : ny, "nz" : nz, "tx" : tx, "ty" : ty, "tz" : tz }`
    (position, normal and tangent offsets; missing ones are 0)
  - `"joints"`: [joint weights](Scene3d-Mesh#withSkin), each a list of the form
    `[ { "joint" : j, "weight" : w }, ... ]`
  - `"colors"`: [vertex colors](Scene3d-Mesh#withVertexColors) of the form
    `{ "r" : r, "g" : g, "b" : b, "a" : a }` (sRGB, from 0 to 1)

and `"cullBackFaces" : true` to [cull back faces](Scene3d-Mesh#cullBackFaces).

@docs indexedTriangles, indexedFacets, indexedFaces

@docs texturedTriangles, texturedFacets, texturedFaces

@docs bumpyFaces


## Shadows

@docs shadow

-}

import Array exposing (Array)
import BoundingBox3d
import Color exposing (Color)
import Json.Decode as Decode exposing (Decoder)
import Length exposing (Meters)
import LineSegment3d exposing (LineSegment3d)
import Pixels exposing (Pixels)
import Point3d exposing (Point3d)
import Polyline3d
import Quantity exposing (Quantity, Unitless)
import Scene3d.Mesh as Mesh exposing (Mesh)
import Scene3d.Types as Types
import Triangle3d exposing (Triangle3d)
import TriangularMesh exposing (TriangularMesh)
import Vector3d exposing (Vector3d)


decodePoint : Decoder (Point3d Meters coordinates)
decodePoint =
    Decode.map3 Point3d.meters
        (Decode.field "x" Decode.float)
        (Decode.field "y" Decode.float)
        (Decode.field "z" Decode.float)


decodeNormal : Decoder (Vector3d Unitless coordinates)
decodeNormal =
    Decode.map3 Vector3d.unitless
        (Decode.field "nx" Decode.float)
        (Decode.field "ny" Decode.float)
        (Decode.field "nz" Decode.float)


decodeUv : Decoder ( Float, Float )
decodeUv =
    Decode.map2 Tuple.pair
        (Decode.field "u" Decode.float)
        (Decode.field "v" Decode.float)


decodeLineSegment : Decoder (LineSegment3d Meters coordinates)
decodeLineSegment =
    Decode.map2 LineSegment3d.from
        (Decode.index 0 decodePoint)
        (Decode.index 1 decodePoint)


decodeTriangle : Decoder (Triangle3d Meters coordinates)
decodeTriangle =
    Decode.map3 Triangle3d.from
        (Decode.index 0 decodePoint)
        (Decode.index 1 decodePoint)
        (Decode.index 2 decodePoint)


decodeMeshFace : Decoder ( Int, Int, Int )
decodeMeshFace =
    Decode.map3 (\i j k -> ( i, j, k ))
        (Decode.index 0 Decode.int)
        (Decode.index 1 Decode.int)
        (Decode.index 2 Decode.int)


decodeTriangularMesh : Decoder vertex -> Decoder (TriangularMesh vertex)
decodeTriangularMesh decodeVertex =
    Decode.map2 TriangularMesh.indexed
        (Decode.field "vertices" (Decode.array decodeVertex))
        (Decode.field "faces" (Decode.list decodeMeshFace))


{-| An indexed mesh, with whichever of the optional fields it has.
-}
indexedMesh : (TriangularMesh vertex -> Mesh coordinates attributes) -> Decoder vertex -> Decoder (Mesh coordinates attributes)
indexedMesh toMesh decodeVertex =
    Decode.map5
        (\triangularMesh morphTargets joints colors cullBackFaces ->
            toMesh triangularMesh
                |> applyIf morphTargets Mesh.withMorphTargets
                |> applyIf joints Mesh.withSkin
                |> applyIf colors Mesh.withVertexColors
                |> (if cullBackFaces == Just True then
                        Mesh.cullBackFaces

                    else
                        identity
                   )
        )
        (decodeTriangularMesh decodeVertex)
        (optionalField "morphTargets" (Decode.list (Decode.array decodeMorphDelta)))
        (optionalField "joints" (Decode.array decodeJointWeights))
        (optionalField "colors" (Decode.array decodeColor))
        (optionalField "cullBackFaces" Decode.bool)


applyIf : Maybe a -> (a -> b -> b) -> b -> b
applyIf maybeValue f value =
    case maybeValue of
        Just given ->
            f given value

        Nothing ->
            value


{-| A field that may be missing, but has to be valid if it's there.
-}
optionalField : String -> Decoder a -> Decoder (Maybe a)
optionalField name decoder =
    Decode.value
        |> Decode.andThen
            (\value ->
                case Decode.decodeValue (Decode.field name Decode.value) value of
                    Ok _ ->
                        Decode.field name (Decode.map Just decoder)

                    Err _ ->
                        Decode.succeed Nothing
            )


floatOrZero : String -> Decoder Float
floatOrZero name =
    Decode.map (Maybe.withDefault 0) (optionalField name Decode.float)


decodeMorphDelta : Decoder (Mesh.MorphDelta coordinates)
decodeMorphDelta =
    let
        vector toVector prefix =
            Decode.map3 toVector
                (floatOrZero (prefix ++ "x"))
                (floatOrZero (prefix ++ "y"))
                (floatOrZero (prefix ++ "z"))
    in
    Decode.map3 (\position normal tangent -> { position = position, normal = normal, tangent = tangent })
        (vector Vector3d.meters "")
        (vector Vector3d.unitless "n")
        (vector Vector3d.unitless "t")


decodeJointWeights : Decoder Mesh.JointWeights
decodeJointWeights =
    Decode.list
        (Decode.map2 (\joint weight -> { joint = joint, weight = weight })
            (Decode.field "joint" Decode.int)
            (Decode.field "weight" Decode.float)
        )


decodeColor : Decoder Color
decodeColor =
    Decode.map4 Color.rgba
        (Decode.field "r" Decode.float)
        (Decode.field "g" Decode.float)
        (Decode.field "b" Decode.float)
        (Decode.map (Maybe.withDefault 1) (optionalField "a" Decode.float))


decodeUniformVertex : Decoder { position : Point3d Meters coordinates, normal : Vector3d Unitless coordinates }
decodeUniformVertex =
    Decode.map2 (\position normal -> { position = position, normal = normal })
        decodePoint
        decodeNormal


decodeUnlitVertex : Decoder { position : Point3d Meters coordinates, uv : ( Float, Float ) }
decodeUnlitVertex =
    Decode.map2 (\position uv -> { position = position, uv = uv })
        decodePoint
        decodeUv


decodeTexturedVertex : Decoder { position : Point3d Meters coordinates, normal : Vector3d Unitless coordinates, uv : ( Float, Float ) }
decodeTexturedVertex =
    Decode.map3 (\position normal uv -> { position = position, normal = normal, uv = uv })
        decodePoint
        decodeNormal
        decodeUv


type alias BumpyVertex coordinates =
    { position : Point3d Meters coordinates
    , normal : Vector3d Unitless coordinates
    , uv : ( Float, Float )
    , secondUv : Maybe ( Float, Float )
    , tangent : Vector3d Unitless coordinates
    , tangentBasisIsRightHanded : Bool
    }


decodeBumpyVertex : Decoder (BumpyVertex coordinates)
decodeBumpyVertex =
    Decode.map5
        (\position normal uv secondUv ( tangent, rightHanded ) ->
            { position = position
            , normal = normal
            , uv = uv
            , secondUv = secondUv
            , tangent = tangent
            , tangentBasisIsRightHanded = rightHanded
            }
        )
        decodePoint
        decodeNormal
        decodeUv
        (Decode.map2 (Maybe.map2 Tuple.pair) (optionalField "u2" Decode.float) (optionalField "v2" Decode.float))
        (Decode.map4 (\x y z w -> ( Vector3d.unitless x y z, w >= 0 ))
            (Decode.field "tx" Decode.float)
            (Decode.field "ty" Decode.float)
            (Decode.field "tz" Decode.float)
            (Decode.field "tw" Decode.float)
        )


{-| Decode a mesh of points, passing in the point radius to use. This expects
JSON of the form

    [ { "x" : x1, "y" : y1, "z" : z1 }
    , { "x" : x2, "y" : y2, "z" : z2 }
    , ...
    ]

Corresponds to [`Mesh.points`](Scene3d-Mesh#points).

-}
points : { radius : Quantity Float Pixels } -> Decoder (Mesh.Plain coordinates)
points radius =
    Decode.map (Mesh.points radius) (Decode.list decodePoint)


{-| Decode a mesh of line segments. This expects JSON of the form

    [ [ { "x" : x1, "y" : y1, "z" : z1 }
      , { "x" : x2, "y" : y2, "z" : z2 }
      ]
    , [ { "x" : x3, "y" : y3, "z" : z3 }
      , { "x" : x4, "y" : y4, "z" : z4 }
      ]
    , ...
    ]

Corresponds to [`Mesh.lineSegments`](Scene3d-Mesh#lineSegments).

-}
lineSegments : Decoder (Mesh.Plain coordinates)
lineSegments =
    Decode.map Mesh.lineSegments (Decode.list decodeLineSegment)


{-| Decode a polyline mesh. This expects JSON of the form

    [ { "x" : x1, "y" : y1, "z" : z1 }
    , { "x" : x2, "y" : y2, "z" : z2 }
    , ...
    ]

Corresponds to [`Mesh.polyline`](Scene3d-Mesh#polyline).

-}
polyline : Decoder (Mesh.Plain coordinates)
polyline =
    Decode.map Mesh.polyline (Decode.map Polyline3d.fromVertices (Decode.list decodePoint))


{-| Decode a mesh of triangles. This expects JSON of the form

    [ [ { "x" : x1, "y" : y1, "z" : z1 }
      , { "x" : x2, "y" : y2, "z" : z2 }
      , { "x" : x3, "y" : y3, "z" : z3 }
      ]
    , [ { "x" : x4, "y" : y4, "z" : z4 }
      , { "x" : x5, "y" : y5, "z" : z5 }
      , { "x" : x6, "y" : y6, "z" : z6 }
      ]
    , ...
    ]

Corresponds to [`Mesh.triangles`](Scene3d-Mesh#triangles).

-}
triangles : Decoder (Mesh.Plain coordinates)
triangles =
    Decode.map Mesh.triangles (Decode.list decodeTriangle)


{-| Decode a mesh of facets. This expects JSON of the form

    [ [ { "x" : x1, "y" : y1, "z" : z1 }
      , { "x" : x2, "y" : y2, "z" : z2 }
      , { "x" : x3, "y" : y3, "z" : z3 }
      ]
    , [ { "x" : x4, "y" : y4, "z" : z4 }
      , { "x" : x5, "y" : y5, "z" : z5 }
      , { "x" : x6, "y" : y6, "z" : z6 }
      ]
    , ...
    ]

Corresponds to [`Mesh.facets`](Scene3d-Mesh#facets).

-}
facets : Decoder (Mesh.Uniform coordinates)
facets =
    Decode.map Mesh.facets (Decode.list decodeTriangle)


{-| Decode an indexed mesh of triangles where each vertex is of the form

    { "x" : x, "y" : y, "z" : z }

Corresponds to [`Mesh.indexedTriangles`](Scene3d-Mesh#indexedTriangles).

-}
indexedTriangles : Decoder (Mesh.Plain coordinates)
indexedTriangles =
    indexedMesh Mesh.indexedTriangles decodePoint


{-| Decode an indexed mesh of facets where each vertex is of the form

    { "x" : x, "y" : y, "z" : z }

Corresponds to [`Mesh.indexedFacets`](Scene3d-Mesh#indexedFacets). (Meshes
made with `Mesh.indexedFacets` are encoded as a list of triangles, so decode those with [`facets`](#facets).)

-}
indexedFacets : Decoder (Mesh.Uniform coordinates)
indexedFacets =
    indexedMesh Mesh.indexedFacets decodePoint


{-| Decode an indexed mesh of faces where each vertex is of the form

    { "x" : x
    , "y" : y
    , "z" : z
    , "nx" : nx
    , "ny" : ny
    , "nz" : nz
    }

Corresponds to [`Mesh.indexedFaces`](Scene3d-Mesh#indexedFaces).

-}
indexedFaces : Decoder (Mesh.Uniform coordinates)
indexedFaces =
    indexedMesh Mesh.indexedFaces decodeUniformVertex


{-| Decode an indexed mesh of textured triangles where each vertex is of the
form

    { "x" : x
    , "y" : y
    , "z" : z
    , "u" : u
    , "v" : v
    }

Corresponds to [`Mesh.texturedTriangles`](Scene3d-Mesh#texturedTriangles).

-}
texturedTriangles : Decoder (Mesh.Unlit coordinates)
texturedTriangles =
    indexedMesh Mesh.texturedTriangles decodeUnlitVertex


{-| Decode an indexed mesh of textured facets where each vertex is of the
form

    { "x" : x
    , "y" : y
    , "z" : z
    , "u" : u
    , "v" : v
    }

Corresponds to [`Mesh.texturedFacets`](Scene3d-Mesh#texturedFacets).

-}
texturedFacets : Decoder (Mesh.Textured coordinates)
texturedFacets =
    indexedMesh Mesh.texturedFacets decodeUnlitVertex


{-| Decode an indexed mesh of textured faces where each vertex is of the
form

    { "x" : x
    , "y" : y
    , "z" : z
    , "nx" : nx
    , "ny" : ny
    , "nz" : nz
    , "u" : u
    , "v" : v
    }

Corresponds to [`Mesh.texturedFaces`](Scene3d-Mesh#texturedFaces).

-}
texturedFaces : Decoder (Mesh.Textured coordinates)
texturedFaces =
    indexedMesh Mesh.texturedFaces decodeTexturedVertex


{-| Decode an indexed mesh of bumpy faces where each vertex is of the form

    { "x" : x
    , "y" : y
    , "z" : z
    , "nx" : nx
    , "ny" : ny
    , "nz" : nz
    , "tx" : tx
    , "ty" : ty
    , "tz" : tz
    , "tw" : tw
    , "u" : u
    , "v" : v
    }

where `tw` is 1 if the tangent basis is right-handed and -1 if not. If every
vertex also has `"u2"` and `"v2"`, they're its second texture coordinates.

Corresponds to [`Mesh.bumpyFaces`](Scene3d-Mesh#bumpyFaces) (and
[`Mesh.bumpyFacesWithSecondUvs`](Scene3d-Mesh#bumpyFacesWithSecondUvs)).

-}
bumpyFaces : Decoder (Mesh.Bumpy coordinates)
bumpyFaces =
    indexedMesh bumpyMesh decodeBumpyVertex


bumpyMesh : TriangularMesh (BumpyVertex coordinates) -> Mesh.Bumpy coordinates
bumpyMesh triangularMesh =
    let
        withSecondUv vertex =
            Maybe.map
                (\secondUv ->
                    { position = vertex.position
                    , normal = vertex.normal
                    , uv = vertex.uv
                    , secondUv = secondUv
                    , tangent = vertex.tangent
                    , tangentBasisIsRightHanded = vertex.tangentBasisIsRightHanded
                    }
                )
                vertex.secondUv

        withoutSecondUv vertex =
            { position = vertex.position
            , normal = vertex.normal
            , uv = vertex.uv
            , tangent = vertex.tangent
            , tangentBasisIsRightHanded = vertex.tangentBasisIsRightHanded
            }

        vertices =
            TriangularMesh.vertices triangularMesh

        secondUvVertices =
            Array.toList vertices |> List.filterMap withSecondUv
    in
    if not (Array.isEmpty vertices) && List.length secondUvVertices == Array.length vertices then
        Mesh.bumpyFacesWithSecondUvs
            (TriangularMesh.indexed (Array.fromList secondUvVertices) (TriangularMesh.faceIndices triangularMesh))

    else
        Mesh.bumpyFaces (TriangularMesh.mapVertices withoutSecondUv triangularMesh)


{-| Decode a [`Shadow`](Scene3d-Mesh#Shadow) value. This expects a mesh in the
same form as [`indexedFaces`](#indexedFaces), but the mesh itself has to be
constructed in a very special way that generates a large number of auxiliary
zero-area faces. In general you should only use this to decode a value produced
by [`Encode.shadow`](Scene3d-Mesh-Encode#shadow). `null` decodes to an empty shadow.
-}
shadow : Decoder (Mesh.Shadow coordinates)
shadow =
    Decode.oneOf
        [ Decode.null Types.EmptyShadow
        , Decode.map
            (\triangularMesh ->
                let
                    vertices =
                        Array.toList (TriangularMesh.vertices triangularMesh)
                in
                case BoundingBox3d.hullOfN (\vertex -> Point3d.fromMeters vertex.position) vertices of
                    Just meshBounds ->
                        Types.shadowFromMesh meshBounds triangularMesh

                    Nothing ->
                        Types.EmptyShadow
            )
            (decodeTriangularMesh decodeShadowVertex)
        ]


decodeShadowVertex : Decoder { position : Types.Xyz, normal : Types.Xyz }
decodeShadowVertex =
    Decode.map6
        (\x y z nx ny nz ->
            { position = { x = x, y = y, z = z }
            , normal = { x = nx, y = ny, z = nz }
            }
        )
        (Decode.field "x" Decode.float)
        (Decode.field "y" Decode.float)
        (Decode.field "z" Decode.float)
        (Decode.field "nx" Decode.float)
        (Decode.field "ny" Decode.float)
        (Decode.field "nz" Decode.float)
