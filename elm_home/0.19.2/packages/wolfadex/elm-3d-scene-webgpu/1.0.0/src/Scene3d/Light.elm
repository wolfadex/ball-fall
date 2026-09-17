module Scene3d.Light exposing
    ( Light, CastsShadows
    , castsShadows, neverCastsShadows
    , directional, point, spot, soft, overhead, ambient, disabled
    , tube, rectangle, disc
    , withRadius, withAngularDiameter
    , luminance
    , placeIn
    , Chromaticity
    , color, daylight, sunlight, skylight, incandescent, fluorescent, colorTemperature, chromaticity
    )

{-|

@docs Light, CastsShadows

@docs castsShadows, neverCastsShadows

@docs directional, point, spot, soft, overhead, ambient, disabled


## Light shapes

Real lights have a size: a bulb, a neon tube, a softbox, the sun. Bigger
lights cast softer shadows (with a wider penumbra, the further the shadow is
from what casts it) and show up as bigger highlights on shiny surfaces,
shaped like the light.

@docs tube, rectangle, disc
@docs withRadius, withAngularDiameter

Lights aren't drawn themselves: draw an emissive shape where the light is,
as bright as it:

    Scene3d.sphere (Material.emissive Light.incandescent (Light.luminance bulb)) bulbSphere

@docs luminance


## Transforming

@docs placeIn


## Chromaticity

@docs Chromaticity

@docs color, daylight, sunlight, skylight, incandescent, fluorescent, colorTemperature, chromaticity

-}

import Angle exposing (Angle)
import Circle3d exposing (Circle3d)
import Color exposing (Color)
import Direction3d exposing (Direction3d)
import Frame3d exposing (Frame3d)
import Illuminance exposing (Illuminance)
import Length exposing (Length, Meters)
import Luminance exposing (Luminance)
import LuminousFlux exposing (LuminousFlux)
import LuminousIntensity exposing (LuminousIntensity)
import Math.Vector3 exposing (Vec3)
import Math.Vector4
import Point3d exposing (Point3d)
import Quantity
import Rectangle3d exposing (Rectangle3d)
import Scene3d.ColorConversions as ColorConversions
import Scene3d.Types as Types exposing (LinearRgb(..))
import SketchPlane3d
import Temperature exposing (Temperature)
import Vector3d



----- LIGHT SOURCES -----
--
-- type:
--   0 : disabled
--   1 : directional (XYZ is direction to light, i.e. reversed light direction)
--   2 : point (XYZ is light position)
--   3 : soft lighting (XYZ is up direction, parameter is ratio of below luminance to above)
--   4 : spot (XYZ is light position, D is its direction)
--   5 : tube (XYZ is its middle, D is half its axis, size its radius)
--   6 : rectangle (XYZ is its middle, D and E are half its axes, shining
--       towards D x E)
--   7 : disc (XYZ is its middle, D is the direction it shines in, size its
--       radius)
--
-- Point, spot and directional lights also have a size: the radius of a
-- point or spot light, the tangent of the angular radius of a directional
-- light. The color of point, tube, rectangle and disc lights is their
-- luminous flux; spot lights, their luminous intensity; directional lights,
-- their illuminance.
--
-- [ x_i     r_i          x_j     r_j         ]
-- [ y_i     g_i          y_j     g_j         ]
-- [ z_i     b_i          z_j     b_j         ]
-- [ type_i  parameter_i  type_j  parameter_j ]


{-| A `Light` represents a single source of light in the scene, such as the sun
or a light bulb. Lights are not rendered themselves; they can only be seen by
how they interact with objects in the scene.
-}
type alias Light coordinates castsShadows =
    Types.Light coordinates castsShadows


{-| A 'light' that does not actually do anything. Can be useful if you have
some conditional logic that decides whether a particular light is on or off:

    lamp =
        if model.lampIsOn then
            Light.point (Light.castsShadows True)
                { position = model.lampPosition
                , chromaticity = Light.incandescent
                , intensity = LuminousFlux.lumens 400
                }

        else
            Light.disabled

-}
disabled : Light coordinates castsShadows
disabled =
    Types.Light
        { type_ = 0
        , castsShadows = False
        , x = 0
        , y = 0
        , z = 0
        , r = 0
        , g = 0
        , b = 0
        , parameter = 0
        , dx = 0
        , dy = 0
        , dz = 0
        , cosCone = 0
        , ex = 0
        , ey = 0
        , ez = 0
        , size = 0
        }


{-| The `CastsShadows` type is used to indicate either whether a given light
casts shadows. Lights can usually be constructed using `Light.castsShadows True`
or `Light.castsShadows False`, but if you want to use more than four lights in a
scene then the extra lights must be constructed with the special
`Light.neverCastsShadows` value. This system allows the first four lights to
have shadows dynamically enabled/disabled at runtime, while using the type
system to guarantee that no more than four lights ever cast shadows.
([`Scene3d.lights`](Scene3d#lights) takes any number of lights, of which the
first eight that cast shadows get them.)
-}
type CastsShadows a
    = CastsShadows Bool


{-| Construct a `CastsShadows Bool` value used to indicate whether a given
light casts shadows.
-}
castsShadows : Bool -> CastsShadows Bool
castsShadows flag =
    CastsShadows flag


{-| Construct a special `CastsShadows Never` value used to indicate that a given
light never casts shadows.
-}
neverCastsShadows : CastsShadows Never
neverCastsShadows =
    CastsShadows False


{-| Create a directional light given its chromaticity, intensity, direction, and
whether or not it casts shadows:

    sunlightAtNoon =
        Light.directional (Light.castsShadows True)
            { chromaticity = Light.sunlight
            , intensity = Illuminance.lux 80000
            , direction = Direction3d.negativeZ
            }

Note that the `direction` is the direction the light is traveling (the direction
_of_ the light, not the direction _to_ the light source from the scene).

Directional lights cast uniform light across the entire scene and result in
relatively simple shadows:

![Scene illuminated by a directional light](https://ianmackenzie.github.io/elm-3d-scene/images/1.0.0/directional-light.png)

(Note that this scene also includes some [soft lighting](#soft) in addition to
the directional light.)

-}
directional :
    CastsShadows castsShadows
    ->
        { chromaticity : Chromaticity
        , intensity : Illuminance
        , direction : Direction3d coordinates
        }
    -> Light coordinates castsShadows
directional (CastsShadows shadowFlag) light =
    let
        { x, y, z } =
            Direction3d.unwrap light.direction

        (LinearRgb rgb) =
            ColorConversions.chromaticityToLinearRgb light.intensity light.chromaticity
    in
    Types.Light
        { type_ = 1
        , castsShadows = shadowFlag
        , x = -x
        , y = -y
        , z = -z
        , r = rgb.x
        , g = rgb.y
        , b = rgb.z
        , parameter = 0
        , dx = 0
        , dy = 0
        , dz = 0
        , cosCone = 0
        , ex = 0
        , ey = 0
        , ez = 0
        , size = 0
        }


{-| Create a point light given its chromaticity, intensity, position, and
whether or not it casts shadows:

    tableLamp =
        Light.point (Light.castsShadows True)
            { chromaticity = Light.incandescent
            , intensity = LuminousFlux.lumens 500
            , position = Point3d.centimeters 40 50 30
            }

Compared to a directional light, the illumination from a point light varies more
over the scene (brighter close to the light, less bright further away) and
results in more interesting shadows:

![Scene illuminated by a point light](https://ianmackenzie.github.io/elm-3d-scene/images/1.0.0/point-light.png)

(Note that this scene also includes some [soft lighting](#soft) in addition to
the point light.)

-}
point :
    CastsShadows castsShadows
    ->
        { chromaticity : Chromaticity
        , intensity : LuminousFlux
        , position : Point3d Meters coordinates
        }
    -> Light coordinates castsShadows
point (CastsShadows shadowFlag) light =
    let
        (LinearRgb rgb) =
            ColorConversions.chromaticityToLinearRgb light.intensity light.chromaticity

        { x, y, z } =
            Point3d.unwrap light.position
    in
    Types.Light
        { type_ = 2
        , castsShadows = shadowFlag
        , x = x
        , y = y
        , z = z
        , r = rgb.x
        , g = rgb.y
        , b = rgb.z
        , parameter = 0
        , dx = 0
        , dy = 0
        , dz = 0
        , cosCone = 0
        , ex = 0
        , ey = 0
        , ez = 0
        , size = 0
        }


{-| Create a spot light: a cone of light shining from a point in a particular
direction, like a flashlight, a stage light or a street lamp.

    streetLamp =
        Light.spot (Light.castsShadows True)
            { chromaticity = Light.incandescent
            , intensity = LuminousIntensity.candelas 2000
            , position = Point3d.meters 0 0 4
            , direction = Direction3d.negativeZ
            , coneAngle = Angle.degrees 100
            , softness = 0.3
            }

  - `intensity` is the luminous intensity in the middle of the cone, in
    candelas: the illuminance one meter away (in lux).
  - `coneAngle` is the full angle of the cone, from edge to edge.
  - `softness` is the fraction of the cone (from 0 to 1, outside in) over which
    the light fades out towards the edge.

-}
spot :
    CastsShadows castsShadows
    ->
        { chromaticity : Chromaticity
        , intensity : LuminousIntensity
        , position : Point3d Meters coordinates
        , direction : Direction3d coordinates
        , coneAngle : Angle
        , softness : Float
        }
    -> Light coordinates castsShadows
spot (CastsShadows shadowFlag) light =
    let
        (LinearRgb rgb) =
            ColorConversions.chromaticityToLinearRgb light.intensity light.chromaticity

        position =
            Point3d.unwrap light.position

        direction =
            Direction3d.unwrap light.direction

        halfAngle =
            0.5 * clamp 0 (0.999 * pi) (Angle.inRadians light.coneAngle)

        innerAngle =
            halfAngle * (1 - clamp 0 1 light.softness)
    in
    Types.Light
        { type_ = 4
        , castsShadows = shadowFlag
        , x = position.x
        , y = position.y
        , z = position.z
        , r = rgb.x
        , g = rgb.y
        , b = rgb.z

        -- keep the inner cosine a little larger, to avoid dividing by zero
        , parameter = max (cos innerAngle) (cos halfAngle + 1.0e-4)
        , dx = direction.x
        , dy = direction.y
        , dz = direction.z
        , cosCone = cos halfAngle
        , ex = 0
        , ey = 0
        , ez = 0
        , size = 0
        }


{-| A tube of light, like a neon tube or a fluorescent strip light, shining
in every direction around it:

    neon =
        Light.tube (Light.castsShadows True)
            { chromaticity = Light.colorTemperature (Temperature.kelvins 4000)
            , intensity = LuminousFlux.lumens 1200
            , start = Point3d.meters -0.6 0 2.5
            , end = Point3d.meters 0.6 0 2.5
            , radius = Length.centimeters 1.5
            }

`intensity` is all the light it gives off, in lumens.

-}
tube :
    CastsShadows castsShadows
    ->
        { chromaticity : Chromaticity
        , intensity : LuminousFlux
        , start : Point3d Meters coordinates
        , end : Point3d Meters coordinates
        , radius : Length
        }
    -> Light coordinates castsShadows
tube (CastsShadows shadowFlag) light =
    let
        (LinearRgb rgb) =
            ColorConversions.chromaticityToLinearRgb light.intensity light.chromaticity

        a =
            Point3d.unwrap light.start

        b =
            Point3d.unwrap light.end
    in
    Types.Light
        { type_ = 5
        , castsShadows = shadowFlag
        , x = 0.5 * (a.x + b.x)
        , y = 0.5 * (a.y + b.y)
        , z = 0.5 * (a.z + b.z)
        , r = rgb.x
        , g = rgb.y
        , b = rgb.z
        , parameter = 0
        , dx = 0.5 * (b.x - a.x)
        , dy = 0.5 * (b.y - a.y)
        , dz = 0.5 * (b.z - a.z)
        , cosCone = 0
        , ex = 0
        , ey = 0
        , ez = 0
        , size = max 1.0e-4 (Length.inMeters light.radius)
        }


{-| A rectangle of light, like a softbox, a ceiling panel, a window or a
screen. It shines from one side, the one its normal (the cross product of
its X and Y directions) points to, equally bright everywhere and from every
angle (a Lambertian emitter):

    panel =
        Light.rectangle (Light.castsShadows True)
            { chromaticity = Light.daylight
            , intensity = LuminousFlux.lumens 3000
            , rectangle =
                Rectangle3d.centeredOn
                    (SketchPlane3d.xy |> SketchPlane3d.flip |> SketchPlane3d.moveTo (Point3d.meters 0 0 2.8))
                    ( Length.meters 1.2, Length.meters 0.6 )
            }

`intensity` is all the light it gives off, in lumens.

-}
rectangle :
    CastsShadows castsShadows
    ->
        { chromaticity : Chromaticity
        , intensity : LuminousFlux
        , rectangle : Rectangle3d Meters coordinates
        }
    -> Light coordinates castsShadows
rectangle (CastsShadows shadowFlag) light =
    let
        (LinearRgb rgb) =
            ColorConversions.chromaticityToLinearRgb light.intensity light.chromaticity

        axes =
            Rectangle3d.axes light.rectangle

        center =
            Point3d.unwrap (SketchPlane3d.originPoint axes)

        ( width, height ) =
            Rectangle3d.dimensions light.rectangle

        u =
            Vector3d.unwrap (Vector3d.withLength (Quantity.half width) (SketchPlane3d.xDirection axes))

        v =
            Vector3d.unwrap (Vector3d.withLength (Quantity.half height) (SketchPlane3d.yDirection axes))
    in
    Types.Light
        { type_ = 6
        , castsShadows = shadowFlag
        , x = center.x
        , y = center.y
        , z = center.z
        , r = rgb.x
        , g = rgb.y
        , b = rgb.z
        , parameter = 0
        , dx = u.x
        , dy = u.y
        , dz = u.z
        , cosCone = 0
        , ex = v.x
        , ey = v.y
        , ez = v.z
        , size = 0
        }


{-| A disc of light, like a round ceiling light or a stage light's lens,
shining from one side (the axial direction of the circle), equally bright
everywhere and from every angle:

    ceilingLight =
        Light.disc (Light.castsShadows True)
            { chromaticity = Light.incandescent
            , intensity = LuminousFlux.lumens 1500
            , circle = Circle3d.withRadius (Length.centimeters 20) Direction3d.negativeZ (Point3d.meters 0 0 2.9)
            }

`intensity` is all the light it gives off, in lumens.

-}
disc :
    CastsShadows castsShadows
    ->
        { chromaticity : Chromaticity
        , intensity : LuminousFlux
        , circle : Circle3d Meters coordinates
        }
    -> Light coordinates castsShadows
disc (CastsShadows shadowFlag) light =
    let
        (LinearRgb rgb) =
            ColorConversions.chromaticityToLinearRgb light.intensity light.chromaticity

        center =
            Point3d.unwrap (Circle3d.centerPoint light.circle)

        normal =
            Direction3d.unwrap (Circle3d.axialDirection light.circle)
    in
    Types.Light
        { type_ = 7
        , castsShadows = shadowFlag
        , x = center.x
        , y = center.y
        , z = center.z
        , r = rgb.x
        , g = rgb.y
        , b = rgb.z
        , parameter = 0
        , dx = normal.x
        , dy = normal.y
        , dz = normal.z
        , cosCone = 0
        , ex = 0
        , ey = 0
        , ez = 0
        , size = max 1.0e-4 (Length.inMeters (Circle3d.radius light.circle))
        }


{-| Give a [point](#point) or [spot](#spot) light a size: the radius of the
ball the light comes from, like a light bulb. Other lights are left as they
are.

    bulb =
        Light.point (Light.castsShadows True)
            { chromaticity = Light.incandescent
            , intensity = LuminousFlux.lumens 800
            , position = Point3d.meters 0 0 2
            }
            |> Light.withRadius (Length.centimeters 5)

-}
withRadius : Length -> Light coordinates castsShadows -> Light coordinates castsShadows
withRadius radius (Types.Light light) =
    if light.type_ == 2 || light.type_ == 4 then
        Types.Light { light | size = max 0 (Length.inMeters radius) }

    else
        Types.Light light


{-| Give a [directional](#directional) light a size: how big it looks, from
edge to edge, like the sun (about half a degree). Other lights are left as
they are.

    sun =
        Light.directional (Light.castsShadows True)
            { chromaticity = Light.sunlight
            , intensity = Illuminance.lux 80000
            , direction = Direction3d.negativeZ
            }
            |> Light.withAngularDiameter (Angle.degrees 0.53)

-}
withAngularDiameter : Angle -> Light coordinates castsShadows -> Light coordinates castsShadows
withAngularDiameter angle (Types.Light light) =
    if light.type_ == 1 then
        Types.Light { light | size = tan (0.5 * clamp 0 (degrees 90) (Angle.inRadians angle)) }

    else
        Types.Light light


{-| How bright the surface of a light is, for an [emissive](Scene3d-Material#emissive)
shape drawn where it is, the same size, to look like it gives off the light
it does. This is the luminance of a light ball for point and spot lights
with a [radius](#withRadius), of the disc of the sun for directional lights
with an [angular diameter](#withAngularDiameter), and of the surface of tube,
rectangle and disc lights. It's zero for lights without a size.
-}
luminance : Light coordinates castsShadows -> Luminance
luminance (Types.Light light) =
    let
        -- the luminous flux, intensity or illuminance (the colors are in
        -- linear sRGB, with a luminance of Y)
        amount =
            0.2126 * light.r + 0.7152 * light.g + 0.0722 * light.b

        halfAxis =
            sqrt (light.dx * light.dx + light.dy * light.dy + light.dz * light.dz)

        secondHalfAxis =
            sqrt (light.ex * light.ex + light.ey * light.ey + light.ez * light.ez)

        -- a Lambertian surface of luminance L gives off pi L of luminous
        -- flux for each square meter
        ofFlux area =
            if area > 0 then
                amount / (pi * area)

            else
                0
    in
    Luminance.nits
        (case round light.type_ of
            1 ->
                -- E = L pi sin^2 of the angular radius
                if light.size > 0 then
                    amount * (1 + light.size * light.size) / (pi * light.size * light.size)

                else
                    0

            2 ->
                ofFlux (4 * pi * light.size * light.size)

            4 ->
                -- the intensity of a ball of light is L times its silhouette
                if light.size > 0 then
                    amount / (pi * light.size * light.size)

                else
                    0

            5 ->
                ofFlux (2 * pi * light.size * 2 * halfAxis + 4 * pi * light.size * light.size)

            6 ->
                ofFlux (4 * halfAxis * secondHalfAxis)

            7 ->
                ofFlux (pi * light.size * light.size)

            _ ->
                0
        )


{-| Add some 'soft' indirect/environmental lighting to a scene: this is a rough
approximation for light coming from all different directions, such as light
coming from the sky (as opposed to direct sunlight) or indirect lighting
reflected from surrounding surfaces. The intensity of the light will vary
smoothly from a given intensity 'above' to 'below', based on given 'up'
direction and with a given chromaticity.

For example, a decent approximation to indoors office lighting might be:

    Light.soft
        { upDirection = Direction3d.positiveZ
        , chromaticity = Light.fluorescent
        , intensityAbove = Illuminance.lux 400
        , intensityBelow = Illuminance.lux 100
        }

Note that soft lighting does not cast shadows. Soft lighting is a great way to
make sure the entire scene has some reasonable illumination; the [point](#point)
and [directional](#directional) light examples both include a small amount of
soft lighting to 'fill in' otherwise unlit areas. For example, here's the point
light example _without_ any additional lighting:

![Scene illuminated by a point light only](https://ianmackenzie.github.io/elm-3d-scene/images/1.0.0/point-light-only.png)

Conversely, soft lighting by itself can be a bit boring, so in many cases you'll
want to add one or more point and/or directional lights to add interest:

![Scene illuminated by soft lighting only](https://ianmackenzie.github.io/elm-3d-scene/images/1.0.0/soft-lighting.png)

-}
soft :
    { upDirection : Direction3d coordinates
    , chromaticity : Chromaticity
    , intensityAbove : Illuminance
    , intensityBelow : Illuminance
    }
    -> Light coordinates Never
soft light =
    if light.intensityAbove == Quantity.zero && light.intensityBelow == Quantity.zero then
        disabled

    else if
        Quantity.abs light.intensityBelow
            |> Quantity.greaterThan (Quantity.abs light.intensityAbove)
    then
        soft
            { upDirection = Direction3d.reverse light.upDirection
            , chromaticity = light.chromaticity
            , intensityAbove = light.intensityBelow
            , intensityBelow = light.intensityAbove
            }

    else
        let
            (LinearRgb rgb) =
                ColorConversions.chromaticityToLinearRgb (Quantity.float 1) light.chromaticity

            nitsAbove =
                abs (Illuminance.inLux light.intensityAbove / pi)

            nitsBelow =
                abs (Illuminance.inLux light.intensityBelow / pi)

            { x, y, z } =
                Direction3d.unwrap light.upDirection
        in
        Types.Light
            { type_ = 3
            , castsShadows = False
            , x = x
            , y = y
            , z = z
            , r = nitsAbove * rgb.x
            , g = nitsAbove * rgb.y
            , b = nitsAbove * rgb.z
            , parameter = nitsBelow / nitsAbove
            , dx = 0
            , dy = 0
            , dz = 0
            , cosCone = 0
            , ex = 0
            , ey = 0
            , ez = 0
            , size = 0
            }


{-| A slightly simplified version of `Light.soft` with the given intensity
above and zero intensity below. This can be useful if you want _color_
(chromaticity) to also vary from above to below; for example, for and outdoors
scene you might use two 'overhead' lights with different chromaticities and
opposite 'up' directions to represent light from the blue sky plus some more
neutral-colored light reflected from the surrounding environment:

    sky =
        Light.overhead
            { upDirection = Direction3d.positiveZ
            , chromaticity = Light.skylight
            , intensity = Illuminance.lux 20000
            }

    environment =
        Light.overhead
            { upDirection = Direction3d.negativeZ
            , chromaticity = Light.daylight
            , intensity = Illuminance.lux 15000
            }

Note that the `environment` light has the 'up' direction set to _negative_ Z
since that light mostly comes from below (reflected from the ground) than above.

-}
overhead :
    { upDirection : Direction3d coordinates
    , chromaticity : Chromaticity
    , intensity : Illuminance
    }
    -> Light coordinates Never
overhead arguments =
    soft
        { upDirection = arguments.upDirection
        , chromaticity = arguments.chromaticity
        , intensityAbove = arguments.intensity
        , intensityBelow = Quantity.zero
        }


{-| A simple version of `Light.soft` with constant intensity light in every
direction. Provided for completeness, but you generally won't want to use this
as it tends to result in very flat, unrealistic-looking scenes:

![Scene illuminated by ambient lighting](https://ianmackenzie.github.io/elm-3d-scene/images/1.0.0/ambient-lighting.png)

-}
ambient :
    { chromaticity : Chromaticity
    , intensity : Illuminance
    }
    -> Light coordinates Never
ambient arguments =
    soft
        { upDirection = Direction3d.z
        , chromaticity = arguments.chromaticity
        , intensityAbove = arguments.intensity
        , intensityBelow = arguments.intensity
        }



----- CHROMATICITY -----


{-| [Chromaticity](https://en.wikipedia.org/wiki/Chromaticity) is a precise way
of describing color independent of brightness. You can think of it as roughly
hue and saturation without value or lightness.

Chromaticity is used for specifying the color of individual lights as well as
the white balance to use for the overall scene.

-}
type alias Chromaticity =
    Types.Chromaticity


{-| The approximate chromaticity of noon daylight; this is a combination of
direct sunlight and blue sky, so is slightly cooler than pure [sunlight](#sunlight).
As a result, this is a good default choice for white balance and indirect
lighting, but for direct lighting you'll likely want to use [`sunlight`](#sunlight),
[`skylight`](#skylight), [`incandescent`](#incandescent) or [`fluorescent`](#fluorescent) instead.

This is standardized as [Illuminant D65, "Noon Daylight"](https://en.wikipedia.org/wiki/Standard_illuminant),
and is the 'white' color of a properly-calibrated [sRGB](https://en.wikipedia.org/wiki/SRGB)
monitor.

-}
daylight : Chromaticity
daylight =
    chromaticity { x = 0.31271, y = 0.32902 }


{-| An approximate chromaticity value for direct daytime sunlight. This doesn't
seem to have an offically standardized value, but 'sunlight' film is apparently
calibrated to a color temperature of 5600 K so that is what is used here. (This
falls at low end of ['vertical daylight'](https://en.wikipedia.org/wiki/Color_temperature)
and above 'horizon daylight', so should be a decent representative value.)
-}
sunlight : Chromaticity
sunlight =
    colorTemperature (Temperature.kelvins 5600)


{-| An approximate chromaticity value for clear blue sky. There seems to be even
less agreement on a representative value to use here, but a color temperature of
12000 K seems fairly reasonable (see e.g. [here](https://www.researchgate.net/figure/CIE-1931-chromaticities-of-our-1567-Granada-clear-skylight-spectra-open-circles_fig2_12125220)).
-}
skylight : Chromaticity
skylight =
    colorTemperature (Temperature.kelvins 12000)


{-| The chromaticity of typical incandescent/tungsten lighting. This is
standardized as [Illuminant A, "Incandescent/Tungsten"](https://en.wikipedia.org/wiki/Standard_illuminant).
-}
incandescent : Chromaticity
incandescent =
    chromaticity { x = 0.44757, y = 0.40745 }


{-| The chromaticity of typical fluorescent lighting. This is standardized as
[Illuminant F2, "Cool White Fluorescent"](https://en.wikipedia.org/wiki/Standard_illuminant).
-}
fluorescent : Chromaticity
fluorescent =
    chromaticity { x = 0.37208, y = 0.37529 }


{-| Specify chromaticity by its _xy_ coordinates in the [CIE xyY color space](https://en.wikipedia.org/wiki/CIE_1931_color_space#CIE_xy_chromaticity_diagram_and_the_CIE_xyY_color_space).
-}
chromaticity : { x : Float, y : Float } -> Chromaticity
chromaticity xy =
    Types.Chromaticity xy


{-| Specify chromaticity by providing a [color temperature](https://en.wikipedia.org/wiki/Color_temperature).
For example, `Light.daylight` is equivalent to

    Light.colorTemperature (Temperature.kelvins 5600)

See [here](https://en.wikipedia.org/wiki/Standard_illuminant#White_points_of_standard_illuminants)
for the color temperatures of many common sources of light.

-}
colorTemperature : Temperature -> Chromaticity
colorTemperature temperature =
    let
        t =
            clamp 1667 25000 (Temperature.inKelvins temperature)

        x =
            if t <= 4000 then
                (-0.2661239 * 1.0e9 / (t * t * t))
                    - (0.2343589 * 1.0e6 / (t * t))
                    + (0.8776956 * 1.0e3 / t)
                    + 0.17991

            else
                (-3.0258469 * 1.0e9 / (t * t * t))
                    + (2.1070379 * 1.0e6 / (t * t))
                    + (0.2226347 * 1.0e3 / t)
                    + 0.24039

        y =
            if t <= 2222 then
                (-1.1063814 * (x * x * x))
                    - (1.3481102 * (x * x))
                    + (2.18555832 * x)
                    - 0.20219683

            else if t <= 4000 then
                (-0.9549476 * (x * x * x))
                    - (1.37418593 * (x * x))
                    + (2.09137015 * x)
                    - 0.16748867

            else
                (3.081758 * (x * x * x))
                    - (5.8733867 * (x * x))
                    + (3.75112997 * x)
                    - 0.37001483
    in
    chromaticity { x = x, y = y }


{-| Extract the chromaticity of a given color. Note that this is a lossy
conversion since it throws away any lightness/brightness information. For
example, any greyscale color value will have chromaticity equal to
`Light.daylight` (since that is the standard 'white' chromaticity for the
sRGB color space).
-}
color : Color -> Chromaticity
color givenColor =
    let
        (Types.CieXyz bigX bigY bigZ _) =
            ColorConversions.colorToCieXyz givenColor

        sum =
            bigX + bigY + bigZ
    in
    chromaticity { x = bigX / sum, y = bigY / sum }


{-| Take a light defined in local coordinates and place it in a frame, like
the lights of a [glTF scene](Scene3d-Gltf) placed in your world along with its
entities. (Directional, soft and ambient lights don't move, but their
directions turn with the frame.)
-}
placeIn : Frame3d Meters globalCoordinates { defines : localCoordinates } -> Light localCoordinates castsShadows -> Light globalCoordinates castsShadows
placeIn frame (Types.Light light) =
    let
        placedPoint =
            Point3d.unwrap (Point3d.placeIn frame (Point3d.unsafe { x = light.x, y = light.y, z = light.z }))

        placedVector =
            Vector3d.unwrap (Vector3d.placeIn frame (Vector3d.unsafe { x = light.x, y = light.y, z = light.z }))

        placedDirection =
            Vector3d.unwrap (Vector3d.placeIn frame (Vector3d.unsafe { x = light.dx, y = light.dy, z = light.dz }))
    in
    case round light.type_ of
        -- directional and soft lights: a direction
        1 ->
            Types.Light { light | x = placedVector.x, y = placedVector.y, z = placedVector.z }

        3 ->
            Types.Light { light | x = placedVector.x, y = placedVector.y, z = placedVector.z }

        -- point lights: a position
        2 ->
            Types.Light { light | x = placedPoint.x, y = placedPoint.y, z = placedPoint.z }

        -- tube and disc lights: a position and an axis or direction
        5 ->
            Types.Light
                { light
                    | x = placedPoint.x
                    , y = placedPoint.y
                    , z = placedPoint.z
                    , dx = placedDirection.x
                    , dy = placedDirection.y
                    , dz = placedDirection.z
                }

        7 ->
            Types.Light
                { light
                    | x = placedPoint.x
                    , y = placedPoint.y
                    , z = placedPoint.z
                    , dx = placedDirection.x
                    , dy = placedDirection.y
                    , dz = placedDirection.z
                }

        -- rectangle lights: a position and two axes
        6 ->
            let
                placedSecond =
                    Vector3d.unwrap (Vector3d.placeIn frame (Vector3d.unsafe { x = light.ex, y = light.ey, z = light.ez }))
            in
            Types.Light
                { light
                    | x = placedPoint.x
                    , y = placedPoint.y
                    , z = placedPoint.z
                    , dx = placedDirection.x
                    , dy = placedDirection.y
                    , dz = placedDirection.z
                    , ex = placedSecond.x
                    , ey = placedSecond.y
                    , ez = placedSecond.z
                }

        -- spot lights: a position and a direction
        4 ->
            Types.Light
                { light
                    | x = placedPoint.x
                    , y = placedPoint.y
                    , z = placedPoint.z
                    , dx = placedDirection.x
                    , dy = placedDirection.y
                    , dz = placedDirection.z
                }

        _ ->
            Types.Light light
