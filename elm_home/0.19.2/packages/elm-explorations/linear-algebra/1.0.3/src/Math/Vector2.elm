module Math.Vector2 exposing
    ( Vec2
    , add, sub, negate, scale, dot, normalize, direction
    , length, lengthSquared, distance, distanceSquared
    , vec2, getX, getY, setX, setY, toRecord, fromRecord
    )

{-| Two dimensional vectors as plain records. Make one with `Vec2 x y` or
`{ x = x, y = y }`, read it with `.x` and `.y`, and change it with
`{ v | x = 1 }`. Write it to a buffer with
[`WebGPU.Layout.vec2`](https://package.elm-lang.org/packages/elm-explorations/webgl/latest/WebGPU-Layout#vec2).


# Type

@docs Vec2


# Operations

@docs add, sub, negate, scale, dot, normalize, direction
@docs length, lengthSquared, distance, distanceSquared


# Compatibility

These are for code written for elm-explorations/linear-algebra, where vectors
were opaque. New code can use record syntax instead.

@docs vec2, getX, getY, setX, setY, toRecord, fromRecord

-}


{-| A two dimensional vector.
-}
type alias Vec2 =
    { x : Float, y : Float }


{-| Vector addition: a + b
-}
add : Vec2 -> Vec2 -> Vec2
add a b =
    { x = a.x + b.x, y = a.y + b.y }


{-| Vector subtraction: a - b
-}
sub : Vec2 -> Vec2 -> Vec2
sub a b =
    { x = a.x - b.x, y = a.y - b.y }


{-| Vector negation: -a
-}
negate : Vec2 -> Vec2
negate a =
    { x = -a.x, y = -a.y }


{-| The normalized direction from b to a: (a - b) / |a - b|
-}
direction : Vec2 -> Vec2 -> Vec2
direction a b =
    let
        x =
            a.x - b.x

        y =
            a.y - b.y

        im =
            1.0 / sqrt (x * x + y * y)
    in
    { x = x * im, y = y * im }


{-| The length of the given vector: |a|
-}
length : { a | x : Float, y : Float } -> Float
length a =
    sqrt (a.x * a.x + a.y * a.y)


{-| The square of the length of the given vector: |a| \* |a|
-}
lengthSquared : { a | x : Float, y : Float } -> Float
lengthSquared a =
    a.x * a.x + a.y * a.y


{-| The distance between two vectors.
-}
distance : Vec2 -> Vec2 -> Float
distance a b =
    let
        dx =
            a.x - b.x

        dy =
            a.y - b.y
    in
    sqrt (dx * dx + dy * dy)


{-| The square of the distance between two vectors.
-}
distanceSquared : Vec2 -> Vec2 -> Float
distanceSquared a b =
    let
        dx =
            a.x - b.x

        dy =
            a.y - b.y
    in
    dx * dx + dy * dy


{-| A unit vector with the same direction as the given vector: a / |a|
-}
normalize : Vec2 -> Vec2
normalize a =
    let
        im =
            1.0 / sqrt (a.x * a.x + a.y * a.y)
    in
    { x = a.x * im, y = a.y * im }


{-| Multiply the vector by a scalar: s \* v
-}
scale : Float -> Vec2 -> Vec2
scale k a =
    { x = a.x * k, y = a.y * k }


{-| The dot product of a and b
-}
dot : { a | x : Float, y : Float } -> { b | x : Float, y : Float } -> Float
dot a b =
    a.x * b.x + a.y * b.y



-- COMPATIBILITY


{-| Same as the record constructor `Vec2 x y`. For compatibility with code
written for elm-explorations/linear-algebra; new code can use `Vec2` or a
record literal.
-}
vec2 : Float -> Float -> Vec2
vec2 x y =
    { x = x, y = y }


{-| Same as `.x`.
-}
getX : Vec2 -> Float
getX v =
    v.x


{-| Same as `.y`.
-}
getY : Vec2 -> Float
getY v =
    v.y


{-| Same as `{ v | x = x }`.
-}
setX : Float -> Vec2 -> Vec2
setX x v =
    { v | x = x }


{-| Same as `{ v | y = y }`.
-}
setY : Float -> Vec2 -> Vec2
setY y v =
    { v | y = y }


{-| The vector itself: vectors are records now. For compatibility.
-}
toRecord : Vec2 -> { x : Float, y : Float }
toRecord v =
    v


{-| The record itself: vectors are records now. For compatibility.
-}
fromRecord : { x : Float, y : Float } -> Vec2
fromRecord v =
    v
