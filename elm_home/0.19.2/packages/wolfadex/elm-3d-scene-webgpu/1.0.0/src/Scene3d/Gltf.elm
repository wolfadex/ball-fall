module Scene3d.Gltf exposing
    ( upload, uploadWith, Options, defaultOptions, lights, light
    , Meshes, uploadMeshes, uploadMeshesWith, posed, posedLights
    , destroy
    )

{-| Draw scenes decoded by the `Gltf` module:

    Gltf.load "assets/ToyCar.glb"
        |> Task.mapError Gltf.errorToString
        |> Task.andThen
            (\gltf ->
                Scene3d.Gltf.upload context gltf
                    |> Task.mapError (\_ -> "Couldn't upload to the GPU")
                    |> Task.map (\entity -> { gltf = gltf, entity = entity })
            )

then

    Scene3d.custom context
        { lights = Scene3d.lights { shadowCasters = Scene3d.Gltf.lights gltf, others = [] }
        , entities = [ entity ]
        , ...
        }

Entities and lights are in [`Gltf.SceneCoordinates`](https://package.elm-lang.org/packages/wolfadex/elm-gltf/latest/Gltf#SceneCoordinates),
where Y is up. To put a scene into a Z-up world, place it with a frame that
stands it upright:

    standingAt : Point3d Meters WorldCoordinates -> Frame3d Meters WorldCoordinates { defines : Gltf.SceneCoordinates }
    standingAt position =
        Frame3d.atPoint position
            |> Frame3d.rotateAroundOwn Frame3d.xAxis (Angle.degrees 90)

    entity |> Scene3d.placeIn (standingAt Point3d.origin)

and lights with [`Light.placeIn`](Scene3d-Light#placeIn).


## How materials are mapped

  - The metallic-roughness model, with base color, metallic, roughness,
    occlusion, normal and emissive textures and their factors, and the alpha
    modes (`Mask` uses an [alpha cutoff](Scene3d-Material#withAlphaCutoff);
    `Blend` only works for constant base colors). The occlusion texture's
    strength is ignored.
  - The material extensions (`KHR_materials_specular`, `_ior`, `_clearcoat`,
    `_sheen`, `_anisotropy`, `_transmission`, `_volume`, `_emissive_strength`,
    `_iridescence`, `_dispersion`, `_diffuse_transmission`) with their
    textures, mapped to the Enterprise PBR layers of
    [`Scene3d.Material`](Scene3d-Material). All materials use the Enterprise
    PBR shading (which is what glTF's material extensions are modeled on).
  - Unlit materials (`KHR_materials_unlit`) become [constant
    colors](Scene3d-Material#color).
  - `KHR_texture_transform`, both sets of texture coordinates and vertex
    colors.
  - Closed meshes (every edge shared by two triangles) with diffuse
    transmission and no volume or transmission get a volume, so light
    scatters through them as a path tracer would see it.
  - Points and lines are drawn one pixel wide, in their base color (without
    textures, vertex colors, morph targets or skins).
  - A material can use up to eight different images (see
    [`Scene3d.Material`](Scene3d-Material#textured-layers)).

@docs upload, uploadWith, Options, defaultOptions, lights, light


## Animation

To animate a scene, upload its meshes once, then draw them where the nodes of a
[`Gltf.Pose`](https://package.elm-lang.org/packages/wolfadex/elm-gltf/latest/Gltf#Pose) put them, every frame:

    Scene3d.Gltf.uploadMeshes context gltf
        |> Task.map (\meshes -> { gltf = gltf, meshes = meshes, time = Quantity.zero })

then

    let
        pose =
            List.foldl (\animation -> Gltf.animate animation model.time)
                (Gltf.restPose model.gltf)
                (Gltf.animations model.gltf)
    in
    Scene3d.Gltf.posed pose model.meshes

Material variants (`KHR_materials_variants`) are chosen with
[`Gltf.withVariant`](https://package.elm-lang.org/packages/wolfadex/elm-gltf/latest/Gltf#withVariant) on the pose, and materials changed by
animations (`KHR_animation_pointer`) are converted again every frame.

@docs Meshes, uploadMeshes, uploadMeshesWith, posed, posedLights


## Freeing GPU memory

@docs destroy

-}

import Angle
import Array exposing (Array)
import BoundingBox3d
import Color exposing (Color)
import Dict exposing (Dict)
import Gltf exposing (Gltf, SceneCoordinates)
import Illuminance
import Length
import LineSegment3d
import Luminance
import LuminousFlux
import LuminousIntensity
import Math.Matrix4 exposing (Mat4)
import Pixels
import Point3d
import Quantity
import Scene3d exposing (Entity)
import Scene3d.Entity as Entity
import Scene3d.Light as Light exposing (Light)
import Scene3d.Material as Material exposing (Material)
import Scene3d.Mesh as Mesh
import Task exposing (Task)
import TriangularMesh
import WebGPU
import WebGPU.Sampler as Sampler


{-| Load the textures of a glTF scene's materials and upload its meshes, giving
one entity with all of them. Opaque meshes cast shadows. Images that can't be
loaded are left out of their materials.
-}
upload : Scene3d.Context -> Gltf -> Task WebGPU.Error (Entity id SceneCoordinates)
upload context gltf =
    uploadWith context defaultOptions gltf


{-| Options for [`uploadWith`](#uploadWith):

  - `emissiveLuminance`: how bright an emissive factor of 1 is. glTF leaves
    this up to the renderer; to make emissive surfaces look as bright as a
    white surface would on screen, use the luminance of your scene's exposure
    (like `Luminance.nits 4000` in daylight, or `Luminance.nits 80` indoors).
  - `dualQuaternionSkinning`: blend the joints of skinned meshes as dual
    quaternions (see [`Scene3d.dualQuaternionSkin`](Scene3d#dualQuaternionSkin))
    instead of as matrices, as glTF does.

-}
type alias Options =
    { emissiveLuminance : Luminance.Luminance
    , dualQuaternionSkinning : Bool
    }


{-| An emissive factor of 1 is 1 nit (very faint, except in very dark scenes).
-}
defaultOptions : Options
defaultOptions =
    { emissiveLuminance = Luminance.nits 1
    , dualQuaternionSkinning = False
    }


{-| Like [`upload`](#upload), with [options](#Options).
-}
uploadWith : Scene3d.Context -> Options -> Gltf -> Task WebGPU.Error (Entity id SceneCoordinates)
uploadWith context options gltf =
    uploadMeshesWith options context gltf
        |> Task.map (posed (Gltf.restPose gltf))


{-| The meshes of a glTF scene, uploaded with their textures, ready to be drawn
in any [pose](#posed).
-}
type Meshes
    = Meshes
        { dualQuaternionSkinning : Bool
        , meshes : Dict Int (List DrawablePrimitive)
        , textures : List (Material.Texture Color)
        }


{-| An uploaded primitive: drawn with its material (or one of its variants),
or with any other material (for materials changed by animations).
-}
type alias DrawablePrimitive =
    { draw : Gltf.Material -> Entity () Gltf.MeshCoordinates

    -- drawn with each of the materials it can have, by index
    , byMaterial : Dict Int (Entity () Gltf.MeshCoordinates)
    , entity : Entity () Gltf.MeshCoordinates
    , materialIndex : Maybe Int
    , variants : Dict Int Int
    , destroy : Task Never ()
    }


{-| Load the textures of a glTF scene's materials and upload the meshes its
nodes use (each once, however many nodes use it). Opaque meshes cast shadows.
Images that can't be loaded are left out of their materials.
-}
uploadMeshes : Scene3d.Context -> Gltf -> Task WebGPU.Error Meshes
uploadMeshes context gltf =
    uploadMeshesWith defaultOptions context gltf


{-| Like [`uploadMeshes`](#uploadMeshes), with [options](#Options).
-}
uploadMeshesWith : Options -> Scene3d.Context -> Gltf -> Task WebGPU.Error Meshes
uploadMeshesWith options context gltf =
    let
        used =
            Gltf.placements (Gltf.restPose gltf)
                |> List.map .mesh
                |> List.foldl (\index -> Dict.insert index ()) Dict.empty

        meshes =
            List.filter (\mesh -> Dict.member mesh.index used) (Gltf.meshes gltf)

        allMaterials =
            Array.fromList (Gltf.materials gltf)

        -- the materials of every primitive, including its variants
        usedMaterials =
            meshes
                |> List.concatMap .primitives
                |> List.concatMap
                    (\primitive ->
                        primitive.material
                            :: List.filterMap (\index -> Array.get index allMaterials) (Dict.values primitive.variants)
                    )
    in
    loadTextures context usedMaterials
        |> Task.andThen
            (\textures ->
                meshes
                    |> List.map
                        (\mesh ->
                            mesh.primitives
                                |> List.map (uploadPrimitive context options textures allMaterials)
                                |> Task.sequence
                                |> Task.map (\drawables -> ( mesh.index, drawables ))
                        )
                    |> Task.sequence
                    |> Task.map
                        (\uploaded ->
                            Meshes
                                { dualQuaternionSkinning = options.dualQuaternionSkinning
                                , meshes = Dict.fromList uploaded
                                , textures = Dict.values textures
                                }
                        )
            )


{-| Free the GPU memory of a scene's meshes and textures right away, instead of
whenever the browser gets around to garbage collecting it. This is optional:
meshes that are no longer used are cleaned up eventually anyway. After
destroying them, make sure that nothing draws them any more. (Entities from
[`upload`](#upload) can't be destroyed; use [`uploadMeshes`](#uploadMeshes) and
[`posed`](#posed) for scenes that you want to destroy.)
-}
destroy : Meshes -> Task Never ()
destroy (Meshes { meshes, textures }) =
    (List.concatMap (List.map .destroy) (Dict.values meshes)
        ++ List.map Material.destroyTexture textures
    )
        |> Task.sequence
        |> Task.map (\_ -> ())


{-| Give an entity the morph target weights of a placement (most meshes have
none, and are left alone).
-}
morphed : Gltf.Placement sceneCoordinates -> Entity id coordinates -> Entity id coordinates
morphed placement entity =
    case placement.weights of
        [] ->
            entity

        weights ->
            Scene3d.morph weights entity


{-| Skin an entity with the joints of a placement, with its skeleton for
`Scene3d.debugSkeleton`.
-}
skinned : Bool -> Gltf.Placement sceneCoordinates -> Entity id coordinates -> Entity id coordinates
skinned dualQuaternion placement entity =
    case placement.joints of
        [] ->
            entity

        joints ->
            Entity.skin dualQuaternion
                joints
                (List.map (\joint -> Just { frame = joint.matrix, parent = joint.parent }) placement.skeleton)
                entity


{-| The meshes of a scene, where the nodes of a pose put them (see
[`Gltf.placements`](https://package.elm-lang.org/packages/wolfadex/elm-gltf/latest/Gltf#placements)), with the pose's material variant and
animated materials.
-}
posed : Gltf.Pose -> Meshes -> Entity id SceneCoordinates
posed pose (Meshes { dualQuaternionSkinning, meshes }) =
    Gltf.placements pose
        |> List.filterMap
            (\placement ->
                Dict.get placement.mesh meshes
                    |> Maybe.map
                        (\drawables ->
                            let
                                entity =
                                    Scene3d.group (List.map (drawPrimitive placement) drawables)
                                        |> morphed placement
                                        |> skinned dualQuaternionSkinning placement

                                ( x, y, z ) =
                                    placement.scale
                            in
                            case placement.instances of
                                [] ->
                                    (if abs (x - 1) < 1.0e-6 && abs (y - 1) < 1.0e-6 && abs (z - 1) < 1.0e-6 then
                                        entity

                                     else
                                        Entity.preScale placement.scale entity
                                    )
                                        |> Scene3d.placeIn placement.frame

                                instances ->
                                    Scene3d.scaledInstances instances entity
                        )
            )
        |> Scene3d.group


drawPrimitive : Gltf.Placement coordinates -> DrawablePrimitive -> Entity id Gltf.MeshCoordinates
drawPrimitive placement drawable =
    let
        index =
            case placement.variant |> Maybe.andThen (\variant -> Dict.get variant drawable.variants) of
                Just variantMaterial ->
                    Just variantMaterial

                Nothing ->
                    drawable.materialIndex
    in
    case index of
        Just materialIndex ->
            case Dict.get materialIndex placement.materials of
                Just animated ->
                    Entity.withoutIds (drawable.draw animated)

                Nothing ->
                    Dict.get materialIndex drawable.byMaterial
                        |> Maybe.withDefault drawable.entity
                        |> Entity.withoutIds

        Nothing ->
            Entity.withoutIds drawable.entity


{-| The lights of a glTF scene, all of them able to cast shadows.
-}
lights : Gltf -> List (Light SceneCoordinates Bool)
lights gltf =
    List.map light (Gltf.lights gltf)


{-| The lights of a glTF scene where a pose puts them (and as animations change
them).
-}
posedLights : Gltf.Pose -> List (Light SceneCoordinates Bool)
posedLights pose =
    List.map light (Gltf.posedLights pose)


{-| A glTF light, able to cast shadows. Light ranges are ignored (lights fall
off physically, with the square of the distance).
-}
light : Gltf.Light coordinates -> Light coordinates Bool
light given =
    let
        luminance =
            relativeLuminance given.color

        chromaticity =
            linearChromaticity given.color

        shadows =
            Light.castsShadows True
    in
    case given.kind of
        Gltf.PointLight intensity ->
            Light.point shadows
                { chromaticity = chromaticity
                , intensity = LuminousFlux.lumens (4 * pi * luminance * LuminousIntensity.inCandelas intensity)
                , position = given.position
                }

        Gltf.SpotLight intensity { innerConeAngle, outerConeAngle } ->
            Light.spot shadows
                { chromaticity = chromaticity
                , intensity = Quantity.multiplyBy luminance intensity
                , position = given.position
                , direction = given.direction
                , coneAngle = Quantity.twice outerConeAngle
                , softness =
                    if Angle.inRadians outerConeAngle > 0 then
                        1 - Quantity.ratio innerConeAngle outerConeAngle

                    else
                        0
                }

        Gltf.DirectionalLight intensity ->
            Light.directional shadows
                { chromaticity = chromaticity
                , intensity = Illuminance.lux (luminance * Illuminance.inLux intensity)
                , direction = given.direction
                }



-- TEXTURES


{-| Every texture a material refers to.
-}
textureRefs : Gltf.Material -> List Gltf.TextureRef
textureRefs material =
    let
        from maybe fields =
            case maybe of
                Just value ->
                    List.map (\field -> field value) fields

                Nothing ->
                    []
    in
    List.filterMap identity
        ([ material.baseColorTexture
         , material.metallicRoughnessTexture
         , material.normalTexture
         , material.occlusionTexture
         , material.emissiveTexture
         ]
            ++ from material.specular [ .texture, .colorTexture ]
            ++ from material.clearcoat [ .texture, .roughnessTexture, .normalTexture ]
            ++ from material.sheen [ .colorTexture, .roughnessTexture ]
            ++ from material.anisotropy [ .texture ]
            ++ from material.transmission [ .texture ]
            ++ from material.volume [ .thicknessTexture ]
            ++ from material.iridescence [ .texture, .thicknessTexture ]
            ++ from material.diffuseTransmission [ .texture, .colorTexture ]
        )


{-| The textures of all materials, loaded once each.
-}
loadTextures : Scene3d.Context -> List Gltf.Material -> Task WebGPU.Error (Dict Int (Material.Texture Color))
loadTextures context materials =
    materials
        |> List.concatMap textureRefs
        |> List.foldl (\ref -> Dict.insert ref.texture.index ref.texture) Dict.empty
        |> Dict.values
        |> List.map
            (\texture ->
                loadTexture context texture
                    |> Task.map (\loaded -> Just ( texture.index, loaded ))
                    |> Task.onError (\_ -> Task.succeed Nothing)
            )
        |> Task.sequence
        |> Task.map (List.filterMap identity >> Dict.fromList)


loadTexture : Scene3d.Context -> Gltf.Texture -> Task WebGPU.Error (Material.Texture Color)
loadTexture context texture =
    let
        options =
            samplerOptions texture.sampler
    in
    case texture.image of
        Gltf.EmbeddedImage { mimeType, bytes } ->
            Material.fromBytes context options { mimeType = mimeType } bytes

        Gltf.ExternalImage { url } ->
            Material.loadWith context options url


samplerOptions : Gltf.Sampler -> Material.Options
samplerOptions sampler =
    let
        filter given =
            case given of
                Gltf.Nearest ->
                    Sampler.Nearest

                Gltf.Linear ->
                    Sampler.Linear

        wrap given =
            case given of
                Gltf.ClampToEdge ->
                    Sampler.ClampToEdge

                Gltf.MirroredRepeat ->
                    Sampler.MirrorRepeat

                Gltf.Repeat ->
                    Sampler.Repeat
    in
    { magnify = filter sampler.magFilter
    , minify = filter sampler.minFilter
    , mipmaps = Maybe.map filter sampler.mipmapFilter
    , horizontalWrap = wrap sampler.wrapS
    , verticalWrap = wrap sampler.wrapT

    -- glTF texture coordinates start at the top left of an image
    , flipY = False
    }


{-| A loaded texture, mapped onto meshes the way a texture reference says
(its `KHR_texture_transform` and set of texture coordinates).
-}
type alias Resolve =
    Maybe Gltf.TextureRef -> Maybe (Material.Texture Color)


resolveWith : Dict Int (Material.Texture Color) -> Resolve
resolveWith textures maybeRef =
    maybeRef
        |> Maybe.andThen
            (\ref ->
                Dict.get ref.texture.index textures
                    |> Maybe.map
                        (\texture ->
                            let
                                transformed =
                                    case ref.transform of
                                        Just { offset, rotation, scale } ->
                                            Material.transformTexture { offset = offset, rotation = Angle.radians rotation, scale = scale } texture

                                        Nothing ->
                                            texture
                            in
                            if ref.texCoord == 1 then
                                Material.useSecondUvs transformed

                            else
                                transformed
                        )
            )


{-| A float property: one channel of its texture times the factor, or just the
factor.
-}
floatTexture : Resolve -> (Material.Texture Color -> Material.Texture Float) -> Float -> Maybe Gltf.TextureRef -> Material.Texture Float
floatTexture resolve channel factor maybeRef =
    case resolve maybeRef of
        Just texture ->
            Material.scaleTexture factor (channel texture)

        Nothing ->
            Material.constant factor


{-| A color property: its texture tinted by the factor, or just the factor.
-}
colorTexture : Resolve -> Color -> Maybe Gltf.TextureRef -> Material.Texture Color
colorTexture resolve factor maybeRef =
    case resolve maybeRef of
        Just texture ->
            Material.tintTexture factor texture

        Nothing ->
            Material.constant factor


normalMap : Resolve -> Maybe Gltf.TextureRef -> Material.NormalMap
normalMap resolve maybeRef =
    case ( resolve maybeRef, maybeRef ) of
        ( Just texture, Just ref ) ->
            Material.toNormalMap Material.openglFormat texture
                |> Material.scaleNormalMap ref.scale

        _ ->
            Material.noNormalMap



-- MESHES


uploadPrimitive :
    Scene3d.Context
    -> Options
    -> Dict Int (Material.Texture Color)
    -> Array Gltf.Material
    -> Gltf.Primitive Gltf.MeshCoordinates
    -> Task WebGPU.Error DrawablePrimitive
uploadPrimitive context options textures allMaterials primitive =
    let
        material =
            primitive.material

        castsShadow given =
            given.alphaMode == Gltf.Opaque && (Maybe.map .factor given.transmission |> Maybe.withDefault 0) == 0 && not given.unlit

        cull given mesh =
            if given.doubleSided then
                mesh

            else
                Mesh.cullBackFaces mesh

        -- a closed mesh with diffuse transmission (and no glass-like
        -- transmission) scatters light through its inside, like a path tracer
        -- would, so it gets a volume if it doesn't have one
        volumeThickness =
            if scattersInside material && isClosed primitive.mesh then
                Just (smallestDimension primitive.mesh)

            else
                Nothing

        asVolume given =
            case ( volumeThickness, scattersInside given ) of
                ( Just thickness, True ) ->
                    { given
                        | volume =
                            Just
                                { thicknessFactor = thickness
                                , thicknessTexture = Nothing
                                , attenuationDistance = Nothing
                                , attenuationColor = { red = 1, green = 1, blue = 1 }
                                }
                    }

                _ ->
                    given

        vertexColors mesh =
            if primitive.hasColors then
                Mesh.withVertexColors (Array.map (.color >> linearColor) (TriangularMesh.vertices primitive.mesh)) mesh

            else
                mesh

        -- the drawable for an uploaded mesh, and its shadow if it casts one
        drawable : (Gltf.Material -> Material Gltf.MeshCoordinates attributes) -> Mesh.Mesh Gltf.MeshCoordinates attributes -> Maybe (Mesh.Shadow Gltf.MeshCoordinates) -> DrawablePrimitive
        drawable toMaterial uploaded shadow =
            let
                draw given =
                    case ( shadow, castsShadow given ) of
                        ( Just uploadedShadow, True ) ->
                            Scene3d.meshWithShadow (toMaterial given) uploaded uploadedShadow

                        _ ->
                            Scene3d.mesh (toMaterial given) uploaded
            in
            { draw = draw
            , byMaterial =
                (primitive.materialIndex :: List.map Just (Dict.values primitive.variants))
                    |> List.filterMap identity
                    |> List.filterMap (\index -> Array.get index allMaterials |> Maybe.map (\given -> ( index, draw given )))
                    |> Dict.fromList
            , entity = draw material
            , materialIndex = primitive.materialIndex
            , variants = primitive.variants
            , destroy =
                Task.sequence [ Mesh.destroy uploaded, Maybe.map Mesh.destroyShadow shadow |> Maybe.withDefault (Task.succeed ()) ]
                    |> Task.map (\_ -> ())
            }

        uploadAs toMaterial mesh =
            Mesh.upload context mesh
                |> Task.andThen
                    (\uploaded ->
                        if castsShadow material then
                            -- the shadow of a deformed mesh is the uploaded mesh
                            -- itself, which this doesn't upload again
                            Mesh.uploadShadow context (Mesh.shadow uploaded)
                                |> Task.map (\shadow -> drawable toMaterial uploaded (Just shadow))

                        else
                            Task.succeed (drawable toMaterial uploaded Nothing)
                    )
    in
    case primitive.topology of
        Gltf.Points ->
            Mesh.points { radius = Pixels.float 1 } (List.map .position (Array.toList (TriangularMesh.vertices primitive.mesh)))
                |> uploadAs (plainMaterial options)

        Gltf.Lines segments ->
            let
                vertices =
                    TriangularMesh.vertices primitive.mesh

                position index =
                    Array.get index vertices |> Maybe.map .position
            in
            segments
                |> List.filterMap (\( a, b ) -> Maybe.map2 LineSegment3d.from (position a) (position b))
                |> Mesh.lineSegments
                |> uploadAs (plainMaterial options)

        Gltf.Triangles ->
            if primitive.hasUvs then
                let
                    refs =
                        textureRefs material

                    needsTangents =
                        material.normalTexture
                            /= Nothing
                            || material.anisotropy
                            /= Nothing
                            || (Maybe.andThen .normalTexture material.clearcoat /= Nothing)

                    withTangents =
                        if needsTangents then
                            Gltf.withTangents primitive

                        else
                            primitive

                    mesh =
                        if primitive.hasSecondUvs && List.any (\ref -> ref.texCoord == 1) refs then
                            withTangents.mesh
                                |> TriangularMesh.mapVertices
                                    (\v ->
                                        { position = v.position
                                        , normal = v.normal
                                        , uv = v.uv
                                        , secondUv = v.uv1
                                        , tangent = v.tangent
                                        , tangentBasisIsRightHanded = v.tangentBasisIsRightHanded
                                        }
                                    )
                                |> Mesh.bumpyFacesWithSecondUvs

                        else
                            withTangents.mesh
                                |> TriangularMesh.mapVertices
                                    (\v ->
                                        { position = v.position
                                        , normal = v.normal
                                        , uv = v.uv
                                        , tangent = v.tangent
                                        , tangentBasisIsRightHanded = v.tangentBasisIsRightHanded
                                        }
                                    )
                                |> Mesh.bumpyFaces
                in
                mesh
                    |> Mesh.withMorphTargets withTangents.morphTargets
                    |> withSkin primitive
                    |> vertexColors
                    |> cull material
                    |> uploadAs (\given -> (toMaterials options textures (asVolume given)).bumpy)

            else
                TriangularMesh.mapVertices (\v -> { position = v.position, normal = v.normal }) primitive.mesh
                    |> Mesh.indexedFaces
                    |> Mesh.withMorphTargets primitive.morphTargets
                    |> withSkin primitive
                    |> vertexColors
                    |> cull material
                    |> uploadAs (\given -> (toMaterials options textures (asVolume given)).uniform)


{-| Whether a material scatters light that gets through its surface around the
inside of a closed mesh: diffuse transmission without a volume or glass-like
transmission.
-}
scattersInside : Gltf.Material -> Bool
scattersInside material =
    (Maybe.map .factor material.diffuseTransmission |> Maybe.withDefault 0)
        > 0
        && material.volume
        == Nothing
        && (Maybe.map .factor material.transmission |> Maybe.withDefault 0)
        == 0


{-| Whether every edge of a mesh is shared by exactly two of its triangles
(with vertices at the same position counted as one, since seams in texture
coordinates or normals split them).
-}
isClosed : TriangularMesh.TriangularMesh { a | position : Point3d.Point3d Length.Meters c } -> Bool
isClosed mesh =
    let
        ( welded, _ ) =
            Array.foldl
                (\vertex ( ids, positions ) ->
                    let
                        p =
                            Point3d.toMeters vertex.position

                        key =
                            ( p.x, p.y, p.z )
                    in
                    case Dict.get key positions of
                        Just id ->
                            ( Array.push id ids, positions )

                        Nothing ->
                            let
                                id =
                                    Dict.size positions
                            in
                            ( Array.push id ids, Dict.insert key id positions )
                )
                ( Array.empty, Dict.empty )
                (TriangularMesh.vertices mesh)

        weld i =
            Array.get i welded |> Maybe.withDefault -1

        addEdge a b counts =
            Dict.update ( min a b, max a b ) (\count -> Just (Maybe.withDefault 0 count + 1)) counts

        edges =
            List.foldl
                (\( i, j, k ) ->
                    let
                        ( a, b, c ) =
                            ( weld i, weld j, weld k )
                    in
                    addEdge a b >> addEdge b c >> addEdge c a
                )
                Dict.empty
                (TriangularMesh.faceIndices mesh)
    in
    not (Dict.isEmpty edges) && List.all (\count -> count == 2) (Dict.values edges)


smallestDimension : TriangularMesh.TriangularMesh { a | position : Point3d.Point3d Length.Meters c } -> Float
smallestDimension mesh =
    case BoundingBox3d.hullN (List.map .position (Array.toList (TriangularMesh.vertices mesh))) of
        Just box ->
            let
                ( x, y, z ) =
                    BoundingBox3d.dimensions box
            in
            Length.inMeters (Quantity.min x (Quantity.min y z))

        Nothing ->
            0


withSkin : Gltf.Primitive coordinates -> Mesh.Mesh coordinates attributes -> Mesh.Mesh coordinates attributes
withSkin primitive mesh =
    case primitive.skin of
        Just skin ->
            Mesh.withSkin skin mesh

        Nothing ->
            mesh


{-| Points and lines: their base color, or their emission if they glow.
-}
plainMaterial : Options -> Gltf.Material -> Material.Plain coordinates
plainMaterial options material =
    let
        factor =
            material.baseColorFactor

        emissive =
            material.emissiveFactor
    in
    if material.unlit || max emissive.red (max emissive.green emissive.blue) <= 0 then
        Material.color (linearColor { factor | alpha = 1 })

    else
        Material.emissive (linearChromaticity emissive)
            (Quantity.multiplyBy (material.emissiveStrength * relativeLuminance emissive) options.emissiveLuminance)



-- MATERIALS


type alias Materials coordinates =
    { bumpy : Material.Bumpy coordinates
    , uniform : Material.Uniform coordinates
    }


toMaterials : Options -> Dict Int (Material.Texture Color) -> Gltf.Material -> Materials coordinates
toMaterials options textures material =
    let
        resolve =
            resolveWith textures

        factor =
            material.baseColorFactor

        baseColor =
            linearColor
                { red = factor.red
                , green = factor.green
                , blue = factor.blue
                , alpha =
                    if material.alphaMode == Gltf.Opaque then
                        1

                    else
                        factor.alpha
                }

        bumpy =
            Material.bumpyPbr
                { baseColor = colorTexture resolve baseColor material.baseColorTexture
                , roughness = floatTexture resolve Material.greenChannel material.roughnessFactor material.metallicRoughnessTexture
                , metallic = floatTexture resolve Material.blueChannel material.metallicFactor material.metallicRoughnessTexture
                , ambientOcclusion = floatTexture resolve Material.redChannel 1 material.occlusionTexture
                , normalMap = normalMap resolve material.normalTexture
                }

        uniform =
            Material.pbr
                { baseColor = baseColor
                , roughness = material.roughnessFactor
                , metallic = material.metallicFactor
                }
    in
    if material.unlit then
        { bumpy =
            case resolve material.baseColorTexture of
                Just texture ->
                    Material.texturedColor (Material.tintTexture baseColor texture)
                        |> alphaCutoff material

                Nothing ->
                    Material.color baseColor |> alphaCutoff material
        , uniform = Material.color baseColor |> alphaCutoff material
        }

    else
        { bumpy = withExtensions options resolve material bumpy

        -- meshes without texture coordinates can't use textures
        , uniform = withExtensions options (\_ -> Nothing) material uniform
        }


alphaCutoff : Gltf.Material -> Material coordinates attributes -> Material coordinates attributes
alphaCutoff material =
    case material.alphaMode of
        Gltf.Mask cutoff ->
            Material.withAlphaCutoff cutoff

        _ ->
            identity


withExtensions : Options -> Resolve -> Gltf.Material -> Material coordinates attributes -> Material coordinates attributes
withExtensions options resolve material =
    let
        apply maybe function given =
            case maybe of
                Just value ->
                    function value given

                Nothing ->
                    given

        emissive =
            material.emissiveFactor

        -- in units of `options.emissiveLuminance`
        emissiveRgb =
            { red = material.emissiveStrength * emissive.red
            , green = material.emissiveStrength * emissive.green
            , blue = material.emissiveStrength * emissive.blue
            }

        brightest =
            max emissiveRgb.red (max emissiveRgb.green emissiveRgb.blue)

        emission given =
            if brightest <= 0 then
                given

            else
                case resolve material.emissiveTexture of
                    Just texture ->
                        Material.withTexturedEmission
                            (Material.tintTexture
                                (rgbColor
                                    { red = emissiveRgb.red / brightest
                                    , green = emissiveRgb.green / brightest
                                    , blue = emissiveRgb.blue / brightest
                                    }
                                )
                                texture
                            )
                            (Quantity.multiplyBy brightest options.emissiveLuminance)
                            given

                    Nothing ->
                        Material.withEmission (linearChromaticity emissiveRgb)
                            (Quantity.multiplyBy (relativeLuminance emissiveRgb) options.emissiveLuminance)
                            given
    in
    -- always setting the index of refraction (1.5 by default, like in glTF)
    -- makes every material use the Enterprise PBR shading, which also
    -- compensates for energy lost on rough surfaces
    Material.withIndexOfRefraction (Maybe.withDefault 1.5 material.ior)
        >> apply material.specular
            (\specular ->
                Material.withTexturedSpecular
                    { strength = floatTexture resolve Material.alphaChannel specular.factor specular.texture
                    , color = colorTexture resolve (rgbColor specular.colorFactor) specular.colorTexture
                    }
            )
        >> apply material.clearcoat
            (\clearcoat ->
                Material.withTexturedClearcoat
                    { strength = floatTexture resolve Material.redChannel clearcoat.factor clearcoat.texture
                    , roughness = floatTexture resolve Material.greenChannel clearcoat.roughnessFactor clearcoat.roughnessTexture
                    , normalMap = normalMap resolve clearcoat.normalTexture
                    }
            )
        >> apply material.sheen
            (\sheen ->
                Material.withTexturedSheen
                    { color = colorTexture resolve (rgbColor sheen.colorFactor) sheen.colorTexture
                    , roughness = floatTexture resolve Material.alphaChannel sheen.roughnessFactor sheen.roughnessTexture
                    }
            )
        >> apply material.anisotropy
            (\anisotropy ->
                Material.withTexturedAnisotropy
                    { strength = anisotropy.strength
                    , rotation = Angle.radians anisotropy.rotation
                    , texture = resolve anisotropy.texture |> Maybe.withDefault (Material.constant Color.white)
                    }
            )
        >> apply material.transmission
            (\transmission -> Material.withTexturedTransmission (floatTexture resolve Material.redChannel transmission.factor transmission.texture))
        >> apply material.volume
            (\volume ->
                Material.withVolume
                    { thickness = Length.meters volume.thicknessFactor
                    , color = rgbColor volume.attenuationColor
                    , distance = Length.meters (Maybe.withDefault 0 volume.attenuationDistance)
                    }
                    >> Material.withThicknessTexture (floatTexture resolve Material.greenChannel 1 volume.thicknessTexture)
            )
        >> apply material.iridescence
            (\iridescence ->
                Material.withTexturedIridescence
                    { strength = floatTexture resolve Material.redChannel iridescence.factor iridescence.texture
                    , indexOfRefraction = iridescence.ior
                    , minimumThickness = Length.nanometers iridescence.thicknessMinimum
                    , maximumThickness = Length.nanometers iridescence.thicknessMaximum
                    , thickness = floatTexture resolve Material.greenChannel 1 iridescence.thicknessTexture
                    }
            )
        >> apply material.dispersion Material.withDispersion
        >> apply material.diffuseTransmission
            (\diffuseTransmission ->
                Material.withTexturedDiffuseTransmission
                    { strength = floatTexture resolve Material.alphaChannel diffuseTransmission.factor diffuseTransmission.texture
                    , color = colorTexture resolve (rgbColor diffuseTransmission.colorFactor) diffuseTransmission.colorTexture
                    }
            )
        >> emission
        >> alphaCutoff material



-- COLORS


relativeLuminance : Gltf.Rgb -> Float
relativeLuminance { red, green, blue } =
    0.2126 * red + 0.7152 * green + 0.0722 * blue


linearChromaticity : Gltf.Rgb -> Light.Chromaticity
linearChromaticity { red, green, blue } =
    let
        brightest =
            max red (max green blue)
    in
    if brightest <= 0 then
        Light.daylight

    else
        Light.color (rgbColor { red = red / brightest, green = green / brightest, blue = blue / brightest })


rgbColor : Gltf.Rgb -> Color
rgbColor { red, green, blue } =
    linearColor { red = red, green = green, blue = blue, alpha = 1 }


{-| A color from linear RGBA components, like glTF's color factors.
-}
linearColor : Gltf.Rgba -> Color
linearColor { red, green, blue, alpha } =
    let
        gamma u =
            let
                clamped =
                    clamp 0 1 u
            in
            if clamped <= 0.0031308 then
                12.92 * clamped

            else
                1.055 * (clamped ^ (1 / 2.4)) - 0.055
    in
    Color.rgba (gamma red) (gamma green) (gamma blue) (clamp 0 1 alpha)
