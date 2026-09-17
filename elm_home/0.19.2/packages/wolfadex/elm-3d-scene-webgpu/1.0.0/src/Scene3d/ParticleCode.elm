module Scene3d.ParticleCode exposing (custom, keyframes, perpendiculars, range, value, vec3, vec4)

{-| Helpers for writing the WGSL of particle effect modules (see
`Scene3d.Particles`): every module's numbers are in the frame's `values`,
starting at the index its code is given.
-}

import Direction3d exposing (Direction3d)
import Scene3d.Types as Types


value : Int -> String
value index =
    "value(" ++ String.fromInt index ++ "u)"


vec3 : Int -> String
vec3 index =
    "vec3f(" ++ value index ++ ", " ++ value (index + 1) ++ ", " ++ value (index + 2) ++ ")"


vec4 : Int -> String
vec4 index =
    "vec4f(" ++ value index ++ ", " ++ value (index + 1) ++ ", " ++ value (index + 2) ++ ", " ++ value (index + 3) ++ ")"


{-| A random number between the two values at `index`.
-}
range : Int -> String
range index =
    "mix(" ++ value index ++ ", " ++ value (index + 1) ++ ", random())"


{-| Two directions perpendicular to the given one and to each other.
-}
perpendiculars : Direction3d coordinates -> ( Direction3d coordinates, Direction3d coordinates )
perpendiculars direction =
    let
        u =
            Direction3d.perpendicularTo direction

        v =
            Direction3d.unsafe
                (let
                    a =
                        Direction3d.unwrap direction

                    b =
                        Direction3d.unwrap u
                 in
                 { x = a.y * b.z - a.z * b.y
                 , y = a.z * b.x - a.x * b.z
                 , z = a.x * b.y - a.y * b.x
                 }
                )
    in
    ( u, v )


{-| Piecewise linear interpolation between keyframes of `size` numbers each
(after their time), sorted by time, into the WGSL variable `name` (of type
`wgslType`), at the time `t`. With no keyframes, `name` is left alone.
-}
keyframes : { name : String, wgslType : String, size : Int, kind : String } -> List ( Float, List Float ) -> Types.ParticleModule
keyframes config keys =
    let
        sorted =
            List.sortBy Tuple.first keys

        count =
            List.length sorted

        stride =
            1 + config.size

        keyValue base =
            if config.size == 1 then
                value (base + 1)

            else
                "vec4f(" ++ value (base + 1) ++ ", " ++ value (base + 2) ++ ", " ++ value (base + 3) ++ ", " ++ value (base + 4) ++ ")"
    in
    { kind = config.kind ++ String.fromInt count
    , values = List.concatMap (\( time, numbers ) -> time :: numbers) sorted
    , code =
        \offset ->
            if count == 0 then
                ""

            else
                "{\n    var key : "
                    ++ config.wgslType
                    ++ " = "
                    ++ keyValue offset
                    ++ ";\n"
                    ++ String.concat
                        (List.map
                            (\i ->
                                let
                                    previous =
                                        offset + (i - 1) * stride

                                    base =
                                        offset + i * stride
                                in
                                "    key = mix(key, "
                                    ++ keyValue base
                                    ++ ", clamp((t - "
                                    ++ value previous
                                    ++ ") / max("
                                    ++ value base
                                    ++ " - "
                                    ++ value previous
                                    ++ ", 1.0e-6), 0.0, 1.0));\n"
                            )
                            (List.range 1 (count - 1))
                        )
                    ++ "    "
                    ++ config.name
                    ++ " *= key;\n  }\n"
    }


{-| A module of your own WGSL statements, run with `parameter(i)` giving its
parameters.
-}
custom : String -> { parameters : List Float, code : String } -> Types.ParticleModule
custom kind config =
    { kind = kind ++ String.fromInt (List.length config.parameters) ++ ":" ++ config.code
    , values = config.parameters
    , code =
        \offset ->
            "{\n    parameterBase = " ++ String.fromInt offset ++ "u;\n" ++ config.code ++ "\n  }\n"
    }
