module Scene3d.Particles.Value exposing (Value, constant, between)

{-| Numbers for particles that can differ from particle to particle, like
lifetimes, sizes and speeds (see
[`Scene3d.Particles.Start`](Scene3d-Particles-Start)), with units:

    Start.lifetime (Value.between (Duration.seconds 0.5) (Duration.seconds 1))

@docs Value, constant, between

-}

import Quantity exposing (Quantity(..))
import Scene3d.Types as Types


{-| A number in some units, picked at random for every particle.
-}
type alias Value units =
    Types.ParticleValue units


{-| The same for every particle.
-}
constant : Quantity Float units -> Value units
constant (Quantity number) =
    Types.ParticleValue number number


{-| Anywhere between two values, at random (evenly spread).
-}
between : Quantity Float units -> Quantity Float units -> Value units
between (Quantity low) (Quantity high) =
    Types.ParticleValue low high
