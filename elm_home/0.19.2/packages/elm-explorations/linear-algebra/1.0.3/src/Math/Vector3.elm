module Math.Vector3 exposing
    ( Vec3, i, j, k
    , add, sub, negate, scale, dot, cross, normalize, direction
    , length, lengthSquared, distance, distanceSquared
    , vec3, getX, getY, getZ, setX, setY, setZ, toRecord, fromRecord
    )

{-| Three dimensional vectors as plain records. Make one with `Vec3 x y z` or
`{ x = x, y = y, z = z }`, read it with `.x`, `.y` and `.z`, and change it
with `{ v | x = 1 }`. Write it to a buffer with
[`WebGPU.Layout.vec3`](https://package.elm-lang.org/packages/elm-explorations/webgl/latest/WebGPU-Layout#vec3).


# Type

@docs Vec3, i, j, k


# Operations

@docs add, sub, negate, scale, dot, cross, normalize, direction
@docs length, lengthSquared, distance, distanceSquared


# Compatibility

These are for code written for elm-explorations/linear-algebra, where vectors
were opaque. New code can use record syntax instead.

@docs vec3, getX, getY, getZ, setX, setY, setZ, toRecord, fromRecord

-}


{-| A three dimensional vector.
-}
type alias Vec3 =
    { x : Float, y : Float, z : Float }


{-| The unit vector î which points in the x direction: `Vec3 1 0 0`
-}
i : Vec3
i =
    { x = 1, y = 0, z = 0 }


{-| The unit vector ĵ which points in the y direction: `Vec3 0 1 0`
-}
j : Vec3
j =
    { x = 0, y = 1, z = 0 }


{-| The unit vector k̂ which points in the z direction: `Vec3 0 0 1`
-}
k : Vec3
k =
    { x = 0, y = 0, z = 1 }


{-| Vector addition: a + b
-}
add : Vec3 -> Vec3 -> Vec3
add a b =
    { x = a.x + b.x, y = a.y + b.y, z = a.z + b.z }


{-| Vector subtraction: a - b
-}
sub : Vec3 -> Vec3 -> Vec3
sub a b =
    { x = a.x - b.x, y = a.y - b.y, z = a.z - b.z }


{-| Vector negation: -a
-}
negate : Vec3 -> Vec3
negate a =
    { x = -a.x, y = -a.y, z = -a.z }


{-| The normalized direction from b to a: (a - b) / |a - b|
-}
direction : Vec3 -> Vec3 -> Vec3
direction a b =
    let
        x =
            a.x - b.x

        y =
            a.y - b.y

        z =
            a.z - b.z

        im =
            1.0 / sqrt (x * x + y * y + z * z)
    in
    { x = x * im, y = y * im, z = z * im }


{-| The length of the given vector: |a|
-}
length : { a | x : Float, y : Float, z : Float } -> Float
length a =
    sqrt (a.x * a.x + a.y * a.y + a.z * a.z)


{-| The square of the length of the given vector: |a| \* |a|
-}
lengthSquared : { a | x : Float, y : Float, z : Float } -> Float
lengthSquared a =
    a.x * a.x + a.y * a.y + a.z * a.z


{-| The distance between two vectors.
-}
distance : Vec3 -> Vec3 -> Float
distance a b =
    let
        dx =
            a.x - b.x

        dy =
            a.y - b.y

        dz =
            a.z - b.z
    in
    sqrt (dx * dx + dy * dy + dz * dz)


{-| The square of the distance between two vectors.
-}
distanceSquared : Vec3 -> Vec3 -> Float
distanceSquared a b =
    let
        dx =
            a.x - b.x

        dy =
            a.y - b.y

        dz =
            a.z - b.z
    in
    dx * dx + dy * dy + dz * dz


{-| A unit vector with the same direction as the given vector: a / |a|
-}
normalize : Vec3 -> Vec3
normalize a =
    let
        im =
            1.0 / sqrt (a.x * a.x + a.y * a.y + a.z * a.z)
    in
    { x = a.x * im, y = a.y * im, z = a.z * im }


{-| Multiply the vector by a scalar: s \* v
-}
scale : Float -> Vec3 -> Vec3
scale s a =
    { x = a.x * s, y = a.y * s, z = a.z * s }


{-| The dot product of a and b
-}
dot : { a | x : Float, y : Float, z : Float } -> { b | x : Float, y : Float, z : Float } -> Float
dot a b =
    a.x * b.x + a.y * b.y + a.z * b.z


{-| The cross product of a and b
-}
cross : Vec3 -> Vec3 -> Vec3
cross a b =
    { x = a.y * b.z - a.z * b.y
    , y = a.z * b.x - a.x * b.z
    , z = a.x * b.y - a.y * b.x
    }



-- COMPATIBILITY


{-| Same as the record constructor `Vec3 x y z`. For compatibility with code
written for elm-explorations/linear-algebra; new code can use `Vec3` or a
record literal.
-}
vec3 : Float -> Float -> Float -> Vec3
vec3 x y z =
    { x = x, y = y, z = z }


{-| Same as `.x`.
-}
getX : Vec3 -> Float
getX v =
    v.x


{-| Same as `.y`.
-}
getY : Vec3 -> Float
getY v =
    v.y


{-| Same as `.z`.
-}
getZ : Vec3 -> Float
getZ v =
    v.z


{-| Same as `{ v | x = x }`.
-}
setX : Float -> Vec3 -> Vec3
setX x v =
    { v | x = x }


{-| Same as `{ v | y = y }`.
-}
setY : Float -> Vec3 -> Vec3
setY y v =
    { v | y = y }


{-| Same as `{ v | z = z }`.
-}
setZ : Float -> Vec3 -> Vec3
setZ z v =
    { v | z = z }


{-| The vector itself: vectors are records now. For compatibility.
-}
toRecord : Vec3 -> { x : Float, y : Float, z : Float }
toRecord v =
    v


{-| The record itself: vectors are records now. For compatibility.
-}
fromRecord : { x : Float, y : Float, z : Float } -> Vec3
fromRecord v =
    v
