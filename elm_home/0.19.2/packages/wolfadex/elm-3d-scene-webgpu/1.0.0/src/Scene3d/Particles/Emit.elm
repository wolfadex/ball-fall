module Scene3d.Particles.Emit exposing
    ( Emitter
    , point, sphere, disc, block, lineSegment
    )

{-| Where particles are spawned (see [`Particles.effect`](Scene3d-Particles#effect)),
in the effect's coordinates: each new particle starts at a random point of its
emitter. Since effects are given again every frame, emitters can move.

@docs Emitter

@docs point, sphere, disc, block, lineSegment

-}

import Block3d exposing (Block3d)
import Circle3d exposing (Circle3d)
import Frame3d
import Length exposing (Meters)
import LineSegment3d exposing (LineSegment3d)
import Point3d exposing (Point3d)
import Quantity
import Scene3d.ParticleCode exposing (perpendiculars, value, vec3)
import Scene3d.Types as Types
import Sphere3d exposing (Sphere3d)
import Vector3d


{-| Where particles start.
-}
type alias Emitter coordinates =
    Types.ParticleEmitter coordinates


pointValues : Point3d Meters coordinates -> List Float
pointValues givenPoint =
    let
        { x, y, z } =
            Point3d.unwrap givenPoint
    in
    [ x, y, z ]


vectorValues : Vector3d.Vector3d Meters coordinates -> List Float
vectorValues vector =
    let
        { x, y, z } =
            Vector3d.unwrap vector
    in
    [ x, y, z ]


{-| All particles start at a single point.
-}
point : Point3d Meters coordinates -> Emitter coordinates
point givenPoint =
    Types.ParticleEmitter
        { kind = "point"
        , values = pointValues givenPoint
        , code = \o -> "emitterCenter = " ++ vec3 o ++ ";\n  p.position = emitterCenter;\n"
        }


{-| Anywhere inside a sphere.
-}
sphere : Sphere3d Meters coordinates -> Emitter coordinates
sphere givenSphere =
    Types.ParticleEmitter
        { kind = "sphere"
        , values = pointValues (Sphere3d.centerPoint givenSphere) ++ [ Length.inMeters (Sphere3d.radius givenSphere) ]
        , code = \o -> "emitterCenter = " ++ vec3 o ++ ";\n  p.position = emitterCenter + randomInSphere() * " ++ value (o + 3) ++ ";\n"
        }


{-| Anywhere on a flat disc, like the bottom of a flame.
-}
disc : Circle3d Meters coordinates -> Emitter coordinates
disc circle =
    let
        ( u, v ) =
            perpendiculars (Circle3d.axialDirection circle)

        radius =
            Circle3d.radius circle
    in
    Types.ParticleEmitter
        { kind = "disc"
        , values =
            pointValues (Circle3d.centerPoint circle)
                ++ vectorValues (Vector3d.withLength radius u)
                ++ vectorValues (Vector3d.withLength radius v)
        , code =
            \o ->
                "emitterCenter = "
                    ++ vec3 o
                    ++ ";\n  {\n    let r = sqrt(random());\n    let angle = 6.28318530718 * random();\n    p.position = emitterCenter + "
                    ++ vec3 (o + 3)
                    ++ " * (r * cos(angle)) + "
                    ++ vec3 (o + 6)
                    ++ " * (r * sin(angle));\n  }\n"
        }


{-| Anywhere inside a block (which can be rotated).
-}
block : Block3d Meters coordinates -> Emitter coordinates
block givenBlock =
    let
        frame =
            Block3d.axes givenBlock

        ( xLength, yLength, zLength ) =
            Block3d.dimensions givenBlock

        halfAlong direction length =
            vectorValues (Vector3d.withLength (Quantity.half length) direction)
    in
    Types.ParticleEmitter
        { kind = "block"
        , values =
            pointValues (Frame3d.originPoint frame)
                ++ halfAlong (Frame3d.xDirection frame) xLength
                ++ halfAlong (Frame3d.yDirection frame) yLength
                ++ halfAlong (Frame3d.zDirection frame) zLength
        , code =
            \o ->
                "emitterCenter = "
                    ++ vec3 o
                    ++ ";\n  p.position = emitterCenter + "
                    ++ vec3 (o + 3)
                    ++ " * (2.0 * random() - 1.0) + "
                    ++ vec3 (o + 6)
                    ++ " * (2.0 * random() - 1.0) + "
                    ++ vec3 (o + 9)
                    ++ " * (2.0 * random() - 1.0);\n"
        }


{-| Anywhere along a line segment, like a fuse or a crack.
-}
lineSegment : LineSegment3d Meters coordinates -> Emitter coordinates
lineSegment segment =
    let
        ( start, end ) =
            LineSegment3d.endpoints segment
    in
    Types.ParticleEmitter
        { kind = "line"
        , values = pointValues start ++ pointValues end
        , code =
            \o ->
                "emitterCenter = 0.5 * ("
                    ++ vec3 o
                    ++ " + "
                    ++ vec3 (o + 3)
                    ++ ");\n  p.position = mix("
                    ++ vec3 o
                    ++ ", "
                    ++ vec3 (o + 3)
                    ++ ", random());\n"
        }
