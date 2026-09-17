module Scene3d.Font exposing
    ( Font, load, Error(..), destroy
    , loadTrueType, fromTrueType, fromTrueTypeWith, Options, defaultOptions
    , Alignment, alignLeft, alignCenter, alignRight
    )

{-| Fonts for [`Scene3d.text`](Scene3d#text), which renders text from a
[multi-channel signed distance field](https://github.com/Chlumsky/msdfgen)
(MSDF) font, so that it stays sharp at any size and from any angle.

An MSDF font is a texture atlas of glyphs plus their metrics. Make one from a
TrueType font file right in the browser with [`loadTrueType`](#loadTrueType)
or [`fromTrueType`](#fromTrueType), or [`load`](#load) one made ahead of time,
in the format of [msdf-bmfont-xml](https://github.com/soimy/msdf-bmfont-xml)
(the BMFont format, as JSON). Tools like [this online generator](https://msdf-bmfont.donmccurdy.com/)
create those from TrueType fonts.

@docs Font, load, Error, destroy


## TrueType fonts

The atlas of a TrueType font is made on the GPU when it's loaded, which takes
a moment (a few milliseconds for a few hundred characters). Fonts with
TrueType outlines (most `.ttf` files, and `.otf` files with a `glyf` table)
work; those with PostScript outlines (`.otf` files with a `CFF` table) don't.
Kerning comes from the font's `kern` table (fonts that only have kerning in
their `GPOS` table get none).

@docs loadTrueType, fromTrueType, fromTrueTypeWith, Options, defaultOptions


## Alignment

@docs Alignment, alignLeft, alignCenter, alignRight

-}

import Bytes exposing (Bytes)
import Dict exposing (Dict)
import Http
import Json.Decode as Decode exposing (Decoder)
import Scene3d.Context exposing (Context)
import Scene3d.Entity as Entity
import Scene3d.FontAtlas as FontAtlas
import Scene3d.TrueType as TrueType
import Scene3d.Types as Types exposing (Glyph)
import Task exposing (Task)
import WebGPU
import WebGPU.Image as Image
import WebGPU.Sampler as Sampler
import WebGPU.Texture


{-| A loaded font.
-}
type alias Font =
    Types.Font


{-| What can go wrong when loading a font: fetching the metrics, decoding them,
or loading the atlas; for TrueType fonts, fetching the font file, reading it
(or fitting its glyphs into an atlas), or making the atlas on the GPU.
-}
type Error
    = MetricsNotLoaded Http.Error
    | InvalidMetrics String
    | AtlasNotLoaded WebGPU.Error
    | FontFileNotLoaded Http.Error
    | InvalidFont String


{-| Load a font from the URLs of its atlas image and its metrics (JSON).
Only single page atlases are supported.

    Font.load context
        { atlas = "assets/font/ya-hei-ascii.png"
        , metrics = "assets/font/ya-hei-ascii-msdf.json"
        }

-}
load : Context -> { atlas : String, metrics : String } -> Task Error Font
load (Types.Context context) urls =
    let
        metricsTask =
            Http.task
                { method = "GET"
                , headers = []
                , url = urls.metrics
                , body = Http.emptyBody
                , resolver =
                    Http.stringResolver
                        (\response ->
                            case response of
                                Http.GoodStatus_ _ body ->
                                    Decode.decodeString metricsDecoder body
                                        |> Result.mapError (Decode.errorToString >> InvalidMetrics)

                                Http.BadStatus_ metadata _ ->
                                    Err (MetricsNotLoaded (Http.BadStatus metadata.statusCode))

                                Http.BadUrl_ url ->
                                    Err (MetricsNotLoaded (Http.BadUrl url))

                                Http.Timeout_ ->
                                    Err (MetricsNotLoaded Http.Timeout)

                                Http.NetworkError_ ->
                                    Err (MetricsNotLoaded Http.NetworkError)
                        )
                , timeout = Nothing
                }

        device =
            context.device

        atlasTask =
            Task.map2
                (\texture sampler -> Types.textureData texture sampler)
                (Image.load urls.atlas
                    |> Task.andThen
                        (WebGPU.Texture.fromImage device
                            { label = urls.atlas

                            -- distances, not colors
                            , format = WebGPU.Texture.Rgba8Unorm
                            , usage = [ WebGPU.Texture.TextureBinding ]
                            , mipmaps = False
                            , flipY = False
                            , premultipliedAlpha = False
                            }
                        )
                )
                (Sampler.create device
                    { label = urls.atlas
                    , addressModeU = Sampler.ClampToEdge
                    , addressModeV = Sampler.ClampToEdge
                    , addressModeW = Sampler.ClampToEdge
                    , magFilter = Sampler.Linear
                    , minFilter = Sampler.Linear
                    , mipmapFilter = Sampler.Linear
                    , lodMinClamp = 0
                    , lodMaxClamp = 32
                    , compare = Nothing
                    , maxAnisotropy = 1
                    }
                )
                |> Task.mapError AtlasNotLoaded
    in
    Task.map2
        (\metrics atlas ->
            Types.Font
                { atlas = atlas
                , atlasWidth = metrics.atlasWidth
                , atlasHeight = metrics.atlasHeight
                , size = metrics.size
                , lineHeight = metrics.lineHeight
                , base = metrics.base
                , distanceRange = metrics.distanceRange
                , glyphs = metrics.glyphs
                , kernings = metrics.kernings
                }
        )
        metricsTask
        atlasTask


{-| Fetch a TrueType font file and make its atlas, with the
[`defaultOptions`](#defaultOptions).

    Font.loadTrueType context "assets/font/LilitaOne-Regular.ttf"

-}
loadTrueType : Context -> String -> Task Error Font
loadTrueType context url =
    Http.task
        { method = "GET"
        , headers = []
        , url = url
        , body = Http.emptyBody
        , resolver =
            Http.bytesResolver
                (\response ->
                    case response of
                        Http.GoodStatus_ _ body ->
                            Ok body

                        Http.BadStatus_ metadata _ ->
                            Err (FontFileNotLoaded (Http.BadStatus metadata.statusCode))

                        Http.BadUrl_ badUrl ->
                            Err (FontFileNotLoaded (Http.BadUrl badUrl))

                        Http.Timeout_ ->
                            Err (FontFileNotLoaded Http.Timeout)

                        Http.NetworkError_ ->
                            Err (FontFileNotLoaded Http.NetworkError)
                )
        , timeout = Nothing
        }
        |> Task.andThen (fromTrueType context)


{-| Make the atlas of a TrueType font file that you've loaded yourself (with
`Http.expectBytes`, for example), with the [`defaultOptions`](#defaultOptions).
-}
fromTrueType : Context -> Bytes -> Task Error Font
fromTrueType context bytes =
    fromTrueTypeWith context defaultOptions bytes


{-| Make the atlas of a TrueType font file with your own options.

    Font.fromTrueTypeWith context
        { defaultOptions | characters = "0123456789:", glyphSize = 96 }
        bytes

-}
fromTrueTypeWith : Context -> Options -> Bytes -> Task Error Font
fromTrueTypeWith (Types.Context context) options bytes =
    case TrueType.fromBytes bytes |> Result.andThen (FontAtlas.layout options) of
        Err problem ->
            Task.fail (InvalidFont problem)

        Ok atlasLayout ->
            FontAtlas.generate context.device "elm-3d-scene font atlas" atlasLayout
                |> Task.mapError AtlasNotLoaded
                |> Task.map
                    (\atlas ->
                        Types.Font
                            { atlas = atlas
                            , atlasWidth = toFloat atlasLayout.width
                            , atlasHeight = toFloat atlasLayout.height
                            , size = atlasLayout.size
                            , lineHeight = atlasLayout.lineHeight
                            , base = atlasLayout.base
                            , distanceRange = atlasLayout.distanceRange
                            , glyphs = atlasLayout.glyphs
                            , kernings = atlasLayout.kernings
                            }
                    )


{-| How to make the atlas of a TrueType font:

  - `characters`: the characters to put in it (characters the font doesn't
    have are left out, and text skips characters that aren't in the atlas),
  - `glyphSize`: how many pixels an em is in the atlas. Bigger glyphs keep
    fine details and sharp corners when text is shown big.
  - `distanceRange`: how far from the outlines distances are stored, in
    pixels of the atlas. Text shown much smaller than the atlas's glyphs
    needs a bigger range to stay smooth.

-}
type alias Options =
    { characters : String
    , glyphSize : Int
    , distanceRange : Int
    }


{-| Printable ASCII and Latin-1 (`U+0020` to `U+007E` and `U+00A0` to
`U+00FF`), 48 pixel glyphs and a distance range of 6 pixels.
-}
defaultOptions : Options
defaultOptions =
    { characters =
        (List.range 0x20 0x7E ++ List.range 0xA0 0xFF)
            |> List.map Char.fromCode
            |> String.fromList
    , glyphSize = 48
    , distanceRange = 6
    }


type alias Metrics =
    { atlasWidth : Float
    , atlasHeight : Float
    , size : Float
    , lineHeight : Float
    , base : Float
    , distanceRange : Float
    , glyphs : Dict Int Glyph
    , kernings : Dict ( Int, Int ) Float
    }


metricsDecoder : Decoder Metrics
metricsDecoder =
    let
        common field =
            Decode.at [ "common", field ] Decode.float

        glyphDecoder =
            Decode.map2 Tuple.pair
                (Decode.field "id" Decode.int)
                (Decode.map7 Glyph
                    (Decode.field "x" Decode.float)
                    (Decode.field "y" Decode.float)
                    (Decode.field "width" Decode.float)
                    (Decode.field "height" Decode.float)
                    (Decode.field "xoffset" Decode.float)
                    (Decode.field "yoffset" Decode.float)
                    (Decode.field "xadvance" Decode.float)
                )

        kerningDecoder =
            Decode.map3 (\first second amount -> ( ( first, second ), amount ))
                (Decode.field "first" Decode.int)
                (Decode.field "second" Decode.int)
                (Decode.field "amount" Decode.float)
    in
    Decode.map8 Metrics
        (common "scaleW")
        (common "scaleH")
        (Decode.at [ "info", "size" ] Decode.float)
        (common "lineHeight")
        (common "base")
        (Decode.at [ "distanceField", "distanceRange" ] Decode.float)
        (Decode.field "chars" (Decode.map Dict.fromList (Decode.list glyphDecoder)))
        (Decode.oneOf
            [ Decode.field "kernings" (Decode.map Dict.fromList (Decode.list kerningDecoder))
            , Decode.succeed Dict.empty
            ]
        )



-- ALIGNMENT


{-| How lines of text are aligned to the origin.
-}
type alias Alignment =
    Entity.Alignment


{-| Lines start at the origin.
-}
alignLeft : Alignment
alignLeft =
    Entity.AlignLeft


{-| Lines are centered on the origin.
-}
alignCenter : Alignment
alignCenter =
    Entity.AlignCenter


{-| Lines end at the origin.
-}
alignRight : Alignment
alignRight =
    Entity.AlignRight


{-| Free a font's atlas texture right away, instead of whenever the browser
gets around to garbage collecting it. This is optional: a font that is no
longer used is cleaned up eventually anyway. After destroying a font, make sure
that nothing draws text with it.
-}
destroy : Font -> Task Never ()
destroy (Types.Font font) =
    WebGPU.Texture.destroy font.atlas.texture
