module Scene3d.Particles.Force exposing
    ( Force
    , gravity, drag, wind, turbulence, attract
    , custom
    )

{-| What moves particles while they live (see
[`Particles.effect`](Scene3d-Particles#effect)): forces change their velocity,
then they move by it. Since effects are given again every frame, forces can
change, like wind picking up.

@docs Force

@docs gravity, drag, wind, turbulence, attract


# Your own

@docs custom

-}

import Acceleration exposing (MetersPerSecondSquared)
import Length exposing (Length, Meters)
import Point3d exposing (Point3d)
import Scene3d.ParticleCode as ParticleCode exposing (value, vec3)
import Scene3d.Types as Types
import Speed exposing (MetersPerSecond)
import Vector3d exposing (Vector3d)


{-| Something that moves particles.
-}
type alias Force coordinates =
    Types.ParticleForce coordinates


xyz : { x : Float, y : Float, z : Float } -> List Float
xyz { x, y, z } =
    [ x, y, z ]


{-| A constant acceleration, like gravity
(`Vector3d.xyz Quantity.zero Quantity.zero (Acceleration.metersPerSecondSquared -9.81)`
when Z is up), or buoyancy for smoke.
-}
gravity : Vector3d MetersPerSecondSquared coordinates -> Force coordinates
gravity acceleration =
    Types.ParticleForce
        { kind = "gravity"
        , values = xyz (Vector3d.unwrap acceleration)
        , code = \o -> "p.velocity += " ++ vec3 o ++ " * deltaTime;\n"
        }


{-| Slowing down in still air: particles lose this fraction of their speed every
second, roughly (more exactly, it decays at this rate). For moving air, see
[`wind`](#wind).
-}
drag : Float -> Force coordinates
drag rate =
    Types.ParticleForce
        { kind = "drag"
        , values = [ max 0 rate ]
        , code = \o -> "p.velocity *= exp(-" ++ value o ++ " * deltaTime);\n"
        }


{-| Carried along by moving air: particles' velocity approaches the wind's,
at `strength` per second (like [`drag`](#drag), which is the same without
wind). Light particles like smoke have a high strength, heavy ones a low one.
-}
wind : { velocity : Vector3d MetersPerSecond coordinates, strength : Float } -> Force coordinates
wind config =
    Types.ParticleForce
        { kind = "wind"
        , values = xyz (Vector3d.unwrap config.velocity) ++ [ max 0 config.strength ]
        , code = \o -> "p.velocity += (" ++ vec3 o ++ " - p.velocity) * (1.0 - exp(-" ++ value (o + 3) ++ " * deltaTime));\n"
        }


{-| Swirling: particles are pushed around by a flow that changes from place to
place (over about `scale`) and over time, with an acceleration of up to about
`strength` (in meters per second squared). The flow doesn't bunch particles
up or thin them out.
-}
turbulence : { strength : Float, scale : Length } -> Force coordinates
turbulence config =
    Types.ParticleForce
        { kind = "turbulence"
        , values = [ config.strength, 1 / max 1.0e-6 (Length.inMeters config.scale) ]
        , code = \o -> "p.velocity += turbulence(p.position * " ++ value (o + 1) ++ ", time()) * (" ++ value o ++ " * deltaTime);\n"
        }


{-| Pulled towards a point with an acceleration of `strength` (in meters per
second squared; pushed away if negative).
-}
attract : { point : Point3d Meters coordinates, strength : Float } -> Force coordinates
attract config =
    Types.ParticleForce
        { kind = "attract"
        , values = xyz (Point3d.unwrap config.point) ++ [ config.strength ]
        , code =
            \o ->
                "{\n    let toPoint = "
                    ++ vec3 o
                    ++ " - p.position;\n    let distance = length(toPoint);\n    if (distance > 1.0e-4) { p.velocity += toPoint * ("
                    ++ value (o + 3)
                    ++ " * deltaTime / distance); }\n  }\n"
        }


{-| WGSL statements of your own, changing the particle `p` (a
`var p : Particle`, see [`Scene3d.Particles`](Scene3d-Particles#the-particles))
over `deltaTime : f32` seconds. They can use `parameter(i : u32) -> f32` to get
the `parameters` (whose number has to stay the same), as well as the functions
all modules can use. Particles move by their velocity after all the forces.

    Force.custom
        { parameters = [ 3.0 ]
        , code = "p.velocity.x += sin(time() * parameter(0u)) * deltaTime;"
        }

-}
custom : { parameters : List Float, code : String } -> Force coordinates
custom config =
    Types.ParticleForce (ParticleCode.custom "force" config)
