module Scene3d.Particles.Start exposing
    ( Start
    , lifetime, size, color, colorBetween
    , velocity, randomVelocity, velocityInCone, velocityFromCenter
    , custom
    )

{-| How particles start out (see [`Particles.effect`](Scene3d-Particles#effect)).
They're applied in order. Before any of them a particle lives 1 second, is
10 cm across, white and opaque, and isn't moving.

    [ Start.lifetime (Value.between (Duration.seconds 2.5) (Duration.seconds 5))
    , Start.size (Value.between (Length.centimeters 2) (Length.centimeters 4))
    , Start.velocityInCone
        { direction = Direction3d.positiveZ
        , angle = Angle.degrees 30
        , speed = Value.between (Speed.metersPerSecond 3) (Speed.metersPerSecond 6)
        }
    ]

@docs Start


# Properties

@docs lifetime, size, color, colorBetween


# Velocity

Velocities add up, so a particle can get a general direction from one and some
randomness from another.

@docs velocity, randomVelocity, velocityInCone, velocityFromCenter


# Your own

@docs custom

-}

import Angle exposing (Angle)
import Color exposing (Color)
import Direction3d exposing (Direction3d)
import Duration exposing (Seconds)
import Length exposing (Meters)
import Math.Vector4 as Vector4
import Quantity
import Scene3d.ColorConversions as ColorConversions
import Scene3d.ParticleCode as ParticleCode exposing (range, value, vec3, vec4)
import Scene3d.Particles.Value exposing (Value)
import Scene3d.Types as Types
import Speed exposing (MetersPerSecond)
import Vector3d exposing (Vector3d)


{-| Something about how particles start.
-}
type alias Start coordinates =
    Types.ParticleStart coordinates


rangeValues : Types.ParticleValue units -> List Float
rangeValues (Types.ParticleValue low high) =
    [ low, high ]


{-| How long particles live.
-}
lifetime : Value Seconds -> Start coordinates
lifetime given =
    Types.ParticleStart
        { kind = "lifetime", values = rangeValues given, code = \o -> "p.lifetime = max(0.0, " ++ range o ++ ");\n" }


{-| How big particles are across. It can change over their lifetime with
[`Life.size`](Scene3d-Particles-Life#size).
-}
size : Value Meters -> Start coordinates
size given =
    Types.ParticleStart
        { kind = "size", values = rangeValues given, code = \o -> "p.size = max(0.0, " ++ range o ++ ");\n" }


colorValues : Color -> List Float
colorValues given =
    let
        (Types.LinearRgb linear) =
            ColorConversions.colorToLinearRgb given

        { x, y, z, w } =
            linear
    in
    [ x, y, z, w ]


{-| The color and opacity of particles (from the color's alpha). It can change
over their lifetime with [`Life.color`](Scene3d-Particles-Life#color) and
[`Life.opacity`](Scene3d-Particles-Life#opacity).
-}
color : Color -> Start coordinates
color given =
    Types.ParticleStart
        { kind = "color", values = colorValues given, code = \o -> "p.color = " ++ vec4 o ++ ";\n" }


{-| Somewhere between two colors, at random, like shades of smoke.
-}
colorBetween : Color -> Color -> Start coordinates
colorBetween first second =
    Types.ParticleStart
        { kind = "colorBetween"
        , values = colorValues first ++ colorValues second
        , code = \o -> "p.color = mix(" ++ vec4 o ++ ", " ++ vec4 (o + 4) ++ ", random());\n"
        }


{-| The same velocity for every particle.
-}
velocity : Vector3d MetersPerSecond coordinates -> Start coordinates
velocity given =
    let
        { x, y, z } =
            Vector3d.unwrap given
    in
    Types.ParticleStart
        { kind = "velocity", values = [ x, y, z ], code = \o -> "p.velocity += " ++ vec3 o ++ ";\n" }


{-| A speed in a random direction.
-}
randomVelocity : Value MetersPerSecond -> Start coordinates
randomVelocity speed =
    Types.ParticleStart
        { kind = "randomVelocity", values = rangeValues speed, code = \o -> "p.velocity += randomDirection() * " ++ range o ++ ";\n" }


{-| A speed in a random direction at most `angle` away from `direction`, like a
fountain or sparks.
-}
velocityInCone : { direction : Direction3d coordinates, angle : Angle, speed : Value MetersPerSecond } -> Start coordinates
velocityInCone { direction, angle, speed } =
    let
        ( u, v ) =
            ParticleCode.perpendiculars direction

        directionValues d =
            let
                { x, y, z } =
                    Direction3d.unwrap d
            in
            [ x, y, z ]
    in
    Types.ParticleStart
        { kind = "cone"
        , values =
            directionValues direction
                ++ directionValues u
                ++ directionValues v
                ++ (Angle.cos (Quantity.clamp Quantity.zero (Angle.degrees 180) angle) :: rangeValues speed)
        , code =
            \o ->
                "{\n    let z = mix("
                    ++ value (o + 9)
                    ++ ", 1.0, random());\n    let angle = 6.28318530718 * random();\n    let r = sqrt(max(0.0, 1.0 - z * z));\n    p.velocity += ("
                    ++ vec3 o
                    ++ " * z + "
                    ++ vec3 (o + 3)
                    ++ " * (r * cos(angle)) + "
                    ++ vec3 (o + 6)
                    ++ " * (r * sin(angle))) * "
                    ++ range (o + 10)
                    ++ ";\n  }\n"
        }


{-| A speed away from the center of the emitter (towards it if negative), like
an explosion, or flames drawn in towards the middle.
-}
velocityFromCenter : Value MetersPerSecond -> Start coordinates
velocityFromCenter speed =
    Types.ParticleStart
        { kind = "fromCenter"
        , values = rangeValues speed
        , code =
            \o ->
                "{\n    let away = p.position - emitterCenter;\n    let distance = length(away);\n    var direction = randomDirection();\n    if (distance > 1.0e-6) { direction = away / distance; }\n    p.velocity += direction * "
                    ++ range o
                    ++ ";\n  }\n"
        }


{-| WGSL statements of your own, changing the new particle `p` (a
`var p : Particle`, see [`Scene3d.Particles`](Scene3d-Particles#the-particles)).
They can use `parameter(i : u32) -> f32` to get the `parameters` (whose number
has to stay the same), `index : u32` (the particle's place), and
`emitterCenter : vec3f`, as well as the functions all modules can use.

    Start.custom
        { parameters = [ 2.0 ]
        , code = "p.velocity.z += parameter(0u) * p.random;"
        }

-}
custom : { parameters : List Float, code : String } -> Start coordinates
custom config =
    Types.ParticleStart (ParticleCode.custom "start" config)
