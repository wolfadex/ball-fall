module Scene3d.DrawMaterial exposing (empty, maxTextureSlots, slotEntries, slotOf, withMaterial)

{-| The parts of a draw that only depend on its material: which texture slots
it uses, and its material's part of the `Draw` uniforms in the shaders, already
encoded. Computed once when a draw is made (see `withMaterial`), rather than
for every draw in every frame.
-}

import Bytes exposing (Bytes, Endianness(..))
import Bytes.Encode as Encode
import Math.Vector4
import Scene3d.Types as Types exposing (Draw, DrawMaterial, MaterialType(..), TextureSlot)
import WebGPU.BindGroup as BindGroup


{-| A draw's material data before it's computed.
-}
empty : DrawMaterial
empty =
    { slots = [], slotEntries = [], front = emptyBytes, middle = emptyBytes, textured = emptyBytes, back = emptyBytes }


emptyBytes : Bytes
emptyBytes =
    Encode.encode (Encode.sequence [])


{-| Compute a draw's material data. Call this whenever a draw is made, and
again after changing any of its material fields (`materialType`, `color`,
`roughness`, `metallic`, `ambientOcclusion`, `textures`, `normalMapType`,
`alphaCutoff`, `distanceRange` or `layers`).
-}
withMaterial : Draw -> Draw
withMaterial draw =
    { draw | material = compute draw }


compute : Draw -> DrawMaterial
compute draw =
    let
        { slots, flags } =
            textureSlots draw

        flag index =
            List.drop index flags |> List.head |> Maybe.withDefault 0

        clearcoatNormal =
            case draw.layers.textures.clearcoatNormal of
                Types.NormalMap { data, format } ->
                    normalMapParameter
                        (case format of
                            Types.OpenglFormat ->
                                1

                            Types.DirectxFormat ->
                                -1
                        )
                        (Just data)
                        (flag 8)

                Types.NoNormalMap ->
                    0

        encode encoders =
            Encode.encode (Encode.sequence encoders)
    in
    { slots = slots
    , slotEntries = slotEntries 0 slots

    -- from `color` to `normalMapType` in the shaders' `Draw`
    , front =
        encode
            [ encodeVec4 draw.color
            , f32 draw.roughness
            , f32 draw.metallic
            , f32 draw.ambientOcclusion
            , f32 (materialTypeValue draw.materialType)
            , Encode.sequence (List.map f32 (List.take 4 flags))
            , f32
                (if draw.normalMapType == 0 then
                    0

                 else
                    normalMapParameter draw.normalMapType draw.textures.normalMap (flag 4)
                )
            ]

    -- after `pointRadius`: from `distanceRange` to the Enterprise PBR layers
    , middle =
        encode
            [ f32 draw.distanceRange
            , f32 draw.alphaCutoff
            , case draw.triplanar of
                Just triplanar ->
                    encodeTriplanar triplanar flag

                Nothing ->
                    encodeLayers draw.layers
            ]

    -- after the instancing fields: the remaining texture flags, the slots'
    -- texture coordinate transforms and the clearcoat normal map
    , textured =
        encode
            [ Encode.sequence (List.map f32 (List.take 12 (List.drop 4 flags)))
            , encodeSlotTransforms slots
            , f32 clearcoatNormal
            ]

    -- after the morph targets and joints: thin film, diffuse transmission,
    -- the last texture flags and dispersion
    , back =
        encode
            [ encodeMoreLayers draw.layers
            , Encode.sequence (List.map f32 (List.drop 16 flags))
            , f32 draw.layers.dispersion
            ]
    }



-- TEXTURE SLOTS


maxTextureSlots : Int
maxTextureSlots =
    8


{-| The bind group 2 entries of texture slots, starting at slot `first`.
-}
slotEntries : Int -> List TextureSlot -> List BindGroup.Entry
slotEntries first slots =
    List.indexedMap
        (\index slot ->
            [ { binding = 2 * (first + index), resource = BindGroup.textureView slot.view }
            , { binding = 2 * (first + index) + 1, resource = BindGroup.sampler slot.sampler }
            ]
        )
        slots
        |> List.concat


slotOf : Types.TextureData -> TextureSlot
slotOf data =
    { view = data.view, sampler = data.sampler, uvTransform = data.uvTransform, uvSet = data.uvSet, pixelArt = data.pixelArt, screenView = data.screenView }


{-| The textures of a draw's material properties, in the order of the
shader's `textureFlags` and `moreTextureFlags`: color, roughness, metallic,
ambient occlusion, normal map, emission, clearcoat, clearcoat roughness,
clearcoat normal map, sheen color, sheen roughness, specular, specular color,
transmission, thickness, anisotropy, iridescence, iridescence thickness,
diffuse transmission, diffuse transmission color.
-}
propertyTextures : Draw -> List (Maybe Types.TextureData)
propertyTextures draw =
    case draw.triplanar of
        Just triplanar ->
            triplanarTextures triplanar

        Nothing ->
            materialTextures draw


{-| The textures of a triplanar material (see `Material.triplanar`), as the
properties from the normal map on (see `kTriplanarMaterial` in the shaders):
the color and normal map of the top, then the sides, then the bottom. The
color property stays untextured, since a color texture there would be used
for the material's alpha.
-}
triplanarTextures : Types.Triplanar -> List (Maybe Types.TextureData)
triplanarTextures { top, sides, bottom } =
    let
        layerTextures layer =
            [ case layer.color of
                Types.Texture { data } ->
                    Just data

                Types.Constant _ ->
                    Nothing
            , case layer.normalMap of
                Types.NormalMap { data } ->
                    Just data

                Types.NoNormalMap ->
                    Nothing
            ]
    in
    List.repeat 4 Nothing
        ++ layerTextures top
        ++ layerTextures sides
        ++ layerTextures bottom
        ++ List.repeat 10 Nothing


materialTextures : Draw -> List (Maybe Types.TextureData)
materialTextures draw =
    let
        layerTextures =
            draw.layers.textures

        layered maybeData =
            if draw.layers.enabled then
                maybeData

            else
                Nothing
    in
    [ draw.textures.color
    , draw.textures.roughness
    , draw.textures.metallic
    , draw.textures.ambientOcclusion
    , draw.textures.normalMap
    , layered layerTextures.emission
    , layered layerTextures.clearcoat
    , layered layerTextures.clearcoatRoughness
    , case layerTextures.clearcoatNormal of
        Types.NormalMap { data } ->
            layered (Just data)

        Types.NoNormalMap ->
            Nothing
    , layered layerTextures.sheenColor
    , layered layerTextures.sheenRoughness
    , layered layerTextures.specular
    , layered layerTextures.specularColor
    , layered layerTextures.transmission
    , layered layerTextures.thickness
    , layered layerTextures.anisotropy
    , layered layerTextures.iridescence
    , layered layerTextures.iridescenceThickness
    , layered layerTextures.diffuseTransmission
    , layered layerTextures.diffuseTransmissionColor
    ]


{-| Which texture slots a draw uses, and the texture flag of each material
property (see `Draw.textureFlags` in the shaders): properties that use the
same image the same way (same view, sampler and texture coordinates) share a
slot. The color texture (or the font atlas of text, which is the only texture
there) comes first, so it's always in slot 0. Properties beyond the eighth
distinct texture are treated as untextured.
-}
textureSlots : Draw -> { slots : List TextureSlot, flags : List Float }
textureSlots draw =
    let
        step maybeData ( slots, flags ) =
            case maybeData of
                Nothing ->
                    ( slots, 0 :: flags )

                Just data ->
                    let
                        slot =
                            slotOf data

                        flag index =
                            toFloat (1 + 8 * index + clamp 0 4 data.channel) :: flags
                    in
                    case indexOf slot slots of
                        Just index ->
                            ( slots, flag index )

                        Nothing ->
                            let
                                count =
                                    List.length slots
                            in
                            if count < maxTextureSlots then
                                ( slots ++ [ slot ], flag count )

                            else
                                ( slots, 0 :: flags )

        ( usedSlots, reversedFlags ) =
            List.foldl step ( [], [] ) (propertyTextures draw)
    in
    { slots = usedSlots, flags = List.reverse reversedFlags }


indexOf : a -> List a -> Maybe Int
indexOf item list =
    let
        go index remaining =
            case remaining of
                [] ->
                    Nothing

                first :: rest ->
                    if first == item then
                        Just index

                    else
                        go (index + 1) rest
    in
    go 0 list



-- ENCODING


f32 : Float -> Encode.Encoder
f32 value =
    Encode.float32 LE value


encodeVec4 : Math.Vector4.Vec4 -> Encode.Encoder
encodeVec4 vector =
    let
        v =
            vector
    in
    Encode.sequence [ f32 v.x, f32 v.y, f32 v.z, f32 v.w ]


padding : Int -> Encode.Encoder
padding bytes =
    Encode.sequence (List.repeat (bytes // 4) (Encode.unsignedInt32 LE 0))


{-| The texture slots (see `textureSlots`) as `Draw.slotTransforms` in the
shaders.
-}
encodeSlotTransforms : List TextureSlot -> Encode.Encoder
encodeSlotTransforms slots =
    let
        encodeSlot { uvTransform, uvSet, pixelArt } =
            Encode.sequence
                [ f32 uvTransform.m11
                , f32 uvTransform.m12
                , f32 uvTransform.m13
                , f32 (toFloat uvSet)
                , f32 uvTransform.m21
                , f32 uvTransform.m22
                , f32 uvTransform.m23
                , f32
                    (if pixelArt then
                        1

                     else
                        0
                    )
                ]
    in
    Encode.sequence
        [ Encode.sequence (List.map encodeSlot slots)
        , padding (32 * (maxTextureSlots - List.length slots))
        ]


{-| A normal map's type (1 for OpenGL format, -1 for DirectX format, 0 for
none) times its strength, as the shaders' `getLocalNormal` expects it.
-}
normalMapParameter : Float -> Maybe Types.TextureData -> Float -> Float
normalMapParameter mapType maybeData flag =
    case maybeData of
        Just data ->
            if flag == 0 then
                0

            else
                mapType * data.factor.x

        Nothing ->
            0


materialTypeValue : MaterialType -> Float
materialTypeValue materialType =
    case materialType of
        ConstantMaterial ->
            0

        EmissiveMaterialType ->
            1

        LambertianMaterialType ->
            2

        PhysicalMaterialType ->
            3

        TriplanarMaterialType ->
            4

        ScreenMaterialType ->
            5


{-| A triplanar material's constants, in place of the Enterprise PBR
properties of `Draw` in the shader (see `triplanarLayer` there): the base
color and roughness of the top (in `specular`), the sides (`sheen`) and the
bottom (`layers`), their metallic values (`emission`, whose `w` stays 0 so
that the Enterprise PBR shading is off), and their normal map types times
strengths with one over the scale (`attenuation`). `flag` gives the texture
flags (see `triplanarTextures`).
-}
encodeTriplanar : Types.Triplanar -> (Int -> Float) -> Encode.Encoder
encodeTriplanar { scale, top, sides, bottom } flag =
    let
        constants layer =
            let
                (Types.LinearRgb color) =
                    case layer.color of
                        Types.Constant linearColor ->
                            linearColor

                        Types.Texture { data } ->
                            Types.LinearRgb data.factor
            in
            Encode.sequence
                [ f32 color.x
                , f32 color.y
                , f32 color.z
                , f32 (clamp 0 1 layer.roughness)
                ]

        normalMap layer index =
            case layer.normalMap of
                Types.NormalMap { data, format } ->
                    normalMapParameter
                        (case format of
                            Types.OpenglFormat ->
                                1

                            Types.DirectxFormat ->
                                -1
                        )
                        (Just data)
                        (flag index)

                Types.NoNormalMap ->
                    0
    in
    Encode.sequence
        [ constants top
        , constants sides
        , constants bottom
        , f32 (clamp 0 1 top.metallic)
        , f32 (clamp 0 1 sides.metallic)
        , f32 (clamp 0 1 bottom.metallic)
        , f32 0
        , padding 16
        , f32 (normalMap top 5)
        , f32 (normalMap sides 7)
        , f32 (normalMap bottom 9)
        , f32 (1 / scale)
        ]


{-| The thin film and diffuse transmission properties of `Draw` in the
shader (`iridescence` and `diffuseTransmission`).
-}
encodeMoreLayers : Types.Layers -> Encode.Encoder
encodeMoreLayers layers =
    if layers.enabled then
        Encode.sequence
            [ f32 layers.iridescence
            , f32 layers.iridescenceIndexOfRefraction
            , f32 (layers.iridescenceThicknessMinimum * 1.0e9)
            , f32 ((layers.iridescenceThicknessMaximum - layers.iridescenceThicknessMinimum) * 1.0e9)
            , f32 layers.diffuseTransmission
            , f32 layers.diffuseTransmissionColor.r
            , f32 layers.diffuseTransmissionColor.g
            , f32 layers.diffuseTransmissionColor.b
            ]

    else
        padding 32


{-| The Enterprise PBR properties of `Draw` in the shader.
-}
encodeLayers : Types.Layers -> Encode.Encoder
encodeLayers layers =
    if layers.enabled then
        let
            f0 =
                ((layers.indexOfRefraction - 1) / (layers.indexOfRefraction + 1)) ^ 2
        in
        Encode.sequence
            [ f32 (f0 * layers.specular * layers.specularColor.r)
            , f32 (f0 * layers.specular * layers.specularColor.g)
            , f32 (f0 * layers.specular * layers.specularColor.b)
            , f32 layers.specular
            , f32 layers.sheenColor.r
            , f32 layers.sheenColor.g
            , f32 layers.sheenColor.b
            , f32 layers.sheenRoughness
            , f32 layers.clearcoat
            , f32 layers.clearcoatRoughness
            , f32 layers.anisotropy
            , f32 layers.anisotropyRotation
            , f32 layers.emission.r
            , f32 layers.emission.g
            , f32 layers.emission.b
            , f32 1
            , f32 layers.transmission
            , f32 layers.thickness
            , f32 layers.attenuationDistance
            , f32 layers.indexOfRefraction
            , f32 layers.attenuationColor.r
            , f32 layers.attenuationColor.g
            , f32 layers.attenuationColor.b
            , f32 0
            ]

    else
        padding 96
