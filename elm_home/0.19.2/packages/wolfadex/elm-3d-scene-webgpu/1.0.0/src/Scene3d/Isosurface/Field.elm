module Scene3d.Isosurface.Field exposing
    ( Field
    , metaball, sphere, capsule, block, cylinder, halfSpace, noise, constant
    , sum, scaleBy, union, intersection, subtract, smoothUnion
    , custom
    )

{-| Fields for [isosurfaces](Scene3d-Isosurface): a number at every point in
space, whose surface is where it equals a threshold, facing away from where
it's above. Fields are built in Elm out of shapes and ways of combining them,
and compiled to a compute shader when the isosurface is created:

    metaballs : List Ball -> Field WorldCoordinates
    metaballs balls =
        Field.sum
            (List.map
                (\ball ->
                    Field.metaball
                        { center = ball.position
                        , radius = Length.centimeters 60
                        , strength = 1
                        }
                )
                balls
            )

Like [particle effects](Scene3d-Particles), every number in a field can change
from frame to frame (where the balls are, how big they are) without compiling
anything; its _structure_ (which shapes and combinations, and how many of each)
has to stay the one the isosurface was created with, or nothing is drawn. To
vary how many shapes there are, make room for the most there can be and give
the unused ones no strength.

There are two kinds of fields, which combine in different ways:

  - **Densities**, like [`metaball`](#metaball), are zero far from the shape
    and rise towards its middle. They're added up with [`sum`](#sum), so
    nearby shapes melt into each other; the threshold decides how far out
    the surface is.
  - **Distances**, like [`sphere`](#sphere) and [`block`](#block), are how far
    inside the shape a point is, in meters (negative outside). They're
    combined with [`union`](#union), [`intersection`](#intersection),
    [`subtract`](#subtract) and [`smoothUnion`](#smoothUnion), and drawn with a
    threshold of 0.

@docs Field


# Shapes

@docs metaball, sphere, capsule, block, cylinder, halfSpace, noise, constant


# Combining fields

@docs sum, scaleBy, union, intersection, subtract, smoothUnion


# Custom fields

@docs custom

-}

import Block3d exposing (Block3d)
import Cylinder3d exposing (Cylinder3d)
import Direction3d exposing (Direction3d)
import Frame3d
import Length exposing (Length, Meters)
import LineSegment3d exposing (LineSegment3d)
import Plane3d exposing (Plane3d)
import Point3d exposing (Point3d)
import Scene3d.Types as Types
import Sphere3d exposing (Sphere3d)


{-| A field in a particular coordinate system.
-}
type alias Field coordinates =
    Types.IsosurfaceField coordinates


{-| A field made of other fields, with its WGSL expression made from theirs.
-}
combination : String -> List (Field coordinates) -> List Float -> (List String -> Int -> String) -> Field coordinates
combination name fields ownValues toExpression =
    let
        parts =
            List.map (\(Types.IsosurfaceField part) -> part) fields
    in
    Types.IsosurfaceField
        { shape = name ++ "(" ++ String.join "," (List.map .shape parts) ++ ")"
        , values = ownValues ++ List.concatMap .values parts
        , compile =
            \offset ->
                let
                    ( _, expressions, definitions ) =
                        List.foldl
                            (\part ( partOffset, accumulatedExpressions, accumulatedDefinitions ) ->
                                let
                                    compiled =
                                        part.compile partOffset
                                in
                                ( partOffset + List.length part.values
                                , accumulatedExpressions ++ [ compiled.expression ]
                                , accumulatedDefinitions ++ compiled.definitions
                                )
                            )
                            ( offset + List.length ownValues, [], [] )
                            parts
                in
                { expression = toExpression expressions offset, definitions = definitions }
        }


{-| A shape: a call of a built-in function with the position and its numbers.
-}
builtIn : String -> String -> List Float -> List (Int -> String) -> Field coordinates
builtIn name function values arguments =
    Types.IsosurfaceField
        { shape = name
        , values = values
        , compile =
            \offset ->
                { expression = function ++ "(" ++ String.join ", " ("position" :: List.map (\argument -> argument offset) arguments) ++ ")"
                , definitions = []
                }
        }


value : Int -> Int -> String
value index offset =
    "isosurfaceFieldValue(" ++ String.fromInt (offset + index) ++ "u)"


vec3 : Int -> Int -> String
vec3 index offset =
    "vec3f(" ++ value index offset ++ ", " ++ value (index + 1) offset ++ ", " ++ value (index + 2) offset ++ ")"


pointValues : Point3d Meters coordinates -> List Float
pointValues point =
    let
        { x, y, z } =
            Point3d.toMeters point
    in
    [ x, y, z ]


directionValues : Direction3d coordinates -> List Float
directionValues direction =
    let
        { x, y, z } =
            Direction3d.unwrap direction
    in
    [ x, y, z ]



-- SHAPES


{-| A ball of density: `strength` at its center, falling smoothly to zero at
`radius` (as `strength * (1 - d²/radius²)³`, the 'soft objects' of Wyvill,
McPheeters and Wyvill). With a threshold of `strength / 8`, a ball on its own
has a surface at about 60% of its radius.
-}
metaball : { center : Point3d Meters coordinates, radius : Length, strength : Float } -> Field coordinates
metaball { center, radius, strength } =
    builtIn "metaball"
        "isosurfaceMetaball"
        (pointValues center ++ [ Length.inMeters radius, strength ])
        [ vec3 0, value 3, value 4 ]


{-| How far inside a sphere a point is.
-}
sphere : Sphere3d Meters coordinates -> Field coordinates
sphere givenSphere =
    builtIn "sphere"
        "isosurfaceSphere"
        (pointValues (Sphere3d.centerPoint givenSphere) ++ [ Length.inMeters (Sphere3d.radius givenSphere) ])
        [ vec3 0, value 3 ]


{-| How far inside a capsule a point is: everywhere within `radius` of a line
segment, like a sausage.
-}
capsule : { segment : LineSegment3d Meters coordinates, radius : Length } -> Field coordinates
capsule { segment, radius } =
    let
        ( start, end ) =
            LineSegment3d.endpoints segment
    in
    builtIn "capsule"
        "isosurfaceCapsule"
        (pointValues start ++ pointValues end ++ [ Length.inMeters radius ])
        [ vec3 0, vec3 3, value 6 ]


{-| How far inside a block (which can be rotated) a point is.
-}
block : Block3d Meters coordinates -> Field coordinates
block givenBlock =
    let
        axes =
            Block3d.axes givenBlock

        ( xLength, yLength, zLength ) =
            Block3d.dimensions givenBlock
    in
    builtIn "block"
        "isosurfaceBlock"
        (pointValues (Frame3d.originPoint axes)
            ++ directionValues (Frame3d.xDirection axes)
            ++ directionValues (Frame3d.yDirection axes)
            ++ directionValues (Frame3d.zDirection axes)
            ++ [ Length.inMeters xLength / 2, Length.inMeters yLength / 2, Length.inMeters zLength / 2 ]
        )
        [ vec3 0, vec3 3, vec3 6, vec3 9, vec3 12 ]


{-| How far inside a cylinder a point is.
-}
cylinder : Cylinder3d Meters coordinates -> Field coordinates
cylinder givenCylinder =
    builtIn "cylinder"
        "isosurfaceCylinder"
        (pointValues (Cylinder3d.centerPoint givenCylinder)
            ++ directionValues (Cylinder3d.axialDirection givenCylinder)
            ++ [ Length.inMeters (Cylinder3d.radius givenCylinder), Length.inMeters (Cylinder3d.length givenCylinder) / 2 ]
        )
        [ vec3 0, vec3 3, value 6, value 7 ]


{-| How far behind a plane a point is (on the opposite side to its normal
direction), like how deep under water it is with a plane whose normal points
up.
-}
halfSpace : Plane3d Meters coordinates -> Field coordinates
halfSpace plane =
    builtIn "halfSpace"
        "isosurfaceHalfSpace"
        (pointValues (Plane3d.originPoint plane) ++ directionValues (Plane3d.normalDirection plane))
        [ vec3 0, vec3 3 ]


{-| Smooth random hills and hollows from about -1 to 1, with features about
`scale` in size and `octaves` layers of finer and finer detail (each half the
size and half as strong as the one before). `seed` picks which noise it is.
Add it to a shape (scaled to how rough the shape should be) to roughen it:

    Field.sum
        [ Field.sphere rock
        , Field.noise { scale = Length.centimeters 30, octaves = 3, seed = 7 }
            |> Field.scaleBy 0.1
        ]

-}
noise : { scale : Length, octaves : Int, seed : Float } -> Field coordinates
noise { scale, octaves, seed } =
    builtIn "noise"
        "isosurfaceNoise"
        [ 1 / max 1.0e-6 (Length.inMeters scale), toFloat (clamp 1 8 octaves), seed ]
        [ value 0, value 1, value 2 ]


{-| The same number everywhere, like `Field.constant -12` to lower a field in a
[`sum`](#sum).
-}
constant : Float -> Field coordinates
constant number =
    Types.IsosurfaceField
        { shape = "constant"
        , values = [ number ]
        , compile = \offset -> { expression = value 0 offset, definitions = [] }
        }



-- COMBINING


{-| Add fields up (an empty sum is zero everywhere).
-}
sum : List (Field coordinates) -> Field coordinates
sum fields =
    combination "sum"
        fields
        []
        (\expressions _ ->
            case expressions of
                [] ->
                    "0.0"

                _ ->
                    "(" ++ String.join " + " expressions ++ ")"
        )


{-| Multiply a field by a number.
-}
scaleBy : Float -> Field coordinates -> Field coordinates
scaleBy factor field =
    combination "scaleBy" [ field ] [ factor ] (\expressions offset -> "(" ++ value 0 offset ++ " * " ++ String.concat expressions ++ ")")


{-| Everywhere inside any of the shapes: the largest of the fields.
-}
union : List (Field coordinates) -> Field coordinates
union fields =
    combination "union" fields [] (\expressions _ -> nested "max" "-3.0e38" expressions)


{-| Only where all of the shapes are: the smallest of the fields.
-}
intersection : List (Field coordinates) -> Field coordinates
intersection fields =
    combination "intersection" fields [] (\expressions _ -> nested "min" "3.0e38" expressions)


{-| Cut one shape out of another, like a bite out of an apple:

    apple |> Field.subtract bite

-}
subtract : Field coordinates -> Field coordinates -> Field coordinates
subtract cutter field =
    combination "subtract" [ field, cutter ] [] (\expressions _ -> "min(" ++ String.join ", -" expressions ++ ")")


{-| Like [`union`](#union), with the creases where shapes meet filled in over
about `radius`, so they flow into each other.
-}
smoothUnion : { radius : Length } -> List (Field coordinates) -> Field coordinates
smoothUnion { radius } fields =
    combination "smoothUnion"
        fields
        [ max 1.0e-6 (Length.inMeters radius) ]
        (\expressions offset ->
            case expressions of
                [] ->
                    "-3.0e38"

                first :: rest ->
                    List.foldl (\expression accumulated -> "isosurfaceSmoothMax(" ++ accumulated ++ ", " ++ expression ++ ", " ++ value 0 offset ++ ")") first rest
        )


nested : String -> String -> List String -> String
nested function empty expressions =
    case expressions of
        [] ->
            empty

        first :: rest ->
            List.foldl (\expression accumulated -> function ++ "(" ++ accumulated ++ ", " ++ expression ++ ")") first rest



-- CUSTOM


{-| A field written in WGSL. `code` is the body of a function of
`position : vec3f` (in meters) that returns the field there as an `f32`. It
can use `parameter(i : u32) -> f32` to get the `parameters` (whose number has
to stay the same), and the functions in `functions`, which are WGSL
definitions shared by every custom field that has the same ones (with names
that don't start with `isosurface`).

    Field.custom
        { functions = ""
        , parameters = [ waveHeight ]
        , code = "return parameter(0u) * sin(position.x) - position.z;"
        }

-}
custom : { functions : String, parameters : List Float, code : String } -> Field coordinates
custom config =
    Types.IsosurfaceField
        { shape = "custom" ++ String.fromInt (List.length config.parameters) ++ ":" ++ config.functions ++ ":" ++ config.code
        , -- one more, unused, so that every custom field's offset (and so
          -- its function's name) is different
          values = config.parameters ++ [ 0 ]
        , compile =
            \offset ->
                let
                    name =
                        "isosurfaceCustom" ++ String.fromInt offset
                in
                { expression = name ++ "(position)"
                , definitions =
                    [ config.functions
                    , "fn "
                        ++ name
                        ++ "(position : vec3f) -> f32 {\n  isosurfaceParameterBase = "
                        ++ String.fromInt offset
                        ++ "u;\n"
                        ++ config.code
                        ++ "\n}\n"
                    ]
                }
        }
