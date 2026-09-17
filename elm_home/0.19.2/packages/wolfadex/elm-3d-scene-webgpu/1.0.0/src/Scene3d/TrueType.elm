module Scene3d.TrueType exposing
    ( Contour
    , Edge(..)
    , Font
    , advance
    , fromBytes
    , kerning
    , outline
    )

{-| Reading TrueType fonts (and OpenType fonts with TrueType outlines), for
`Scene3d.Font.fromTrueType`: the metrics, the outlines of glyphs, how far each
glyph advances and the kerning of pairs of glyphs (from the `kern` table).

This is the parser of `Sdf.Font` from elm-sdf-webgpu, with outlines as lists
of edges.

-}

import Array exposing (Array)
import Bitwise
import Bytes exposing (Bytes, Endianness(..))
import Bytes.Decode as Decode exposing (Decoder)
import Dict exposing (Dict)


{-| A font read from a font file. Glyphs are numbered by the font, see
`glyphIndex` for the glyph of a character (0 when the font has none).
-}
type alias Font =
    { bytes : Bytes
    , unitsPerEm : Float
    , ascender : Float
    , descender : Float
    , lineGap : Float
    , glyphIndex : Int -> Int
    , advances : Array Int
    , kerningPairs : Dict Int Int
    , glyf : Int
    , loca : Array Int
    }


{-| A closed contour: edges that each start where the one before it ends, the
last one ending where the first one starts.
-}
type alias Contour =
    List Edge


{-| A straight edge, or a quadratic Bézier curve (start, control point, end),
in font units (y up).
-}
type Edge
    = Line ( Float, Float ) ( Float, Float )
    | Quadratic ( Float, Float ) ( Float, Float ) ( Float, Float )


type Segment
    = LineTo ( Float, Float )
    | QuadraticTo ( Float, Float ) ( Float, Float )


toEdges : ( Float, Float ) -> List Segment -> List Edge
toEdges start segments =
    let
        step segment ( from, edges ) =
            case segment of
                LineTo to ->
                    if to == from then
                        ( from, edges )

                    else
                        ( to, Line from to :: edges )

                QuadraticTo control to ->
                    ( to, Quadratic from control to :: edges )

        ( last, reversed ) =
            List.foldl step ( start, [] ) segments

        closed =
            if last == start then
                reversed

            else
                Line last start :: reversed
    in
    List.reverse closed


mapContour : (( Float, Float ) -> ( Float, Float )) -> Contour -> Contour
mapContour f =
    List.map
        (\edge ->
            case edge of
                Line a b ->
                    Line (f a) (f b)

                Quadratic a b c ->
                    Quadratic (f a) (f b) (f c)
        )


{-| How much closer (negative) or further apart two glyphs are when one
follows the other, in font units.
-}
kerning : Font -> Int -> Int -> Float
kerning font left right =
    Dict.get (left * 65536 + right) font.kerningPairs
        |> Maybe.map toFloat
        |> Maybe.withDefault 0



-- READING


u8 : Decoder Int
u8 =
    Decode.unsignedInt8


u16 : Decoder Int
u16 =
    Decode.unsignedInt16 BE


i16 : Decoder Int
i16 =
    Decode.signedInt16 BE


u32 : Decoder Int
u32 =
    Decode.unsignedInt32 BE


{-| Decode at an offset in the file.
-}
at : Bytes -> Int -> Decoder a -> Maybe a
at bytes offset decoder =
    if offset < 0 || offset > Bytes.width bytes then
        Nothing

    else
        Decode.decode (Decode.bytes offset |> Decode.andThen (\_ -> decoder)) bytes


list : Int -> Decoder a -> Decoder (List a)
list n decoder =
    Decode.loop ( n, [] )
        (\( left, acc ) ->
            if left <= 0 then
                Decode.succeed (Decode.Done (List.reverse acc))

            else
                Decode.map (\x -> Decode.Loop ( left - 1, x :: acc )) decoder
        )


tagName : Int -> String
tagName value =
    List.map (\shift -> Char.fromCode (Bitwise.and 0xFF (Bitwise.shiftRightZfBy shift value))) [ 24, 16, 8, 0 ]
        |> String.fromList


{-| Read a font file (TrueType, or OpenType with TrueType outlines; the first
font of a collection).
-}
fromBytes : Bytes -> Result String Font
fromBytes bytes =
    case at bytes 0 u32 of
        Nothing ->
            Err "not a font file"

        Just 0x74746366 ->
            -- a collection ("ttcf"): the first font
            case at bytes 12 u32 of
                Just offset ->
                    fromOffset bytes offset

                Nothing ->
                    Err "not a font file"

        Just 0x4F54544F ->
            Err "fonts with PostScript (CFF) outlines aren't supported, only TrueType ones"

        Just _ ->
            fromOffset bytes 0


fromOffset : Bytes -> Int -> Result String Font
fromOffset bytes start =
    let
        tables =
            at bytes (start + 4) u16
                |> Maybe.andThen
                    (\count ->
                        at bytes (start + 12) (list count (Decode.map4 (\tag _ offset _ -> ( tagName tag, offset )) u32 u32 u32 u32))
                    )
                |> Maybe.withDefault []
                |> Dict.fromList

        table name =
            Dict.get name tables |> Result.fromMaybe ("the font has no " ++ name ++ " table")

        read name offset decoder =
            at bytes offset decoder |> Result.fromMaybe ("can't read the " ++ name ++ " table")
    in
    Result.map5
        (\head maxp hhea hmtx ( loca, glyf ) -> { head = head, maxp = maxp, hhea = hhea, hmtx = hmtx, loca = loca, glyf = glyf })
        (table "head")
        (table "maxp")
        (table "hhea")
        (table "hmtx")
        (Result.map2 Tuple.pair (table "loca") (table "glyf"))
        |> Result.andThen
            (\t ->
                Result.map4
                    (\( unitsPerEm, longOffsets ) glyphCount ( ascender, descender, ( lineGap, metricCount ) ) glyphIndex ->
                        let
                            advanceList =
                                at bytes t.hmtx (list metricCount (Decode.map2 (\a _ -> a) u16 i16))
                                    |> Maybe.withDefault []

                            loca =
                                (if longOffsets then
                                    at bytes t.loca (list (glyphCount + 1) u32)

                                 else
                                    at bytes t.loca (list (glyphCount + 1) (Decode.map (\x -> 2 * x) u16))
                                )
                                    |> Maybe.withDefault []
                                    |> Array.fromList

                            data =
                                { bytes = bytes
                                , unitsPerEm = toFloat (max 1 unitsPerEm)
                                , ascender = toFloat ascender
                                , descender = toFloat descender
                                , lineGap = toFloat lineGap
                                , glyphIndex = glyphIndex
                                , advances = Array.fromList advanceList
                                , kerningPairs =
                                    Dict.get "kern" tables
                                        |> Maybe.map (readKerning bytes)
                                        |> Maybe.withDefault Dict.empty
                                , glyf = t.glyf
                                , loca = loca
                                }
                        in
                        data
                    )
                    (read "head" (t.head + 18) u16
                        |> Result.andThen
                            (\units ->
                                read "head" (t.head + 50) i16 |> Result.map (\format -> ( units, format == 1 ))
                            )
                    )
                    (read "maxp" (t.maxp + 4) u16)
                    (read "hhea" (t.hhea + 4) (Decode.map3 (\a d g -> ( a, d, g )) i16 i16 i16)
                        |> Result.andThen
                            (\( a, d, g ) ->
                                read "hhea" (t.hhea + 34) u16 |> Result.map (\count -> ( a, d, ( g, count ) ))
                            )
                    )
                    (table "cmap" |> Result.andThen (readCmap bytes))
            )



-- CHARACTERS TO GLYPHS


readCmap : Bytes -> Int -> Result String (Int -> Int)
readCmap bytes cmap =
    let
        records =
            at bytes (cmap + 2) u16
                |> Maybe.andThen (\count -> at bytes (cmap + 4) (list count (Decode.map3 (\platform encoding offset -> ( ( platform, encoding ), cmap + offset )) u16 u16 u32)))
                |> Maybe.withDefault []

        format offset =
            at bytes offset u16 |> Maybe.withDefault -1

        -- the best subtable: Unicode with all characters, then the Basic
        -- Multilingual Plane
        candidates =
            List.filterMap
                (\( platform, encoding ) ->
                    List.filter (\( key, _ ) -> key == ( platform, encoding )) records |> List.head
                )
                [ ( 3, 10 ), ( 0, 6 ), ( 0, 4 ), ( 3, 1 ), ( 0, 3 ), ( 0, 2 ), ( 0, 1 ), ( 0, 0 ) ]
                |> List.filter (\( _, offset ) -> format offset == 4 || format offset == 12)
    in
    case candidates of
        ( _, offset ) :: _ ->
            if format offset == 12 then
                Ok (format12 bytes offset)

            else
                Ok (format4 bytes offset)

        [] ->
            Err "the font has no Unicode character map that can be read"


format4 : Bytes -> Int -> Int -> Int
format4 bytes offset =
    let
        segments =
            (at bytes (offset + 6) u16 |> Maybe.withDefault 0) // 2

        array start =
            at bytes start (list segments u16) |> Maybe.withDefault [] |> Array.fromList

        ends =
            array (offset + 14)

        starts =
            array (offset + 16 + 2 * segments)

        deltas =
            array (offset + 16 + 4 * segments)

        rangeOffsetsAt =
            offset + 16 + 6 * segments

        rangeOffsets =
            array rangeOffsetsAt

        get i a =
            Array.get i a |> Maybe.withDefault 0

        -- the first segment ending at or after the character
        find c low high =
            if low >= high then
                low

            else
                let
                    middle =
                        (low + high) // 2
                in
                if get middle ends < c then
                    find c (middle + 1) high

                else
                    find c low middle
    in
    \c ->
        let
            k =
                find c 0 segments
        in
        if k >= segments || get k starts > c then
            0

        else if get k rangeOffsets == 0 then
            modBy 65536 (c + get k deltas)

        else
            case at bytes (rangeOffsetsAt + 2 * k + get k rangeOffsets + 2 * (c - get k starts)) u16 of
                Just 0 ->
                    0

                Just g ->
                    modBy 65536 (g + get k deltas)

                Nothing ->
                    0


format12 : Bytes -> Int -> Int -> Int
format12 bytes offset =
    let
        groups =
            at bytes (offset + 12) u32
                |> Maybe.andThen (\count -> at bytes (offset + 16) (list count (Decode.map3 (\s e g -> ( s, e, g )) u32 u32 u32)))
                |> Maybe.withDefault []
                |> Array.fromList

        find c low high =
            if low >= high then
                low

            else
                let
                    middle =
                        (low + high) // 2

                    ( _, end, _ ) =
                        Array.get middle groups |> Maybe.withDefault ( 0, 0, 0 )
                in
                if end < c then
                    find c (middle + 1) high

                else
                    find c low middle
    in
    \c ->
        case Array.get (find c 0 (Array.length groups)) groups of
            Just ( s, _, g ) ->
                if s <= c then
                    g + c - s

                else
                    0

            Nothing ->
                0


{-| Pairs of glyphs (left \* 65536 + right) and how much closer or further
apart they go, from a `kern` table (the version of Windows, format 0).
-}
readKerning : Bytes -> Int -> Dict Int Int
readKerning bytes kern =
    case at bytes kern (Decode.map2 Tuple.pair u16 u16) of
        Just ( 0, count ) ->
            let
                subtable offset left acc =
                    if left <= 0 then
                        acc

                    else
                        case at bytes offset (Decode.map3 (\_ length coverage -> ( length, coverage )) u16 u16 u16) of
                            Just ( length, coverage ) ->
                                let
                                    pairs =
                                        -- format 0, horizontal
                                        if Bitwise.shiftRightZfBy 8 coverage == 0 && Bitwise.and coverage 1 == 1 then
                                            at bytes (offset + 6) u16
                                                |> Maybe.andThen (\n -> at bytes (offset + 14) (list n (Decode.map3 (\l r v -> ( l * 65536 + r, v )) u16 u16 i16)))
                                                |> Maybe.withDefault []

                                        else
                                            []
                                in
                                subtable (offset + length) (left - 1) (Dict.union acc (Dict.fromList pairs))

                            Nothing ->
                                acc
            in
            subtable (kern + 4) count Dict.empty

        _ ->
            Dict.empty



-- GLYPHS


type alias Point =
    { x : Float, y : Float, on : Bool }


{-| The outline of a glyph, in font units, as closed contours.
-}
outline : Font -> Int -> Int -> List Contour
outline data depth glyph =
    let
        start =
            Array.get glyph data.loca |> Maybe.withDefault 0

        end =
            Array.get (glyph + 1) data.loca |> Maybe.withDefault start

        offset =
            data.glyf + start
    in
    if end <= start || depth > 8 then
        []

    else
        case at data.bytes offset i16 of
            Just contours ->
                if contours >= 0 then
                    simpleGlyph data.bytes offset contours

                else
                    compositeGlyph data depth (offset + 10)

            Nothing ->
                []


simpleGlyph : Bytes -> Int -> Int -> List Contour
simpleGlyph bytes offset contours =
    let
        decoder =
            list contours u16
                |> Decode.andThen
                    (\endPoints ->
                        let
                            count =
                                List.foldl max -1 endPoints + 1
                        in
                        u16
                            |> Decode.andThen Decode.bytes
                            |> Decode.andThen (\_ -> flags count)
                            |> Decode.andThen
                                (\fs ->
                                    coordinates 2 16 fs
                                        |> Decode.andThen
                                            (\xs ->
                                                coordinates 4 32 fs
                                                    |> Decode.map
                                                        (\ys ->
                                                            ( endPoints
                                                            , List.map3 (\f x y -> { x = toFloat x, y = toFloat y, on = Bitwise.and f 1 == 1 }) fs xs ys
                                                            )
                                                        )
                                            )
                                )
                    )
    in
    case at bytes (offset + 10) decoder of
        Just ( endPoints, points ) ->
            splitContours endPoints points
                |> List.filterMap contour

        Nothing ->
            []


{-| The flags of the points, which may say to repeat them.
-}
flags : Int -> Decoder (List Int)
flags count =
    Decode.loop ( count, [] )
        (\( left, acc ) ->
            if left <= 0 then
                Decode.succeed (Decode.Done (List.reverse acc))

            else
                u8
                    |> Decode.andThen
                        (\f ->
                            if Bitwise.and f 8 /= 0 then
                                u8 |> Decode.map (\n -> Decode.Loop ( left - 1 - n, List.repeat (n + 1) f ++ acc ))

                            else
                                Decode.succeed (Decode.Loop ( left - 1, f :: acc ))
                        )
        )


{-| The x or y coordinates of the points: each is a change from the previous
one, a byte (the `short` flag, with the `same` flag for its sign) or two
bytes, or none (the `same` flag without the short one).
-}
coordinates : Int -> Int -> List Int -> Decoder (List Int)
coordinates short same fs =
    Decode.loop ( fs, 0, [] )
        (\( left, current, acc ) ->
            case left of
                [] ->
                    Decode.succeed (Decode.Done (List.reverse acc))

                f :: rest ->
                    if Bitwise.and f short /= 0 then
                        u8
                            |> Decode.map
                                (\delta ->
                                    let
                                        next =
                                            if Bitwise.and f same /= 0 then
                                                current + delta

                                            else
                                                current - delta
                                    in
                                    Decode.Loop ( rest, next, next :: acc )
                                )

                    else if Bitwise.and f same /= 0 then
                        Decode.succeed (Decode.Loop ( rest, current, current :: acc ))

                    else
                        i16 |> Decode.map (\delta -> Decode.Loop ( rest, current + delta, (current + delta) :: acc ))
        )


splitContours : List Int -> List Point -> List (List Point)
splitContours endPoints points =
    let
        step endPoint ( from, rest, acc ) =
            let
                n =
                    endPoint - from + 1
            in
            ( endPoint + 1, List.drop n rest, List.take n rest :: acc )

        ( _, _, contours ) =
            List.foldl step ( 0, points, [] ) endPoints
    in
    List.reverse contours


{-| A closed contour of points on and off the curve: two points off the curve
in a row have one on the curve halfway between them.
-}
contour : List Point -> Maybe Contour
contour points =
    let
        mid a b =
            { x = (a.x + b.x) / 2, y = (a.y + b.y) / 2, on = True }

        -- start on the curve
        ( first, rest ) =
            case points of
                [] ->
                    ( Nothing, [] )

                p :: more ->
                    if p.on then
                        ( Just p, more ++ [ p ] )

                    else
                        case List.partition .on points of
                            ( [], _ ) ->
                                case more of
                                    q :: _ ->
                                        let
                                            m =
                                                mid p q
                                        in
                                        ( Just m, more ++ [ p, m ] )

                                    [] ->
                                        ( Nothing, [] )

                            _ ->
                                -- rotate to the first point on the curve
                                let
                                    offCurve =
                                        List.length (takeWhile (not << .on) points)
                                in
                                case List.drop offCurve points ++ List.take offCurve points of
                                    q :: rotated ->
                                        ( Just q, rotated ++ [ q ] )

                                    [] ->
                                        ( Nothing, [] )

        step p ( pending, segments ) =
            case ( p.on, pending ) of
                ( True, Just control ) ->
                    ( Nothing, QuadraticTo ( control.x, control.y ) ( p.x, p.y ) :: segments )

                ( True, Nothing ) ->
                    ( Nothing, LineTo ( p.x, p.y ) :: segments )

                ( False, Just control ) ->
                    let
                        m =
                            mid control p
                    in
                    ( Just p, QuadraticTo ( control.x, control.y ) ( m.x, m.y ) :: segments )

                ( False, Nothing ) ->
                    ( Just p, segments )
    in
    case first of
        Just s ->
            case toEdges ( s.x, s.y ) (List.reverse (Tuple.second (List.foldl step ( Nothing, [] ) rest))) of
                [] ->
                    Nothing

                edges ->
                    Just edges

        Nothing ->
            Nothing


takeWhile : (a -> Bool) -> List a -> List a
takeWhile f items =
    case items of
        x :: rest ->
            if f x then
                x :: takeWhile f rest

            else
                []

        [] ->
            []


{-| A glyph made of other glyphs, each moved and maybe scaled.
-}
compositeGlyph : Font -> Int -> Int -> List Contour
compositeGlyph data depth offset =
    let
        f2dot14 =
            Decode.map (\v -> toFloat v / 16384) i16

        component =
            Decode.map2 Tuple.pair u16 u16
                |> Decode.andThen
                    (\( flag, glyph ) ->
                        (if Bitwise.and flag 1 /= 0 then
                            Decode.map2 Tuple.pair i16 i16

                         else
                            Decode.map2 Tuple.pair Decode.signedInt8 Decode.signedInt8
                        )
                            |> Decode.andThen
                                (\( e, f ) ->
                                    (if Bitwise.and flag 8 /= 0 then
                                        Decode.map (\s -> ( s, 0, ( 0, s ) )) f2dot14

                                     else if Bitwise.and flag 0x40 /= 0 then
                                        Decode.map2 (\sx sy -> ( sx, 0, ( 0, sy ) )) f2dot14 f2dot14

                                     else if Bitwise.and flag 0x80 /= 0 then
                                        Decode.map4 (\a b c d -> ( a, b, ( c, d ) )) f2dot14 f2dot14 f2dot14 f2dot14

                                     else
                                        Decode.succeed ( 1, 0, ( 0, 1 ) )
                                    )
                                        |> Decode.map
                                            (\( a, b, ( c, d ) ) ->
                                                let
                                                    -- offsets, unless they are numbers of points to match
                                                    ( dx, dy ) =
                                                        if Bitwise.and flag 2 /= 0 then
                                                            ( toFloat e, toFloat f )

                                                        else
                                                            ( 0, 0 )
                                                in
                                                { flag = flag
                                                , glyph = glyph
                                                , transform = \( x, y ) -> ( a * x + c * y + dx, b * x + d * y + dy )
                                                }
                                            )
                                )
                    )

        components =
            Decode.loop []
                (\acc ->
                    component
                        |> Decode.map
                            (\c ->
                                if Bitwise.and c.flag 0x20 /= 0 then
                                    Decode.Loop (c :: acc)

                                else
                                    Decode.Done (List.reverse (c :: acc))
                            )
                )
    in
    case at data.bytes offset components of
        Just parts ->
            List.concatMap (\c -> List.map (mapContour c.transform) (outline data (depth + 1) c.glyph)) (List.reverse parts)

        Nothing ->
            []


advance : Font -> Int -> Float
advance data glyph =
    case Array.get glyph data.advances of
        Just a ->
            toFloat a

        Nothing ->
            -- glyphs after the last metric have its advance
            Array.get (Array.length data.advances - 1) data.advances |> Maybe.withDefault 0 |> toFloat
