module Scene3d.Material exposing
    ( Material
    , color, emissive, matte
    , nonmetal, metal, pbr
    , withClearcoat, withSheen, withAnisotropy, withSpecular, withIndexOfRefraction, withEmission
    , withTransmission, withVolume
    , withTexturedEmission, withTexturedClearcoat, withTexturedSheen, withTexturedSpecular, withTexturedAnisotropy
    , withTexturedTransmission, withThicknessTexture
    , withIridescence, withTexturedIridescence, withDispersion, withDiffuseTransmission, withTexturedDiffuseTransmission
    , withAlphaCutoff
    , Texture, constant, load
    , texturedColor, texturedEmissive, texturedMatte
    , texturedNonmetal, texturedMetal, texturedPbr
    , NormalMap, noNormalMap, loadNormalMap
    , bumpyMatte, bumpyNonmetal, bumpyMetal, bumpyPbr
    , triplanar
    , Plain, Unlit, Uniform, Textured, Bumpy
    , plain, unlit, uniform, textured, bumpy
    , loadWith, Options, nearestNeighborFiltering, bilinearFiltering, trilinearFiltering
    , NormalMapFormat, loadNormalMapWith, openglFormat, directxFormat
    , fromBytes, toNormalMap
    , redChannel, greenChannel, blueChannel, alphaChannel
    , scaleTexture, tintTexture, scaleNormalMap
    , UvTransform, transformTexture, transformNormalMap
    , useSecondUvs, useSecondUvsForNormalMap
    , pixelArt
    , destroyTexture, destroyNormalMap
    , map
    )

{-|

@docs Material


# Simple materials

@docs color, emissive, matte


# Physically-based materials

[Physically based rendering](https://learnopengl.com/PBR/Theory) (PBR) is a
modern rendering technique that attempts to realistically render real-world
materials such as metals and plastics. `elm-3d-scene` uses a fairly simple,
common variant of PBR where materials have three main parameters:

  - Base color
  - Roughness, with 0 meaning perfectly smooth (shiny) and 1 meaning very rough
    (matte)
  - 'Metallicness', usually either 0 or 1, with 0 meaning non-metal and 1
    meaning metal

@docs nonmetal, metal, pbr


## Enterprise PBR

Materials can have the extra layers of the [Enterprise
PBR shading model](https://dassaultsystemes-technology.github.io/EnterprisePBRShadingModel/)
on top of any physically based material (including textured and bumpy ones):

    carPaint =
        Material.metal { baseColor = Color.darkRed, roughness = 0.4 }
            |> Material.withClearcoat { strength = 1, roughness = 0.05 }

    velvet =
        Material.nonmetal { baseColor = Color.purple, roughness = 0.9 }
            |> Material.withSheen { color = Color.lightPurple, roughness = 0.4 }

    brushedSteel =
        Material.metal { baseColor = Color.grey, roughness = 0.35 }
            |> Material.withAnisotropy { strength = 0.8, rotation = Angle.degrees 0 }

A material with any of these layers also compensates for the energy that the
simple PBR model loses on rough surfaces (light that bounces between
microfacets more than once), so rough metals don't look darker than they
should. Applied to a [`matte`](#matte) material, a layer turns it into a
physically based material that has no specular reflection of its own (so it
still looks matte apart from the layer). Layers have no effect on
[`color`](#color) and [`emissive`](#emissive) materials.

@docs withClearcoat, withSheen, withAnisotropy, withSpecular, withIndexOfRefraction, withEmission


## Transmission

Glass, water, gems and thin plastic let light through instead of being
transparent the way a [partially transparent color](#color) is: they still
reflect light like any other surface, and what's behind them is refracted,
blurred by roughness and tinted:

    frostedGlass =
        Material.nonmetal { baseColor = Color.white, roughness = 0.3 }
            |> Material.withTransmission 1

    wine =
        Material.nonmetal { baseColor = Color.white, roughness = 0 }
            |> Material.withTransmission 1
            |> Material.withIndexOfRefraction 1.34
            |> Material.withVolume
                { thickness = Length.centimeters 6
                , color = Color.rgb255 120 0 20
                , distance = Length.centimeters 2
                }

Objects only show the opaque objects behind them (and the background) through
them, not other transmissive or transparent objects, and their shadows are as
dark as those of opaque objects.

@docs withTransmission, withVolume


## Textured layers

Every layer property can also vary across the surface, as in glTF models. The
textures multiply the layer's values: a [constant](#constant) texture just sets
the value, and [`scaleTexture`](#scaleTexture) and [`tintTexture`](#tintTexture)
give a loaded texture a factor.

    carPaint =
        Material.texturedPbr { baseColor = paint, roughness = Material.constant 0.4, metallic = Material.constant 1 }
            |> Material.withTexturedClearcoat
                { strength = Material.redChannel coatMask
                , roughness = Material.constant 0.05
                , normalMap = Material.noNormalMap
                }

A material can use up to
eight different images (counting images used with different [texture
coordinates](#transformTexture) as different); any others are ignored.

@docs withTexturedEmission, withTexturedClearcoat, withTexturedSheen, withTexturedSpecular, withTexturedAnisotropy
@docs withTexturedTransmission, withThicknessTexture


## Thin films, dispersion and diffuse transmission

More effects from glTF's material extensions: the rainbow colors of soap
bubbles and oil films, the colored fringes of cut gems, and light shining
diffusely through leaves, paper or thin fabric.

    soapBubble =
        Material.nonmetal { baseColor = Color.white, roughness = 0 }
            |> Material.withTransmission 1
            |> Material.withIridescence
                { strength = 1
                , indexOfRefraction = 1.33
                , thickness = Length.nanometers 400
                }

@docs withIridescence, withTexturedIridescence, withDispersion, withDiffuseTransmission, withTexturedDiffuseTransmission


## Alpha cutoff

@docs withAlphaCutoff


# Textures

Textures are loaded with a [`Context`](Scene3d#Context), since the image has
to be uploaded to the GPU. Once loaded, a texture is an ordinary value that can
be used in any number of materials.

@docs Texture, constant, load


## Textured materials

@docs texturedColor, texturedEmissive, texturedMatte
@docs texturedNonmetal, texturedMetal, texturedPbr


## Normal mapping

@docs NormalMap, noNormalMap, loadNormalMap
@docs bumpyMatte, bumpyNonmetal, bumpyMetal, bumpyPbr


## Triplanar mapping

Surfaces without texture coordinates, like [isosurfaces](Scene3d#isosurface)
or generated terrain, can still be textured by projecting the textures onto
them along the world axes.

@docs triplanar


# Type annotations

The functions in this module all return values with a 'free' type parameter -
for example, the return type of `Material.matte` is

    Material coordinates { a | normals = () }

This makes most code simpler (it means that such a material can work with _any_
kind of mesh that has normal vectors, even if for example that mesh also has
texture coordinates) but makes it tricky to store a `Material` value in your own
data structures without those data structures _also_ needing a type parameter.
The `coordinates` type parameter can usually be set to just `WorldCoordinates`
(a type you will need to define yourself), but the `a` is a bit trickier.

The type aliases and functions below help deal with this problem in a convenient
way. To store a material in a data structure, you can use one of the type
aliases. For example, the material above might be stored as a

    Material.Uniform WorldCoordinates

Then, if you need to turn this value _back_ into a

    Material coordinates { a | normals = () }

(so that you could apply it to a textured mesh, for example) you can use
`Material.uniform` to do so. You can think of `Material.uniform material` as
saying "yes, I know this is a uniform material, but I still want to apply it to
this textured mesh".

@docs Plain, Unlit, Uniform, Textured, Bumpy

@docs plain, unlit, uniform, textured, bumpy


# Customized texture loading

@docs loadWith, Options, nearestNeighborFiltering, bilinearFiltering, trilinearFiltering
@docs NormalMapFormat, loadNormalMapWith, openglFormat, directxFormat


## Images from bytes

Model formats like [glTF](https://www.khronos.org/gltf/) embed their images in
a binary file, and use one image for several properties:

    loadMaterial : Context -> Bytes -> Bytes -> Task WebGPU.Error (Material.Bumpy coordinates)
    loadMaterial context colorPng packedPng =
        Task.map2
            (\baseColor packed ->
                Material.bumpyPbr
                    { baseColor = baseColor
                    , roughness = Material.greenChannel packed
                    , metallic = Material.blueChannel packed
                    , ambientOcclusion = Material.redChannel packed
                    , normalMap = Material.noNormalMap
                    }
            )
            (Material.fromBytes context options { mimeType = "image/png" } colorPng)
            (Material.fromBytes context options { mimeType = "image/png" } packedPng)

@docs fromBytes, toNormalMap
@docs redChannel, greenChannel, blueChannel, alphaChannel


## Texture factors and coordinates

Like glTF materials, textures can be multiplied by a factor, and each texture
can map onto a mesh its own way: repeated, rotated or offset, or using the
mesh's [second set of texture coordinates](Scene3d-Mesh#bumpyFacesWithSecondUvs).

    tiles =
        Material.texturedNonmetal
            { baseColor =
                tileTexture
                    |> Material.tintTexture Color.lightBlue
                    |> Material.transformTexture
                        { offset = ( 0, 0 ), rotation = Angle.degrees 0, scale = ( 4, 4 ) }
            , roughness = Material.constant 0.6
            }

@docs scaleTexture, tintTexture, scaleNormalMap
@docs UvTransform, transformTexture, transformNormalMap
@docs useSecondUvs, useSecondUvsForNormalMap


## Pixel art

@docs pixelArt


## Freeing GPU memory

@docs destroyTexture, destroyNormalMap


# Advanced

@docs map

-}

import Angle exposing (Angle)
import Bytes exposing (Bytes)
import Color exposing (Color)
import Length exposing (Length)
import Luminance exposing (Luminance)
import Math.Vector4 exposing (Vec4)
import Quantity
import Scene3d.ColorConversions as ColorConversions
import Scene3d.Context exposing (Context)
import Scene3d.Light exposing (Chromaticity)
import Scene3d.Types as Types exposing (LinearRgb(..))
import Task exposing (Task)
import WebGPU
import WebGPU.Image as Image
import WebGPU.Sampler as Sampler
import WebGPU.Texture


{-| A `Material` controls the color, reflectivity etc. of a given object. It may
be constant across the object or be textured.

For (non-textured) materials based on a `Color` value, `elm-3d-scene` will attempt
to respect any alpha (transparency) value of that color, by rendering any entity
using that material in a special 'transparent objects' pass after all opaque objects
have been rendered. This rendering pass will ensure that the foremost (closest to the
camera) transparent surfaces will be rendered on top of everything else, so simple
transparent objects (spheres, cubes etc.) should look OK. For more complex objects
(where there may be several different transparent surfaces layered on top of each other),
you may still notice some transparency-related rendering artifacts (incorrect layering,
or even some overlaid surfaces not rendered at all).

The `attributes` type parameter of a material is used to restrict what objects
it can be used with. For example, `Material.matte` returns a value with an
`attributes` type of `{ a | normals : () }`; you can read this as "this material
can be applied to any mesh that has normals".

The `coordinates` type parameter is currently unused but will be used in the
future for things like [procedural textures](https://en.wikipedia.org/wiki/Procedural_texture)
defined in a particular coordinate system; those textures will then only be able
to be applied to objects defined in the same coordinate system.

-}
type alias Material coordinates attributes =
    Types.Material coordinates attributes


{-| A simple constant color material. This material can be applied to any
object and ignores lighting entirely - the entire object will have exactly the
given color regardless of lights or scene exposure/white balance settings.
Here's a rubber duck model with a constant blue color:

![Duckling with constant color](https://ianmackenzie.github.io/elm-3d-scene/images/1.0.0/constant-color.png)

-}
color : Color -> Material coordinates attributes
color givenColor =
    Types.UnlitMaterial Types.UseMeshUvs (Types.Constant (toVec4 givenColor))


{-| A perfectly matte ([Lambertian](https://en.wikipedia.org/wiki/Lambertian_reflectance))
material which reflects light equally in all directions. Lambertian materials
are faster to render than physically-based materials like `Material.metal` or
`Material.nonmetal`, so consider using them for large surfaces like floors that
don't need to be shiny:

![Matte duckling](https://ianmackenzie.github.io/elm-3d-scene/images/1.0.0/matte.png)

(Note that this doesn't appear to be quite the same blue as before, since the
lights themselves are colored.)

-}
matte : Color -> Material coordinates { a | normals : () }
matte materialColor =
    Types.LambertianMaterial Types.UseMeshUvs
        (Types.Constant (ColorConversions.colorToLinearRgb materialColor))
        (constant 1)
        Types.NoNormalMap


{-| An emissive or 'glowing' material, where you specify the [chromaticity](Scene3d-Light#Chromaticity)
and intensity of the emitted light. The result will be a constant color, but one
that (unlike [`Material.color`](#color)) will depend on the exposure and white
balance settings used when rendering the scene.
-}
emissive : Chromaticity -> Luminance -> Material coordinates attributes
emissive givenChromaticity brightness =
    let
        baseColor =
            ColorConversions.chromaticityToLinearRgb (Quantity.float 1) givenChromaticity
    in
    Types.EmissiveMaterial Types.UseMeshUvs (Types.Constant baseColor) brightness


{-| A metal material such as steel, aluminum, gold etc. See [here](https://docs.unrealengine.com/en-US/Engine/Rendering/Materials/PhysicallyBased/index.html)
and [here](https://www.chaosgroup.com/blog/understanding-metalness) for base
colors of different metals. Here's what 'blue metal' might look like:

![Rough metal duckling](https://ianmackenzie.github.io/elm-3d-scene/images/1.0.0/rough-metal.png)

As with nonmetals, roughness can be decreased to get a shinier surface:

![Shiny metal duckling](https://ianmackenzie.github.io/elm-3d-scene/images/1.0.0/shiny-metal.png)

Note that metals are generally more sensitive to light direction than nonmetals,
so if you only have directional and/or point lights in your scene then metallic
objects will often have a couple bright highlights but otherwise be very dark.
This can usually be addressed by using at least a small amount of [soft lighting](Scene3d-Light#soft)
so that there is at least a small amount of light coming from _every_ direction.

-}
metal : { baseColor : Color, roughness : Float } -> Material coordinates { a | normals : () }
metal { baseColor, roughness } =
    pbr { baseColor = baseColor, roughness = roughness, metallic = 1 }


{-| A non-metal material such as plastic, wood, paper etc. This allows for some
nice lighting highlights compared to `matte`:

![Rough plastic duckling](https://ianmackenzie.github.io/elm-3d-scene/images/1.0.0/rough-plastic.png)

An even shinier version (lower roughness):

![Shiny plastic duckling](https://ianmackenzie.github.io/elm-3d-scene/images/1.0.0/shiny-plastic.png)

-}
nonmetal : { baseColor : Color, roughness : Float } -> Material coordinates { a | normals : () }
nonmetal { baseColor, roughness } =
    pbr { baseColor = baseColor, roughness = roughness, metallic = 0 }


{-| A custom PBR material with a `metallic` parameter that can be anywhere
between 0 and 1. Values in between 0 and 1 can be used to approximate things
like dusty metal, where a surface can be thought of as partially metal and
partially non-metal:

![Partially metallic duckling](https://ianmackenzie.github.io/elm-3d-scene/images/1.0.0/partially-metallic.png)

-}
pbr :
    { baseColor : Color, roughness : Float, metallic : Float }
    -> Material coordinates { a | normals : () }
pbr { baseColor, roughness, metallic } =
    Types.PbrMaterial Types.UseMeshUvs
        (Types.Constant (ColorConversions.colorToLinearRgb baseColor))
        (Types.Constant (clamp 0 1 roughness))
        (Types.Constant (clamp 0 1 metallic))
        (Types.Constant 1)
        Types.NoNormalMap
        Types.noLayers


{-| A `Texture` value represents an image that is mapped over the surface of an
object. Textures can be used to control the color at different points on an
object (`Texture Color`) but can also be used to control roughness or
metallicness when using a physically-based material (`Texture Float`).
-}
type alias Texture value =
    Types.Texture value


{-| A special texture that has the same value everywhere. This can be useful
with materials like [`texturedPbr`](#texturedPbr) which take multiple `Texture`
arguments; sometimes you might want to use an actual texture for color but a
constant value for roughness (or vice versa). For example, you might use

    Material.constant blue

instead of loading a `Texture Color` from an image, or

    Material.constant 0.5

to use a constant roughness value instead of a `Texture Float` loaded from an
image.

-}
constant : value -> Texture value
constant givenValue =
    Types.Constant givenValue


{-| Load a texture from a given URL. Note that the resulting value can be used
as either a `Texture Color` _or_ a `Texture Float` - if used as a
`Texture Float` then it will be the greyscale value of each pixel that is used
(more precisely, its [luminance](https://en.wikipedia.org/wiki/Relative_luminance)).

The loaded texture will use [bilinear texture filtering](#bilinearFiltering). To
use nearest-neighbor filtering, trilinear filtering or to customize other
texture options, use [`loadWith`](#loadWith) instead.

Images can be any size.

-}
load : Context -> String -> Task WebGPU.Error (Texture value)
load context url =
    loadWith context bilinearFiltering url


{-| Options for loading a texture:

  - `magnify`: filtering used when a texture pixel is bigger than a screen pixel
  - `minify`: filtering used when a texture pixel is smaller than a screen pixel
  - `mipmaps`: `Nothing` to use only the full size image, or `Just` the filter
    used between [mipmap](https://en.wikipedia.org/wiki/Mipmap) levels, which
    are then generated when loading
  - `horizontalWrap` / `verticalWrap`: how texture coordinates outside of 0 to
    1 are handled
  - `flipY`: whether to flip the image vertically when loading, so that a `v`
    texture coordinate of 0 is the bottom of the image

-}
type alias Options =
    { magnify : Sampler.FilterMode
    , minify : Sampler.FilterMode
    , mipmaps : Maybe Sampler.FilterMode
    , horizontalWrap : Sampler.AddressMode
    , verticalWrap : Sampler.AddressMode
    , flipY : Bool
    }


{-| Load a texture with particular [options](#Options), which control things
like what form of [texture filtering](https://en.wikipedia.org/wiki/Texture_filtering)
is used and how out-of-range texture coordinates are interpreted (clamped,
wrapped around, etc.).

This module contains a few reasonable defaults ([`nearestNeighborFiltering`](#nearestNeighborFiltering),
[`bilinearFiltering`](#bilinearFiltering), and [`trilinearFiltering`](#trilinearFiltering))
but you can directly construct your own custom options record if desired.

-}
loadWith : Context -> Options -> String -> Task WebGPU.Error (Texture value)
loadWith context options url =
    loadTextureData context options url
        |> Task.map (\data -> Types.Texture { url = url, data = data })


{-| Create a texture from the bytes of an encoded image (like a PNG or JPEG
file), given its [MIME type](https://developer.mozilla.org/en-US/docs/Web/HTTP/Guides/MIME_types/Common_types).
Like a texture [loaded from a URL](#load), it can be used as either a
`Texture Color` or a `Texture Float`, or turned into a normal map with
[`toNormalMap`](#toNormalMap).
-}
fromBytes : Context -> Options -> { mimeType : String } -> Bytes -> Task WebGPU.Error (Texture value)
fromBytes context options mimeType bytes =
    textureData context options "image from bytes" (Image.fromBytes mimeType bytes)
        |> Task.map (\data -> Types.Texture { url = "", data = data })


{-| Use a loaded texture as a normal map in the given format, so that one image
can be loaded once and used in several ways. A [constant](#constant) texture
gives [`noNormalMap`](#noNormalMap).
-}
toNormalMap : NormalMapFormat -> Texture value -> NormalMap
toNormalMap format texture =
    case texture of
        Types.Constant _ ->
            Types.NoNormalMap

        Types.Texture { url, data } ->
            Types.NormalMap { url = url, data = { data | channel = 0 }, format = format }


{-| Use only the red channel of a texture as a `Texture Float` (instead of the
luminance of each pixel). Images often pack several properties into one, like
glTF's occlusion (red), roughness (green) and metallic (blue) channels. For a
constant color, this is its (gamma-corrected) red component, the same value the
red channel of an image of that color would have.
-}
redChannel : Texture Color -> Texture Float
redChannel =
    channel 1 .red


{-| Like [`redChannel`](#redChannel), for the green channel.
-}
greenChannel : Texture Color -> Texture Float
greenChannel =
    channel 2 .green


{-| Like [`redChannel`](#redChannel), for the blue channel.
-}
blueChannel : Texture Color -> Texture Float
blueChannel =
    channel 3 .blue


{-| Like [`redChannel`](#redChannel), for the alpha channel.
-}
alphaChannel : Texture Color -> Texture Float
alphaChannel =
    channel 4 .alpha


channel : Int -> ({ red : Float, green : Float, blue : Float, alpha : Float } -> Float) -> Texture Color -> Texture Float
channel index component texture =
    case texture of
        Types.Constant givenColor ->
            Types.Constant (component (Color.toRgba givenColor))

        Types.Texture { url, data } ->
            Types.Texture { url = url, data = { data | channel = index } }


{-| Multiply the values of a `Texture Float` by a factor; for a constant
texture, this multiplies its value.
-}
scaleTexture : Float -> Texture Float -> Texture Float
scaleTexture factor texture =
    case texture of
        Types.Constant value ->
            Types.Constant (factor * value)

        Types.Texture properties ->
            let
                data =
                    properties.data
            in
            Types.Texture { properties | data = { data | factor = Math.Vector4.scale factor data.factor } }


{-| Multiply the colors of a texture by a color (in linear color space, like
light through tinted glass), including alpha. For a constant texture, this
multiplies its color.
-}
tintTexture : Color -> Texture Color -> Texture Color
tintTexture tint texture =
    let
        (LinearRgb tintRgb) =
            ColorConversions.colorToLinearRgb tint

        tintVec4 =
            { tintRgb | w = (Color.toRgba tint).alpha }
    in
    case texture of
        Types.Constant givenColor ->
            let
                (LinearRgb rgb) =
                    ColorConversions.colorToLinearRgb givenColor

                product =
                    multiplyVec4 tintVec4 { rgb | w = (Color.toRgba givenColor).alpha }
            in
            Types.Constant
                (Color.fromRgba
                    { red = gammaEncode product.x
                    , green = gammaEncode product.y
                    , blue = gammaEncode product.z
                    , alpha = product.w
                    }
                )

        Types.Texture properties ->
            let
                data =
                    properties.data
            in
            Types.Texture { properties | data = { data | factor = multiplyVec4 tintVec4 data.factor } }


multiplyVec4 : Vec4 -> Vec4 -> Vec4
multiplyVec4 a b =
    Vec4 (a.x * b.x) (a.y * b.y) (a.z * b.z) (a.w * b.w)


gammaEncode : Float -> Float
gammaEncode u =
    if u <= 0.0031308 then
        12.92 * u

    else
        1.055 * (u ^ (1 / 2.4)) - 0.055


{-| Make a normal map's bumps stronger or weaker: 1 is the normal map as is, 0
is flat.
-}
scaleNormalMap : Float -> NormalMap -> NormalMap
scaleNormalMap factor normalMap =
    updateNormalMapData (\data -> { data | factor = Math.Vector4.scale factor data.factor }) normalMap


updateNormalMapData : (Types.TextureData -> Types.TextureData) -> NormalMap -> NormalMap
updateNormalMapData update normalMap =
    case normalMap of
        Types.NoNormalMap ->
            Types.NoNormalMap

        Types.NormalMap properties ->
            Types.NormalMap { properties | data = update properties.data }


updateTextureData : (Types.TextureData -> Types.TextureData) -> Texture value -> Texture value
updateTextureData update texture =
    case texture of
        Types.Constant value ->
            Types.Constant value

        Types.Texture properties ->
            Types.Texture { properties | data = update properties.data }


{-| How a texture maps onto a mesh, on top of the mesh's texture coordinates:
first scaled, then rotated (counterclockwise, as seen with `u` to the right
and `v` up) around the origin, then offset. A `scale` of `( 2, 2 )` repeats the
image twice across each direction, for example (with the default `Repeat`
wrapping of [`Options`](#Options)). This is the same as glTF's
`KHR_texture_transform`.
-}
type alias UvTransform =
    { offset : ( Float, Float )
    , rotation : Angle
    , scale : ( Float, Float )
    }


{-| Change how a texture maps onto meshes (see [`UvTransform`](#UvTransform)),
after any earlier transformations. Has no effect on constant textures.
-}
transformTexture : UvTransform -> Texture value -> Texture value
transformTexture uvTransform =
    updateTextureData (applyUvTransform uvTransform)


{-| Like [`transformTexture`](#transformTexture), for normal maps.
-}
transformNormalMap : UvTransform -> NormalMap -> NormalMap
transformNormalMap uvTransform =
    updateNormalMapData (applyUvTransform uvTransform)


applyUvTransform : UvTransform -> Types.TextureData -> Types.TextureData
applyUvTransform { offset, rotation, scale } data =
    let
        ( offsetU, offsetV ) =
            offset

        ( scaleU, scaleV ) =
            scale

        c =
            Angle.cos rotation

        s =
            Angle.sin rotation

        -- translation * rotation * scale, as in KHR_texture_transform
        n =
            { m11 = c * scaleU
            , m12 = s * scaleV
            , m13 = offsetU
            , m21 = -s * scaleU
            , m22 = c * scaleV
            , m23 = offsetV
            }

        e =
            data.uvTransform
    in
    { data
        | uvTransform =
            { m11 = n.m11 * e.m11 + n.m12 * e.m21
            , m12 = n.m11 * e.m12 + n.m12 * e.m22
            , m13 = n.m11 * e.m13 + n.m12 * e.m23 + n.m13
            , m21 = n.m21 * e.m11 + n.m22 * e.m21
            , m22 = n.m21 * e.m12 + n.m22 * e.m22
            , m23 = n.m21 * e.m13 + n.m22 * e.m23 + n.m23
            }
    }


{-| Map a texture using a mesh's second set of texture coordinates (see
[`Mesh.bumpyFacesWithSecondUvs`](Scene3d-Mesh#bumpyFacesWithSecondUvs)) instead
of its first. On meshes with only one set, both are the same.
-}
useSecondUvs : Texture value -> Texture value
useSecondUvs =
    updateTextureData (\data -> { data | uvSet = 1 })


{-| Keep the pixels of a pixel-art texture crisp squares when they're bigger
than the pixels of the screen, with smooth edges instead of the jagged edges
(that crawl when the texture moves, or is seen at an angle) of
[nearest neighbor filtering](#nearestNeighborFiltering). Load the texture with
linear filtering and mipmaps ([`trilinearFiltering`](#trilinearFiltering)),
which is still used where its pixels are smaller than the screen's:

    Material.loadWith context Material.trilinearFiltering "hero.png"
        |> Task.map Material.pixelArt

Each edge between two texture pixels is blended over the width of one screen
pixel, so that a sprite moving by less than a pixel still moves smoothly.

-}
pixelArt : Texture value -> Texture value
pixelArt =
    updateTextureData (\data -> { data | pixelArt = True })


{-| Free a loaded texture's GPU memory right away, instead of whenever the
browser gets around to garbage collecting it. This is optional: a texture that
is no longer used is cleaned up eventually anyway. Textures made from the same
loaded texture (with [`redChannel`](#redChannel), [`scaleTexture`](#scaleTexture),
[`toNormalMap`](#toNormalMap) and so on) share its image, so destroying any of
them destroys them all; after destroying a texture, make sure that nothing
draws a material that uses it. Destroying a [constant](#constant) does nothing.
-}
destroyTexture : Texture value -> Task Never ()
destroyTexture texture =
    case texture of
        Types.Constant _ ->
            Task.succeed ()

        Types.Texture { data } ->
            WebGPU.Texture.destroy data.texture


{-| Like [`destroyTexture`](#destroyTexture), for normal maps.
-}
destroyNormalMap : NormalMap -> Task Never ()
destroyNormalMap normalMap =
    case normalMap of
        Types.NoNormalMap ->
            Task.succeed ()

        Types.NormalMap { data } ->
            WebGPU.Texture.destroy data.texture


{-| Like [`useSecondUvs`](#useSecondUvs), for normal maps.
-}
useSecondUvsForNormalMap : NormalMap -> NormalMap
useSecondUvsForNormalMap =
    updateNormalMapData (\data -> { data | uvSet = 1 })


{-| Load a normal map with a custom format, using custom texture-loading options.
-}
loadNormalMapWith : Context -> { format : NormalMapFormat, options : Options } -> String -> Task WebGPU.Error NormalMap
loadNormalMapWith context { format, options } url =
    loadTextureData context options url
        |> Task.map (\data -> Types.NormalMap { url = url, data = data, format = format })


loadTextureData : Context -> Options -> String -> Task WebGPU.Error Types.TextureData
loadTextureData context options url =
    textureData context options url (Image.load url)


textureData : Context -> Options -> String -> Task WebGPU.Error Image.Image -> Task WebGPU.Error Types.TextureData
textureData (Types.Context context) options url imageTask =
    let
        device =
            context.device
    in
    Task.map2
        (\texture sampler -> Types.textureData texture sampler)
        (imageTask
            |> Task.andThen
                (WebGPU.Texture.fromImage device
                    { label = url
                    , format = WebGPU.Texture.Rgba8Unorm
                    , usage = [ WebGPU.Texture.TextureBinding ]
                    , mipmaps = options.mipmaps /= Nothing
                    , flipY = options.flipY
                    , -- the shaders expect premultiplied colors (see `fromSrgb`), which
                      -- also filter properly at the edges of transparent parts
                      premultipliedAlpha = True
                    }
                )
        )
        (Sampler.create device
            { label = url
            , addressModeU = options.horizontalWrap
            , addressModeV = options.verticalWrap
            , addressModeW = Sampler.ClampToEdge
            , magFilter = options.magnify
            , minFilter = options.minify
            , mipmapFilter = Maybe.withDefault Sampler.Nearest options.mipmaps
            , lodMinClamp = 0
            , lodMaxClamp = 32
            , compare = Nothing
            , maxAnisotropy = 1
            }
        )


{-| Don't interpolate between texture pixels at all when rendering; each
on-screen pixel will simply get the color of the _nearest_ texture pixel. This
can be useful if you're deliberately going for a 'pixelated' look and want
texture pixels to show up exactly on screen without any blurring.

    nearestNeighborFiltering =
        { magnify = Sampler.Nearest
        , minify = Sampler.Nearest
        , mipmaps = Nothing
        , horizontalWrap = Sampler.Repeat
        , verticalWrap = Sampler.Repeat
        , flipY = True
        }

-}
nearestNeighborFiltering : Options
nearestNeighborFiltering =
    { magnify = Sampler.Nearest
    , minify = Sampler.Nearest
    , mipmaps = Nothing
    , horizontalWrap = Sampler.Repeat
    , verticalWrap = Sampler.Repeat
    , flipY = True
    }


{-| Apply some simple texture smoothing; each on-screen pixel will be a weighted
average of the four closest texture pixels. No [mipmapping](https://en.wikipedia.org/wiki/Mipmap)
is used, so pixelation/aliasing may still occur especially for far-away objects
where one texture pixel is much smaller than one screen pixel.

    bilinearFiltering =
        { magnify = Sampler.Linear
        , minify = Sampler.Linear
        , mipmaps = Nothing
        , horizontalWrap = Sampler.Repeat
        , verticalWrap = Sampler.Repeat
        , flipY = True
        }

-}
bilinearFiltering : Options
bilinearFiltering =
    { magnify = Sampler.Linear
    , minify = Sampler.Linear
    , mipmaps = Nothing
    , horizontalWrap = Sampler.Repeat
    , verticalWrap = Sampler.Repeat
    , flipY = True
    }


{-| Interpolate between nearby texture pixels as with bilinear filtering, but
_also_ interpolate between the two nearest [mipmap](https://en.wikipedia.org/wiki/Mipmap)
levels. This will generally give the smoothest possible appearance, but may also
lead to excessive blurriness.

    trilinearFiltering =
        { magnify = Sampler.Linear
        , minify = Sampler.Linear
        , mipmaps = Just Sampler.Linear
        , horizontalWrap = Sampler.Repeat
        , verticalWrap = Sampler.Repeat
        , flipY = True
        }

-}
trilinearFiltering : Options
trilinearFiltering =
    { magnify = Sampler.Linear
    , minify = Sampler.Linear
    , mipmaps = Just Sampler.Linear
    , horizontalWrap = Sampler.Repeat
    , verticalWrap = Sampler.Repeat
    , flipY = True
    }


{-| Transform the value of a constant texture. Has no effect on a loaded
texture.
-}
map : (a -> b) -> Texture a -> Texture b
map function texture =
    case texture of
        Types.Constant value ->
            Types.Constant (function value)

        Types.Texture properties ->
            Types.Texture properties


{-| A textured plain-color material, unaffected by lighting.

![Textured color duckling](https://ianmackenzie.github.io/elm-3d-scene/images/1.0.0/textured-color.png)

-}
texturedColor : Texture Color -> Material coordinates { a | uvs : () }
texturedColor colorTexture =
    Types.UnlitMaterial Types.UseMeshUvs (map toVec4 colorTexture)


{-| A textured matte material.

![Textured matte duckling](https://ianmackenzie.github.io/elm-3d-scene/images/1.0.0/textured-matte.png)

-}
texturedMatte : Texture Color -> Material coordinates { a | normals : (), uvs : () }
texturedMatte colorTexture =
    Types.LambertianMaterial Types.UseMeshUvs
        (map ColorConversions.colorToLinearRgb colorTexture)
        (constant 1)
        Types.NoNormalMap


{-| A textured emissive material. The color from the texture will be multiplied
by the given luminance to obtain the final emissive color.
-}
texturedEmissive : Texture Color -> Luminance -> Material coordinates { a | uvs : () }
texturedEmissive colorTexture brightness =
    Types.EmissiveMaterial Types.UseMeshUvs
        (map ColorConversions.colorToLinearRgb colorTexture)
        brightness


{-| A textured metal material.

![Textured metal duckling](https://ianmackenzie.github.io/elm-3d-scene/images/1.0.0/textured-metal.png)

-}
texturedMetal :
    { baseColor : Texture Color
    , roughness : Texture Float
    }
    -> Material coordinates { a | normals : (), uvs : () }
texturedMetal { baseColor, roughness } =
    texturedPbr
        { baseColor = baseColor
        , roughness = roughness
        , metallic = constant 1
        }


{-| A textured non-metal material. If you only have a texture for one of the two
parameters (base color and roughness), you can use [`Material.constant`](#constant)
for the other.

![Rough textured nonmetal duckling](https://ianmackenzie.github.io/elm-3d-scene/images/1.0.0/textured-nonmetal-rough.png)

-}
texturedNonmetal :
    { baseColor : Texture Color
    , roughness : Texture Float
    }
    -> Material coordinates { a | normals : (), uvs : () }
texturedNonmetal { baseColor, roughness } =
    texturedPbr
        { baseColor = baseColor
        , roughness = roughness
        , metallic = constant 0
        }


{-| A fully custom textured PBR material, where textures can be used to control
all three parameters. As before, you can freely mix and match 'actual' textures
with [`constant`](#constant) values for any of the three parameters.

![Sphere with textured roughness](https://ianmackenzie.github.io/elm-3d-scene/images/1.0.0/textured-roughness.png)

-}
texturedPbr :
    { baseColor : Texture Color
    , roughness : Texture Float
    , metallic : Texture Float
    }
    -> Material coordinates { a | normals : (), uvs : () }
texturedPbr { baseColor, roughness, metallic } =
    Types.PbrMaterial Types.UseMeshUvs
        (map ColorConversions.colorToLinearRgb baseColor)
        (map (clamp 0 1) roughness)
        (map (clamp 0 1) metallic)
        (constant 1)
        Types.NoNormalMap
        Types.noLayers


{-| A [normal map](https://en.wikipedia.org/wiki/Normal_mapping) is a special kind of texture that
represents how the normal vector varies over a given surface. It is useful for adding small details
like bumps and grooves without having to use a very detailed mesh with lots of small triangles.
-}
type alias NormalMap =
    Types.NormalMap


{-| Normal maps typically come in [one of two formats](https://substance3d.adobe.com/documentation/bake/what-is-the-difference-between-the-opengl-and-directx-normal-format-182256965.html),
so when loading a normal map you need to specify which format it is in.
-}
type alias NormalMapFormat =
    Types.NormalMapFormat


{-| Specify that a given normal map is in OpenGL format.
-}
openglFormat : NormalMapFormat
openglFormat =
    Types.OpenglFormat


{-| Specify that a given normal map is in DirectX format.
-}
directxFormat : NormalMapFormat
directxFormat =
    Types.DirectxFormat


{-| A dummy normal map that performs no normal mapping at all.
-}
noNormalMap : NormalMap
noNormalMap =
    Types.NoNormalMap


{-| Load a normal map from an image URL, defaulting to OpenGL format and trilinear filtering.
-}
loadNormalMap : Context -> String -> Task WebGPU.Error NormalMap
loadNormalMap context url =
    loadNormalMapWith context { format = openglFormat, options = trilinearFiltering } url


{-| A normal-mapped matte material, given:

  - A `Texture Color` specifying the material color
  - A `Texture Float` specifying the ambient occlusion
  - A `NormalMap` specifying the normal map

-}
bumpyMatte : Texture Color -> Texture Float -> NormalMap -> Bumpy coordinates
bumpyMatte colorTexture ambientOcclusionTexture normalMapTexture =
    Types.LambertianMaterial Types.UseMeshUvs
        (map ColorConversions.colorToLinearRgb colorTexture)
        ambientOcclusionTexture
        normalMapTexture


{-| A normal-mapped metallic material.
-}
bumpyMetal :
    { baseColor : Texture Color
    , roughness : Texture Float
    , ambientOcclusion : Texture Float
    , normalMap : NormalMap
    }
    -> Bumpy coordinates
bumpyMetal { baseColor, roughness, ambientOcclusion, normalMap } =
    bumpyPbr
        { baseColor = baseColor
        , roughness = roughness
        , metallic = constant 1
        , ambientOcclusion = ambientOcclusion
        , normalMap = normalMap
        }


{-| A normal-mapped nonmetallic material.
-}
bumpyNonmetal :
    { baseColor : Texture Color
    , roughness : Texture Float
    , ambientOcclusion : Texture Float
    , normalMap : NormalMap
    }
    -> Bumpy coordinates
bumpyNonmetal { baseColor, roughness, ambientOcclusion, normalMap } =
    bumpyPbr
        { baseColor = baseColor
        , roughness = roughness
        , metallic = constant 0
        , ambientOcclusion = ambientOcclusion
        , normalMap = normalMap
        }


{-| A fully custom normal-mapped material.
-}
bumpyPbr :
    { baseColor : Texture Color
    , roughness : Texture Float
    , metallic : Texture Float
    , ambientOcclusion : Texture Float
    , normalMap : NormalMap
    }
    -> Bumpy coordinates
bumpyPbr { baseColor, roughness, metallic, ambientOcclusion, normalMap } =
    Types.PbrMaterial Types.UseMeshUvs
        (map ColorConversions.colorToLinearRgb baseColor)
        (map (clamp 0 1) roughness)
        (map (clamp 0 1) metallic)
        (map (clamp 0 1) ambientOcclusion)
        normalMap
        Types.noLayers


{-| A material that projects other materials' textures onto a surface along
the X, Y and Z axes of the world, so it doesn't need texture coordinates
(or tangent vectors for normal mapping): `top` on surfaces that face up
(positive Z), `sides` on surfaces that face sideways, `bottom` on surfaces
that face down, blended smoothly where a surface faces in between. `scale` is
how much of the surface one repeat of the textures covers.

    rockyGround =
        Material.triplanar
            { scale = Length.meters 2
            , top = Material.bumpyNonmetal { baseColor = grass, roughness = Material.constant 0.9, normalMap = grassNormals }
            , sides = Material.bumpyNonmetal { baseColor = rock, roughness = Material.constant 0.7, normalMap = rockNormals }
            , bottom = Material.matte Color.darkBrown
            }

Only the base color (constant or textured), roughness, metallic and normal map
of each material are used, with textured roughness and metallic values
replaced by their factors (see [`scaleTexture`](#scaleTexture)); any layers,
ambient occlusion textures and alpha cutoffs are ignored. Texture coordinate
transformations (see [`transformTexture`](#transformTexture)) apply to the
projected coordinates. The textures stay in place in the world when the
entity they're on moves.

-}
triplanar :
    { scale : Length
    , top : Material coordinates a
    , sides : Material coordinates b
    , bottom : Material coordinates c
    }
    -> Material coordinates { d | normals : () }
triplanar { scale, top, sides, bottom } =
    Types.TriplanarMaterial
        { scale = max 1.0e-6 (Length.inMeters scale)
        , top = triplanarLayer top
        , sides = triplanarLayer sides
        , bottom = triplanarLayer bottom
        }


triplanarLayer : Material coordinates attributes -> Types.TriplanarLayer
triplanarLayer material =
    let
        value texture =
            case texture of
                Types.Constant constantValue ->
                    constantValue

                Types.Texture { data } ->
                    data.factor.x

        unlitColor texture =
            case texture of
                Types.Constant srgba ->
                    -- `color` keeps the sRGB color
                    let
                        { x, y, z, w } =
                            srgba
                    in
                    Types.Constant (ColorConversions.colorToLinearRgb (Color.rgba x y z w))

                Types.Texture properties ->
                    Types.Texture properties

        plainLayer colorTexture =
            { color = colorTexture, roughness = 1, metallic = 0, normalMap = Types.NoNormalMap }
    in
    case material of
        Types.PbrMaterial _ colorTexture roughnessTexture metallicTexture _ normalMap _ ->
            { color = colorTexture
            , roughness = value roughnessTexture
            , metallic = value metallicTexture
            , normalMap = normalMap
            }

        Types.LambertianMaterial _ colorTexture _ normalMap ->
            { color = colorTexture, roughness = 1, metallic = 0, normalMap = normalMap }

        Types.UnlitMaterial _ colorTexture ->
            plainLayer (unlitColor colorTexture)

        Types.EmissiveMaterial _ colorTexture _ ->
            plainLayer colorTexture

        Types.CutoutMaterial _ underlying ->
            triplanarLayer underlying

        Types.TriplanarMaterial { top } ->
            top


{-| Change the Enterprise PBR layers of a material, turning matte materials
into physically based ones without specular reflection.
-}
updateLayers : (Types.Layers -> Types.Layers) -> Material coordinates attributes -> Material coordinates attributes
updateLayers update material =
    case material of
        Types.PbrMaterial textureMap colorTexture roughnessTexture metallicTexture ambientOcclusionTexture normalMap layers ->
            Types.PbrMaterial textureMap colorTexture roughnessTexture metallicTexture ambientOcclusionTexture normalMap (update { layers | enabled = True })

        Types.LambertianMaterial textureMap colorTexture ambientOcclusionTexture normalMap ->
            let
                noLayers =
                    Types.noLayers
            in
            Types.PbrMaterial textureMap colorTexture (constant 1) (constant 0) ambientOcclusionTexture normalMap (update { noLayers | enabled = True, specular = 0 })

        Types.UnlitMaterial _ _ ->
            material

        Types.EmissiveMaterial _ _ _ ->
            material

        Types.CutoutMaterial cutoff underlying ->
            Types.CutoutMaterial cutoff (updateLayers update underlying)

        Types.TriplanarMaterial _ ->
            material


{-| Make the parts of a material whose alpha (from its color texture, or its
color) is below the given cutoff completely see-through, and the rest
completely opaque, like leaves, fences or cut-out cardboard. Unlike partly
transparent materials, such materials are drawn as opaque objects, so they
hide what's behind them correctly however they overlap (with
[multisampling](Scene3d#multisampling), their edges stay smooth). Their see-through
parts are also left out of [ambient occlusion](Scene3d#ambientOcclusion) and
[picking](Scene3d#pick), and of shadows cast by quads and sprites
([`quadWithShadow`](Scene3d#quadWithShadow), [`spriteWithShadow`](Scene3d#spriteWithShadow)).
A cutoff of 0.5 suits most textures.

    Material.texturedColor leavesTexture
        |> Material.withAlphaCutoff 0.5

-}
withAlphaCutoff : Float -> Material coordinates attributes -> Material coordinates attributes
withAlphaCutoff cutoff material =
    case material of
        Types.CutoutMaterial _ underlying ->
            withAlphaCutoff cutoff underlying

        _ ->
            if cutoff <= 0 then
                material

            else
                Types.CutoutMaterial (min 1 cutoff) material


linearRgb : Color -> { r : Float, g : Float, b : Float }
linearRgb givenColor =
    let
        (LinearRgb rgb) =
            ColorConversions.colorToLinearRgb givenColor
    in
    { r = rgb.x, g = rgb.y, b = rgb.z }


{-| A clear, glossy coat on top of the material, like the lacquer on car paint
or varnish on wood: `strength` from 0 (no coat) to 1, and the `roughness` of the
coat itself. The coat reflects light the way glass does, so it shows sharp
reflections even on top of a rough or metallic base, and darkens what's below
it slightly at grazing angles. It ignores [normal maps](#NormalMap), the way a
smooth coat over a bumpy surface would.
-}
withClearcoat : { strength : Float, roughness : Float } -> Material coordinates attributes -> Material coordinates attributes
withClearcoat { strength, roughness } =
    updateLayers (\layers -> { layers | clearcoat = clamp 0 1 strength, clearcoatRoughness = clamp 0 1 roughness })


{-| A soft sheen at grazing angles, as on velvet, satin and other fabrics with
fibers sticking out: the `color` of the sheen (black for none) and its
`roughness`, from tight highlights along edges (low) to a soft glow (high).
-}
withSheen : { color : Color, roughness : Float } -> Material coordinates attributes -> Material coordinates attributes
withSheen properties =
    updateLayers (\layers -> { layers | sheenColor = linearRgb properties.color, sheenRoughness = clamp 0.07 1 properties.roughness })


{-| Stretch reflections in one direction, as on brushed metal: `strength`
from 0 (none) to 1 raises the roughness along the surface's tangent direction,
turned by `rotation` around the surface normal, which stretches highlights
along that direction (across the brushing). This is the same as glTF's
`KHR_materials_anisotropy`: at strength 1 the roughness along the direction
is 1, and across it is the material's roughness.

The brushing direction follows the mesh's tangent vectors if it has them
(meshes created with [`Mesh.texturedFaces`](Scene3d-Mesh#texturedFaces), for
example). Otherwise it runs around the model's Z axis, which gives spheres,
cylinders and cones the circular brushing of a turned or spun metal part.

-}
withAnisotropy : { strength : Float, rotation : Angle } -> Material coordinates attributes -> Material coordinates attributes
withAnisotropy { strength, rotation } =
    updateLayers (\layers -> { layers | anisotropy = clamp 0 1 strength, anisotropyRotation = Angle.inRadians rotation })


{-| Change the reflections of non-metals: `strength` from 0 (no reflection at
all) to 1 (normal), and a `color` that tints them, which is how some fabrics,
coated plastics and minerals look. Metals are unaffected, since their base
color already is their reflection color.
-}
withSpecular : { strength : Float, color : Color } -> Material coordinates attributes -> Material coordinates attributes
withSpecular properties =
    updateLayers (\layers -> { layers | specular = clamp 0 1 properties.strength, specularColor = linearRgb properties.color })


{-| Set how strongly non-metals reflect light head on, as an [index of
refraction](https://en.wikipedia.org/wiki/List_of_refractive_indices): the
default 1.5 is right for most plastics and glass, water is about 1.33 and
diamond about 2.42. Metals are unaffected.
-}
withIndexOfRefraction : Float -> Material coordinates attributes -> Material coordinates attributes
withIndexOfRefraction indexOfRefraction =
    updateLayers (\layers -> { layers | indexOfRefraction = max 1 indexOfRefraction })


{-| Make the material glow on top of how it reflects light, like the screen of
a phone or a glowing hot piece of metal; unlike [`emissive`](#emissive), the
surface still reflects light, shows shadows and so on.
-}
withEmission : Chromaticity -> Luminance -> Material coordinates attributes -> Material coordinates attributes
withEmission givenChromaticity luminance =
    let
        (LinearRgb rgb) =
            ColorConversions.chromaticityToLinearRgb (Quantity.float 1) givenChromaticity

        nits =
            Luminance.inNits luminance
    in
    updateLayers
        (\layers ->
            { layers
                | emission =
                    { r = nits * rgb.x
                    , g = nits * rgb.y
                    , b = nits * rgb.z
                    }
            }
        )


{-| Let light through the surface, from 0 (none, the default) to 1 (all the
light that isn't reflected): what's behind it shows through, tinted by the base
color and blurred by the roughness (and the more so the higher the [index of
refraction](#withIndexOfRefraction)). Metals don't let light through.
-}
withTransmission : Float -> Material coordinates attributes -> Material coordinates attributes
withTransmission strength =
    updateLayers (\layers -> { layers | transmission = clamp 0 1 strength })


{-| Give a transmissive surface a volume behind it, for solid objects like a
glass ball or a glass of wine (instead of thin ones like a soap bubble or a
window pane): `thickness` is roughly how far light travels through the object,
which shifts what's behind it by refraction; light is absorbed along the way so
that after travelling `distance`, the fraction `color` of it remains. The
thickness scales along with the object.

Where the object's own back faces are in view, light goes through to them
instead (so the thickness only matters where they aren't, like an open mesh):
a hollow glass shell refracts like its walls, not like a solid ball.

-}
withVolume : { thickness : Length, color : Color, distance : Length } -> Material coordinates attributes -> Material coordinates attributes
withVolume properties =
    updateLayers
        (\layers ->
            { layers
                | thickness = max 0 (Length.inMeters properties.thickness)
                , attenuationColor = linearRgb properties.color
                , attenuationDistance = max 0 (Length.inMeters properties.distance)
            }
        )


{-| The value of a `Texture Float` for a layer: the constant, or the texture's
factor along with the texture.
-}
floatLayer : Texture Float -> ( Float, Maybe Types.TextureData )
floatLayer texture =
    case texture of
        Types.Constant value ->
            ( value, Nothing )

        Types.Texture { data } ->
            ( data.factor.x, Just data )


{-| Like `floatLayer`, for a `Texture Color` (linear RGB).
-}
colorLayer : Texture Color -> ( { r : Float, g : Float, b : Float }, Maybe Types.TextureData )
colorLayer texture =
    case texture of
        Types.Constant givenColor ->
            ( linearRgb givenColor, Nothing )

        Types.Texture { data } ->
            let
                factor =
                    data.factor
            in
            ( { r = factor.x, g = factor.y, b = factor.z }, Just data )


updateLayerTextures : (Types.LayerTextures -> Types.LayerTextures) -> Types.Layers -> Types.Layers
updateLayerTextures update layers =
    { layers | textures = update layers.textures }


{-| Like [`withEmission`](#withEmission), with the color of the glow from a
texture (like [`texturedEmissive`](#texturedEmissive)): the given luminance is
that of white in the texture.
-}
withTexturedEmission : Texture Color -> Luminance -> Material coordinates attributes -> Material coordinates attributes
withTexturedEmission texture luminance =
    let
        ( color_, data ) =
            colorLayer texture

        nits =
            Luminance.inNits luminance
    in
    updateLayers
        (\layers ->
            { layers | emission = { r = nits * color_.r, g = nits * color_.g, b = nits * color_.b } }
                |> updateLayerTextures (\textures -> { textures | emission = data })
        )


{-| Like [`withClearcoat`](#withClearcoat), with the strength and roughness
from textures, and a normal map for the coat itself (independent of the
material's own normal map, like a coat that follows the bumps of a surface
only partly, or a smooth surface with embossed lacquer).
-}
withTexturedClearcoat :
    { strength : Texture Float, roughness : Texture Float, normalMap : NormalMap }
    -> Material coordinates attributes
    -> Material coordinates attributes
withTexturedClearcoat properties =
    let
        ( strength, strengthData ) =
            floatLayer properties.strength

        ( roughness, roughnessData ) =
            floatLayer properties.roughness
    in
    updateLayers
        (\layers ->
            { layers | clearcoat = clamp 0 1 strength, clearcoatRoughness = clamp 0 1 roughness }
                |> updateLayerTextures
                    (\textures ->
                        { textures
                            | clearcoat = strengthData
                            , clearcoatRoughness = roughnessData
                            , clearcoatNormal = properties.normalMap
                        }
                    )
        )


{-| Like [`withSheen`](#withSheen), with the color and roughness from textures.
-}
withTexturedSheen : { color : Texture Color, roughness : Texture Float } -> Material coordinates attributes -> Material coordinates attributes
withTexturedSheen properties =
    let
        ( sheenColor, colorData ) =
            colorLayer properties.color

        ( roughness, roughnessData ) =
            floatLayer properties.roughness
    in
    updateLayers
        (\layers ->
            { layers | sheenColor = sheenColor, sheenRoughness = clamp 0.07 1 roughness }
                |> updateLayerTextures (\textures -> { textures | sheenColor = colorData, sheenRoughness = roughnessData })
        )


{-| Like [`withSpecular`](#withSpecular), with the strength and color from
textures.
-}
withTexturedSpecular : { strength : Texture Float, color : Texture Color } -> Material coordinates attributes -> Material coordinates attributes
withTexturedSpecular properties =
    let
        ( strength, strengthData ) =
            floatLayer properties.strength

        ( specularColor, colorData ) =
            colorLayer properties.color
    in
    updateLayers
        (\layers ->
            { layers | specular = clamp 0 1 strength, specularColor = specularColor }
                |> updateLayerTextures (\textures -> { textures | specular = strengthData, specularColor = colorData })
        )


{-| Like [`withAnisotropy`](#withAnisotropy), with the brushing direction
varying across the surface: the `texture`'s red and green channels are the
direction (from -1 to 1, along the mesh's tangent and bitangent; it's then
rotated by `rotation`), and its blue channel multiplies the `strength`. This is
the same as glTF's `KHR_materials_anisotropy`; the mesh needs tangent vectors.
-}
withTexturedAnisotropy : { strength : Float, rotation : Angle, texture : Texture Color } -> Material coordinates attributes -> Material coordinates attributes
withTexturedAnisotropy properties =
    let
        data =
            case properties.texture of
                Types.Constant _ ->
                    Nothing

                Types.Texture texture ->
                    Just texture.data
    in
    updateLayers
        (\layers ->
            { layers | anisotropy = clamp 0 1 properties.strength, anisotropyRotation = Angle.inRadians properties.rotation }
                |> updateLayerTextures (\textures -> { textures | anisotropy = data })
        )


{-| Like [`withTransmission`](#withTransmission), with how much light passes
through from a texture.
-}
withTexturedTransmission : Texture Float -> Material coordinates attributes -> Material coordinates attributes
withTexturedTransmission texture =
    let
        ( strength, data ) =
            floatLayer texture
    in
    updateLayers
        (\layers ->
            { layers | transmission = clamp 0 1 strength }
                |> updateLayerTextures (\textures -> { textures | transmission = data })
        )


{-| Vary the thickness of a [volume](#withVolume) across the surface: the
texture's values multiply its `thickness` (so they're usually between 0 and 1).
Apply it after `withVolume`, which sets the thickness again.
-}
withThicknessTexture : Texture Float -> Material coordinates attributes -> Material coordinates attributes
withThicknessTexture texture =
    let
        ( scale, data ) =
            floatLayer texture
    in
    updateLayers
        (\layers ->
            { layers | thickness = scale * layers.thickness }
                |> updateLayerTextures (\textures -> { textures | thickness = data })
        )


{-| A thin film on the surface, like a soap bubble, an oil film on water or the
inside of a shell, whose reflections take on rainbow colors from the
interference of light reflected at its two sides: `strength` from 0 (none) to
1, the film's index of refraction and its `thickness` (a few hundred
nanometers; the colors cycle as it grows).
-}
withIridescence : { strength : Float, indexOfRefraction : Float, thickness : Length } -> Material coordinates attributes -> Material coordinates attributes
withIridescence properties =
    let
        thickness =
            max 0 (Length.inMeters properties.thickness)
    in
    updateLayers
        (\layers ->
            { layers
                | iridescence = clamp 0 1 properties.strength
                , iridescenceIndexOfRefraction = max 1 properties.indexOfRefraction
                , iridescenceThicknessMinimum = thickness
                , iridescenceThicknessMaximum = thickness
            }
                |> updateLayerTextures (\textures -> { textures | iridescence = Nothing, iridescenceThickness = Nothing })
        )


{-| Like [`withIridescence`](#withIridescence), with the strength from a
texture, and the thickness varying across the surface between a `minimum`
(where the `thickness` texture is 0) and a `maximum` (where it's 1), as in
glTF's `KHR_materials_iridescence`.
-}
withTexturedIridescence :
    { strength : Texture Float, indexOfRefraction : Float, minimumThickness : Length, maximumThickness : Length, thickness : Texture Float }
    -> Material coordinates attributes
    -> Material coordinates attributes
withTexturedIridescence properties =
    let
        ( strength, strengthData ) =
            floatLayer properties.strength

        ( thicknessScale, thicknessData ) =
            floatLayer properties.thickness

        minimum =
            max 0 (Length.inMeters properties.minimumThickness)

        maximum =
            max 0 (Length.inMeters properties.maximumThickness)
    in
    updateLayers
        (\layers ->
            { layers
                | iridescence = clamp 0 1 strength
                , iridescenceIndexOfRefraction = max 1 properties.indexOfRefraction
                , iridescenceThicknessMinimum = minimum
                , iridescenceThicknessMaximum = minimum + thicknessScale * (maximum - minimum)
            }
                |> updateLayerTextures (\textures -> { textures | iridescence = strengthData, iridescenceThickness = thicknessData })
        )


{-| Make the index of refraction of a [transmissive](#withTransmission) volume
depend on the wavelength, splitting what's seen through it into colored
fringes, like a prism or a cut diamond. The value is that of glTF's
`KHR_materials_dispersion`: 20 divided by the material's [Abbe
number](https://en.wikipedia.org/wiki/Abbe_number) (about 0.3 for glass, 0.4
for diamond, up to about 1 for strongly dispersive materials). Only volumes
(see [`withVolume`](#withVolume)) refract light, so thin surfaces are
unaffected.
-}
withDispersion : Float -> Material coordinates attributes -> Material coordinates attributes
withDispersion dispersion =
    updateLayers (\layers -> { layers | dispersion = max 0 dispersion })


{-| Let light through the surface diffusely, so that a surface lit from behind
glows, like a leaf, a lampshade, paper or a thin curtain: `strength` from 0
(none) to 1 (all the light that would be diffusely reflected goes through
instead), and the `color` it's tinted by, on top of the base color. Unlike
[transmission](#withTransmission), you can't see through the surface.

A thin surface only lets through light from behind it. With a
[volume](#withVolume) (of any thickness), the surface is that of a solid object
the light scatters through, like wax, marble or milky glass, which glows all
over when lit from any side.

-}
withDiffuseTransmission : { strength : Float, color : Color } -> Material coordinates attributes -> Material coordinates attributes
withDiffuseTransmission properties =
    updateLayers
        (\layers ->
            { layers | diffuseTransmission = clamp 0 1 properties.strength, diffuseTransmissionColor = linearRgb properties.color }
                |> updateLayerTextures (\textures -> { textures | diffuseTransmission = Nothing, diffuseTransmissionColor = Nothing })
        )


{-| Like [`withDiffuseTransmission`](#withDiffuseTransmission), with the
strength and color from textures.
-}
withTexturedDiffuseTransmission : { strength : Texture Float, color : Texture Color } -> Material coordinates attributes -> Material coordinates attributes
withTexturedDiffuseTransmission properties =
    let
        ( strength, strengthData ) =
            floatLayer properties.strength

        ( transmissionColor, colorData ) =
            colorLayer properties.color
    in
    updateLayers
        (\layers ->
            { layers | diffuseTransmission = clamp 0 1 strength, diffuseTransmissionColor = transmissionColor }
                |> updateLayerTextures (\textures -> { textures | diffuseTransmission = strengthData, diffuseTransmissionColor = colorData })
        )


toVec4 : Color -> Vec4
toVec4 givenColor =
    let
        { red, green, blue, alpha } =
            Color.toRgba givenColor
    in
    Vec4 red green blue alpha


{-| A material that doesn't require any particular vertex attributes. The only
possibilities here are [`color`](#color) and [`emissive`](#emissive).
-}
type alias Plain coordinates =
    Material coordinates {}


{-| A material that requires normal vectors but not UV coordinates: [`matte`](#matte),
[`metal`](#metal), [`nonmetal`](#nonmetal) or [`pbr`](#pbr).
-}
type alias Uniform coordinates =
    Material coordinates { normals : () }


{-| A material that requires UV (texture) coordinates but not normal vectors:
[`texturedColor`](#texturedColor) or [`texturedEmissive`](#texturedEmissive).
-}
type alias Unlit coordinates =
    Material coordinates { uvs : () }


{-| A material that requires both normal vectors and UV coordinates:
[`texturedMatte`](#texturedMatte), [`texturedMetal`](#texturedMetal),
[`texturedNonmetal`](#texturedNonmetal) or [`texturedPbr`](#texturedPbr).
-}
type alias Textured coordinates =
    Material coordinates { normals : (), uvs : () }


{-| A material that requires both normal and tangent vectors but not UV coordinates. Likely not very
common (usually tangent vectors are used for normal mapping, which also requires UV coordinates) and
not actually used/supported yet by `elm-3d-scene` but provided for completeness.
-}
type alias Anisotropic coordinates =
    Material coordinates { normals : (), tangents : () }


{-| A material that requires normal vectors, tangent vectors _and_ UV coordinates, used for
normal mapping: [`bumpyMatte`](#bumpyMatte), [`bumpyNonmetal`](#bumpyNonmetal),
[`bumpyMetal`](#bumpyMetal) or [`bumpyPbr`](#bumpyPbr).
-}
type alias Bumpy coordinates =
    Material coordinates { normals : (), uvs : (), tangents : () }


{-| Convert a `Plain` material (that can only be applied to a [`Plain`](Scene3d-Mesh#Plain)
mesh) back into one that can be applied to _any_ mesh.
-}
plain : Plain coordinates -> Material coordinates attributes
plain =
    coerce


{-| Convert a `Uniform` material (one that can only be applied to a [`Uniform`](Scene3d-Mesh#Uniform)
mesh) back into one that can be applied to _any_ mesh that has normal vectors.
-}
uniform : Uniform coordinates -> Material coordinates { a | normals : () }
uniform =
    coerce


{-| Convert an `Unlit` material (one that can only be applied to an [`Unlit`](Scene3d-Mesh#Unlit)
mesh) back into one that can be applied to _any_ mesh that has texture
coordinates.
-}
unlit : Unlit coordinates -> Material coordinates { a | uvs : () }
unlit =
    coerce


{-| Convert a `Textured` material (one that can only be applied to a
[`Textured`](Scene3d-Mesh#Textured) mesh) back into one that can be applied to
_any_ mesh that has normal vectors and texture coordinates.
-}
textured : Textured coordinates -> Material coordinates { a | normals : (), uvs : () }
textured =
    coerce


{-| Convert a `Bumpy` material (one that can only be applied to a
[`Bumpy`](Scene3d-Mesh#Bumpy) mesh) back into one that can be applied to _any_
mesh that has normal vectors, texture coordinates and tangent vectors.
-}
bumpy : Bumpy coordinates -> Material coordinates { a | normals : (), uvs : (), tangents : () }
bumpy =
    coerce


anisotropic : Anisotropic coordinates -> Material coordinates { a | normals : (), tangents : () }
anisotropic =
    coerce


coerce : Material coordinates a -> Material coordinates b
coerce material =
    case material of
        Types.UnlitMaterial textureMap colorTexture ->
            Types.UnlitMaterial textureMap colorTexture

        Types.EmissiveMaterial textureMap colorTexture brightness ->
            Types.EmissiveMaterial textureMap colorTexture brightness

        Types.LambertianMaterial textureMap colorTexture ambientOcclusionTexture normalMapTexture ->
            Types.LambertianMaterial textureMap colorTexture ambientOcclusionTexture normalMapTexture

        Types.PbrMaterial textureMap colorTexture roughnessTexture metallicTexture ambientOcclusionTexture normalMapTexture layers ->
            Types.PbrMaterial textureMap colorTexture roughnessTexture metallicTexture ambientOcclusionTexture normalMapTexture layers

        Types.CutoutMaterial cutoff underlying ->
            Types.CutoutMaterial cutoff (coerce underlying)

        Types.TriplanarMaterial triplanarMaterial ->
            Types.TriplanarMaterial triplanarMaterial
