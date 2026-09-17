module WebGPU.Layout exposing
    ( Layout, storage, uniform, vertex
    , Field, float, int, uint, vec2, vec3, vec4, mat4
    , toBytes, listToBytes
    , stride, vertexBufferLayout
    )

{-| Write Elm records into buffers, laid out the way WGSL reads them.

A layout lists the fields of a struct, each with how to get it from your
value. The layout works out the offsets and padding, and writes values (or
whole lists of them) straight into one `Bytes`:

    type alias Cube =
        { transform : Mat4
        , color : { x : Float, y : Float, z : Float }
        , weight : Float
        }

    cubeLayout : Layout Cube
    cubeLayout =
        Layout.storage
            [ Layout.mat4 .transform
            , Layout.vec3 .color
            , Layout.float .weight
            ]

    Command.writeBuffer
        { buffer = cubeBuffer, offset = 0, data = Layout.listToBytes cubeLayout cubes }

matches

```wgsl
struct Cube {
    transform : mat4x4f,
    color : vec3f,
    weight : f32,
}

@group(0) @binding(0) var<storage> cubes : array<Cube>;
```

Make layouts once, as top level values: a layout works out its offsets when
it's made, and the kernel prepares it the first time it writes.

Vectors are records with `x`, `y`, `z` and `w` fields, and matrices are
records with 16 fields named `m<row><column>` (`m11`, `m21`, … `m44`). Any
record with those fields will do, so these work with any math package that
uses records.


# Layouts

@docs Layout, storage, uniform, vertex


# Fields

@docs Field, float, int, uint, vec2, vec3, vec4, mat4


# Writing

@docs toBytes, listToBytes


# Information

@docs stride, vertexBufferLayout

-}

import Bytes exposing (Bytes)
import Elm.Kernel.WebGPULayout
import WebGPU.RenderPipeline as RenderPipeline


{-| The layout of a struct of type `a` in a buffer: its fields, their offsets,
and the stride between consecutive values.
-}
type Layout a
    = Layout
        { fields : List (Field a)
        , offsets : List Int
        , stride : Int

        -- for the kernel, which turns them into arrays once per layout
        , codes : List Int
        , getters : List (a -> Never)
        }


{-| One field of a struct: how to get it from a value, and what it is in WGSL.
-}
type Field a
    = Field Kind (a -> Never)


type Kind
    = KindFloat
    | KindInt
    | KindUint
    | KindVec2
    | KindVec3
    | KindVec4
    | KindMat4



-- LAYOUTS


{-| For storage buffers (`var<storage>`), and for the buffers of compute
shaders. Follows WGSL's alignment rules: for example a `vec3f` takes 12 bytes
but starts at a multiple of 16, and the struct's size is rounded up to its
largest alignment, which is the stride of `array<Struct>`.
-}
storage : List (Field a) -> Layout a
storage fields =
    layout (\k -> alignOf k) fields
        |> (\( offsets, end, align ) -> make fields offsets (roundUp align end))


{-| For uniform buffers (`var<uniform>`). Like [`storage`](#storage), with the
stride rounded up to a multiple of 16, which uniform buffers need for arrays
of structs.
-}
uniform : List (Field a) -> Layout a
uniform fields =
    layout (\k -> alignOf k) fields
        |> (\( offsets, end, align ) -> make fields offsets (roundUp (max 16 align) end))


{-| For vertex buffers: the fields are packed one after another, with no
padding (a `vec3f` takes 12 bytes). Use
[`vertexBufferLayout`](#vertexBufferLayout) to describe it to the pipeline.
-}
vertex : List (Field a) -> Layout a
vertex fields =
    layout (\_ -> 4) fields
        |> (\( offsets, end, _ ) -> make fields offsets end)


make : List (Field a) -> List Int -> Int -> Layout a
make fields offsets stride_ =
    Layout
        { fields = fields
        , offsets = offsets
        , stride = stride_
        , codes = List.map (\(Field kind _) -> kindCode kind) fields
        , getters = List.map (\(Field _ get) -> get) fields
        }


layout : (Kind -> Int) -> List (Field a) -> ( List Int, Int, Int )
layout align fields =
    List.foldl
        (\(Field kind _) ( offsets, end, maxAlign ) ->
            let
                offset =
                    roundUp (align kind) end
            in
            ( offset :: offsets, offset + sizeOf kind, max maxAlign (align kind) )
        )
        ( [], 0, 4 )
        fields
        |> (\( offsets, end, maxAlign ) -> ( List.reverse offsets, end, maxAlign ))


roundUp : Int -> Int -> Int
roundUp k n =
    ((n + k - 1) // k) * k


alignOf : Kind -> Int
alignOf kind =
    case kind of
        KindFloat ->
            4

        KindInt ->
            4

        KindUint ->
            4

        KindVec2 ->
            8

        KindVec3 ->
            16

        KindVec4 ->
            16

        KindMat4 ->
            16


sizeOf : Kind -> Int
sizeOf kind =
    case kind of
        KindFloat ->
            4

        KindInt ->
            4

        KindUint ->
            4

        KindVec2 ->
            8

        KindVec3 ->
            12

        KindVec4 ->
            16

        KindMat4 ->
            64


{-| The number the kernel switches on.
-}
kindCode : Kind -> Int
kindCode kind =
    case kind of
        KindFloat ->
            0

        KindInt ->
            1

        KindUint ->
            2

        KindVec2 ->
            3

        KindVec3 ->
            4

        KindVec4 ->
            5

        KindMat4 ->
            6



-- FIELDS


field : Kind -> (a -> b) -> Field a
field kind get =
    Field kind (Elm.Kernel.WebGPULayout.coerce get)


{-| An `f32`.
-}
float : (a -> Float) -> Field a
float =
    field KindFloat


{-| An `i32`.
-}
int : (a -> Int) -> Field a
int =
    field KindInt


{-| A `u32`. Negative numbers wrap around, like `bitcast<u32>` would.
-}
uint : (a -> Int) -> Field a
uint =
    field KindUint


{-| A `vec2f`.
-}
vec2 : (a -> { b | x : Float, y : Float }) -> Field a
vec2 =
    field KindVec2


{-| A `vec3f`.
-}
vec3 : (a -> { b | x : Float, y : Float, z : Float }) -> Field a
vec3 =
    field KindVec3


{-| A `vec4f`.
-}
vec4 : (a -> { b | x : Float, y : Float, z : Float, w : Float }) -> Field a
vec4 =
    field KindVec4


{-| A `mat4x4f`, from a record with fields `m<row><column>`. WGSL matrices are
column major, so it's written `m11`, `m21`, `m31`, `m41`, `m12`, ….
-}
mat4 :
    (a
     ->
        { b
            | m11 : Float
            , m21 : Float
            , m31 : Float
            , m41 : Float
            , m12 : Float
            , m22 : Float
            , m32 : Float
            , m42 : Float
            , m13 : Float
            , m23 : Float
            , m33 : Float
            , m43 : Float
            , m14 : Float
            , m24 : Float
            , m34 : Float
            , m44 : Float
        }
    )
    -> Field a
mat4 =
    field KindMat4



-- WRITING


{-| One value, padded to the layout's [`stride`](#stride).
-}
toBytes : Layout a -> a -> Bytes
toBytes l value =
    listToBytes l [ value ]


{-| Values one after another, [`stride`](#stride) bytes apart: an
`array<Struct>` in WGSL, or the elements of a vertex buffer.
-}
listToBytes : Layout a -> List a -> Bytes
listToBytes (Layout l) values =
    Elm.Kernel.WebGPULayout.write l values



-- INFORMATION


{-| Bytes from the start of one value to the next.
-}
stride : Layout a -> Int
stride (Layout l) =
    l.stride


{-| Describes a buffer written with a layout to the render pipeline. The
fields get shader locations in order, starting at `firstLocation`; a `mat4`
field takes four locations, one per column, which the shader reads as four
`vec4f`s:

    RenderPipeline.vertex
        { shader = shader
        , entryPoint = "main"
        , constants = []
        , buffers =
            [ Layout.vertexBufferLayout { stepMode = RenderPipeline.PerVertex, firstLocation = 0 } vertexLayout
            , Layout.vertexBufferLayout { stepMode = RenderPipeline.PerInstance, firstLocation = 2 } instanceLayout
            ]
        }

Any layout can be used as a vertex buffer, but [`vertex`](#vertex) layouts
don't waste space on padding.

-}
vertexBufferLayout : { stepMode : RenderPipeline.StepMode, firstLocation : Int } -> Layout a -> RenderPipeline.VertexBufferLayout
vertexBufferLayout { stepMode, firstLocation } (Layout l) =
    let
        attributes =
            List.map2 (\(Field kind _) offset -> ( kind, offset )) l.fields l.offsets
                |> List.foldl
                    (\( kind, offset ) ( location, acc ) ->
                        case kind of
                            KindMat4 ->
                                ( location + 4
                                , List.map (\column -> { format = RenderPipeline.Float32x4, offset = offset + 16 * column, shaderLocation = location + column }) [ 3, 2, 1, 0 ]
                                    ++ acc
                                )

                            _ ->
                                ( location + 1, { format = vertexFormat kind, offset = offset, shaderLocation = location } :: acc )
                    )
                    ( firstLocation, [] )
                |> Tuple.second
                |> List.reverse
    in
    { arrayStride = l.stride
    , stepMode = stepMode
    , attributes = attributes
    }


vertexFormat : Kind -> RenderPipeline.VertexFormat
vertexFormat kind =
    case kind of
        KindFloat ->
            RenderPipeline.Float32

        KindInt ->
            RenderPipeline.Sint32

        KindUint ->
            RenderPipeline.Uint32

        KindVec2 ->
            RenderPipeline.Float32x2

        KindVec3 ->
            RenderPipeline.Float32x3

        KindVec4 ->
            RenderPipeline.Float32x4

        KindMat4 ->
            RenderPipeline.Float32x4
