module Gltf exposing
    ( Gltf, SceneCoordinates, load, decode, Error(..), errorToString
    , scenes, sceneIndex, withScene
    , primitives, boundingBox, Primitive, Topology(..), Vertex, MorphDelta, JointWeights, withTangents
    , Material, AlphaMode(..), TextureRef, Texture, Image(..), Sampler, Filter(..), Wrap(..), UvTransform, Rgb, Rgba
    , materials, variants
    , cameras, Camera
    , lights, Light, LightKind(..)
    , meshes, MeshCoordinates, Animation, animations, animationName, animationDuration
    , Pose, restPose, animate, withVariant, placements, Placement, posedCameras, posedLights
    )

{-| Decode [glTF](https://www.khronos.org/gltf/) 2.0 files (`.gltf` with
separate or embedded buffers and images, or binary `.glb`) into plain data:
triangle meshes made of [`elm-geometry`](https://package.elm-lang.org/packages/ianmackenzie/elm-geometry/latest/)
points and vectors, and glTF's materials, cameras and lights.

This module doesn't depend on any renderer (like [`elm-obj-file`](https://package.elm-lang.org/packages/w0rm/elm-obj-file/latest/)).
To draw a glTF scene with `elm-3d-scene`, see `Scene3d.Gltf`.

Everything is in the scene's own coordinate system,
[`SceneCoordinates`](#SceneCoordinates), where Y is up and positions are in
meters. For static scenes, the node hierarchy is flattened:
each [`Primitive`](#Primitive) (a piece of a mesh with one material) from
[`primitives`](#primitives) already has its node's transformation applied to
its vertices, and each camera and light is placed where its node puts it. For
[animation](#animation), meshes come in their own coordinates, to be placed
where the nodes of a [`Pose`](#Pose) put them.

Besides the core of glTF 2.0 (including sparse accessors, triangle strips and
fans, points and lines, vertex colors, morph targets, skins and animations),
these extensions are supported: `KHR_lights_punctual`, `KHR_texture_transform`,
`KHR_mesh_quantization`, `EXT_meshopt_compression` and
`KHR_meshopt_compression`, `EXT_mesh_gpu_instancing`, `KHR_node_visibility`,
`KHR_animation_pointer`, `KHR_materials_variants`, `EXT_texture_webp` and
`EXT_texture_avif` (for browsers that can decode those images), and the
material extensions listed under [`Material`](#Material). Files that require
other extensions (like Draco or KTX2 compression) fail to decode.

@docs Gltf, SceneCoordinates, load, decode, Error, errorToString


# Scenes

@docs scenes, sceneIndex, withScene


# Meshes

@docs primitives, boundingBox, Primitive, Topology, Vertex, MorphDelta, JointWeights, withTangents


# Materials

@docs Material, AlphaMode, TextureRef, Texture, Image, Sampler, Filter, Wrap, UvTransform, Rgb, Rgba
@docs materials, variants


# Cameras

@docs cameras, Camera


# Lights

@docs lights, Light, LightKind


# Animation

@docs meshes, MeshCoordinates, Animation, animations, animationName, animationDuration
@docs Pose, restPose, animate, withVariant, placements, Placement, posedCameras, posedLights

-}

import Angle exposing (Angle)
import Array exposing (Array)
import Bitwise
import BoundingBox3d exposing (BoundingBox3d)
import Bytes exposing (Bytes)
import Bytes.Decode as BD
import Bytes.Encode as BE
import Camera3d exposing (Camera3d)
import Dict exposing (Dict)
import Direction3d exposing (Direction3d)
import Duration exposing (Duration)
import Frame3d exposing (Frame3d)
import Gltf.Meshopt as Meshopt
import Http
import Illuminance exposing (Illuminance)
import Json.Decode as JD
import Length exposing (Length, Meters)
import LuminousIntensity exposing (LuminousIntensity)
import Math.Matrix4 exposing (Mat4)
import Point3d exposing (Point3d)
import Quantity exposing (Unitless)
import SketchPlane3d
import Task exposing (Task)
import TriangularMesh exposing (TriangularMesh)
import Vector3d exposing (Vector3d)



-- PUBLIC TYPES


{-| A decoded glTF file, showing one of its [scenes](#scenes) (the file's
default scene, or else its first one).
-}
type Gltf
    = Gltf
        { meshes : Array (List (Primitive MeshCoordinates))
        , meshNames : Array String
        , meshWeights : Array (List Float)
        , nodes : Array Node
        , roots : List Int
        , scene : Int
        , scenes : Array { name : String, roots : List Int }
        , cameras : Array CameraInfo
        , lights : Array LightInfo
        , animations : List Animation
        , skins : Array Skin
        , materials : Array Material
        , variants : List String

        -- `EXT_mesh_gpu_instancing`: the transformations of each instance of
        -- a node's mesh, relative to the node
        , instances : Dict Int (List Matrix)

        -- the bounding box of the shown scene (at rest), computed once since
        -- it needs every vertex placed
        , bounds : Maybe (BoundingBox3d Meters SceneCoordinates)

        -- the placements of the shown scene at rest, computed once since
        -- they need every node's transformation (see `restPose`)
        , restPlacements : List (Placement SceneCoordinates)
        }


{-| The coordinate system of a glTF scene: Y is up, the front of a model faces
+Z, and positions are in meters. To use a scene in a Z-up world, place what you
get from it in a frame that stands it upright (facing -Y):

    Frame3d.atPoint position
        |> Frame3d.rotateAroundOwn Frame3d.xAxis (Angle.degrees 90)

-}
type SceneCoordinates
    = SceneCoordinates


{-| A skin: the nodes of its joints, and the inverse of each joint's
transformation when the mesh was bound to it.
-}
type alias Skin =
    { joints : List Int
    , inverseBindMatrices : List Matrix
    }


{-| A piece of a mesh with one material, placed in the scene.

Vertices always have normals (computed from the faces if the file has none,
giving each triangle its own vertices). `hasUvs`, `hasSecondUvs` and
`hasTangents` say whether the file gave texture coordinates (`TEXCOORD_0` and
`TEXCOORD_1`) and tangents; the corresponding vertex fields are zero (or an
arbitrary tangent) otherwise. Use [`withTangents`](#withTangents) to compute
missing tangents.

Triangles are counterclockwise seen from the front, even for mirrored nodes.
For primitives that are [points or lines](#Topology), the mesh has the vertices
but no faces.

`hasColors` says whether the file gave vertex colors (`COLOR_0`); vertices
without them are white.

`materialIndex` is the index of the material in the file (see
[`materials`](#materials)), if the primitive has one, and `variants` the
material it has in each of the file's [variants](#variants) that change it.

`morphTargets` are the primitive's [morph targets](#MorphDelta), and `skin`
says which joints move each vertex of a skinned primitive (from `JOINTS_0` and
`WEIGHTS_0`, and `JOINTS_1` and `WEIGHTS_1` for up to eight joints). The primitives from [`primitives`](#primitives) are already
morphed by their node's (or mesh's) weights, and skinned primitives are
already posed by their skeleton (so they have no `skin`).

-}
type alias Primitive coordinates =
    { name : String
    , mesh : TriangularMesh (Vertex coordinates)
    , hasUvs : Bool
    , hasSecondUvs : Bool
    , hasTangents : Bool
    , topology : Topology
    , hasColors : Bool
    , material : Material
    , materialIndex : Maybe Int
    , variants : Dict Int Int
    , morphTargets : List (Array (MorphDelta coordinates))
    , skin : Maybe (Array JointWeights)
    }


{-| What a [`Primitive`](#Primitive) draws: triangles (the faces of its mesh),
line segments between pairs of its vertices (by their index; line strips and
loops are turned into separate segments), or its vertices as points.
-}
type Topology
    = Triangles
    | Lines (List ( Int, Int ))
    | Points


{-| Which joints of its node's skin move a vertex of a skinned
[`Primitive`](#Primitive) (as indices into the skin's joints, up to four), and
how much each of them does.
-}
type alias JointWeights =
    List { joint : Int, weight : Float }


{-| How a morph target moves one vertex of a [`Primitive`](#Primitive):
offsets of its position, normal and tangent (zero for those the file doesn't
give), multiplied by the target's weight. Each of a primitive's `morphTargets`
has one per vertex, in the order of the mesh's vertices.
-}
type alias MorphDelta coordinates =
    { position : Vector3d Meters coordinates
    , normal : Vector3d Unitless coordinates
    , tangent : Vector3d Unitless coordinates
    }


{-| A vertex of a [`Primitive`](#Primitive). The bitangent is
`cross normal tangent`, reversed if `tangentBasisIsRightHanded` is false; like
in glTF it points towards decreasing `v`, up in the image.
-}
type alias Vertex coordinates =
    { position : Point3d Meters coordinates
    , normal : Vector3d Unitless coordinates
    , uv : ( Float, Float )
    , uv1 : ( Float, Float )
    , tangent : Vector3d Unitless coordinates
    , tangentBasisIsRightHanded : Bool
    , color : Rgba
    }


{-| A glTF material: the metallic-roughness model and the properties of the
material extensions (`KHR_materials_specular`, `_ior`, `_clearcoat`, `_sheen`,
`_anisotropy`, `_transmission`, `_volume`, `_emissive_strength`,
`_iridescence`, `_dispersion` and `_diffuse_transmission`), which are `Nothing`
when the material doesn't use them. `unlit` is true for `KHR_materials_unlit`
materials, which are just their base color.

Materials using the archived `KHR_materials_pbrSpecularGlossiness` are
converted to the metallic-roughness model: the diffuse color becomes the base
color, the specular color becomes `specular` (with an index of refraction that
makes it the reflectance head on) and the glossiness is the roughness reversed
(except for the glossiness texture, which is ignored). Dassault Systèmes'
translucency (`3DS_materials_translucency` in a material's `extras`, as in the
Enterprise PBR validation scenes) becomes `diffuseTransmission`.

Colors are linear RGB(A). A texture is multiplied by its factor; the `scale`
of a `normalTexture` is its normal scale, and that of `occlusionTexture` its
strength.

-}
type alias Material =
    { name : String
    , baseColorFactor : Rgba
    , baseColorTexture : Maybe TextureRef
    , metallicFactor : Float
    , roughnessFactor : Float
    , metallicRoughnessTexture : Maybe TextureRef
    , normalTexture : Maybe TextureRef
    , occlusionTexture : Maybe TextureRef
    , emissiveFactor : Rgb
    , emissiveTexture : Maybe TextureRef
    , emissiveStrength : Float
    , alphaMode : AlphaMode
    , doubleSided : Bool
    , specular : Maybe { factor : Float, texture : Maybe TextureRef, colorFactor : Rgb, colorTexture : Maybe TextureRef }
    , ior : Maybe Float
    , clearcoat :
        Maybe
            { factor : Float
            , texture : Maybe TextureRef
            , roughnessFactor : Float
            , roughnessTexture : Maybe TextureRef
            , normalTexture : Maybe TextureRef
            }
    , sheen : Maybe { colorFactor : Rgb, colorTexture : Maybe TextureRef, roughnessFactor : Float, roughnessTexture : Maybe TextureRef }
    , anisotropy : Maybe { strength : Float, rotation : Float, texture : Maybe TextureRef }
    , transmission : Maybe { factor : Float, texture : Maybe TextureRef }
    , volume :
        Maybe
            { thicknessFactor : Float
            , thicknessTexture : Maybe TextureRef
            , attenuationDistance : Maybe Float
            , attenuationColor : Rgb
            }
    , iridescence :
        Maybe
            { factor : Float
            , texture : Maybe TextureRef
            , ior : Float
            , thicknessMinimum : Float
            , thicknessMaximum : Float
            , thicknessTexture : Maybe TextureRef
            }
    , dispersion : Maybe Float
    , diffuseTransmission : Maybe { factor : Float, texture : Maybe TextureRef, colorFactor : Rgb, colorTexture : Maybe TextureRef }
    , unlit : Bool
    }


{-| How the alpha of the base color is used: ignored, as a cutoff below which
the surface is see-through, or for blending.
-}
type AlphaMode
    = Opaque
    | Mask Float
    | Blend


{-| A use of a texture by a material property: which set of texture
coordinates it uses (0 or 1), its `KHR_texture_transform`, and its scale (see
[`Material`](#Material)).
-}
type alias TextureRef =
    { texture : Texture
    , texCoord : Int
    , transform : Maybe UvTransform
    , scale : Float
    }


{-| An image and how to sample it. `index` is the texture's index in the file,
so that renderers can load each texture once.
-}
type alias Texture =
    { index : Int
    , image : Image
    , sampler : Sampler
    }


{-| An image, either embedded in the file (or a `data:` URI) or at a URL
(relative to the URL the file was loaded from by [`load`](#load), or exactly as
in the file for [`decode`](#decode)). `index` is the image's index in the file.
-}
type Image
    = EmbeddedImage { index : Int, mimeType : String, bytes : Bytes }
    | ExternalImage { index : Int, url : String }


{-| Texture filtering and wrapping. Texture coordinates start at the top left
of the image.
-}
type alias Sampler =
    { magFilter : Filter
    , minFilter : Filter
    , mipmapFilter : Maybe Filter
    , wrapS : Wrap
    , wrapT : Wrap
    }


{-| -}
type Filter
    = Nearest
    | Linear


{-| -}
type Wrap
    = ClampToEdge
    | MirroredRepeat
    | Repeat


{-| A `KHR_texture_transform`: texture coordinates are scaled, then rotated
(by `rotation` radians), then offset.
-}
type alias UvTransform =
    { offset : ( Float, Float )
    , rotation : Float
    , scale : ( Float, Float )
    }


{-| -}
type alias Rgb =
    { red : Float, green : Float, blue : Float }


{-| -}
type alias Rgba =
    { red : Float, green : Float, blue : Float, alpha : Float }


{-| A camera of the scene. `aspectRatio` is the width to height ratio of the
viewport, if the file specifies one; `clipDepth` and `farClipDepth` are the
distances of the near and far clipping planes.
-}
type alias Camera coordinates =
    { name : String
    , camera : Camera3d Meters coordinates
    , aspectRatio : Maybe Float
    , clipDepth : Length
    , farClipDepth : Maybe Length
    }


{-| A `KHR_lights_punctual` light. `color` is a linear RGB multiplier of the
intensity. Directional and spot lights shine in `direction`; `range` is the
distance beyond which a point or spot light has no effect, if any.
-}
type alias Light coordinates =
    { name : String
    , kind : LightKind
    , color : Rgb
    , range : Maybe Length
    , position : Point3d Meters coordinates
    , direction : Direction3d coordinates
    }


{-| A light's type and intensity. Spot light cone angles are measured from the
middle of the cone; the light fades out between the inner and outer angle.
-}
type LightKind
    = DirectionalLight Illuminance
    | PointLight LuminousIntensity
    | SpotLight LuminousIntensity { innerConeAngle : Angle, outerConeAngle : Angle }


{-| -}
type Error
    = HttpError String Http.Error
    | InvalidFile String String


{-| -}
errorToString : Error -> String
errorToString error =
    case error of
        HttpError url httpError ->
            "Couldn't load "
                ++ url
                ++ ": "
                ++ (case httpError of
                        Http.BadUrl _ ->
                            "bad URL"

                        Http.Timeout ->
                            "timeout"

                        Http.NetworkError ->
                            "network error"

                        Http.BadStatus status ->
                            "status " ++ String.fromInt status

                        Http.BadBody body ->
                            body
                   )

        InvalidFile url message ->
            "Invalid glTF file " ++ url ++ ": " ++ message



-- PUBLIC API


{-| Load a `.gltf` or `.glb` file from a URL, along with the buffers it refers to
(relative to its URL). Images are not loaded: external images are given as
URLs (see [`Image`](#Image)).
-}
load : String -> Task Error Gltf
load url =
    getBytes url
        |> Task.andThen
            (\bytes ->
                case parseContainer bytes |> Result.andThen decodeDocument of
                    Ok ( document, binaryChunk ) ->
                        loadBuffers url document binaryChunk
                            |> Task.andThen
                                (\buffers ->
                                    case build (resolveUri url) document buffers of
                                        Ok gltf ->
                                            Task.succeed gltf

                                        Err message ->
                                            Task.fail (InvalidFile url message)
                                )

                    Err message ->
                        Task.fail (InvalidFile url message)
            )


{-| Decode a self-contained file: a `.glb` file, or a `.gltf` file whose
buffers are `data:` URIs. Images at URLs keep their URLs exactly as in the
file.
-}
decode : Bytes -> Result String Gltf
decode bytes =
    parseContainer bytes
        |> Result.andThen decodeDocument
        |> Result.andThen
            (\( document, binaryChunk ) ->
                embeddedBuffers document binaryChunk
                    |> Result.andThen (build identity document)
            )


{-| The names of the file's scenes (empty for unnamed ones), in order.
-}
scenes : Gltf -> List String
scenes (Gltf gltf) =
    List.map .name (Array.toList gltf.scenes)


{-| The index (in [`scenes`](#scenes)) of the scene shown: the file's default
scene (which isn't always the first), or the one picked with
[`withScene`](#withScene).
-}
sceneIndex : Gltf -> Int
sceneIndex (Gltf gltf) =
    gltf.scene


{-| Show another of the file's scenes (by its index in [`scenes`](#scenes)).
-}
withScene : Int -> Gltf -> Gltf
withScene index (Gltf gltf) =
    case Array.get index gltf.scenes of
        Just scene ->
            withBounds (Gltf { gltf | roots = scene.roots, scene = index })

        Nothing ->
            Gltf gltf


{-| All materials of the file, in order (as primitives' `materialIndex` and
`variants` refer to them).
-}
materials : Gltf -> List Material
materials (Gltf gltf) =
    Array.toList gltf.materials


{-| The names of the file's material variants (`KHR_materials_variants`), like
the colors a product comes in; see [`withVariant`](#withVariant).
-}
variants : Gltf -> List String
variants (Gltf gltf) =
    gltf.variants


{-| The primitives of all meshes of the scene, placed where their nodes put
them (without animation, with the default materials). Each instance of a node
with `EXT_mesh_gpu_instancing` gets its own copy.
-}
primitives : Gltf -> List (Primitive SceneCoordinates)
primitives (Gltf gltf) =
    let
        worldMatrices =
            worldMatricesOf gltf.nodes gltf.roots
    in
    placedNodes gltf.nodes gltf.roots
        |> List.concatMap
            (\( index, node, nodeMatrix ) ->
                List.concatMap (\matrix -> nodePrimitives gltf worldMatrices node matrix)
                    (case Dict.get index gltf.instances of
                        Just instances ->
                            List.map (multiply nodeMatrix) instances

                        Nothing ->
                            [ nodeMatrix ]
                    )
            )


nodePrimitives :
    { a | meshWeights : Array (List Float), skins : Array Skin, meshes : Array (List (Primitive MeshCoordinates)) }
    -> Dict Int Matrix
    -> Node
    -> Matrix
    -> List (Primitive coordinates)
nodePrimitives gltf worldMatrices node matrix =
    case node.mesh of
        Just mesh ->
            let
                weights =
                    nodeWeights gltf.meshWeights mesh node

                jointMatrices =
                    node.skin
                        |> Maybe.andThen (\index -> Array.get index gltf.skins)
                        |> Maybe.map (skinMatrices worldMatrices)

                place primitive =
                    case ( jointMatrices, primitive.skin ) of
                        ( Just joints, Just skin ) ->
                            -- skinned meshes are where their joints put them,
                            -- regardless of their node
                            placeIn (skinnedVertexMatrix joints skin) False node.name weights primitive

                        _ ->
                            let
                                normals =
                                    normalMatrix matrix
                            in
                            placeIn (\_ -> ( matrix, normals )) (determinant matrix < 0) node.name weights primitive
            in
            List.map place (Maybe.withDefault [] (Array.get mesh gltf.meshes))

        Nothing ->
            []


{-| The joint matrices of a skin: each joint's transformation (relative to the
scene) times its inverse bind matrix.
-}
skinMatrices : Dict Int Matrix -> Skin -> Array Matrix
skinMatrices worldMatrices skin =
    List.map2
        (\joint inverseBind ->
            multiply (Maybe.withDefault identityMatrix (Dict.get joint worldMatrices)) inverseBind
        )
        skin.joints
        (skin.inverseBindMatrices ++ List.repeat (List.length skin.joints - List.length skin.inverseBindMatrices) identityMatrix)
        |> Array.fromList


{-| Where a skin's joints are, and the index of each one's parent joint: the
nearest of its node's ancestors that is one of the joints.
-}
skeletonOf : Dict Int Int -> Dict Int Matrix -> Skin -> List { matrix : Mat4, parent : Maybe Int }
skeletonOf parents worldMatrices skin =
    let
        jointIndices =
            Dict.fromList (List.indexedMap (\index joint -> ( joint, index )) skin.joints)

        parentJoint depth node =
            case Dict.get node parents of
                Just parent ->
                    case Dict.get parent jointIndices of
                        Just index ->
                            Just index

                        Nothing ->
                            if depth > 64 then
                                Nothing

                            else
                                parentJoint (depth + 1) parent

                Nothing ->
                    Nothing
    in
    List.map
        (\joint ->
            { matrix = toMat4 (Maybe.withDefault identityMatrix (Dict.get joint worldMatrices))
            , parent = parentJoint 0 joint
            }
        )
        skin.joints


{-| The blend of a vertex's joint matrices, and its normal matrix.
-}
skinnedVertexMatrix : Array Matrix -> Array JointWeights -> Int -> ( Matrix, Matrix )
skinnedVertexMatrix joints skin index =
    let
        blended =
            Maybe.withDefault [] (Array.get index skin)
                |> List.take 4
                |> List.foldl
                    (\{ joint, weight } sum ->
                        case Array.get joint joints of
                            Just m ->
                                if weight == 0 then
                                    sum

                                else
                                    addMatrices sum (scaleMatrix weight m)

                            Nothing ->
                                sum
                    )
                    zeroMatrix
    in
    ( blended, normalMatrix blended )


zeroMatrix : Matrix
zeroMatrix =
    { m11 = 0, m12 = 0, m13 = 0, m14 = 0, m21 = 0, m22 = 0, m23 = 0, m24 = 0, m31 = 0, m32 = 0, m33 = 0, m34 = 0 }


addMatrices : Matrix -> Matrix -> Matrix
addMatrices a b =
    { m11 = a.m11 + b.m11
    , m12 = a.m12 + b.m12
    , m13 = a.m13 + b.m13
    , m14 = a.m14 + b.m14
    , m21 = a.m21 + b.m21
    , m22 = a.m22 + b.m22
    , m23 = a.m23 + b.m23
    , m24 = a.m24 + b.m24
    , m31 = a.m31 + b.m31
    , m32 = a.m32 + b.m32
    , m33 = a.m33 + b.m33
    , m34 = a.m34 + b.m34
    }


scaleMatrix : Float -> Matrix -> Matrix
scaleMatrix s m =
    { m11 = s * m.m11
    , m12 = s * m.m12
    , m13 = s * m.m13
    , m14 = s * m.m14
    , m21 = s * m.m21
    , m22 = s * m.m22
    , m23 = s * m.m23
    , m24 = s * m.m24
    , m31 = s * m.m31
    , m32 = s * m.m32
    , m33 = s * m.m33
    , m34 = s * m.m34
    }


toMat4 : Matrix -> Mat4
toMat4 m =
    { m11 = m.m11
    , m12 = m.m12
    , m13 = m.m13
    , m14 = m.m14
    , m21 = m.m21
    , m22 = m.m22
    , m23 = m.m23
    , m24 = m.m24
    , m31 = m.m31
    , m32 = m.m32
    , m33 = m.m33
    , m34 = m.m34
    , m41 = 0
    , m42 = 0
    , m43 = 0
    , m44 = 1
    }


{-| The bounding box of all primitives of the scene (without animation),
useful for placing a camera when the file doesn't have one.
-}
boundingBox : Gltf -> Maybe (BoundingBox3d Meters SceneCoordinates)
boundingBox (Gltf gltf) =
    gltf.bounds


{-| Compute what's kept about the shown scene at rest: its placements and
bounding box.
-}
withBounds : Gltf -> Gltf
withBounds ((Gltf gltf) as whole) =
    Gltf
        { gltf
            | restPlacements = computePlacements (restPoseOf whole Nothing)
            , bounds =
                case List.filterMap meshBounds (primitives whole) of
                    first :: rest ->
                        Just (BoundingBox3d.aggregate first rest)

                    [] ->
                        Nothing
        }


{-| The cameras of the scene, in the order of the scene's nodes (without
animation).
-}
cameras : Gltf -> List (Camera SceneCoordinates)
cameras gltf =
    posedCameras (restPose gltf)


{-| The lights of the scene, in the order of the scene's nodes (without
animation). Lights of hidden nodes (`KHR_node_visibility`) are left out.
-}
lights : Gltf -> List (Light SceneCoordinates)
lights gltf =
    posedLights (restPose gltf)


{-| Like [`cameras`](#cameras), where a pose puts them (and as animations
change them).
-}
posedCameras : Pose -> List (Camera SceneCoordinates)
posedCameras (Pose pose) =
    allPlacedNodes pose.nodes pose.roots
        |> List.filterMap
            (\placed ->
                Maybe.andThen (\camera -> Array.get camera pose.cameras) placed.node.camera
                    |> Maybe.map (toCamera placed.matrix)
            )


{-| Like [`lights`](#lights), where a pose puts them (and as animations change
them).
-}
posedLights : Pose -> List (Light SceneCoordinates)
posedLights (Pose pose) =
    placedNodes pose.nodes pose.roots
        |> List.filterMap
            (\( _, node, matrix ) ->
                Maybe.andThen (\light -> Array.get light pose.lights) node.light
                    |> Maybe.andThen (toLight matrix)
            )



-- ANIMATION AND POSES


{-| The coordinate system of a mesh before its node places it in the scene
(see [`meshes`](#meshes) and [`Placement`](#Placement)).
-}
type MeshCoordinates
    = MeshCoordinates Never


{-| The meshes of the file, with their primitives in their own coordinates
(including meshes that the scene doesn't use). `index` is the mesh's index in
the file, which [`placements`](#placements) refer to. A primitive is named
after its mesh, or is unnamed if the mesh has no name.

Use these with [`placements`](#placements) to draw animated scenes: upload each
mesh once and draw it at every placement. `weights` are the default weights of
the mesh's morph targets (empty if it has none, or the file doesn't give them).

-}
meshes : Gltf -> List { index : Int, name : String, primitives : List (Primitive MeshCoordinates), weights : List Float }
meshes (Gltf gltf) =
    Array.toList gltf.meshes
        |> List.indexedMap
            (\index meshPrimitives ->
                { index = index
                , name = Maybe.withDefault "" (Array.get index gltf.meshNames)
                , primitives = meshPrimitives
                , weights = Maybe.withDefault [] (Array.get index gltf.meshWeights)
                }
            )


{-| An animation of the file: a set of nodes whose translation, rotation,
scale or morph target weights change over time, and with
`KHR_animation_pointer`, properties of materials (factors, texture transforms
and so on), lights, cameras and the visibility of nodes.
-}
type Animation
    = Animation { name : String, duration : Float, channels : List Channel }


{-| The animations of the file.
-}
animations : Gltf -> List Animation
animations (Gltf gltf) =
    gltf.animations


{-| -}
animationName : Animation -> String
animationName (Animation animation) =
    animation.name


{-| How long an animation lasts: the time of its last keyframe.
-}
animationDuration : Animation -> Duration
animationDuration (Animation animation) =
    Duration.seconds animation.duration


{-| Where every node of a scene is: where the file puts them, changed by
[animations](#animate), along with everything else animations can change, and
which [material variant](#withVariant) is shown.
-}
type Pose
    = Pose
        { nodes : Array Node
        , roots : List Int
        , meshWeights : Array (List Float)
        , skins : Array Skin
        , materials : Array Material

        -- materials changed by animations
        , animatedMaterials : Dict Int ()
        , cameras : Array CameraInfo
        , lights : Array LightInfo
        , instances : Dict Int (List Matrix)
        , variant : Maybe Int

        -- the placements, when they're known (for the rest pose)
        , placements : Maybe (List (Placement SceneCoordinates))
        }


{-| The scene as the file puts it, without animation.
-}
restPose : Gltf -> Pose
restPose (Gltf gltf) =
    restPoseOf (Gltf gltf) (Just gltf.restPlacements)


restPoseOf : Gltf -> Maybe (List (Placement SceneCoordinates)) -> Pose
restPoseOf (Gltf gltf) knownPlacements =
    Pose
        { nodes = gltf.nodes
        , roots = gltf.roots
        , meshWeights = gltf.meshWeights
        , skins = gltf.skins
        , materials = gltf.materials
        , animatedMaterials = Dict.empty
        , cameras = gltf.cameras
        , lights = gltf.lights
        , instances = gltf.instances
        , variant = Nothing
        , placements = knownPlacements
        }


{-| Show one of the file's [material variants](#variants) (by its index), or
the default materials. Placements then say which variant to use.
-}
withVariant : Maybe Int -> Pose -> Pose
withVariant variant (Pose pose) =
    if variant == pose.variant then
        Pose pose

    else
        Pose
            { pose
                | variant = variant
                , placements = Maybe.map (List.map (\placement -> { placement | variant = variant })) pose.placements
            }


{-| Move the nodes of an animation to where they are at the given time, and
set their morph target weights (which
is clamped to the animation's duration; to loop, use something like
`Quantity.fractionalModBy (Gltf.animationDuration animation) time`).
Animations can be combined, like the separate animations of the parts of a
scene:

    List.foldl (\animation pose -> Gltf.animate animation time pose)
        (Gltf.restPose gltf)
        (Gltf.animations gltf)

-}
animate : Animation -> Duration -> Pose -> Pose
animate (Animation animation) time (Pose pose) =
    let
        seconds =
            clamp 0 animation.duration (Duration.inSeconds time)
    in
    case List.foldl (applyChannel seconds) (Pose pose) animation.channels of
        Pose animated ->
            -- moved nodes are placed anew
            Pose { animated | placements = Nothing }


{-| Where a node puts a mesh (see [`meshes`](#meshes)): the mesh is scaled along
its own axes, then placed in `frame`. The frame is left-handed when the node
mirrors the mesh. Shear (which only comes from non-uniformly scaled nodes with
rotated children) is left out. `weights` are the weights of the mesh's
[morph targets](#MorphDelta) (the node's, or its mesh's by default).

For skinned meshes, `joints` are the matrices of the skin's joints (each
joint's transformation times its inverse bind matrix), which take the mesh's
vertices to the scene directly (see [`JointWeights`](#JointWeights)); the frame
is then the scene's origin and the scale 1. `skeleton` has the transformation
of each of those joints relative to the scene (where its node is), and its
parent: the index of the nearest of its node's ancestors that is a joint too,
if any (for drawing the skeleton). Otherwise `joints` and `skeleton` are empty.

For nodes with `EXT_mesh_gpu_instancing`, `instances` places each copy of the
mesh in the scene (with a uniform scale, the average of the instance's scale
along its axes), instead of `frame` and `scale`; otherwise it's empty.

`variant` is the [material variant](#withVariant) to use (see the primitives'
`variants`), and `materials` are the materials changed by animations, by their
index (empty without `KHR_animation_pointer`); these are the same for every
placement of a pose.

-}
type alias Placement coordinates =
    { mesh : Int
    , node : Int
    , frame : Frame3d Meters coordinates { defines : MeshCoordinates }
    , scale : ( Float, Float, Float )
    , weights : List Float
    , joints : List Mat4
    , skeleton : List { matrix : Mat4, parent : Maybe Int }
    , instances : List { frame : Frame3d Meters coordinates { defines : MeshCoordinates }, scale : Float }
    , variant : Maybe Int
    , materials : Dict Int Material
    }


{-| Every mesh of a posed scene, where its node puts it, in the order of the
scene's nodes.
-}
placements : Pose -> List (Placement SceneCoordinates)
placements (Pose pose) =
    case pose.placements of
        Just known ->
            known

        Nothing ->
            computePlacements (Pose pose)


computePlacements : Pose -> List (Placement SceneCoordinates)
computePlacements (Pose pose) =
    let
        worldMatrices =
            worldMatricesOf pose.nodes pose.roots

        -- the parent of every node that has one
        parents =
            Array.foldl
                (\node ( index, acc ) -> ( index + 1, List.foldl (\child -> Dict.insert child index) acc node.children ))
                ( 0, Dict.empty )
                pose.nodes
                |> Tuple.second

        animatedMaterials =
            Dict.foldl
                (\index () acc ->
                    case Array.get index pose.materials of
                        Just material ->
                            Dict.insert index material acc

                        Nothing ->
                            acc
                )
                Dict.empty
                pose.animatedMaterials

        frameOf matrix parts =
            Frame3d.unsafe
                { originPoint = Point3d.meters matrix.m14 matrix.m24 matrix.m34
                , xDirection = Direction3d.unsafe parts.xAxis
                , yDirection = Direction3d.unsafe parts.yAxis
                , zDirection = Direction3d.unsafe parts.zAxis
                }

        instancesOf index matrix =
            case Dict.get index pose.instances of
                Just instances ->
                    List.map
                        (\instance ->
                            let
                                world =
                                    multiply matrix instance

                                parts =
                                    decompose world
                            in
                            { frame = frameOf world parts
                            , scale = (abs parts.scale.x + abs parts.scale.y + abs parts.scale.z) / 3
                            }
                        )
                        instances

                Nothing ->
                    []
    in
    placedNodes pose.nodes pose.roots
        |> List.filterMap
            (\( index, node, matrix ) ->
                Maybe.map
                    (\mesh ->
                        case node.skin |> Maybe.andThen (\skin -> Array.get skin pose.skins) of
                            Just skin ->
                                -- skinned meshes are where their joints put
                                -- them, regardless of their node
                                { mesh = mesh
                                , node = index
                                , frame = Frame3d.atOrigin
                                , scale = ( 1, 1, 1 )
                                , weights = nodeWeights pose.meshWeights mesh node
                                , joints = List.map toMat4 (Array.toList (skinMatrices worldMatrices skin))
                                , skeleton = skeletonOf parents worldMatrices skin
                                , instances = []
                                , variant = pose.variant
                                , materials = animatedMaterials
                                }

                            Nothing ->
                                let
                                    parts =
                                        decompose matrix
                                in
                                { mesh = mesh
                                , node = index
                                , frame = frameOf matrix parts
                                , scale = ( parts.scale.x, parts.scale.y, parts.scale.z )
                                , weights = nodeWeights pose.meshWeights mesh node
                                , joints = []
                                , skeleton = []
                                , instances = instancesOf index matrix
                                , variant = pose.variant
                                , materials = animatedMaterials
                                }
                    )
                    node.mesh
            )


{-| Compute tangents from the first set of texture coordinates, if the
primitive has texture coordinates but no tangents (otherwise it's returned
unchanged). Needed for normal mapping and anisotropy.
-}
withTangents : Primitive coordinates -> Primitive coordinates
withTangents primitive =
    if primitive.hasTangents || not primitive.hasUvs || primitive.topology /= Triangles then
        primitive

    else
        let
            faces =
                TriangularMesh.faceIndices primitive.mesh

            internal =
                Array.map
                    (\v ->
                        { position = Point3d.toMeters v.position
                        , normal = Vector3d.toUnitless v.normal
                        , uv = v.uv
                        , uv1 = v.uv1
                        , tangent = Nothing
                        , color = v.color
                        }
                    )
                    (TriangularMesh.vertices primitive.mesh)
        in
        { primitive
            | mesh = TriangularMesh.indexed (Array.map toVertex (computeTangents internal faces)) faces
            , hasTangents = True
        }



-- DOCUMENT


type alias Document =
    { scene : Int
    , scenes : Array { name : String, nodes : List Int }
    , nodes : Array Node
    , meshes : Array { name : String, primitives : List PrimitiveInfo, weights : List Float }
    , accessors : Array Accessor
    , bufferViews : Array BufferView
    , buffers : List (Maybe String)
    , materials : Array JD.Value
    , textures : Array { source : Maybe Int, sampler : Maybe Int }
    , images : Array ImageInfo
    , samplers : Array Sampler
    , cameras : Array CameraInfo
    , lights : Array LightInfo
    , animations : List AnimationInfo
    , skins : Array { joints : List Int, inverseBindMatrices : Maybe Int }
    , extensionsRequired : List String
    , variants : List String
    }


type alias AnimationInfo =
    { name : String
    , channels : List { sampler : Int, node : Maybe Int, path : String, pointer : Maybe String }
    , samplers : Array { input : Int, output : Int, interpolation : String }
    }


type alias Node =
    { name : String
    , children : List Int
    , mesh : Maybe Int
    , camera : Maybe Int
    , light : Maybe Int
    , local : Local

    -- morph target weights, if the node (or an animation) gives them
    , weights : Maybe (List Float)
    , skin : Maybe Int

    -- `KHR_node_visibility`
    , visible : Bool

    -- `EXT_mesh_gpu_instancing`: accessors of the instances' translation,
    -- rotation and scale
    , instancing : Dict String Int
    }


{-| A node's transformation relative to its parent. Animations only change
nodes given by translation, rotation and scale (as glTF requires); other
nodes are turned into those when animated (see `toTrs`).
-}
type Local
    = Trs { translation : Vec3, rotation : Quaternion, scale : Vec3 }
    | LocalMatrix Matrix


type alias Quaternion =
    { x : Float, y : Float, z : Float, w : Float }


type alias PrimitiveInfo =
    { attributes : Dict String Int
    , indices : Maybe Int
    , material : Maybe Int
    , mode : Int
    , targets : List (Dict String Int)

    -- `KHR_materials_variants`: the material of each variant
    , variants : List { material : Int, variants : List Int }
    }


type alias Accessor =
    { bufferView : Maybe Int
    , byteOffset : Int
    , componentType : Int
    , normalized : Bool
    , count : Int
    , components : Int
    , sparse : Maybe Sparse
    }


{-| Elements of an accessor that differ from its buffer view (or from zero):
their indices, and their values.
-}
type alias Sparse =
    { count : Int
    , indices : { bufferView : Int, byteOffset : Int, componentType : Int }
    , values : { bufferView : Int, byteOffset : Int }
    }


type alias BufferView =
    { buffer : Int
    , byteOffset : Int
    , byteLength : Int
    , byteStride : Maybe Int
    , meshopt : Maybe MeshoptView
    }


{-| A buffer view compressed with `EXT_meshopt_compression` or
`KHR_meshopt_compression`.
-}
type alias MeshoptView =
    { buffer : Int
    , byteOffset : Int
    , byteLength : Int
    , byteStride : Int
    , count : Int
    , mode : Meshopt.Mode
    , filter : Meshopt.Filter
    }


type alias ImageInfo =
    { uri : Maybe String
    , bufferView : Maybe Int
    , mimeType : Maybe String
    }


type CameraInfo
    = PerspectiveCamera { name : String, yfov : Float, aspectRatio : Maybe Float, znear : Float, zfar : Maybe Float }
    | OrthographicCamera { name : String, ymag : Float, znear : Float, zfar : Float }


type alias LightInfo =
    { name : String
    , type_ : String
    , color : List Float
    , intensity : Float
    , range : Maybe Float
    , innerConeAngle : Float
    , outerConeAngle : Float
    }


defaultMaterial : Material
defaultMaterial =
    { name = ""
    , baseColorFactor = { red = 1, green = 1, blue = 1, alpha = 1 }
    , baseColorTexture = Nothing
    , metallicFactor = 1
    , roughnessFactor = 1
    , metallicRoughnessTexture = Nothing
    , normalTexture = Nothing
    , occlusionTexture = Nothing
    , emissiveFactor = { red = 0, green = 0, blue = 0 }
    , emissiveTexture = Nothing
    , emissiveStrength = 1
    , alphaMode = Opaque
    , doubleSided = False
    , specular = Nothing
    , ior = Nothing
    , clearcoat = Nothing
    , sheen = Nothing
    , anisotropy = Nothing
    , transmission = Nothing
    , volume = Nothing
    , iridescence = Nothing
    , dispersion = Nothing
    , diffuseTransmission = Nothing
    , unlit = False
    }



-- JSON DECODING


optional : String -> JD.Decoder a -> a -> JD.Decoder a
optional name decoder default =
    JD.map (Maybe.withDefault default) (JD.maybe (JD.field name decoder))


maybeField : String -> JD.Decoder a -> JD.Decoder (Maybe a)
maybeField name decoder =
    JD.maybe (JD.field name decoder)


array : String -> JD.Decoder a -> JD.Decoder (Array a)
array name decoder =
    optional name (JD.array decoder) Array.empty


{-| Decode a field of the `extensions` object, if there is one.
-}
extension : String -> JD.Decoder a -> JD.Decoder (Maybe a)
extension name decoder =
    JD.maybe (JD.at [ "extensions", name ] decoder)


andMap : JD.Decoder a -> JD.Decoder (a -> b) -> JD.Decoder b
andMap =
    JD.map2 (|>)


documentDecoder : JD.Decoder Document
documentDecoder =
    JD.succeed Document
        |> andMap (optional "scene" JD.int 0)
        |> andMap
            (array "scenes"
                (JD.map2 (\name nodes -> { name = name, nodes = nodes })
                    (optional "name" JD.string "")
                    (optional "nodes" (JD.list JD.int) [])
                )
            )
        |> andMap (array "nodes" nodeDecoder)
        |> andMap
            (array "meshes"
                (JD.map3 (\name prims weights -> { name = name, primitives = prims, weights = weights })
                    (optional "name" JD.string "")
                    (JD.field "primitives" (JD.list primitiveDecoder))
                    (optional "weights" (JD.list JD.float) [])
                )
            )
        |> andMap (array "accessors" accessorDecoder)
        |> andMap (array "bufferViews" bufferViewDecoder)
        |> andMap (optional "buffers" (JD.list (maybeField "uri" JD.string)) [])
        |> andMap (array "materials" JD.value)
        |> andMap
            (array "textures"
                (JD.map4
                    (\source webp avif sampler ->
                        -- prefer images in formats that browsers decode
                        -- (and that are usually smaller) to the fallback
                        { source = firstJust [ webp, avif, source ], sampler = sampler }
                    )
                    (maybeField "source" JD.int)
                    (extension "EXT_texture_webp" (JD.field "source" JD.int))
                    (extension "EXT_texture_avif" (JD.field "source" JD.int))
                    (maybeField "sampler" JD.int)
                )
            )
        |> andMap
            (array "images"
                (JD.map3 ImageInfo
                    (maybeField "uri" JD.string)
                    (maybeField "bufferView" JD.int)
                    (maybeField "mimeType" JD.string)
                )
            )
        |> andMap (array "samplers" samplerDecoder)
        |> andMap (array "cameras" cameraDecoder)
        |> andMap
            (JD.map (Maybe.withDefault Array.empty)
                (extension "KHR_lights_punctual" (JD.field "lights" (JD.array lightDecoder)))
            )
        |> andMap (optional "animations" (JD.list animationDecoder) [])
        |> andMap
            (array "skins"
                (JD.map2 (\joints inverseBindMatrices -> { joints = joints, inverseBindMatrices = inverseBindMatrices })
                    (JD.field "joints" (JD.list JD.int))
                    (maybeField "inverseBindMatrices" JD.int)
                )
            )
        |> andMap (optional "extensionsRequired" (JD.list JD.string) [])
        |> andMap
            (JD.map (Maybe.withDefault [])
                (extension "KHR_materials_variants" (JD.field "variants" (JD.list (optional "name" JD.string ""))))
            )


firstJust : List (Maybe a) -> Maybe a
firstJust maybes =
    case maybes of
        (Just value) :: _ ->
            Just value

        Nothing :: rest ->
            firstJust rest

        [] ->
            Nothing


animationDecoder : JD.Decoder AnimationInfo
animationDecoder =
    JD.map3 AnimationInfo
        (optional "name" JD.string "")
        (optional "channels"
            (JD.list
                (JD.map4 (\sampler node path pointer -> { sampler = sampler, node = node, path = path, pointer = pointer })
                    (JD.field "sampler" JD.int)
                    (JD.at [ "target" ] (maybeField "node" JD.int))
                    (JD.at [ "target", "path" ] JD.string)
                    (JD.field "target" (extension "KHR_animation_pointer" (JD.field "pointer" JD.string)))
                )
            )
            []
        )
        (array "samplers"
            (JD.map3 (\input output interpolation -> { input = input, output = output, interpolation = interpolation })
                (JD.field "input" JD.int)
                (JD.field "output" JD.int)
                (optional "interpolation" JD.string "LINEAR")
            )
        )


nodeDecoder : JD.Decoder Node
nodeDecoder =
    JD.succeed Node
        |> andMap (optional "name" JD.string "")
        |> andMap (optional "children" (JD.list JD.int) [])
        |> andMap (maybeField "mesh" JD.int)
        |> andMap (maybeField "camera" JD.int)
        |> andMap (JD.map (Maybe.andThen identity) (extension "KHR_lights_punctual" (maybeField "light" JD.int)))
        |> andMap
            (JD.oneOf
                [ JD.field "matrix" (JD.list JD.float) |> JD.map (fromColumnMajor >> LocalMatrix)
                , JD.map3
                    (\translation rotation scale ->
                        Trs { translation = toVec3 translation, rotation = toQuaternion rotation, scale = toVec3 scale }
                    )
                    (optional "translation" (JD.list JD.float) [ 0, 0, 0 ])
                    (optional "rotation" (JD.list JD.float) [ 0, 0, 0, 1 ])
                    (optional "scale" (JD.list JD.float) [ 1, 1, 1 ])
                ]
            )
        |> andMap (maybeField "weights" (JD.list JD.float))
        |> andMap (maybeField "skin" JD.int)
        |> andMap (JD.map (Maybe.withDefault True) (extension "KHR_node_visibility" (optional "visible" JD.bool True)))
        |> andMap (JD.map (Maybe.withDefault Dict.empty) (extension "EXT_mesh_gpu_instancing" (optional "attributes" (JD.dict JD.int) Dict.empty)))


primitiveDecoder : JD.Decoder PrimitiveInfo
primitiveDecoder =
    JD.map6 PrimitiveInfo
        (JD.field "attributes" (JD.dict JD.int))
        (maybeField "indices" JD.int)
        (maybeField "material" JD.int)
        (optional "mode" JD.int 4)
        (optional "targets" (JD.list (JD.dict JD.int)) [])
        (JD.map (Maybe.withDefault [])
            (extension "KHR_materials_variants"
                (optional "mappings"
                    (JD.list
                        (JD.map2 (\material variantIndices -> { material = material, variants = variantIndices })
                            (JD.field "material" JD.int)
                            (optional "variants" (JD.list JD.int) [])
                        )
                    )
                    []
                )
            )
        )


accessorDecoder : JD.Decoder Accessor
accessorDecoder =
    JD.map7 Accessor
        (maybeField "bufferView" JD.int)
        (optional "byteOffset" JD.int 0)
        (JD.field "componentType" JD.int)
        (optional "normalized" JD.bool False)
        (JD.field "count" JD.int)
        (JD.field "type" JD.string
            |> JD.map
                (\type_ ->
                    case type_ of
                        "SCALAR" ->
                            1

                        "VEC2" ->
                            2

                        "VEC3" ->
                            3

                        "VEC4" ->
                            4

                        "MAT2" ->
                            4

                        "MAT3" ->
                            9

                        _ ->
                            16
                )
        )
        (maybeField "sparse"
            (JD.map3 (\count indices values -> { count = count, indices = indices, values = values })
                (JD.field "count" JD.int)
                (JD.field "indices"
                    (JD.map3 (\bufferView byteOffset componentType -> { bufferView = bufferView, byteOffset = byteOffset, componentType = componentType })
                        (JD.field "bufferView" JD.int)
                        (optional "byteOffset" JD.int 0)
                        (JD.field "componentType" JD.int)
                    )
                )
                (JD.field "values"
                    (JD.map2 (\bufferView byteOffset -> { bufferView = bufferView, byteOffset = byteOffset })
                        (JD.field "bufferView" JD.int)
                        (optional "byteOffset" JD.int 0)
                    )
                )
            )
        )


bufferViewDecoder : JD.Decoder BufferView
bufferViewDecoder =
    let
        meshopt =
            JD.succeed MeshoptView
                |> andMap (JD.field "buffer" JD.int)
                |> andMap (optional "byteOffset" JD.int 0)
                |> andMap (JD.field "byteLength" JD.int)
                |> andMap (JD.field "byteStride" JD.int)
                |> andMap (JD.field "count" JD.int)
                |> andMap
                    (JD.field "mode" JD.string
                        |> JD.andThen
                            (\mode ->
                                case mode of
                                    "ATTRIBUTES" ->
                                        JD.succeed Meshopt.Attributes

                                    "TRIANGLES" ->
                                        JD.succeed Meshopt.Triangles

                                    "INDICES" ->
                                        JD.succeed Meshopt.Indices

                                    _ ->
                                        JD.fail ("unknown meshopt mode " ++ mode)
                            )
                    )
                |> andMap
                    (optional "filter" JD.string "NONE"
                        |> JD.map
                            (\filter ->
                                case filter of
                                    "OCTAHEDRAL" ->
                                        Meshopt.Octahedral

                                    "QUATERNION" ->
                                        Meshopt.Quaternion

                                    "EXPONENTIAL" ->
                                        Meshopt.Exponential

                                    "COLOR" ->
                                        Meshopt.ColorFilter

                                    _ ->
                                        Meshopt.NoFilter
                            )
                    )
    in
    JD.map5 BufferView
        (JD.field "buffer" JD.int)
        (optional "byteOffset" JD.int 0)
        (JD.field "byteLength" JD.int)
        (maybeField "byteStride" JD.int)
        (JD.map2 firstJust2
            (extension "KHR_meshopt_compression" meshopt)
            (extension "EXT_meshopt_compression" meshopt)
        )


firstJust2 : Maybe a -> Maybe a -> Maybe a
firstJust2 a b =
    case a of
        Just _ ->
            a

        Nothing ->
            b


samplerDecoder : JD.Decoder Sampler
samplerDecoder =
    let
        filter isNearest =
            if isNearest then
                Nearest

            else
                Linear

        wrap mode =
            case mode of
                33071 ->
                    ClampToEdge

                33648 ->
                    MirroredRepeat

                _ ->
                    Repeat
    in
    JD.map4
        (\magFilter minFilter wrapS wrapT ->
            { magFilter = filter (magFilter == Just 9728)
            , minFilter = filter (List.member minFilter [ Just 9728, Just 9984, Just 9986 ])
            , mipmapFilter =
                case minFilter of
                    Just 9728 ->
                        Nothing

                    Just 9729 ->
                        Nothing

                    Just 9984 ->
                        Just Nearest

                    Just 9985 ->
                        Just Nearest

                    _ ->
                        Just Linear
            , wrapS = wrap wrapS
            , wrapT = wrap wrapT
            }
        )
        (maybeField "magFilter" JD.int)
        (maybeField "minFilter" JD.int)
        (optional "wrapS" JD.int 10497)
        (optional "wrapT" JD.int 10497)


defaultSampler : Sampler
defaultSampler =
    { magFilter = Linear, minFilter = Linear, mipmapFilter = Just Linear, wrapS = Repeat, wrapT = Repeat }


cameraDecoder : JD.Decoder CameraInfo
cameraDecoder =
    optional "name" JD.string ""
        |> JD.andThen
            (\name ->
                JD.oneOf
                    [ JD.field "perspective"
                        (JD.map4 (\yfov aspectRatio znear zfar -> PerspectiveCamera { name = name, yfov = yfov, aspectRatio = aspectRatio, znear = znear, zfar = zfar })
                            (JD.field "yfov" JD.float)
                            (maybeField "aspectRatio" JD.float)
                            (optional "znear" JD.float 0.01)
                            (maybeField "zfar" JD.float)
                        )
                    , JD.field "orthographic"
                        (JD.map3 (\ymag znear zfar -> OrthographicCamera { name = name, ymag = ymag, znear = znear, zfar = zfar })
                            (JD.field "ymag" JD.float)
                            (optional "znear" JD.float 0.01)
                            (optional "zfar" JD.float 100)
                        )
                    ]
            )


lightDecoder : JD.Decoder LightInfo
lightDecoder =
    JD.succeed LightInfo
        |> andMap (optional "name" JD.string "")
        |> andMap (JD.field "type" JD.string)
        |> andMap (optional "color" (JD.list JD.float) [ 1, 1, 1 ])
        |> andMap (optional "intensity" JD.float 1)
        |> andMap (maybeField "range" JD.float)
        |> andMap (optional "spot" (optional "innerConeAngle" JD.float 0) 0)
        |> andMap (optional "spot" (optional "outerConeAngle" JD.float (pi / 4)) (pi / 4))


rgb : List Float -> Rgb
rgb list =
    case list of
        r :: g :: b :: _ ->
            { red = r, green = g, blue = b }

        _ ->
            { red = 1, green = 1, blue = 1 }


rgba : List Float -> Rgba
rgba list =
    case list of
        [ r, g, b, a ] ->
            { red = r, green = g, blue = b, alpha = a }

        _ ->
            { red = 1, green = 1, blue = 1, alpha = 1 }


pair : List Float -> Float -> ( Float, Float )
pair list default =
    case list of
        [ a, b ] ->
            ( a, b )

        _ ->
            ( default, default )


{-| A texture reference, resolved with the given function from texture indices
to textures (a reference to a missing texture is `Nothing`). `scaleField` is the
name of the reference's scale property, if it has one.
-}
textureRefDecoder : (Int -> Maybe Texture) -> String -> JD.Decoder (Maybe TextureRef)
textureRefDecoder texture scaleField =
    JD.map4
        (\index texCoord transform scale ->
            texture index
                |> Maybe.map
                    (\resolved ->
                        case transform of
                            Just ( uvTransform, overriddenTexCoord ) ->
                                { texture = resolved
                                , texCoord = Maybe.withDefault texCoord overriddenTexCoord
                                , transform = Just uvTransform
                                , scale = scale
                                }

                            Nothing ->
                                { texture = resolved, texCoord = texCoord, transform = Nothing, scale = scale }
                    )
        )
        (JD.field "index" JD.int)
        (optional "texCoord" JD.int 0)
        (extension "KHR_texture_transform"
            (JD.map4
                (\offset rotation scale texCoord ->
                    ( { offset = pair offset 0, rotation = rotation, scale = pair scale 1 }, texCoord )
                )
                (optional "offset" (JD.list JD.float) [ 0, 0 ])
                (optional "rotation" JD.float 0)
                (optional "scale" (JD.list JD.float) [ 1, 1 ])
                (maybeField "texCoord" JD.int)
            )
        )
        (if scaleField == "" then
            JD.succeed 1

         else
            optional scaleField JD.float 1
        )


materialDecoder : (Int -> Maybe Texture) -> JD.Decoder Material
materialDecoder texture =
    let
        textureField name =
            optional name (textureRefDecoder texture "") Nothing

        pbr name decoder default =
            optional "pbrMetallicRoughness" (optional name decoder default) default

        specularGlossiness =
            JD.map5
                (\diffuse diffuseTexture specularFactor glossiness specularTexture ->
                    { diffuse = diffuse, diffuseTexture = diffuseTexture, specular = specularFactor, glossiness = glossiness, specularTexture = specularTexture }
                )
                (optional "diffuseFactor" (JD.map rgba (JD.list JD.float)) defaultMaterial.baseColorFactor)
                (textureField "diffuseTexture")
                (optional "specularFactor" (JD.map rgb (JD.list JD.float)) { red = 1, green = 1, blue = 1 })
                (optional "glossinessFactor" JD.float 1)
                (textureField "specularGlossinessTexture")
    in
    JD.map2
        (\maybeSpecularGlossiness material ->
            case maybeSpecularGlossiness of
                Just sg ->
                    let
                        -- reflectance head on: the specular color, as an index
                        -- of refraction for its brightest channel, and that
                        -- channel's fraction for each channel
                        brightest =
                            clamp 0 0.995 (max sg.specular.red (max sg.specular.green sg.specular.blue))

                        root =
                            sqrt brightest

                        scale value =
                            if brightest > 0 then
                                min 1 (value / brightest)

                            else
                                1
                    in
                    { material
                        | baseColorFactor = sg.diffuse
                        , baseColorTexture = sg.diffuseTexture
                        , metallicFactor = 0
                        , roughnessFactor = 1 - sg.glossiness
                        , metallicRoughnessTexture = Nothing
                        , specular =
                            Just
                                { factor =
                                    if brightest > 0 then
                                        1

                                    else
                                        0
                                , texture = Nothing
                                , colorFactor = { red = scale sg.specular.red, green = scale sg.specular.green, blue = scale sg.specular.blue }
                                , colorTexture = sg.specularTexture
                                }
                        , ior = Just ((1 + root) / (1 - root))
                    }

                Nothing ->
                    material
        )
        (extension "KHR_materials_pbrSpecularGlossiness" specularGlossiness)
        (JD.map2 withDassaultAnisotropy
            (JD.maybe
                (JD.at [ "extras", "3DS_materials_anisotropy" ]
                    (JD.map2 Tuple.pair
                        (optional "anisotropyFactor" JD.float 0)
                        (optional "anisotropyRotationFactor" JD.float 0)
                    )
                )
            )
            (metallicRoughnessDecoder texture)
        )


{-| Dassault Systèmes' anisotropy (in the Enterprise PBR validation scenes),
converted to `KHR_materials_anisotropy`. Its roughnesses along and across the
tangent are r² and (r (1 - anisotropy))²; glTF's are 1 mixed with α by the
strength squared, and α: so α is the roughness across, squared, and the
strength makes up the difference. The rotation goes from 0 to 1 for a full
turn, counterclockwise (as the specification's table says; its formula has
the opposite sign, which doesn't match the reference images).
-}
withDassaultAnisotropy : Maybe ( Float, Float ) -> Material -> Material
withDassaultAnisotropy dassault material =
    case ( dassault, material.anisotropy ) of
        ( Just ( factor, rotation ), Nothing ) ->
            let
                roughness =
                    material.roughnessFactor

                across =
                    roughness * (1 - clamp 0 1 factor)

                alongAlpha =
                    roughness * roughness

                acrossAlpha =
                    across * across

                strength =
                    if acrossAlpha < 1 then
                        sqrt (max 0 ((alongAlpha - acrossAlpha) / (1 - acrossAlpha)))

                    else
                        0
            in
            { material
                | roughnessFactor = across
                , anisotropy = Just { strength = strength, rotation = 2 * pi * rotation, texture = Nothing }
            }

        _ ->
            material


metallicRoughnessDecoder : (Int -> Maybe Texture) -> JD.Decoder Material
metallicRoughnessDecoder texture =
    let
        textureField name =
            optional name (textureRefDecoder texture "") Nothing

        pbr name decoder default =
            optional "pbrMetallicRoughness" (optional name decoder default) default
    in
    JD.succeed Material
        |> andMap (optional "name" JD.string "")
        |> andMap (pbr "baseColorFactor" (JD.map rgba (JD.list JD.float)) defaultMaterial.baseColorFactor)
        |> andMap (pbr "baseColorTexture" (textureRefDecoder texture "") Nothing)
        |> andMap (pbr "metallicFactor" JD.float 1)
        |> andMap (pbr "roughnessFactor" JD.float 1)
        |> andMap (pbr "metallicRoughnessTexture" (textureRefDecoder texture "") Nothing)
        |> andMap (optional "normalTexture" (textureRefDecoder texture "scale") Nothing)
        |> andMap (optional "occlusionTexture" (textureRefDecoder texture "strength") Nothing)
        |> andMap (optional "emissiveFactor" (JD.map rgb (JD.list JD.float)) defaultMaterial.emissiveFactor)
        |> andMap (textureField "emissiveTexture")
        |> andMap
            (JD.map (Maybe.withDefault 1)
                (extension "KHR_materials_emissive_strength" (optional "emissiveStrength" JD.float 1))
            )
        |> andMap
            (JD.map2
                (\mode cutoff ->
                    case mode of
                        "MASK" ->
                            Mask cutoff

                        "BLEND" ->
                            Blend

                        _ ->
                            Opaque
                )
                (optional "alphaMode" JD.string "OPAQUE")
                (optional "alphaCutoff" JD.float 0.5)
            )
        |> andMap (optional "doubleSided" JD.bool False)
        |> andMap
            (extension "KHR_materials_specular"
                (JD.map4 (\factor tex color colorTex -> { factor = factor, texture = tex, colorFactor = color, colorTexture = colorTex })
                    (optional "specularFactor" JD.float 1)
                    (textureField "specularTexture")
                    (optional "specularColorFactor" (JD.map rgb (JD.list JD.float)) { red = 1, green = 1, blue = 1 })
                    (textureField "specularColorTexture")
                )
            )
        |> andMap (extension "KHR_materials_ior" (optional "ior" JD.float 1.5))
        |> andMap
            (extension "KHR_materials_clearcoat"
                (JD.map5
                    (\factor tex roughness roughnessTex normalTex ->
                        { factor = factor, texture = tex, roughnessFactor = roughness, roughnessTexture = roughnessTex, normalTexture = normalTex }
                    )
                    (optional "clearcoatFactor" JD.float 0)
                    (textureField "clearcoatTexture")
                    (optional "clearcoatRoughnessFactor" JD.float 0)
                    (textureField "clearcoatRoughnessTexture")
                    (optional "clearcoatNormalTexture" (textureRefDecoder texture "scale") Nothing)
                )
            )
        |> andMap
            (extension "KHR_materials_sheen"
                (JD.map4 (\color colorTex roughness roughnessTex -> { colorFactor = color, colorTexture = colorTex, roughnessFactor = roughness, roughnessTexture = roughnessTex })
                    (optional "sheenColorFactor" (JD.map rgb (JD.list JD.float)) { red = 0, green = 0, blue = 0 })
                    (textureField "sheenColorTexture")
                    (optional "sheenRoughnessFactor" JD.float 0)
                    (textureField "sheenRoughnessTexture")
                )
            )
        |> andMap
            (extension "KHR_materials_anisotropy"
                (JD.map3 (\strength rotation tex -> { strength = strength, rotation = rotation, texture = tex })
                    (optional "anisotropyStrength" JD.float 0)
                    (optional "anisotropyRotation" JD.float 0)
                    (textureField "anisotropyTexture")
                )
            )
        |> andMap
            (extension "KHR_materials_transmission"
                (JD.map2 (\factor tex -> { factor = factor, texture = tex })
                    (optional "transmissionFactor" JD.float 0)
                    (textureField "transmissionTexture")
                )
            )
        |> andMap
            (extension "KHR_materials_volume"
                (JD.map4
                    (\thickness thicknessTex distance color ->
                        { thicknessFactor = thickness, thicknessTexture = thicknessTex, attenuationDistance = distance, attenuationColor = color }
                    )
                    (optional "thicknessFactor" JD.float 0)
                    (textureField "thicknessTexture")
                    (maybeField "attenuationDistance" JD.float)
                    (optional "attenuationColor" (JD.map rgb (JD.list JD.float)) { red = 1, green = 1, blue = 1 })
                )
            )
        |> andMap
            (extension "KHR_materials_iridescence"
                (JD.map6
                    (\factor tex ior thicknessMinimum thicknessMaximum thicknessTex ->
                        { factor = factor
                        , texture = tex
                        , ior = ior
                        , thicknessMinimum = thicknessMinimum
                        , thicknessMaximum = thicknessMaximum
                        , thicknessTexture = thicknessTex
                        }
                    )
                    (optional "iridescenceFactor" JD.float 0)
                    (textureField "iridescenceTexture")
                    (optional "iridescenceIor" JD.float 1.3)
                    (optional "iridescenceThicknessMinimum" JD.float 100)
                    (optional "iridescenceThicknessMaximum" JD.float 400)
                    (textureField "iridescenceThicknessTexture")
                )
            )
        |> andMap (extension "KHR_materials_dispersion" (optional "dispersion" JD.float 0))
        |> andMap
            (JD.map2
                (\khr translucency ->
                    case khr of
                        Just _ ->
                            khr

                        Nothing ->
                            translucency
                )
                (extension "KHR_materials_diffuse_transmission"
                    (JD.map4 (\factor tex color colorTex -> { factor = factor, texture = tex, colorFactor = color, colorTexture = colorTex })
                        (optional "diffuseTransmissionFactor" JD.float 0)
                        (textureField "diffuseTransmissionTexture")
                        (optional "diffuseTransmissionColorFactor" (JD.map rgb (JD.list JD.float)) { red = 1, green = 1, blue = 1 })
                        (textureField "diffuseTransmissionColorTexture")
                    )
                )
                -- Dassault Systèmes' translucency (in the Enterprise PBR
                -- validation scenes), which diffuse transmission is based on
                (JD.maybe
                    (JD.at [ "extras", "3DS_materials_translucency" ]
                        (JD.map2 (\factor tex -> { factor = factor, texture = tex, colorFactor = { red = 1, green = 1, blue = 1 }, colorTexture = Nothing })
                            (optional "translucencyFactor" JD.float 0)
                            (textureField "translucencyTexture")
                        )
                    )
                )
            )
        |> andMap (JD.map (\unlit -> unlit /= Nothing) (extension "KHR_materials_unlit" JD.value))



-- LOADING FILES


getBytes : String -> Task Error Bytes
getBytes url =
    Http.task
        { method = "GET"
        , headers = []
        , url = url
        , body = Http.emptyBody
        , resolver =
            Http.bytesResolver
                (\response ->
                    case response of
                        Http.GoodStatus_ _ body ->
                            Ok body

                        Http.BadUrl_ badUrl ->
                            Err (HttpError url (Http.BadUrl badUrl))

                        Http.Timeout_ ->
                            Err (HttpError url Http.Timeout)

                        Http.NetworkError_ ->
                            Err (HttpError url Http.NetworkError)

                        Http.BadStatus_ metadata _ ->
                            Err (HttpError url (Http.BadStatus metadata.statusCode))
                )
        , timeout = Nothing
        }


{-| The JSON text of a `.gltf` file, or the JSON and binary chunks of a `.glb`.
-}
parseContainer : Bytes -> Result String ( String, Maybe Bytes )
parseContainer bytes =
    let
        uint32 =
            BD.unsignedInt32 Bytes.LE

        chunk =
            BD.map2 Tuple.pair uint32 uint32
                |> BD.andThen (\( length, type_ ) -> BD.map (Tuple.pair type_) (BD.bytes length))

        glb =
            BD.map3 (\_ _ totalLength -> totalLength) uint32 uint32 uint32
                |> BD.andThen (\totalLength -> BD.map (Tuple.pair totalLength) chunk)
                |> BD.andThen
                    (\( totalLength, ( jsonType, jsonChunk ) ) ->
                        if jsonType /= 0x4E4F534A then
                            BD.fail

                        else if 20 + Bytes.width jsonChunk + 8 <= totalLength then
                            chunk |> BD.map (\( _, binary ) -> ( jsonChunk, Just binary ))

                        else
                            BD.succeed ( jsonChunk, Nothing )
                    )
                |> BD.andThen
                    (\( jsonChunk, binary ) ->
                        case BD.decode (BD.string (Bytes.width jsonChunk)) jsonChunk of
                            Just json ->
                                BD.succeed ( json, binary )

                            Nothing ->
                                BD.fail
                    )

        isGlb =
            BD.decode uint32 bytes == Just 0x46546C67
    in
    if isGlb then
        BD.decode glb bytes |> Result.fromMaybe "invalid binary glTF container"

    else
        BD.decode (BD.string (Bytes.width bytes)) bytes
            |> Maybe.map (\json -> ( json, Nothing ))
            |> Result.fromMaybe "not UTF-8 text"


decodeDocument : ( String, Maybe Bytes ) -> Result String ( Document, Maybe Bytes )
decodeDocument ( json, binary ) =
    JD.decodeString documentDecoder json
        |> Result.mapError JD.errorToString
        |> Result.map (\document -> ( document, binary ))


resolveUri : String -> String -> String
resolveUri baseUrl uri =
    if String.contains "://" uri || String.startsWith "/" uri || String.startsWith "data:" uri then
        uri

    else
        let
            directory =
                case List.reverse (String.indexes "/" baseUrl) of
                    last :: _ ->
                        String.left (last + 1) baseUrl

                    [] ->
                        ""
        in
        directory ++ uri


loadBuffers : String -> Document -> Maybe Bytes -> Task Error (Array Bytes)
loadBuffers url document binaryChunk =
    document.buffers
        |> List.indexedMap
            (\index maybeUri ->
                case maybeUri of
                    Just uri ->
                        case dataUri uri of
                            Just ( _, data ) ->
                                Task.succeed data

                            Nothing ->
                                getBytes (resolveUri url uri)

                    Nothing ->
                        case ( index, binaryChunk ) of
                            ( 0, Just binary ) ->
                                Task.succeed binary

                            _ ->
                                -- like the fallback buffers of compressed
                                -- buffer views, which aren't needed
                                Task.succeed emptyBytes
            )
        |> Task.sequence
        |> Task.map Array.fromList


embeddedBuffers : Document -> Maybe Bytes -> Result String (Array Bytes)
embeddedBuffers document binaryChunk =
    document.buffers
        |> List.indexedMap
            (\index maybeUri ->
                case maybeUri of
                    Just uri ->
                        dataUri uri
                            |> Maybe.map Tuple.second
                            |> Result.fromMaybe ("buffer " ++ uri ++ " is not embedded (use Gltf.load instead)")

                    Nothing ->
                        case ( index, binaryChunk ) of
                            ( 0, Just binary ) ->
                                Ok binary

                            _ ->
                                Ok emptyBytes
            )
        |> List.foldr (Result.map2 (::)) (Ok [])
        |> Result.map Array.fromList


emptyBytes : Bytes
emptyBytes =
    BE.encode (BE.sequence [])


{-| The MIME type and decoded contents of a base64 `data:` URI.
-}
dataUri : String -> Maybe ( String, Bytes )
dataUri uri =
    if String.startsWith "data:" uri then
        case String.split "," uri of
            [ header, data ] ->
                if String.endsWith ";base64" header then
                    base64Decode data
                        |> Maybe.map (Tuple.pair (String.dropRight 7 (String.dropLeft 5 header)))

                else
                    Nothing

            _ ->
                Nothing

    else
        Nothing


base64Decode : String -> Maybe Bytes
base64Decode string =
    let
        value char =
            let
                code =
                    Char.toCode char
            in
            if code >= 65 && code <= 90 then
                Just (code - 65)

            else if code >= 97 && code <= 122 then
                Just (code - 71)

            else if code >= 48 && code <= 57 then
                Just (code + 4)

            else if char == '+' || char == '-' then
                Just 62

            else if char == '/' || char == '_' then
                Just 63

            else
                Nothing

        go chars encoders =
            case chars of
                a :: b :: c :: d :: rest ->
                    let
                        bits =
                            Bitwise.or (Bitwise.shiftLeftBy 18 a) (Bitwise.or (Bitwise.shiftLeftBy 12 b) (Bitwise.or (Bitwise.shiftLeftBy 6 c) d))
                    in
                    go rest
                        (BE.unsignedInt8 (Bitwise.and 255 bits)
                            :: BE.unsignedInt8 (Bitwise.and 255 (Bitwise.shiftRightZfBy 8 bits))
                            :: BE.unsignedInt8 (Bitwise.shiftRightZfBy 16 bits)
                            :: encoders
                        )

                [ a, b, c ] ->
                    let
                        bits =
                            Bitwise.or (Bitwise.shiftLeftBy 18 a) (Bitwise.or (Bitwise.shiftLeftBy 12 b) (Bitwise.shiftLeftBy 6 c))
                    in
                    BE.unsignedInt8 (Bitwise.and 255 (Bitwise.shiftRightZfBy 8 bits))
                        :: BE.unsignedInt8 (Bitwise.shiftRightZfBy 16 bits)
                        :: encoders

                [ a, b ] ->
                    BE.unsignedInt8 (Bitwise.shiftRightZfBy 16 (Bitwise.or (Bitwise.shiftLeftBy 18 a) (Bitwise.shiftLeftBy 12 b)))
                        :: encoders

                _ ->
                    encoders
    in
    String.toList (String.filter (\char -> char /= '=' && char /= '\n' && char /= '\u{000D}') string)
        |> List.foldr (\char -> Maybe.map2 (::) (value char)) (Just [])
        |> Maybe.map (\values -> BE.encode (BE.sequence (List.reverse (go values []))))


{-| A slice of a buffer, as given by a buffer view.
-}
bufferViewBytes : Document -> Array Bytes -> Int -> Maybe Bytes
bufferViewBytes document buffers index =
    Array.get index document.bufferViews
        |> Maybe.andThen
            (\view ->
                Array.get view.buffer buffers
                    |> Maybe.andThen (BD.decode (skip view.byteOffset |> BD.andThen (\_ -> BD.bytes view.byteLength)))
            )


skip : Int -> BD.Decoder ()
skip count =
    if count <= 0 then
        BD.succeed ()

    else
        BD.bytes count |> BD.map (\_ -> ())



-- TEXTURES AND MATERIALS


{-| All textures of the file whose image can be found, by index.
-}
resolveTextures : (String -> String) -> Document -> Array Bytes -> Dict Int Texture
resolveTextures resolve document buffers =
    document.textures
        |> Array.toIndexedList
        |> List.filterMap
            (\( index, texture ) ->
                texture.source
                    |> Maybe.andThen
                        (\source ->
                            Array.get source document.images
                                |> Maybe.andThen (resolveImage resolve document buffers source)
                        )
                    |> Maybe.map
                        (\image ->
                            ( index
                            , { index = index
                              , image = image
                              , sampler =
                                    texture.sampler
                                        |> Maybe.andThen (\sampler -> Array.get sampler document.samplers)
                                        |> Maybe.withDefault defaultSampler
                              }
                            )
                        )
            )
        |> Dict.fromList


resolveImage : (String -> String) -> Document -> Array Bytes -> Int -> ImageInfo -> Maybe Image
resolveImage resolve document buffers index image =
    case ( image.uri, image.bufferView ) of
        ( Just uri, _ ) ->
            case dataUri uri of
                Just ( mimeType, bytes ) ->
                    Just (EmbeddedImage { index = index, mimeType = mimeType, bytes = bytes })

                Nothing ->
                    Just (ExternalImage { index = index, url = resolve uri })

        ( Nothing, Just view ) ->
            bufferViewBytes document buffers view
                |> Maybe.map
                    (\bytes ->
                        EmbeddedImage
                            { index = index
                            , mimeType = Maybe.withDefault "image/png" image.mimeType
                            , bytes = bytes
                            }
                    )

        ( Nothing, Nothing ) ->
            Nothing


resolveMaterials : Dict Int Texture -> Document -> Result String (Array Material)
resolveMaterials textures document =
    document.materials
        |> Array.toList
        |> List.map (JD.decodeValue (materialDecoder (\index -> Dict.get index textures)) >> Result.mapError JD.errorToString)
        |> List.foldr (Result.map2 (::)) (Ok [])
        |> Result.map Array.fromList



-- ACCESSORS


readAccessor : Document -> Array Bytes -> Int -> Result String (Array (List Float))
readAccessor document buffers index =
    case Array.get index document.accessors of
        Nothing ->
            Err ("missing accessor " ++ String.fromInt index)

        Just accessor ->
            let
                dense =
                    case accessor.bufferView of
                        Nothing ->
                            -- no data means zeros (with sparse elements)
                            Ok (Array.repeat accessor.count (List.repeat accessor.components 0))

                        Just viewIndex ->
                            readElements document buffers index viewIndex accessor.byteOffset accessor.componentType accessor.normalized accessor.count accessor.components
            in
            case accessor.sparse of
                Nothing ->
                    dense

                Just sparse ->
                    Result.map3
                        (\elements indices values ->
                            List.map2 Tuple.pair (Array.toList indices) (Array.toList values)
                                |> List.foldl
                                    (\( sparseIndex, value ) acc ->
                                        Array.set (round (Maybe.withDefault 0 (List.head sparseIndex))) value acc
                                    )
                                    elements
                        )
                        dense
                        (readElements document buffers index sparse.indices.bufferView sparse.indices.byteOffset sparse.indices.componentType False sparse.count 1)
                        (readElements document buffers index sparse.values.bufferView sparse.values.byteOffset accessor.componentType accessor.normalized sparse.count accessor.components)


{-| `count` elements of `components` components each, from a buffer view.
-}
readElements : Document -> Array Bytes -> Int -> Int -> Int -> Int -> Bool -> Int -> Int -> Result String (Array (List Float))
readElements document buffers index viewIndex byteOffset componentType normalized elementCount components =
    let
        accessor =
            { byteOffset = byteOffset, count = elementCount, components = components }
    in
    case ( Array.get viewIndex document.bufferViews, componentDecoder componentType normalized ) of
        ( Just view, Just ( component, componentSize ) ) ->
            let
                elementSize =
                    componentSize * accessor.components

                stride =
                    Maybe.withDefault elementSize view.byteStride

                element =
                    case accessor.components of
                        1 ->
                            BD.map List.singleton component

                        2 ->
                            BD.map2 (\a b -> [ a, b ]) component component

                        3 ->
                            BD.map3 (\a b c -> [ a, b, c ]) component component component

                        4 ->
                            BD.map4 (\a b c d -> [ a, b, c, d ]) component component component component

                        count ->
                            BD.loop ( count, [] )
                                (\( remaining, values ) ->
                                    if remaining == 0 then
                                        BD.succeed (BD.Done (List.reverse values))

                                    else
                                        BD.map (\value -> BD.Loop ( remaining - 1, value :: values )) component
                                )

                step ( remaining, elements ) =
                    if remaining == 0 then
                        BD.succeed (BD.Done elements)

                    else
                        element
                            |> BD.andThen
                                (\values ->
                                    (if remaining > 1 then
                                        skip (stride - elementSize)

                                     else
                                        BD.succeed ()
                                    )
                                        |> BD.map (\_ -> BD.Loop ( remaining - 1, Array.push values elements ))
                                )

                decoder =
                    skip (view.byteOffset + accessor.byteOffset)
                        |> BD.andThen (\_ -> BD.loop ( accessor.count, Array.empty ) step)
            in
            Array.get view.buffer buffers
                |> Maybe.andThen (BD.decode decoder)
                |> Result.fromMaybe ("accessor " ++ String.fromInt index ++ " is out of bounds")

        _ ->
            Err ("unsupported accessor " ++ String.fromInt index)


componentDecoder : Int -> Bool -> Maybe ( BD.Decoder Float, Int )
componentDecoder componentType normalized =
    let
        integer decoder size maxValue =
            Just
                ( BD.map
                    (\value ->
                        if normalized then
                            max -1 (toFloat value / maxValue)

                        else
                            toFloat value
                    )
                    decoder
                , size
                )
    in
    case componentType of
        5126 ->
            Just ( BD.float32 Bytes.LE, 4 )

        5120 ->
            integer BD.signedInt8 1 127

        5121 ->
            integer BD.unsignedInt8 1 255

        5122 ->
            integer (BD.signedInt16 Bytes.LE) 2 32767

        5123 ->
            integer (BD.unsignedInt16 Bytes.LE) 2 65535

        5125 ->
            integer (BD.unsignedInt32 Bytes.LE) 4 4294967295

        _ ->
            Nothing



-- MATRICES


{-| An affine transformation: `x' = m11 x + m12 y + m13 z + m14` etc.
-}
type alias Matrix =
    { m11 : Float
    , m12 : Float
    , m13 : Float
    , m14 : Float
    , m21 : Float
    , m22 : Float
    , m23 : Float
    , m24 : Float
    , m31 : Float
    , m32 : Float
    , m33 : Float
    , m34 : Float
    }


identityMatrix : Matrix
identityMatrix =
    { m11 = 1, m12 = 0, m13 = 0, m14 = 0, m21 = 0, m22 = 1, m23 = 0, m24 = 0, m31 = 0, m32 = 0, m33 = 1, m34 = 0 }


fromColumnMajor : List Float -> Matrix
fromColumnMajor list =
    case list of
        [ m11, m21, m31, _, m12, m22, m32, _, m13, m23, m33, _, m14, m24, m34, _ ] ->
            { m11 = m11, m12 = m12, m13 = m13, m14 = m14, m21 = m21, m22 = m22, m23 = m23, m24 = m24, m31 = m31, m32 = m32, m33 = m33, m34 = m34 }

        _ ->
            identityMatrix


localMatrix : Local -> Matrix
localMatrix local =
    case local of
        LocalMatrix matrix ->
            matrix

        Trs { translation, rotation, scale } ->
            let
                { x, y, z, w } =
                    rotation
            in
            { m11 = (1 - 2 * (y * y + z * z)) * scale.x
            , m12 = 2 * (x * y - z * w) * scale.y
            , m13 = 2 * (x * z + y * w) * scale.z
            , m14 = translation.x
            , m21 = 2 * (x * y + z * w) * scale.x
            , m22 = (1 - 2 * (x * x + z * z)) * scale.y
            , m23 = 2 * (y * z - x * w) * scale.z
            , m24 = translation.y
            , m31 = 2 * (x * z - y * w) * scale.x
            , m32 = 2 * (y * z + x * w) * scale.y
            , m33 = (1 - 2 * (x * x + y * y)) * scale.z
            , m34 = translation.z
            }


toQuaternion : List Float -> Quaternion
toQuaternion list =
    case list of
        [ x, y, z, w ] ->
            normalizeQuaternion { x = x, y = y, z = z, w = w }

        _ ->
            { x = 0, y = 0, z = 0, w = 1 }


normalizeQuaternion : Quaternion -> Quaternion
normalizeQuaternion q =
    let
        length =
            sqrt (q.x * q.x + q.y * q.y + q.z * q.z + q.w * q.w)
    in
    if length == 0 then
        { x = 0, y = 0, z = 0, w = 1 }

    else
        { x = q.x / length, y = q.y / length, z = q.z / length, w = q.w / length }


{-| Split a matrix into a rotation (an orthonormal frame, made left-handed for
mirroring matrices, given as its axes) and scaling along its axes; any shear is
lost.
-}
decompose : Matrix -> { xAxis : Vec3, yAxis : Vec3, zAxis : Vec3, scale : Vec3 }
decompose m =
    let
        c1 =
            { x = m.m11, y = m.m21, z = m.m31 }

        c2 =
            { x = m.m12, y = m.m22, z = m.m32 }

        c3 =
            { x = m.m13, y = m.m23, z = m.m33 }

        xAxis =
            if dot c1 c1 == 0 then
                { x = 1, y = 0, z = 0 }

            else
                normalize c1

        yRaw =
            normalize (sub c2 (scaleBy (dot c2 xAxis) xAxis))

        yAxis =
            if dot yRaw yRaw < 0.5 then
                perpendicular xAxis

            else
                yRaw

        zAxis =
            if determinant m < 0 then
                scaleBy -1 (cross xAxis yAxis)

            else
                cross xAxis yAxis
    in
    { xAxis = xAxis
    , yAxis = yAxis
    , zAxis = zAxis
    , scale = { x = sqrt (dot c1 c1), y = dot c2 yAxis, z = dot c3 zAxis }
    }


{-| A node's transformation as translation, rotation and scale, so that
animations can change them.
-}
toTrs : Local -> { translation : Vec3, rotation : Quaternion, scale : Vec3 }
toTrs local =
    case local of
        Trs trs ->
            trs

        LocalMatrix m ->
            let
                parts =
                    decompose m

                -- a mirroring matrix becomes a rotation and a negative scale
                ( zAxis, scale ) =
                    if determinant m < 0 then
                        ( scaleBy -1 parts.zAxis, { x = parts.scale.x, y = parts.scale.y, z = -parts.scale.z } )

                    else
                        ( parts.zAxis, parts.scale )
            in
            { translation = { x = m.m14, y = m.m24, z = m.m34 }
            , rotation = rotationToQuaternion parts.xAxis parts.yAxis zAxis
            , scale = scale
            }


{-| The quaternion of a rotation matrix with the given columns.
-}
rotationToQuaternion : Vec3 -> Vec3 -> Vec3 -> Quaternion
rotationToQuaternion c1 c2 c3 =
    let
        trace =
            c1.x + c2.y + c3.z
    in
    normalizeQuaternion
        (if trace > 0 then
            let
                s =
                    0.5 / sqrt (trace + 1)
            in
            { w = 0.25 / s, x = (c2.z - c3.y) * s, y = (c3.x - c1.z) * s, z = (c1.y - c2.x) * s }

         else if c1.x > c2.y && c1.x > c3.z then
            let
                s =
                    2 * sqrt (1 + c1.x - c2.y - c3.z)
            in
            { w = (c2.z - c3.y) / s, x = 0.25 * s, y = (c2.x + c1.y) / s, z = (c3.x + c1.z) / s }

         else if c2.y > c3.z then
            let
                s =
                    2 * sqrt (1 + c2.y - c1.x - c3.z)
            in
            { w = (c3.x - c1.z) / s, x = (c2.x + c1.y) / s, y = 0.25 * s, z = (c3.y + c2.z) / s }

         else
            let
                s =
                    2 * sqrt (1 + c3.z - c1.x - c2.y)
            in
            { w = (c1.y - c2.x) / s, x = (c3.x + c1.z) / s, y = (c3.y + c2.z) / s, z = 0.25 * s }
        )


multiply : Matrix -> Matrix -> Matrix
multiply a b =
    { m11 = a.m11 * b.m11 + a.m12 * b.m21 + a.m13 * b.m31
    , m12 = a.m11 * b.m12 + a.m12 * b.m22 + a.m13 * b.m32
    , m13 = a.m11 * b.m13 + a.m12 * b.m23 + a.m13 * b.m33
    , m14 = a.m11 * b.m14 + a.m12 * b.m24 + a.m13 * b.m34 + a.m14
    , m21 = a.m21 * b.m11 + a.m22 * b.m21 + a.m23 * b.m31
    , m22 = a.m21 * b.m12 + a.m22 * b.m22 + a.m23 * b.m32
    , m23 = a.m21 * b.m13 + a.m22 * b.m23 + a.m23 * b.m33
    , m24 = a.m21 * b.m14 + a.m22 * b.m24 + a.m23 * b.m34 + a.m24
    , m31 = a.m31 * b.m11 + a.m32 * b.m21 + a.m33 * b.m31
    , m32 = a.m31 * b.m12 + a.m32 * b.m22 + a.m33 * b.m32
    , m33 = a.m31 * b.m13 + a.m32 * b.m23 + a.m33 * b.m33
    , m34 = a.m31 * b.m14 + a.m32 * b.m24 + a.m33 * b.m34 + a.m34
    }


determinant : Matrix -> Float
determinant m =
    m.m11
        * (m.m22 * m.m33 - m.m23 * m.m32)
        - m.m12
        * (m.m21 * m.m33 - m.m23 * m.m31)
        + m.m13
        * (m.m21 * m.m32 - m.m22 * m.m31)


type alias Vec3 =
    { x : Float, y : Float, z : Float }


transformPoint : Matrix -> Vec3 -> Vec3
transformPoint m { x, y, z } =
    { x = m.m11 * x + m.m12 * y + m.m13 * z + m.m14
    , y = m.m21 * x + m.m22 * y + m.m23 * z + m.m24
    , z = m.m31 * x + m.m32 * y + m.m33 * z + m.m34
    }


transformVector : Matrix -> Vec3 -> Vec3
transformVector m { x, y, z } =
    { x = m.m11 * x + m.m12 * y + m.m13 * z
    , y = m.m21 * x + m.m22 * y + m.m23 * z
    , z = m.m31 * x + m.m32 * y + m.m33 * z
    }


{-| Normals transform with the cofactor matrix (the inverse transpose, scaled by
the determinant, whose sign is removed so normals keep pointing outwards).
-}
normalMatrix : Matrix -> Matrix
normalMatrix m =
    let
        sign =
            if determinant m < 0 then
                -1

            else
                1
    in
    { m11 = sign * (m.m22 * m.m33 - m.m23 * m.m32)
    , m12 = sign * (m.m23 * m.m31 - m.m21 * m.m33)
    , m13 = sign * (m.m21 * m.m32 - m.m22 * m.m31)
    , m14 = 0
    , m21 = sign * (m.m13 * m.m32 - m.m12 * m.m33)
    , m22 = sign * (m.m11 * m.m33 - m.m13 * m.m31)
    , m23 = sign * (m.m12 * m.m31 - m.m11 * m.m32)
    , m24 = 0
    , m31 = sign * (m.m12 * m.m23 - m.m13 * m.m22)
    , m32 = sign * (m.m13 * m.m21 - m.m11 * m.m23)
    , m33 = sign * (m.m11 * m.m22 - m.m12 * m.m21)
    , m34 = 0
    }


normalize : Vec3 -> Vec3
normalize v =
    let
        length =
            sqrt (v.x * v.x + v.y * v.y + v.z * v.z)
    in
    if length == 0 then
        v

    else
        { x = v.x / length, y = v.y / length, z = v.z / length }


cross : Vec3 -> Vec3 -> Vec3
cross a b =
    { x = a.y * b.z - a.z * b.y, y = a.z * b.x - a.x * b.z, z = a.x * b.y - a.y * b.x }


dot : Vec3 -> Vec3 -> Float
dot a b =
    a.x * b.x + a.y * b.y + a.z * b.z


sub : Vec3 -> Vec3 -> Vec3
sub a b =
    { x = a.x - b.x, y = a.y - b.y, z = a.z - b.z }


add : Vec3 -> Vec3 -> Vec3
add a b =
    { x = a.x + b.x, y = a.y + b.y, z = a.z + b.z }


scaleBy : Float -> Vec3 -> Vec3
scaleBy s v =
    { x = s * v.x, y = s * v.y, z = s * v.z }


toVec3 : List Float -> Vec3
toVec3 list =
    case list of
        x :: y :: z :: _ ->
            { x = x, y = y, z = z }

        _ ->
            { x = 0, y = 0, z = 0 }


{-| Any unit vector perpendicular to the given one.
-}
perpendicular : Vec3 -> Vec3
perpendicular n =
    if abs n.x < 0.9 then
        normalize (cross n { x = 1, y = 0, z = 0 })

    else
        normalize (cross n { x = 0, y = 1, z = 0 })



-- BUILDING THE SCENE


supportedExtensions : List String
supportedExtensions =
    [ "KHR_lights_punctual"
    , "KHR_texture_transform"
    , "KHR_mesh_quantization"
    , "EXT_meshopt_compression"
    , "KHR_meshopt_compression"
    , "EXT_mesh_gpu_instancing"
    , "KHR_node_visibility"
    , "KHR_animation_pointer"
    , "KHR_materials_variants"
    , "EXT_texture_webp"
    , "EXT_texture_avif"
    , "KHR_materials_specular"
    , "KHR_materials_ior"
    , "KHR_materials_clearcoat"
    , "KHR_materials_sheen"
    , "KHR_materials_anisotropy"
    , "KHR_materials_transmission"
    , "KHR_materials_volume"
    , "KHR_materials_emissive_strength"
    , "KHR_materials_iridescence"
    , "KHR_materials_dispersion"
    , "KHR_materials_diffuse_transmission"
    , "KHR_materials_unlit"
    , "KHR_materials_pbrSpecularGlossiness"
    ]


build : (String -> String) -> Document -> Array Bytes -> Result String Gltf
build resolve givenDocument givenBuffers =
    case List.filter (\name -> not (List.member name supportedExtensions)) givenDocument.extensionsRequired of
        [] ->
            decompress givenDocument givenBuffers
                |> Result.andThen (\( document, buffers ) -> buildScene resolve document buffers)

        unsupported ->
            Err ("needs unsupported extensions: " ++ String.join ", " unsupported)


{-| Decode the buffer views compressed with meshopt into new buffers.
-}
decompress : Document -> Array Bytes -> Result String ( Document, Array Bytes )
decompress document buffers =
    Array.foldl
        (\view result ->
            result
                |> Result.andThen
                    (\( views, allBuffers ) ->
                        case view.meshopt of
                            Nothing ->
                                Ok ( Array.push view views, allBuffers )

                            Just compressed ->
                                Array.get compressed.buffer allBuffers
                                    |> Maybe.andThen (BD.decode (skip compressed.byteOffset |> BD.andThen (\_ -> BD.bytes compressed.byteLength)))
                                    |> Result.fromMaybe "compressed buffer view is out of bounds"
                                    |> Result.andThen
                                        (Meshopt.decode
                                            { mode = compressed.mode
                                            , filter = compressed.filter
                                            , count = compressed.count
                                            , byteStride = compressed.byteStride
                                            }
                                        )
                                    |> Result.map
                                        (\decoded ->
                                            ( Array.push
                                                { buffer = Array.length allBuffers
                                                , byteOffset = 0
                                                , byteLength = Bytes.width decoded
                                                , byteStride =
                                                    if compressed.mode == Meshopt.Attributes then
                                                        Just compressed.byteStride

                                                    else
                                                        Nothing
                                                , meshopt = Nothing
                                                }
                                                views
                                            , Array.push decoded allBuffers
                                            )
                                        )
                    )
        )
        (Ok ( Array.empty, buffers ))
        document.bufferViews
        |> Result.map (\( views, allBuffers ) -> ( { document | bufferViews = views }, allBuffers ))


{-| The transformations of the instances of each node with
`EXT_mesh_gpu_instancing`.
-}
buildInstances : Document -> Array Bytes -> Result String (Dict Int (List Matrix))
buildInstances document buffers =
    document.nodes
        |> Array.toIndexedList
        |> List.filter (\( _, node ) -> not (Dict.isEmpty node.instancing))
        |> List.map
            (\( index, node ) ->
                let
                    attribute name =
                        case Dict.get name node.instancing of
                            Just accessor ->
                                readAccessor document buffers accessor |> Result.map Just

                            Nothing ->
                                Ok Nothing
                in
                Result.map3
                    (\translations rotations scales ->
                        let
                            count =
                                [ translations, rotations, scales ]
                                    |> List.filterMap (Maybe.map Array.length)
                                    |> List.maximum
                                    |> Maybe.withDefault 0

                            at maybeArray i default =
                                maybeArray |> Maybe.andThen (Array.get i) |> Maybe.withDefault default
                        in
                        ( index
                        , List.range 0 (count - 1)
                            |> List.map
                                (\i ->
                                    localMatrix
                                        (Trs
                                            { translation = toVec3 (at translations i [ 0, 0, 0 ])
                                            , rotation = toQuaternion (at rotations i [ 0, 0, 0, 1 ])
                                            , scale = toVec3 (at scales i [ 1, 1, 1 ])
                                            }
                                        )
                                )
                        )
                    )
                    (attribute "TRANSLATION")
                    (attribute "ROTATION")
                    (attribute "SCALE")
            )
        |> combine
        |> Result.map Dict.fromList


buildScene : (String -> String) -> Document -> Array Bytes -> Result String Gltf
buildScene resolve document buffers =
    let
        textures =
            resolveTextures resolve document buffers

        sceneRoots =
            Array.map (\scene -> { name = scene.name, roots = scene.nodes }) document.scenes

        sceneShown =
            if document.scene >= 0 && document.scene < Array.length sceneRoots then
                document.scene

            else
                0

        roots =
            Array.get sceneShown sceneRoots
                |> Maybe.map .roots
                |> Maybe.withDefault []
    in
    Result.map2 Tuple.pair (resolveMaterials textures document) (buildInstances document buffers)
        |> Result.andThen
            (\( builtMaterials, instances ) ->
                Result.map3
                    (\builtMeshes builtAnimations builtSkins ->
                        Gltf
                            { meshes = Array.fromList builtMeshes
                            , meshNames = Array.map .name document.meshes
                            , meshWeights = Array.map .weights document.meshes
                            , nodes = document.nodes
                            , roots = roots
                            , scene = sceneShown
                            , scenes = sceneRoots
                            , cameras = document.cameras
                            , lights = document.lights
                            , animations = builtAnimations
                            , skins = Array.fromList builtSkins
                            , materials = builtMaterials
                            , variants = document.variants
                            , instances = instances
                            , bounds = Nothing
                            , restPlacements = []
                            }
                            |> withBounds
                    )
                    (document.meshes
                        |> Array.toList
                        |> List.map (buildMesh document buffers builtMaterials)
                        |> combine
                    )
                    (document.animations
                        |> List.map (buildAnimation document buffers)
                        |> combine
                    )
                    (document.skins
                        |> Array.toList
                        |> List.map
                            (\info ->
                                case info.inverseBindMatrices of
                                    Just accessor ->
                                        readAccessor document buffers accessor
                                            |> Result.map (\matrices -> { joints = info.joints, inverseBindMatrices = List.map fromColumnMajor (Array.toList matrices) })

                                    Nothing ->
                                        Ok { joints = info.joints, inverseBindMatrices = List.map (always identityMatrix) info.joints }
                            )
                        |> combine
                    )
            )


combine : List (Result String a) -> Result String (List a)
combine results =
    List.foldr (Result.map2 (::)) (Ok []) results


{-| The triangle primitives of a mesh, in the mesh's own coordinates.
-}
buildMesh : Document -> Array Bytes -> Array Material -> { name : String, primitives : List PrimitiveInfo, weights : List Float } -> Result String (List (Primitive MeshCoordinates))
buildMesh document buffers allMaterials mesh =
    mesh.primitives
        |> List.map (buildPrimitive document buffers allMaterials identityMatrix mesh.name)
        |> combine
        |> Result.map (List.filterMap (Maybe.map Tuple.first))


{-| Every visible node of a scene (in depth first order, parents before their
children) with its transformation relative to the scene.
-}
placedNodes : Array Node -> List Int -> List ( Int, Node, Matrix )
placedNodes nodes roots =
    allPlacedNodes nodes roots
        |> List.filterMap
            (\placed ->
                if placed.visible then
                    Just ( placed.index, placed.node, placed.matrix )

                else
                    Nothing
            )


{-| Every node of a scene, visible (`KHR_node_visibility`, with all of its
ancestors) or not, with its transformation relative to the scene.
-}
allPlacedNodes : Array Node -> List Int -> List { index : Int, node : Node, matrix : Matrix, visible : Bool }
allPlacedNodes nodes roots =
    let
        visit depth parentMatrix parentVisible index acc =
            case Array.get index nodes of
                Just node ->
                    if depth > 64 then
                        acc

                    else
                        let
                            matrix =
                                multiply parentMatrix (localMatrix node.local)

                            visible =
                                parentVisible && node.visible
                        in
                        List.foldl (visit (depth + 1) matrix visible)
                            ({ index = index, node = node, matrix = matrix, visible = visible } :: acc)
                            node.children

                Nothing ->
                    acc
    in
    List.reverse (List.foldl (visit 0 identityMatrix True) [] roots)


{-| The transformation of every node (even hidden ones, which can still be
joints of skins) relative to the scene.
-}
worldMatricesOf : Array Node -> List Int -> Dict Int Matrix
worldMatricesOf nodes roots =
    List.foldl (\placed -> Dict.insert placed.index placed.matrix) Dict.empty (allPlacedNodes nodes roots)


{-| A primitive placed with the given matrix, morphed by the given weights,
named after its node if its mesh has no name.
-}
placeIn : (Int -> ( Matrix, Matrix )) -> Bool -> String -> List Float -> Primitive MeshCoordinates -> Primitive coordinates
placeIn matrixAt mirrored nodeName weights primitive =
    let
        -- the weighted sum of a vertex's deltas
        morphed index =
            List.map2 Tuple.pair weights primitive.morphTargets
                |> List.foldl
                    (\( weight, target ) sum ->
                        case Array.get index target of
                            Just d ->
                                if weight == 0 then
                                    sum

                                else
                                    { position = add sum.position (scaleBy weight (Vector3d.toMeters d.position))
                                    , normal = add sum.normal (scaleBy weight (Vector3d.toUnitless d.normal))
                                    , tangent = add sum.tangent (scaleBy weight (Vector3d.toUnitless d.tangent))
                                    }

                            Nothing ->
                                sum
                    )
                    { position = zeroVec3, normal = zeroVec3, tangent = zeroVec3 }

        vertex index v =
            let
                ( matrix, normals ) =
                    matrixAt index

                offsets =
                    morphed index

                position =
                    transformPoint matrix (add (Point3d.toMeters v.position) offsets.position)

                normal =
                    normalize (transformVector normals (add (Vector3d.toUnitless v.normal) offsets.normal))

                tangent =
                    normalize (transformVector matrix (add (Vector3d.toUnitless v.tangent) offsets.tangent))
            in
            { position = Point3d.meters position.x position.y position.z
            , normal = Vector3d.unitless normal.x normal.y normal.z
            , uv = v.uv
            , uv1 = v.uv1
            , tangent = Vector3d.unitless tangent.x tangent.y tangent.z
            , tangentBasisIsRightHanded = v.tangentBasisIsRightHanded /= mirrored
            , color = v.color
            }

        delta index d =
            let
                ( matrix, normals ) =
                    matrixAt index

                position =
                    transformVector matrix (Vector3d.toMeters d.position)

                normal =
                    transformVector normals (Vector3d.toUnitless d.normal)

                tangent =
                    transformVector matrix (Vector3d.toUnitless d.tangent)
            in
            { position = Vector3d.meters position.x position.y position.z
            , normal = Vector3d.unitless normal.x normal.y normal.z
            , tangent = Vector3d.unitless tangent.x tangent.y tangent.z
            }

        faces =
            if mirrored then
                List.map (\( a, b, c ) -> ( a, c, b )) (TriangularMesh.faceIndices primitive.mesh)

            else
                TriangularMesh.faceIndices primitive.mesh
    in
    { name =
        if primitive.name == "" then
            nodeName

        else
            primitive.name
    , mesh = TriangularMesh.indexed (Array.indexedMap vertex (TriangularMesh.vertices primitive.mesh)) faces
    , hasUvs = primitive.hasUvs
    , hasSecondUvs = primitive.hasSecondUvs
    , hasTangents = primitive.hasTangents
    , topology = primitive.topology
    , hasColors = primitive.hasColors
    , material = primitive.material
    , materialIndex = primitive.materialIndex
    , variants = primitive.variants
    , morphTargets = List.map (Array.indexedMap delta) primitive.morphTargets
    , skin = Nothing
    }


meshBounds : Primitive coordinates -> Maybe (BoundingBox3d Meters coordinates)
meshBounds primitive =
    TriangularMesh.vertices primitive.mesh
        |> Array.map (\v -> { position = Point3d.toMeters v.position, normal = zeroVec3, uv = ( 0, 0 ), uv1 = ( 0, 0 ), tangent = Nothing, color = white })
        |> boundsOf


{-| A node's morph target weights: its own (or animated) ones, or else its
mesh's.
-}
nodeWeights : Array (List Float) -> Int -> Node -> List Float
nodeWeights meshWeights mesh node =
    case node.weights of
        Just weights ->
            weights

        Nothing ->
            Maybe.withDefault [] (Array.get mesh meshWeights)


zeroVec3 : Vec3
zeroVec3 =
    { x = 0, y = 0, z = 0 }



-- ANIMATION


type Path
    = TranslationPath
    | RotationPath
    | ScalePath
    | WeightsPath


type Interpolation
    = Step
    | LinearInterpolation
    | CubicSpline


{-| What a channel animates: a node's transformation or weights, or with
`KHR_animation_pointer`, a node's visibility, or a property of a material,
light or camera (as the rest of its JSON pointer).
-}
type Target
    = NodeTarget Int Path
    | VisibilityTarget Int
    | MaterialTarget Int (List String)
    | LightTarget Int (List String)
    | CameraTarget Int (List String)


type alias Channel =
    { target : Target
    , interpolation : Interpolation

    -- keyframe times in seconds, and the value of each keyframe (for cubic
    -- splines, three per keyframe: in-tangent, value, out-tangent)
    , times : Array Float
    , values : Array (List Float)
    }


buildAnimation : Document -> Array Bytes -> AnimationInfo -> Result String Animation
buildAnimation document buffers info =
    info.channels
        |> List.map
            (\channel ->
                let
                    target =
                        case ( channel.path, channel.node, channel.pointer ) of
                            ( "pointer", _, Just pointer ) ->
                                pointerTarget pointer

                            ( path, Just node, _ ) ->
                                Maybe.map (NodeTarget node) (toPath path)

                            _ ->
                                Nothing
                in
                case ( target, Array.get channel.sampler info.samplers ) of
                    ( Just validTarget, Just sampler ) ->
                        Result.map2
                            (\input output ->
                                let
                                    times =
                                        Array.map (List.head >> Maybe.withDefault 0) input

                                    interpolation =
                                        case sampler.interpolation of
                                            "STEP" ->
                                                Step

                                            "CUBICSPLINE" ->
                                                CubicSpline

                                            _ ->
                                                LinearInterpolation

                                    perKeyframe =
                                        if interpolation == CubicSpline then
                                            3

                                        else
                                            1

                                    -- weights are given as scalars, all of a
                                    -- keyframe's weights in a row
                                    flat =
                                        Array.foldr (++) [] output

                                    count =
                                        Array.length times * perKeyframe

                                    size =
                                        if count == 0 then
                                            0

                                        else
                                            List.length flat // count
                                in
                                Just
                                    { target = validTarget
                                    , interpolation = interpolation
                                    , times = times
                                    , values = Array.fromList (chunksOf size flat)
                                    }
                            )
                            (readAccessor document buffers sampler.input)
                            (readAccessor document buffers sampler.output)

                    _ ->
                        -- other targets aren't supported
                        Ok Nothing
            )
        |> combine
        |> Result.map
            (\maybeChannels ->
                let
                    channels =
                        List.filterMap identity maybeChannels
                in
                Animation
                    { name = info.name
                    , channels = channels
                    , duration =
                        List.foldl (\channel longest -> max longest (Maybe.withDefault 0 (Array.get (Array.length channel.times - 1) channel.times))) 0 channels
                    }
            )


{-| The target of a `KHR_animation_pointer` JSON pointer.
-}
pointerTarget : String -> Maybe Target
pointerTarget pointer =
    let
        index string =
            String.toInt string
    in
    case List.drop 1 (String.split "/" pointer) of
        [ "nodes", node, "extensions", "KHR_node_visibility", "visible" ] ->
            Maybe.map VisibilityTarget (index node)

        [ "nodes", node, path ] ->
            Maybe.map2 NodeTarget (index node) (toPath path)

        "materials" :: material :: rest ->
            Maybe.map (\i -> MaterialTarget i rest) (index material)

        "extensions" :: "KHR_lights_punctual" :: "lights" :: light :: rest ->
            Maybe.map (\i -> LightTarget i rest) (index light)

        "cameras" :: camera :: rest ->
            Maybe.map (\i -> CameraTarget i rest) (index camera)

        _ ->
            Nothing


isRotation : Channel -> Bool
isRotation channel =
    case channel.target of
        NodeTarget _ RotationPath ->
            True

        _ ->
            False


toPath : String -> Maybe Path
toPath path =
    case path of
        "translation" ->
            Just TranslationPath

        "rotation" ->
            Just RotationPath

        "scale" ->
            Just ScalePath

        "weights" ->
            Just WeightsPath

        _ ->
            Nothing


chunksOf : Int -> List Float -> List (List Float)
chunksOf size list =
    if size <= 0 then
        []

    else
        let
            go remaining acc =
                case remaining of
                    [] ->
                        List.reverse acc

                    _ ->
                        go (List.drop size remaining) (List.take size remaining :: acc)
        in
        go list []


{-| The value of a channel at a time in seconds.
-}
sample : Channel -> Float -> List Float
sample channel time =
    let
        count =
            Array.length channel.times

        timeAt i =
            Maybe.withDefault 0 (Array.get i channel.times)

        valueAt i =
            Maybe.withDefault [] (Array.get i channel.values)

        keyframeValue i =
            if channel.interpolation == CubicSpline then
                valueAt (3 * i + 1)

            else
                valueAt i

        -- the last keyframe at or before the time
        search low high =
            if high - low <= 1 then
                low

            else
                let
                    middle =
                        (low + high) // 2
                in
                if timeAt middle <= time then
                    search middle high

                else
                    search low middle
    in
    if count == 0 then
        []

    else if time <= timeAt 0 then
        keyframeValue 0

    else if time >= timeAt (count - 1) then
        keyframeValue (count - 1)

    else
        let
            i =
                search 0 (count - 1)

            t0 =
                timeAt i

            t1 =
                timeAt (i + 1)

            delta =
                t1 - t0

            s =
                if delta > 0 then
                    (time - t0) / delta

                else
                    0
        in
        case channel.interpolation of
            Step ->
                keyframeValue i

            LinearInterpolation ->
                if isRotation channel then
                    slerp (keyframeValue i) (keyframeValue (i + 1)) s

                else
                    List.map2 (\a b -> a + (b - a) * s) (keyframeValue i) (keyframeValue (i + 1))

            CubicSpline ->
                let
                    s2 =
                        s * s

                    s3 =
                        s2 * s

                    h00 =
                        2 * s3 - 3 * s2 + 1

                    h10 =
                        (s3 - 2 * s2 + s) * delta

                    h01 =
                        -2 * s3 + 3 * s2

                    h11 =
                        (s3 - s2) * delta

                    result =
                        List.map4 (\v0 b0 v1 a1 -> h00 * v0 + h10 * b0 + h01 * v1 + h11 * a1)
                            (valueAt (3 * i + 1))
                            (valueAt (3 * i + 2))
                            (valueAt (3 * i + 4))
                            (valueAt (3 * i + 3))
                in
                if isRotation channel then
                    normalizeList result

                else
                    result


normalizeList : List Float -> List Float
normalizeList values =
    let
        length =
            sqrt (List.foldl (\v sum -> sum + v * v) 0 values)
    in
    if length == 0 then
        values

    else
        List.map (\v -> v / length) values


{-| Spherical linear interpolation between quaternions, the short way around.
-}
slerp : List Float -> List Float -> Float -> List Float
slerp a b s =
    let
        cosine =
            List.foldl (+) 0 (List.map2 (*) a b)

        ( target, cosAngle ) =
            if cosine < 0 then
                ( List.map negate b, -cosine )

            else
                ( b, cosine )
    in
    if cosAngle > 0.9995 then
        normalizeList (List.map2 (\x y -> x + (y - x) * s) a target)

    else
        let
            angle =
                acos cosAngle

            wa =
                sin ((1 - s) * angle) / sin angle

            wb =
                sin (s * angle) / sin angle
        in
        List.map2 (\x y -> wa * x + wb * y) a target


applyChannel : Float -> Channel -> Pose -> Pose
applyChannel time channel (Pose pose) =
    let
        value =
            sample channel time
    in
    case channel.target of
        NodeTarget index path ->
            Pose { pose | nodes = updateArray index (animateNode path value) pose.nodes }

        VisibilityTarget index ->
            Pose { pose | nodes = updateArray index (\node -> { node | visible = List.head value |> Maybe.map (\v -> v >= 0.5) |> Maybe.withDefault node.visible }) pose.nodes }

        MaterialTarget index path ->
            Pose
                { pose
                    | materials = updateArray index (animateMaterial path value) pose.materials
                    , animatedMaterials = Dict.insert index () pose.animatedMaterials
                }

        LightTarget index path ->
            Pose { pose | lights = updateArray index (animateLight path value) pose.lights }

        CameraTarget index path ->
            Pose { pose | cameras = updateArray index (animateCamera path value) pose.cameras }


updateArray : Int -> (a -> a) -> Array a -> Array a
updateArray index update items =
    case Array.get index items of
        Just item ->
            Array.set index (update item) items

        Nothing ->
            items


animateNode : Path -> List Float -> Node -> Node
animateNode path value node =
    let
        trs =
            toTrs node.local

        updated =
            case ( path, value ) of
                ( TranslationPath, [ x, y, z ] ) ->
                    Just { trs | translation = { x = x, y = y, z = z } }

                ( RotationPath, [ x, y, z, w ] ) ->
                    Just { trs | rotation = normalizeQuaternion { x = x, y = y, z = z, w = w } }

                ( ScalePath, [ x, y, z ] ) ->
                    Just { trs | scale = { x = x, y = y, z = z } }

                _ ->
                    Nothing
    in
    if path == WeightsPath then
        { node | weights = Just value }

    else
        case updated of
            Just newTrs ->
                { node | local = Trs newTrs }

            Nothing ->
                node


{-| Set a property of a material from a `KHR_animation_pointer` (the part of
the pointer after the material).
-}
animateMaterial : List String -> List Float -> Material -> Material
animateMaterial path value material =
    let
        number default =
            Maybe.withDefault default (List.head value)

        color3 default =
            case value of
                [ r, g, b ] ->
                    { red = r, green = g, blue = b }

                _ ->
                    default

        updateMaybe maybe update =
            Maybe.map update maybe
    in
    case path of
        [ "pbrMetallicRoughness", "baseColorFactor" ] ->
            case value of
                [ r, g, b, a ] ->
                    { material | baseColorFactor = { red = r, green = g, blue = b, alpha = a } }

                _ ->
                    material

        [ "pbrMetallicRoughness", "metallicFactor" ] ->
            { material | metallicFactor = number material.metallicFactor }

        [ "pbrMetallicRoughness", "roughnessFactor" ] ->
            { material | roughnessFactor = number material.roughnessFactor }

        [ "emissiveFactor" ] ->
            { material | emissiveFactor = color3 material.emissiveFactor }

        [ "alphaCutoff" ] ->
            case material.alphaMode of
                Mask cutoff ->
                    { material | alphaMode = Mask (number cutoff) }

                _ ->
                    material

        [ "normalTexture", "scale" ] ->
            { material | normalTexture = updateMaybe material.normalTexture (\ref -> { ref | scale = number ref.scale }) }

        [ "occlusionTexture", "strength" ] ->
            { material | occlusionTexture = updateMaybe material.occlusionTexture (\ref -> { ref | scale = number ref.scale }) }

        [ "extensions", "KHR_materials_emissive_strength", "emissiveStrength" ] ->
            { material | emissiveStrength = number material.emissiveStrength }

        [ "extensions", "KHR_materials_ior", "ior" ] ->
            { material | ior = Just (number (Maybe.withDefault 1.5 material.ior)) }

        [ "extensions", "KHR_materials_transmission", "transmissionFactor" ] ->
            { material | transmission = updateMaybe material.transmission (\t -> { t | factor = number t.factor }) }

        [ "extensions", "KHR_materials_volume", "thicknessFactor" ] ->
            { material | volume = updateMaybe material.volume (\v -> { v | thicknessFactor = number v.thicknessFactor }) }

        [ "extensions", "KHR_materials_volume", "attenuationDistance" ] ->
            { material | volume = updateMaybe material.volume (\v -> { v | attenuationDistance = Just (number 0) }) }

        [ "extensions", "KHR_materials_volume", "attenuationColor" ] ->
            { material | volume = updateMaybe material.volume (\v -> { v | attenuationColor = color3 v.attenuationColor }) }

        [ "extensions", "KHR_materials_clearcoat", "clearcoatFactor" ] ->
            { material | clearcoat = updateMaybe material.clearcoat (\c -> { c | factor = number c.factor }) }

        [ "extensions", "KHR_materials_clearcoat", "clearcoatRoughnessFactor" ] ->
            { material | clearcoat = updateMaybe material.clearcoat (\c -> { c | roughnessFactor = number c.roughnessFactor }) }

        [ "extensions", "KHR_materials_sheen", "sheenColorFactor" ] ->
            { material | sheen = updateMaybe material.sheen (\c -> { c | colorFactor = color3 c.colorFactor }) }

        [ "extensions", "KHR_materials_sheen", "sheenRoughnessFactor" ] ->
            { material | sheen = updateMaybe material.sheen (\c -> { c | roughnessFactor = number c.roughnessFactor }) }

        [ "extensions", "KHR_materials_specular", "specularFactor" ] ->
            { material | specular = updateMaybe material.specular (\c -> { c | factor = number c.factor }) }

        [ "extensions", "KHR_materials_specular", "specularColorFactor" ] ->
            { material | specular = updateMaybe material.specular (\c -> { c | colorFactor = color3 c.colorFactor }) }

        [ "extensions", "KHR_materials_anisotropy", "anisotropyStrength" ] ->
            { material | anisotropy = updateMaybe material.anisotropy (\c -> { c | strength = number c.strength }) }

        [ "extensions", "KHR_materials_anisotropy", "anisotropyRotation" ] ->
            { material | anisotropy = updateMaybe material.anisotropy (\c -> { c | rotation = number c.rotation }) }

        [ "extensions", "KHR_materials_iridescence", "iridescenceFactor" ] ->
            { material | iridescence = updateMaybe material.iridescence (\c -> { c | factor = number c.factor }) }

        [ "extensions", "KHR_materials_iridescence", "iridescenceIor" ] ->
            { material | iridescence = updateMaybe material.iridescence (\c -> { c | ior = number c.ior }) }

        [ "extensions", "KHR_materials_iridescence", "iridescenceThicknessMinimum" ] ->
            { material | iridescence = updateMaybe material.iridescence (\c -> { c | thicknessMinimum = number c.thicknessMinimum }) }

        [ "extensions", "KHR_materials_iridescence", "iridescenceThicknessMaximum" ] ->
            { material | iridescence = updateMaybe material.iridescence (\c -> { c | thicknessMaximum = number c.thicknessMaximum }) }

        [ "extensions", "KHR_materials_dispersion", "dispersion" ] ->
            { material | dispersion = Just (number (Maybe.withDefault 0 material.dispersion)) }

        [ "extensions", "KHR_materials_diffuse_transmission", "diffuseTransmissionFactor" ] ->
            { material | diffuseTransmission = updateMaybe material.diffuseTransmission (\c -> { c | factor = number c.factor }) }

        [ "extensions", "KHR_materials_diffuse_transmission", "diffuseTransmissionColorFactor" ] ->
            { material | diffuseTransmission = updateMaybe material.diffuseTransmission (\c -> { c | colorFactor = color3 c.colorFactor }) }

        _ ->
            -- a texture transform
            case List.reverse path of
                property :: "KHR_texture_transform" :: "extensions" :: reversedTexture ->
                    updateTextureRef (List.reverse reversedTexture) (animateTransform property value) material

                _ ->
                    material


animateTransform : String -> List Float -> TextureRef -> TextureRef
animateTransform property value ref =
    let
        transform =
            Maybe.withDefault { offset = ( 0, 0 ), rotation = 0, scale = ( 1, 1 ) } ref.transform

        updated =
            case ( property, value ) of
                ( "offset", [ u, v ] ) ->
                    { transform | offset = ( u, v ) }

                ( "scale", [ u, v ] ) ->
                    { transform | scale = ( u, v ) }

                ( "rotation", [ r ] ) ->
                    { transform | rotation = r }

                _ ->
                    transform
    in
    { ref | transform = Just updated }


{-| Change the texture of a material at a JSON path (like
`pbrMetallicRoughness/baseColorTexture`), if it has one.
-}
updateTextureRef : List String -> (TextureRef -> TextureRef) -> Material -> Material
updateTextureRef path update material =
    let
        ref =
            Maybe.map update
    in
    case path of
        [ "pbrMetallicRoughness", "baseColorTexture" ] ->
            { material | baseColorTexture = ref material.baseColorTexture }

        [ "pbrMetallicRoughness", "metallicRoughnessTexture" ] ->
            { material | metallicRoughnessTexture = ref material.metallicRoughnessTexture }

        [ "normalTexture" ] ->
            { material | normalTexture = ref material.normalTexture }

        [ "occlusionTexture" ] ->
            { material | occlusionTexture = ref material.occlusionTexture }

        [ "emissiveTexture" ] ->
            { material | emissiveTexture = ref material.emissiveTexture }

        [ "extensions", "KHR_materials_clearcoat", "clearcoatTexture" ] ->
            { material | clearcoat = Maybe.map (\c -> { c | texture = ref c.texture }) material.clearcoat }

        [ "extensions", "KHR_materials_clearcoat", "clearcoatRoughnessTexture" ] ->
            { material | clearcoat = Maybe.map (\c -> { c | roughnessTexture = ref c.roughnessTexture }) material.clearcoat }

        [ "extensions", "KHR_materials_clearcoat", "clearcoatNormalTexture" ] ->
            { material | clearcoat = Maybe.map (\c -> { c | normalTexture = ref c.normalTexture }) material.clearcoat }

        [ "extensions", "KHR_materials_sheen", "sheenColorTexture" ] ->
            { material | sheen = Maybe.map (\c -> { c | colorTexture = ref c.colorTexture }) material.sheen }

        [ "extensions", "KHR_materials_sheen", "sheenRoughnessTexture" ] ->
            { material | sheen = Maybe.map (\c -> { c | roughnessTexture = ref c.roughnessTexture }) material.sheen }

        [ "extensions", "KHR_materials_specular", "specularTexture" ] ->
            { material | specular = Maybe.map (\c -> { c | texture = ref c.texture }) material.specular }

        [ "extensions", "KHR_materials_specular", "specularColorTexture" ] ->
            { material | specular = Maybe.map (\c -> { c | colorTexture = ref c.colorTexture }) material.specular }

        [ "extensions", "KHR_materials_transmission", "transmissionTexture" ] ->
            { material | transmission = Maybe.map (\c -> { c | texture = ref c.texture }) material.transmission }

        [ "extensions", "KHR_materials_volume", "thicknessTexture" ] ->
            { material | volume = Maybe.map (\c -> { c | thicknessTexture = ref c.thicknessTexture }) material.volume }

        [ "extensions", "KHR_materials_anisotropy", "anisotropyTexture" ] ->
            { material | anisotropy = Maybe.map (\c -> { c | texture = ref c.texture }) material.anisotropy }

        [ "extensions", "KHR_materials_iridescence", "iridescenceTexture" ] ->
            { material | iridescence = Maybe.map (\c -> { c | texture = ref c.texture }) material.iridescence }

        [ "extensions", "KHR_materials_iridescence", "iridescenceThicknessTexture" ] ->
            { material | iridescence = Maybe.map (\c -> { c | thicknessTexture = ref c.thicknessTexture }) material.iridescence }

        [ "extensions", "KHR_materials_diffuse_transmission", "diffuseTransmissionTexture" ] ->
            { material | diffuseTransmission = Maybe.map (\c -> { c | texture = ref c.texture }) material.diffuseTransmission }

        [ "extensions", "KHR_materials_diffuse_transmission", "diffuseTransmissionColorTexture" ] ->
            { material | diffuseTransmission = Maybe.map (\c -> { c | colorTexture = ref c.colorTexture }) material.diffuseTransmission }

        _ ->
            material


animateLight : List String -> List Float -> LightInfo -> LightInfo
animateLight path value light =
    let
        number default =
            Maybe.withDefault default (List.head value)
    in
    case path of
        [ "color" ] ->
            { light | color = value }

        [ "intensity" ] ->
            { light | intensity = number light.intensity }

        [ "range" ] ->
            { light | range = Just (number 0) }

        [ "spot", "innerConeAngle" ] ->
            { light | innerConeAngle = number light.innerConeAngle }

        [ "spot", "outerConeAngle" ] ->
            { light | outerConeAngle = number light.outerConeAngle }

        _ ->
            light


animateCamera : List String -> List Float -> CameraInfo -> CameraInfo
animateCamera path value camera =
    let
        number default =
            Maybe.withDefault default (List.head value)
    in
    case ( camera, path ) of
        ( PerspectiveCamera c, [ "perspective", "yfov" ] ) ->
            PerspectiveCamera { c | yfov = number c.yfov }

        ( PerspectiveCamera c, [ "perspective", "znear" ] ) ->
            PerspectiveCamera { c | znear = number c.znear }

        ( PerspectiveCamera c, [ "perspective", "zfar" ] ) ->
            PerspectiveCamera { c | zfar = Just (number 0) }

        ( PerspectiveCamera c, [ "perspective", "aspectRatio" ] ) ->
            PerspectiveCamera { c | aspectRatio = Just (number 1) }

        ( OrthographicCamera c, [ "orthographic", "ymag" ] ) ->
            OrthographicCamera { c | ymag = number c.ymag }

        ( OrthographicCamera c, [ "orthographic", "znear" ] ) ->
            OrthographicCamera { c | znear = number c.znear }

        ( OrthographicCamera c, [ "orthographic", "zfar" ] ) ->
            OrthographicCamera { c | zfar = number c.zfar }

        _ ->
            camera


toCamera : Matrix -> CameraInfo -> Camera coordinates
toCamera matrix info =
    let
        xAxis =
            normalize { x = matrix.m11, y = matrix.m21, z = matrix.m31 }

        zAxis =
            normalize (cross xAxis { x = matrix.m12, y = matrix.m22, z = matrix.m32 })

        yAxis =
            cross zAxis xAxis

        viewPlane =
            SketchPlane3d.unsafe
                { originPoint = Point3d.meters matrix.m14 matrix.m24 matrix.m34
                , xDirection = Direction3d.unsafe xAxis
                , yDirection = Direction3d.unsafe yAxis
                }
    in
    case info of
        PerspectiveCamera { name, yfov, aspectRatio, znear, zfar } ->
            { name = name
            , camera =
                Camera3d.with
                    { viewPlane = viewPlane
                    , focalDistance = Length.meters 1
                    , projection = Camera3d.Perspective
                    , fov = Camera3d.angle (Angle.radians yfov)
                    }
            , aspectRatio = aspectRatio
            , clipDepth = Length.meters znear
            , farClipDepth = Maybe.map Length.meters zfar
            }

        OrthographicCamera { name, ymag, znear, zfar } ->
            { name = name
            , camera =
                Camera3d.with
                    { viewPlane = viewPlane
                    , focalDistance = Length.meters 1
                    , projection = Camera3d.Orthographic
                    , fov = Camera3d.height (Length.meters (2 * ymag))
                    }
            , aspectRatio = Nothing
            , clipDepth = Length.meters znear
            , farClipDepth = Just (Length.meters zfar)
            }


toLight : Matrix -> LightInfo -> Maybe (Light coordinates)
toLight matrix info =
    let
        light kind =
            Just
                { name = info.name
                , kind = kind
                , color = rgb info.color
                , range = Maybe.map Length.meters info.range
                , position = Point3d.meters matrix.m14 matrix.m24 matrix.m34

                -- lights shine along their local negative Z axis
                , direction = Direction3d.unsafe (normalize { x = -matrix.m13, y = -matrix.m23, z = -matrix.m33 })
                }
    in
    case info.type_ of
        "point" ->
            light (PointLight (LuminousIntensity.candelas info.intensity))

        "spot" ->
            light
                (SpotLight (LuminousIntensity.candelas info.intensity)
                    { innerConeAngle = Angle.radians info.innerConeAngle
                    , outerConeAngle = Angle.radians info.outerConeAngle
                    }
                )

        "directional" ->
            light (DirectionalLight (Illuminance.lux info.intensity))

        _ ->
            Nothing


type alias InternalVertex =
    { position : Vec3
    , normal : Vec3
    , uv : ( Float, Float )
    , uv1 : ( Float, Float )
    , tangent : Maybe ( Vec3, Float )
    , color : Rgba
    }


toVertex : InternalVertex -> Vertex coordinates
toVertex v =
    let
        ( tangent, sign ) =
            Maybe.withDefault ( perpendicular v.normal, 1 ) v.tangent
    in
    { position = Point3d.meters v.position.x v.position.y v.position.z
    , normal = Vector3d.unitless v.normal.x v.normal.y v.normal.z
    , uv = v.uv
    , uv1 = v.uv1
    , tangent = Vector3d.unitless tangent.x tangent.y tangent.z
    , tangentBasisIsRightHanded = sign >= 0
    , color = v.color
    }


{-| One primitive of a mesh, placed with the given matrix, and its bounding box.
`Nothing` for primitives without positions (or without any faces, lines or
points).
-}
buildPrimitive :
    Document
    -> Array Bytes
    -> Array Material
    -> Matrix
    -> String
    -> PrimitiveInfo
    -> Result String (Maybe ( Primitive coordinates, BoundingBox3d Meters coordinates ))
buildPrimitive document buffers allMaterials matrix name info =
    let
        accessorAt maybeIndex =
            case maybeIndex of
                Just index ->
                    readAccessor document buffers index |> Result.map Just

                Nothing ->
                    Ok Nothing

        attribute attributeName =
            accessorAt (Dict.get attributeName info.attributes)

        material =
            info.material
                |> Maybe.andThen (\index -> Array.get index allMaterials)
                |> Maybe.withDefault defaultMaterial

        morphTargets =
            info.targets
                |> List.map
                    (\target ->
                        Result.map3 (\positions normals tangents -> { positions = positions, normals = normals, tangents = tangents })
                            (accessorAt (Dict.get "POSITION" target))
                            (accessorAt (Dict.get "NORMAL" target))
                            (accessorAt (Dict.get "TANGENT" target))
                    )
                |> combine
    in
    Result.map5
        (\maybePositions maybeNormals maybeUvs maybeTangents ( ( maybeUvs1, maybeIndices, targets ), ( maybeJoints, maybeWeights, maybeColors ), ( maybeJoints1, maybeWeights1 ) ) ->
            maybePositions
                |> Maybe.andThen
                    (\positions ->
                        let
                            count =
                                Array.length positions

                            indices =
                                case maybeIndices of
                                    Just values ->
                                        Array.map (\value -> round (Maybe.withDefault 0 (List.head value))) values

                                    Nothing ->
                                        Array.initialize count identity
                        in
                        placePrimitive matrix
                            { positions = positions
                            , normals = maybeNormals
                            , uvs = maybeUvs
                            , uvs1 = maybeUvs1
                            , tangents = maybeTangents
                            , colors = maybeColors
                            , targets = targets
                            , joints = Maybe.map2 Tuple.pair maybeJoints maybeWeights
                            , moreJoints = Maybe.map2 Tuple.pair maybeJoints1 maybeWeights1
                            }
                            (primitiveShape info.mode (determinant matrix < 0) count indices)
                    )
                |> Maybe.map
                    (\( ( mesh, box ), ( deltas, skin, topology ) ) ->
                        ( { name = name
                          , mesh = mesh
                          , hasUvs = maybeUvs /= Nothing
                          , hasSecondUvs = maybeUvs1 /= Nothing
                          , hasTangents = maybeTangents /= Nothing
                          , topology = topology
                          , hasColors = maybeColors /= Nothing
                          , material = material
                          , materialIndex = info.material
                          , variants =
                                info.variants
                                    |> List.concatMap (\mapping -> List.map (\variant -> ( variant, mapping.material )) mapping.variants)
                                    |> Dict.fromList
                          , morphTargets = deltas
                          , skin = skin
                          }
                        , box
                        )
                    )
        )
        (attribute "POSITION")
        (attribute "NORMAL")
        (attribute "TEXCOORD_0")
        (attribute "TANGENT")
        (Result.map3 (\a b c -> ( a, b, c ))
            (Result.map3 (\a b c -> ( a, b, c ))
                (attribute "TEXCOORD_1")
                (accessorAt info.indices)
                morphTargets
            )
            (Result.map3 (\a b c -> ( a, b, c )) (attribute "JOINTS_0") (attribute "WEIGHTS_0") (attribute "COLOR_0"))
            (Result.map2 Tuple.pair (attribute "JOINTS_1") (attribute "WEIGHTS_1"))
        )


{-| The triangles (vertex indices in counterclockwise order, reversed when the
transformation mirrors) of a primitive with the given mode, or its lines or
points. Elements with indices out of range are left out.
-}
primitiveShape : Int -> Bool -> Int -> Array Int -> ( List ( Int, Int, Int ), Topology )
primitiveShape mode flipped count indices =
    let
        length =
            Array.length indices

        at i =
            Maybe.withDefault -1 (Array.get i indices)

        valid i =
            i >= 0 && i < count

        triangle ( a, b, c ) =
            if valid a && valid b && valid c then
                Just
                    (if flipped then
                        ( a, c, b )

                     else
                        ( a, b, c )
                    )

            else
                Nothing

        line ( a, b ) =
            if valid a && valid b then
                Just ( a, b )

            else
                Nothing

        lines pairs =
            ( [], Lines (List.filterMap line pairs) )
    in
    case mode of
        0 ->
            ( [], Points )

        1 ->
            lines (List.map (\i -> ( at (2 * i), at (2 * i + 1) )) (List.range 0 (length // 2 - 1)))

        2 ->
            lines (List.map (\i -> ( at i, at (modBy length (i + 1)) )) (List.range 0 (length - 1)))

        3 ->
            lines (List.map (\i -> ( at i, at (i + 1) )) (List.range 0 (length - 2)))

        5 ->
            ( List.range 0 (length - 3)
                |> List.filterMap
                    (\i ->
                        if modBy 2 i == 0 then
                            triangle ( at i, at (i + 1), at (i + 2) )

                        else
                            triangle ( at i, at (i + 2), at (i + 1) )
                    )
            , Triangles
            )

        6 ->
            ( List.range 0 (length - 3)
                |> List.filterMap (\i -> triangle ( at (i + 1), at (i + 2), at 0 ))
            , Triangles
            )

        _ ->
            ( List.range 0 (length // 3 - 1)
                |> List.filterMap (\i -> triangle ( at (3 * i), at (3 * i + 1), at (3 * i + 2) ))
            , Triangles
            )


placePrimitive :
    Matrix
    ->
        { positions : Array (List Float)
        , normals : Maybe (Array (List Float))
        , uvs : Maybe (Array (List Float))
        , uvs1 : Maybe (Array (List Float))
        , tangents : Maybe (Array (List Float))
        , colors : Maybe (Array (List Float))
        , targets : List { positions : Maybe (Array (List Float)), normals : Maybe (Array (List Float)), tangents : Maybe (Array (List Float)) }
        , joints : Maybe ( Array (List Float), Array (List Float) )
        , moreJoints : Maybe ( Array (List Float), Array (List Float) )
        }
    -> ( List ( Int, Int, Int ), Topology )
    -> Maybe ( ( TriangularMesh (Vertex coordinates), BoundingBox3d Meters coordinates ), ( List (Array (MorphDelta coordinates)), Maybe (Array JointWeights), Topology ) )
placePrimitive matrix attributes ( faces, topology ) =
    let
        normals =
            normalMatrix matrix

        tangentSign =
            if determinant matrix < 0 then
                -1

            else
                1

        uvAt maybeArray index =
            case maybeArray |> Maybe.andThen (Array.get index) of
                Just [ u, v ] ->
                    ( u, v )

                _ ->
                    ( 0, 0 )

        vertexAt index =
            { position = transformPoint matrix (toVec3 (Maybe.withDefault [] (Array.get index attributes.positions)))
            , normal =
                case attributes.normals |> Maybe.andThen (Array.get index) of
                    Just normal ->
                        normalize (transformVector normals (toVec3 normal))

                    Nothing ->
                        { x = 0, y = 0, z = 0 }
            , uv = uvAt attributes.uvs index
            , uv1 = uvAt attributes.uvs1 index
            , tangent =
                case attributes.tangents |> Maybe.andThen (Array.get index) of
                    Just [ x, y, z, w ] ->
                        Just ( normalize (transformVector matrix { x = x, y = y, z = z }), tangentSign * w )

                    _ ->
                        Nothing
            , color =
                case attributes.colors |> Maybe.andThen (Array.get index) of
                    Just [ r, g, b ] ->
                        { red = r, green = g, blue = b, alpha = 1 }

                    Just [ r, g, b, a ] ->
                        { red = r, green = g, blue = b, alpha = a }

                    _ ->
                        white
            }

        allVertices () =
            Array.initialize (Array.length attributes.positions) vertexAt

        -- without normals, each triangle gets its own vertices with its
        -- face normal
        ( vertices, indexedFaces, sources ) =
            case ( topology, attributes.normals ) of
                ( Triangles, Nothing ) ->
                    ( faces
                        |> List.concatMap
                            (\( a, b, c ) ->
                                let
                                    va =
                                        vertexAt a

                                    vb =
                                        vertexAt b

                                    vc =
                                        vertexAt c

                                    faceNormal =
                                        normalize (cross (sub vb.position va.position) (sub vc.position va.position))
                                in
                                [ { va | normal = faceNormal }, { vb | normal = faceNormal }, { vc | normal = faceNormal } ]
                            )
                        |> Array.fromList
                    , List.indexedMap (\i _ -> ( 3 * i, 3 * i + 1, 3 * i + 2 )) faces
                      -- the vertex of the file each vertex comes from
                    , List.concatMap (\( a, b, c ) -> [ a, b, c ]) faces
                    )

                _ ->
                    ( allVertices (), faces, List.range 0 (Array.length attributes.positions - 1) )

        isEmpty =
            case topology of
                Triangles ->
                    List.isEmpty indexedFaces

                Lines segments ->
                    List.isEmpty segments

                Points ->
                    Array.isEmpty vertices
    in
    if isEmpty then
        Nothing

    else
        let
            vectorAt maybeArray index =
                let
                    v =
                        toVec3 (maybeArray |> Maybe.andThen (Array.get index) |> Maybe.withDefault [])
                in
                ( v.x, v.y, v.z )

            influencesAt maybeSet index =
                case maybeSet of
                    Just ( joints, weights ) ->
                        List.map2 (\joint weight -> { joint = round joint, weight = weight })
                            (Maybe.withDefault [] (Array.get index joints))
                            (Maybe.withDefault [] (Array.get index weights))

                    Nothing ->
                        []

            -- JOINTS_0 and WEIGHTS_0, then JOINTS_1 and WEIGHTS_1
            jointWeights firstSet =
                sources
                    |> List.map
                        (\index ->
                            (influencesAt (Just firstSet) index ++ influencesAt attributes.moreJoints index)
                                |> List.filter (\influence -> influence.weight /= 0)
                        )
                    |> Array.fromList

            deltas target =
                sources
                    |> List.map
                        (\index ->
                            let
                                ( px, py, pz ) =
                                    vectorAt target.positions index

                                ( nx, ny, nz ) =
                                    vectorAt target.normals index

                                ( tx, ty, tz ) =
                                    vectorAt target.tangents index
                            in
                            { position = Vector3d.meters px py pz
                            , normal = Vector3d.unitless nx ny nz
                            , tangent = Vector3d.unitless tx ty tz
                            }
                        )
                    |> Array.fromList
        in
        boundsOf vertices
            |> Maybe.map
                (\box ->
                    ( ( TriangularMesh.indexed (Array.map toVertex vertices) indexedFaces, box )
                    , ( List.map deltas attributes.targets
                      , Maybe.map jointWeights attributes.joints
                      , topology
                      )
                    )
                )


white : Rgba
white =
    { red = 1, green = 1, blue = 1, alpha = 1 }


boundsOf : Array InternalVertex -> Maybe (BoundingBox3d Meters coordinates)
boundsOf vertices =
    Array.get 0 vertices
        |> Maybe.map
            (\first ->
                let
                    extrema =
                        Array.foldl
                            (\{ position } acc ->
                                { minX = min acc.minX position.x
                                , maxX = max acc.maxX position.x
                                , minY = min acc.minY position.y
                                , maxY = max acc.maxY position.y
                                , minZ = min acc.minZ position.z
                                , maxZ = max acc.maxZ position.z
                                }
                            )
                            { minX = first.position.x
                            , maxX = first.position.x
                            , minY = first.position.y
                            , maxY = first.position.y
                            , minZ = first.position.z
                            , maxZ = first.position.z
                            }
                            vertices
                in
                BoundingBox3d.fromExtrema
                    { minX = Length.meters extrema.minX
                    , maxX = Length.meters extrema.maxX
                    , minY = Length.meters extrema.minY
                    , maxY = Length.meters extrema.maxY
                    , minZ = Length.meters extrema.minZ
                    , maxZ = Length.meters extrema.maxZ
                    }
            )


{-| Per-vertex tangents from the texture coordinates. The bitangent points up
in the image (towards decreasing `v` in glTF's texture coordinates), like
glTF's tangents.
-}
computeTangents : Array InternalVertex -> List ( Int, Int, Int ) -> Array InternalVertex
computeTangents vertices faces =
    let
        zero =
            { x = 0, y = 0, z = 0 }

        accumulate ( a, b, c ) sums =
            case ( Array.get a vertices, Array.get b vertices, Array.get c vertices ) of
                ( Just va, Just vb, Just vc ) ->
                    let
                        ( u0, v0 ) =
                            va.uv

                        ( u1, v1 ) =
                            vb.uv

                        ( u2, v2 ) =
                            vc.uv

                        e1 =
                            sub vb.position va.position

                        e2 =
                            sub vc.position va.position

                        du1 =
                            u1 - u0

                        dv1 =
                            v1 - v0

                        du2 =
                            u2 - u0

                        dv2 =
                            v2 - v0

                        det =
                            du1 * dv2 - du2 * dv1
                    in
                    if det == 0 then
                        sums

                    else
                        let
                            r =
                                1 / det

                            tangent =
                                scaleBy r (sub (scaleBy dv2 e1) (scaleBy dv1 e2))

                            -- towards increasing v, so negated
                            bitangent =
                                scaleBy -r (sub (scaleBy du1 e2) (scaleBy du2 e1))

                            addTo index soFar =
                                case Array.get index soFar of
                                    Just ( t, bt ) ->
                                        Array.set index ( add t tangent, add bt bitangent ) soFar

                                    Nothing ->
                                        soFar
                        in
                        sums |> addTo a |> addTo b |> addTo c

                _ ->
                    sums

        summed =
            List.foldl accumulate (Array.repeat (Array.length vertices) ( zero, zero )) faces
    in
    Array.indexedMap
        (\index vertex ->
            case Array.get index summed of
                Just ( t, bt ) ->
                    let
                        n =
                            vertex.normal

                        orthogonal =
                            normalize (sub t (scaleBy (dot n t) n))
                    in
                    if dot orthogonal orthogonal < 0.5 then
                        vertex

                    else
                        { vertex
                            | tangent =
                                Just
                                    ( orthogonal
                                    , if dot (cross n orthogonal) bt < 0 then
                                        -1

                                      else
                                        1
                                    )
                        }

                Nothing ->
                    vertex
        )
        vertices
