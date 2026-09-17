module Scene3d.Particles.Life exposing (Life, color, opacity, size)

{-| How particles change as they age (see
[`Particles.effect`](Scene3d-Particles#effect)), given as keyframes: pairs of a
time through their life (0 when they're spawned, 1 when they're gone) and a
value, with straight lines in between (and the first and last values before
and after them). They multiply what particles [started](Scene3d-Particles-Start)
with:

    [ -- yellow at the base, red at the tips
      Life.color [ ( 0, Color.rgb 1 0.8 0.5 ), ( 1, Color.rgb 1 0.45 0.2 ) ]
    , -- fading in quickly, then out
      Life.opacity [ ( 0, 0 ), ( 0.1, 1 ), ( 1, 0 ) ]
    , -- shrinking to half its size
      Life.size [ ( 0, 1 ), ( 1, 0.5 ) ]
    ]

@docs Life, color, opacity, size

-}

import Color exposing (Color)
import Math.Vector4 as Vector4
import Scene3d.ColorConversions as ColorConversions
import Scene3d.ParticleCode as ParticleCode
import Scene3d.Types as Types


{-| Something that changes over particles' lifetime.
-}
type alias Life =
    Types.ParticleLife


{-| Color (and opacity, from the colors' alpha) over a particle's life,
multiplying the color it started with.
-}
color : List ( Float, Color ) -> Life
color keys =
    Types.ParticleLife
        (ParticleCode.keyframes { name = "p.color", wgslType = "vec4f", size = 4, kind = "lifeColor" }
            (List.map
                (\( time, given ) ->
                    let
                        (Types.LinearRgb linear) =
                            ColorConversions.colorToLinearRgb given

                        { x, y, z, w } =
                            linear
                    in
                    ( time, [ x, y, z, w ] )
                )
                keys
            )
        )


{-| Opacity over a particle's life, multiplying the opacity it started with.
-}
opacity : List ( Float, Float ) -> Life
opacity keys =
    Types.ParticleLife
        (ParticleCode.keyframes { name = "p.color.a", wgslType = "f32", size = 1, kind = "lifeOpacity" }
            (List.map (\( time, given ) -> ( time, [ given ] )) keys)
        )


{-| Size over a particle's life, multiplying the size it started with.
-}
size : List ( Float, Float ) -> Life
size keys =
    Types.ParticleLife
        (ParticleCode.keyframes { name = "p.size", wgslType = "f32", size = 1, kind = "lifeSize" }
            (List.map (\( time, given ) -> ( time, [ given ] )) keys)
        )
