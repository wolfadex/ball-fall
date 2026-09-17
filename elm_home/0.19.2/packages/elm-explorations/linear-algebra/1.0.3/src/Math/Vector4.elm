module Math.Vector4 exposing
    ( Vec4
    , add, sub, negate, scale, dot, normalize, direction
    , length, lengthSquared, distance, distanceSquared
    , vec4, getX, getY, getZ, getW, setX, setY, setZ, setW, toRecord, fromRecord
    )

{-| Four dimensional vectors as plain records. Make one with `Vec4 x y z w`
or `{ x = x, y = y, z = z, w = w }`, read it with `.x`, `.y`, `.z` and `.w`,
and change it with `{ v | w = 1 }`. Write it to a buffer with
[`WebGPU.Layout.vec4`](https://package.elm-lang.org/packages/elm-explorations/webgl/latest/WebGPU-Layout#vec4).


# Type

@docs Vec4


# Operations

@docs add, sub, negate, scale, dot, normalize, direction
@docs length, lengthSquared, distance, distanceSquared


# Compatibility

These are for code written for elm-explorations/linear-algebra, where vectors
were opaque. New code can use record syntax instead.

@docs vec4, getX, getY, getZ, getW, setX, setY, setZ, setW, toRecord, fromRecord

-}


{-| A four dimensional vector.
-}
type alias Vec4 =
    { x : Float, y : Float, z : Float, w : Float }


{-| Vector addition: a + b
-}
add : Vec4 -> Vec4 -> Vec4
add a b =
    { x = a.x + b.x, y = a.y + b.y, z = a.z + b.z, w = a.w + b.w }


{-| Vector subtraction: a - b
-}
sub : Vec4 -> Vec4 -> Vec4
sub a b =
    { x = a.x - b.x, y = a.y - b.y, z = a.z - b.z, w = a.w - b.w }


{-| Vector negation: -a
-}
negate : Vec4 -> Vec4
negate a =
    { x = -a.x, y = -a.y, z = -a.z, w = -a.w }


{-| The normalized direction from b to a: (a - b) / |a - b|
-}
direction : Vec4 -> Vec4 -> Vec4
direction a b =
    let
        x =
            a.x - b.x

        y =
            a.y - b.y

        z =
            a.z - b.z

        w =
            a.w - b.w

        im =
            1.0 / sqrt (x * x + y * y + z * z + w * w)
    in
    { x = x * im, y = y * im, z = z * im, w = w * im }


{-| The length of the given vector: |a|
-}
length : { a | x : Float, y : Float, z : Float, w : Float } -> Float
length a =
    sqrt (a.x * a.x + a.y * a.y + a.z * a.z + a.w * a.w)


{-| The square of the length of the given vector: |a| \* |a|
-}
lengthSquared : { a | x : Float, y : Float, z : Float, w : Float } -> Float
lengthSquared a =
    a.x * a.x + a.y * a.y + a.z * a.z + a.w * a.w


{-| The distance between two vectors.
-}
distance : Vec4 -> Vec4 -> Float
distance a b =
    let
        dx =
            a.x - b.x

        dy =
            a.y - b.y

        dz =
            a.z - b.z

        dw =
            a.w - b.w
    in
    sqrt (dx * dx + dy * dy + dz * dz + dw * dw)


{-| The square of the distance between two vectors.
-}
distanceSquared : Vec4 -> Vec4 -> Float
distanceSquared a b =
    let
        dx =
            a.x - b.x

        dy =
            a.y - b.y

        dz =
            a.z - b.z

        dw =
            a.w - b.w
    in
    dx * dx + dy * dy + dz * dz + dw * dw


{-| A unit vector with the same direction as the given vector: a / |a|
-}
normalize : Vec4 -> Vec4
normalize a =
    let
        im =
            1.0 / sqrt (a.x * a.x + a.y * a.y + a.z * a.z + a.w * a.w)
    in
    { x = a.x * im, y = a.y * im, z = a.z * im, w = a.w * im }


{-| Multiply the vector by a scalar: s \* v
-}
scale : Float -> Vec4 -> Vec4
scale k a =
    { x = a.x * k, y = a.y * k, z = a.z * k, w = a.w * k }


{-| The dot product of a and b
-}
dot : { a | x : Float, y : Float, z : Float, w : Float } -> { b | x : Float, y : Float, z : Float, w : Float } -> Float
dot a b =
    a.x * b.x + a.y * b.y + a.z * b.z + a.w * b.w



-- COMPATIBILITY


{-| Same as the record constructor `Vec4 x y z w`. For compatibility with code
written for elm-explorations/linear-algebra; new code can use `Vec4` or a
record literal.
-}
vec4 : Float -> Float -> Float -> Float -> Vec4
vec4 x y z w =
    { x = x, y = y, z = z, w = w }


{-| Same as `.x`.
-}
getX : Vec4 -> Float
getX v =
    v.x


{-| Same as `.y`.
-}
getY : Vec4 -> Float
getY v =
    v.y


{-| Same as `.z`.
-}
getZ : Vec4 -> Float
getZ v =
    v.z


{-| Same as `.w`.
-}
getW : Vec4 -> Float
getW v =
    v.w


{-| Same as `{ v | x = x }`.
-}
setX : Float -> Vec4 -> Vec4
setX x v =
    { v | x = x }


{-| Same as `{ v | y = y }`.
-}
setY : Float -> Vec4 -> Vec4
setY y v =
    { v | y = y }


{-| Same as `{ v | z = z }`.
-}
setZ : Float -> Vec4 -> Vec4
setZ z v =
    { v | z = z }


{-| Same as `{ v | w = w }`.
-}
setW : Float -> Vec4 -> Vec4
setW w v =
    { v | w = w }


{-| The vector itself: vectors are records now. For compatibility.
-}
toRecord : Vec4 -> { x : Float, y : Float, z : Float, w : Float }
toRecord v =
    v


{-| The record itself: vectors are records now. For compatibility.
-}
fromRecord : { x : Float, y : Float, z : Float, w : Float } -> Vec4
fromRecord v =
    v
