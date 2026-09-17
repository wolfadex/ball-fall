module Scene3d.Shadows exposing
    ( Box, Sphere, CasterViews
    , addBox, boxSphere
    , casterViews
    , numLayers
    )

{-| Shadow views: the cameras that shadow maps are rendered from.

  - Directional lights get four cascades, orthographic views each covering a
    slice of the camera's view frustum (split between uniform and logarithmic
    spacing), snapped to whole shadow map texels so that shadow edges don't
    shimmer when the camera moves.
  - Point lights get a perspective view for each cube face, in the order +X,
    -X, +Y, -Y, +Z, -Z (the shaders pick the face by the major axis).
  - Spot lights get a single perspective view covering their cone.
  - Tube, rectangle and disc lights get the views of a point light at their
    middle.

Each view also has what soft shadows need: the far plane (perspective views,
whose near plane is always the far plane over 4000) or the depth range
(orthographic views), and the size of the light (its radius, or the tangent
of the angular radius of a directional light) or zero for hard shadows.

Each view is encoded as the `ShadowView` struct of the shaders.

@docs Box, Sphere, CasterViews
@docs addBox, boxSphere
@docs casterViews
@docs numLayers

-}

import Bytes exposing (Endianness(..))
import Bytes.Encode as Encode
import Math.Matrix4 as Matrix4 exposing (Mat4)
import Math.Vector3 as Vector3 exposing (Vec3)
import Scene3d.Types as Types


{-| An axis-aligned box in world coordinates.
-}
type alias Box =
    { minX : Float
    , minY : Float
    , minZ : Float
    , maxX : Float
    , maxY : Float
    , maxZ : Float
    }


type alias Sphere =
    { center : Vec3
    , radius : Float
    }


{-| The shadow views of one shadow casting light: its type for the shaders
(1 directional, 2 point or another light with a cube of views, 4 spot) and
the encoded views; no views if it has nothing to shadow.
-}
type alias CasterViews =
    { kind : Int
    , views : List Encode.Encoder
    }


{-| Grow a box to include a sphere.
-}
addBox : { x : Float, y : Float, z : Float, radius : Float } -> Maybe Box -> Maybe Box
addBox s current =
    let
        box =
            { minX = s.x - s.radius
            , minY = s.y - s.radius
            , minZ = s.z - s.radius
            , maxX = s.x + s.radius
            , maxY = s.y + s.radius
            , maxZ = s.z + s.radius
            }
    in
    case current of
        Nothing ->
            Just box

        Just b ->
            Just
                { minX = min b.minX box.minX
                , minY = min b.minY box.minY
                , minZ = min b.minZ box.minZ
                , maxX = max b.maxX box.maxX
                , maxY = max b.maxY box.maxY
                , maxZ = max b.maxZ box.maxZ
                }


boxSphere : Box -> Sphere
boxSphere b =
    let
        dx =
            b.maxX - b.minX

        dy =
            b.maxY - b.minY

        dz =
            b.maxZ - b.minZ
    in
    { center = Vec3 ((b.minX + b.maxX) / 2) ((b.minY + b.maxY) / 2) ((b.minZ + b.maxZ) / 2)
    , radius = 0.5 * sqrt (dx * dx + dy * dy + dz * dz)
    }


{-| Shadow map layers to allocate for the given number of shadow views,
rounded up so that the shadow map isn't recreated whenever lights come and go.
-}
numLayers : Int -> Int
numLayers views =
    if views <= 0 then
        1

    else if views <= 4 then
        4

    else if views <= 8 then
        8

    else if views <= 16 then
        16

    else if views <= 32 then
        32

    else
        Types.maxShadowViews


cascades : Int
cascades =
    4


{-| Blend between logarithmic (1) and uniform (0) cascade splits.
-}
splitLambda : Float
splitLambda =
    0.7


casterViews :
    { viewMatrix : Mat4
    , projectionMatrix : Mat4
    , nearClipDepth : Float
    , farClipDepth : Float
    , casters : Maybe Box
    , everything : Maybe Box
    }
    -> Types.Light coordinates castsShadows
    -> CasterViews
casterViews camera (Types.Light light) =
    let
        lightType =
            round light.type_

        kind =
            if lightType >= 5 then
                2

            else
                lightType

        halfAxis =
            Vector3.length (Vec3 light.dx light.dy light.dz)

        secondHalfAxis =
            Vector3.length (Vec3 light.ex light.ey light.ez)

        -- how big the light is, for the width of penumbras: a ball as big
        -- across as it is, roughly
        size =
            case lightType of
                5 ->
                    light.size + 0.5 * halfAxis

                6 ->
                    0.6 * sqrt (halfAxis * halfAxis + secondHalfAxis * secondHalfAxis)

                _ ->
                    light.size
    in
    case ( camera.casters, camera.everything ) of
        ( Just casterBox, Just everythingBox ) ->
            { kind = kind
            , views =
                case kind of
                    1 ->
                        directionalViews camera (boxSphere casterBox) (Vector3.normalize (Vec3 light.x light.y light.z)) size

                    2 ->
                        pointViews (boxSphere everythingBox) (Vec3 light.x light.y light.z) size

                    4 ->
                        spotViews (boxSphere everythingBox) (Vec3 light.x light.y light.z) (Vec3 light.dx light.dy light.dz) light.cosCone size

                    _ ->
                        []
            }

        _ ->
            { kind = kind, views = [] }



-- DIRECTIONAL LIGHTS


directionalViews :
    { a | viewMatrix : Mat4, projectionMatrix : Mat4, nearClipDepth : Float, farClipDepth : Float }
    -> Sphere
    -> Vec3
    -> Float
    -> List Encode.Encoder
directionalViews camera casterSphere directionToLight size =
    case Matrix4.inverse (Matrix4.mul camera.projectionMatrix camera.viewMatrix) of
        Nothing ->
            []

        Just inverseViewProjection ->
            let
                near =
                    camera.nearClipDepth

                far =
                    camera.farClipDepth

                corners z =
                    [ ( -1, -1 ), ( 1, -1 ), ( -1, 1 ), ( 1, 1 ) ]
                        |> List.map (\( x, y ) -> Matrix4.transform inverseViewProjection (Vec3 x y z))

                nearCorners =
                    corners -1

                farCorners =
                    corners 1

                -- frustum corners at a view depth: frustum edges are straight
                -- lines along which view depth changes linearly
                cornersAt depth =
                    let
                        t =
                            (depth - near) / (far - near)
                    in
                    List.map2 (\n f -> Vector3.add n (Vector3.scale t (Vector3.sub f n))) nearCorners farCorners

                split i =
                    let
                        fraction =
                            toFloat i / toFloat cascades

                        uniform =
                            near + (far - near) * fraction

                        logarithmic =
                            near * ((far / near) ^ fraction)
                    in
                    splitLambda * logarithmic + (1 - splitLambda) * uniform

                rotation =
                    Matrix4.makeLookAt (Vec3 0 0 0) (Vector3.negate directionToLight) (upFor directionToLight)

                casterCenter =
                    Matrix4.transform rotation casterSphere.center
            in
            List.range 0 (cascades - 1)
                |> List.map
                    (\i ->
                        let
                            sliceFar =
                                split (i + 1)

                            sliceCorners =
                                cornersAt (split i) ++ cornersAt sliceFar

                            center =
                                Vector3.scale (1 / 8) (List.foldl Vector3.add (Vec3 0 0 0) sliceCorners)

                            radius =
                                sliceCorners
                                    |> List.map (Vector3.distance center)
                                    |> List.maximum
                                    |> Maybe.withDefault 0

                            texel =
                                2 * radius / toFloat Types.shadowMapSize

                            lightCenter =
                                Matrix4.transform rotation center

                            snap value =
                                toFloat (round (value / texel)) * texel

                            x =
                                snap lightCenter.x

                            y =
                                snap lightCenter.y

                            -- the light looks down -z: cover the slice, and
                            -- every caster between it and the light
                            nearPlane =
                                min (-lightCenter.z - radius) (-casterCenter.z - casterSphere.radius)

                            farPlane =
                                -lightCenter.z + radius

                            projection =
                                Matrix4.makeOrtho (x - radius) (x + radius) (y - radius) (y + radius) nearPlane farPlane
                        in
                        encodeView (Matrix4.mul projection rotation) directionToLight 1 sliceFar texel (farPlane - nearPlane) size
                    )



-- POINT AND SPOT LIGHTS


{-| Near and far planes for a perspective view from a light that cover
everything.
-}
depthRange : Sphere -> Vec3 -> ( Float, Float )
depthRange everything position =
    let
        far =
            max 0.1 ((Vector3.distance position everything.center + everything.radius) * 1.01)
    in
    ( max 0.01 (far / 4000), far )


pointViews : Sphere -> Vec3 -> Float -> List Encode.Encoder
pointViews everything position size =
    let
        ( near, far ) =
            depthRange everything position

        -- slightly over 90 degrees so that filtering near face edges stays
        -- inside the face
        halfTangent =
            1 + 4 / toFloat Types.shadowMapSize

        projection =
            Matrix4.makePerspective (2 * atan halfTangent * 180 / pi) 1 near far

        face direction =
            let
                view =
                    Matrix4.makeLookAt position (Vector3.add position direction) (upFor direction)
            in
            encodeView (Matrix4.mul projection view) position 2 0 (2 * halfTangent / toFloat Types.shadowMapSize) far size
    in
    List.map face
        [ Vec3 1 0 0
        , Vec3 -1 0 0
        , Vec3 0 1 0
        , Vec3 0 -1 0
        , Vec3 0 0 1
        , Vec3 0 0 -1
        ]


spotViews : Sphere -> Vec3 -> Vec3 -> Float -> Float -> List Encode.Encoder
spotViews everything position direction cosCone size =
    let
        ( near, far ) =
            depthRange everything position

        halfAngle =
            min (degrees 80) (acos (clamp -1 1 cosCone))

        halfTangent =
            tan halfAngle * (1 + 4 / toFloat Types.shadowMapSize)

        projection =
            Matrix4.makePerspective (2 * atan halfTangent * 180 / pi) 1 near far

        unitDirection =
            Vector3.normalize direction

        view =
            Matrix4.makeLookAt position (Vector3.add position unitDirection) (upFor unitDirection)
    in
    [ encodeView (Matrix4.mul projection view) position 2 0 (2 * halfTangent / toFloat Types.shadowMapSize) far size ]


{-| An up vector that isn't parallel to the given direction.
-}
upFor : Vec3 -> Vec3
upFor direction =
    if abs direction.z < 0.99 then
        Vec3 0 0 1

    else
        Vec3 0 1 0



-- ENCODING


encodeView : Mat4 -> Vec3 -> Float -> Float -> Float -> Float -> Float -> Encode.Encoder
encodeView viewProjection light lightType splitDepth texelSize depthExtent size =
    let
        m =
            viewProjection
    in
    Encode.sequence
        (List.map (\value -> Encode.float32 LE value)
            [ m.m11
            , m.m21
            , m.m31
            , m.m41
            , m.m12
            , m.m22
            , m.m32
            , m.m42
            , m.m13
            , m.m23
            , m.m33
            , m.m43
            , m.m14
            , m.m24
            , m.m34
            , m.m44
            , light.x
            , light.y
            , light.z
            , lightType
            , splitDepth
            , texelSize
            , depthExtent
            , size
            ]
        )
