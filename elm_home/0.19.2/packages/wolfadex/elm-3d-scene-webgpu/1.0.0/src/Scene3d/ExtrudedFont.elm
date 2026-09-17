module Scene3d.ExtrudedFont exposing
    ( ExtrudedFont, Error(..)
    , load, fromTrueType, fromTrueTypeWith, Options, defaultOptions
    , lineHeight, destroy
    )

{-| Fonts of solid, three dimensional letters for
[`Scene3d.extrudedText`](Scene3d#extrudedText): each glyph of a TrueType font
is extruded into a mesh, with rounded (or chamfered) bevels around its front
and back faces, so that it catches the light along its edges.

Making the meshes takes a moment when the font is loaded (they're made in Elm,
a few milliseconds per glyph, then uploaded to the GPU); after that, text
can change every frame for free. Fonts with TrueType outlines (most `.ttf`
files, and `.otf` files with a `glyf` table) work; those with PostScript
outlines (`.otf` files with a `CFF` table) don't. Kerning comes from the font's
`kern` table.

@docs ExtrudedFont, Error
@docs load, fromTrueType, fromTrueTypeWith, Options, defaultOptions
@docs lineHeight, destroy

-}

import Bytes exposing (Bytes)
import Dict
import Http
import Scene3d.Context exposing (Context)
import Scene3d.Extrusion as Extrusion
import Scene3d.Mesh as Mesh
import Scene3d.TrueType as TrueType
import Scene3d.Types as Types
import Task exposing (Task)
import WebGPU


{-| A loaded font of solid glyphs.
-}
type alias ExtrudedFont =
    Types.ExtrudedFont


{-| What can go wrong when loading a font: fetching the font file, reading it,
or uploading the glyphs' meshes to the GPU.
-}
type Error
    = FontFileNotLoaded Http.Error
    | InvalidFont String
    | MeshesNotUploaded WebGPU.Error


{-| How the glyphs are made, in ems (the font size: a depth of 0.2 is a fifth
of the text's size):

  - `characters`: the characters to make glyphs for (text skips the others),
  - `depth`: how deep the letters are, from front to back,
  - `bevel`: how far the bevels reach in from the outline and back from the
    front and back faces (0 for no bevels; at most half the depth),
  - `bevelSegments`: how many flat pieces make up the rounded profile of a
    bevel (1 for a flat chamfer).

-}
type alias Options =
    { characters : String
    , depth : Float
    , bevel : Float
    , bevelSegments : Int
    }


{-| Printable ASCII and Latin-1 (`U+0020` to `U+007E` and `U+00A0` to
`U+00FF`), a fifth of an em deep, with rounded bevels a fiftieth of an em
across, in three segments.
-}
defaultOptions : Options
defaultOptions =
    { characters =
        (List.range 0x20 0x7E ++ List.range 0xA0 0xFF)
            |> List.map Char.fromCode
            |> String.fromList
    , depth = 0.2
    , bevel = 0.02
    , bevelSegments = 3
    }


{-| Fetch a TrueType font file and make its glyphs, with the
[`defaultOptions`](#defaultOptions).

    ExtrudedFont.load context "assets/font/LilitaOne-Regular.ttf"

-}
load : Context -> String -> Task Error ExtrudedFont
load context url =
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


{-| Make the glyphs of a TrueType font file that you've loaded yourself, with
the [`defaultOptions`](#defaultOptions).
-}
fromTrueType : Context -> Bytes -> Task Error ExtrudedFont
fromTrueType context bytes =
    fromTrueTypeWith context defaultOptions bytes


{-| Make the glyphs of a TrueType font file with your own options.

    ExtrudedFont.fromTrueTypeWith context
        { defaultOptions | depth = 0.5, bevel = 0.05, bevelSegments = 1 }
        bytes

-}
fromTrueTypeWith : Context -> Options -> Bytes -> Task Error ExtrudedFont
fromTrueTypeWith context options bytes =
    case TrueType.fromBytes bytes of
        Err problem ->
            Task.fail (InvalidFont problem)

        Ok font ->
            let
                scale =
                    1 / font.unitsPerEm

                extrusion =
                    { depth = options.depth, bevel = options.bevel, bevelSegments = options.bevelSegments }

                codes =
                    String.toList options.characters
                        |> List.map Char.toCode
                        |> List.foldl (\code set -> Dict.insert code () set) Dict.empty
                        |> Dict.keys
                        |> List.filter (\code -> font.glyphIndex code /= 0)

                makeGlyph code =
                    let
                        index =
                            font.glyphIndex code

                        glyph shape =
                            ( code, { index = index, advance = scale * TrueType.advance font index, shape = shape } )
                    in
                    case Extrusion.glyph extrusion scale (TrueType.outline font 0 index) of
                        Just triangularMesh ->
                            Mesh.upload context (Mesh.cullBackFaces (Mesh.indexedFaces triangularMesh))
                                |> Task.map (\mesh -> glyph (Maybe.map (\shadow -> { mesh = mesh, shadow = shadow }) (sharedShadow mesh)))

                        Nothing ->
                            Task.succeed (glyph Nothing)

                indices =
                    List.map font.glyphIndex codes
                        |> List.foldl (\index set -> Dict.insert index () set) Dict.empty

                kerning =
                    font.kerningPairs
                        |> Dict.filter (\key _ -> Dict.member (key // 65536) indices && Dict.member (modBy 65536 key) indices)
                        |> Dict.map (\_ amount -> scale * toFloat amount)
            in
            codes
                |> List.map makeGlyph
                |> Task.sequence
                |> Task.mapError MeshesNotUploaded
                |> Task.map
                    (\glyphs ->
                        Types.ExtrudedFont
                            { glyphs = Dict.fromList glyphs
                            , kerning = kerning
                            , lineHeight = scale * (font.ascender - font.descender + font.lineGap)
                            }
                    )


{-| Shadow maps only need positions, so a glyph's shadow is drawn from its own
mesh (like the shadows of morphing meshes) instead of a separate shadow mesh.
-}
sharedShadow : Mesh.Uniform Types.GlyphCoordinates -> Maybe (Mesh.Shadow Types.GlyphCoordinates)
sharedShadow mesh =
    case mesh of
        Types.MeshWithNormals boundingBox _ buffers _ ->
            Just (Types.Shadow boundingBox Nothing buffers)

        _ ->
            Nothing


{-| How far apart lines of text are (from baseline to baseline), in ems: text
of size 1 meter has lines this many meters apart.
-}
lineHeight : ExtrudedFont -> Float
lineHeight (Types.ExtrudedFont font) =
    font.lineHeight


{-| Free the glyphs' meshes right away, instead of whenever the browser gets
around to garbage collecting them. After destroying a font, make sure that
nothing draws text with it.
-}
destroy : ExtrudedFont -> Task Never ()
destroy (Types.ExtrudedFont font) =
    Dict.values font.glyphs
        |> List.filterMap .shape
        |> List.map (\shape -> Mesh.destroy shape.mesh)
        |> Task.sequence
        |> Task.map (\_ -> ())
