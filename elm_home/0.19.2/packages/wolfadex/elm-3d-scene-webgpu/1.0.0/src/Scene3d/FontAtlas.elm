module Scene3d.FontAtlas exposing (Options, generate, layout)

{-| Making the multi-channel signed distance field (MSDF) atlas of a TrueType
font at runtime, for `Scene3d.Font.fromTrueType`.

In Elm: the outlines of the glyphs are read (`Scene3d.TrueType`), their edges
colored like msdfgen's simple edge coloring (see `colorContour`), and the
glyphs packed into an atlas in rows (see `pack`). On the GPU: one compute
shader invocation per texel of each glyph (see `source`) finds, for each color
channel, the nearest edge of that color, and stores its signed pseudo-distance
(the distance to the edge, or past its ends, to the line it ends on). Corners
stay sharp because the channels' nearest edges differ there, and the median of
the three channels gives the distance to the outline everywhere else. Where the
median has the wrong sign (overlapping contours, or edges that are almost the
same distance away), the texel falls back to the true signed distance, whose
sign comes from the winding number of the outline around it. The alpha channel
holds the true signed distance too.

-}

import Bytes
import Bytes.Encode as Encode
import Dict exposing (Dict)
import Scene3d.TrueType as TrueType exposing (Edge(..))
import Scene3d.Types as Types exposing (Glyph)
import Set
import Task exposing (Task)
import WebGPU
import WebGPU.BindGroup as BindGroup
import WebGPU.Buffer as Buffer
import WebGPU.Command as Command
import WebGPU.ComputePass as ComputePass
import WebGPU.ComputePipeline as ComputePipeline
import WebGPU.PipelineLayout as PipelineLayout
import WebGPU.Sampler as Sampler
import WebGPU.Shader as Shader
import WebGPU.Texture as Texture


{-| Which characters to put in the atlas, how big the glyphs are in it (pixels
per em), and the distance range of the field in pixels: how far from the
outline distances are stored.
-}
type alias Options =
    { characters : String
    , glyphSize : Int
    , distanceRange : Int
    }


type alias Point =
    ( Float, Float )


{-| Edge colors are bits: red 1, green 2, blue 4.
-}
white : Int
white =
    7


cyan : Int
cyan =
    6


magenta : Int
magenta =
    5


yellow : Int
yellow =
    3


{-| A glyph to draw into the atlas: its colored edges in pixels, relative to
the bottom left corner of its box (y up), and the box's size.
-}
type alias AtlasGlyph =
    { glyph : Int
    , edges : List ( Edge, Int )
    , width : Int
    , height : Int

    -- in pixels, relative to the pen position on the baseline (y up)
    , left : Float
    , top : Float
    }


type alias Placed =
    { atlasGlyph : AtlasGlyph, x : Int, y : Int }


{-| The atlas layout of a font: the glyphs placed in it, the atlas size, and
the font's metrics in the format of `Types.FontData`.
-}
type alias Layout =
    { placed : List Placed
    , width : Int
    , height : Int
    , size : Float
    , lineHeight : Float
    , base : Float
    , distanceRange : Float
    , glyphs : Dict Int Glyph
    , kernings : Dict ( Int, Int ) Float
    }


{-| Lay out the atlas of the given characters of a font, or fail if they don't
fit in a 4096 × 4096 atlas.
-}
layout : Options -> TrueType.Font -> Result String Layout
layout options font =
    let
        scale =
            toFloat options.glyphSize / font.unitsPerEm

        -- room for the distance range around each glyph
        padding =
            options.distanceRange // 2 + 1

        codes =
            String.toList options.characters
                |> List.map Char.toCode
                |> Set.fromList
                |> Set.toList
                |> List.filter (\code -> font.glyphIndex code /= 0 || code == 32)

        glyphIndices =
            Set.fromList (List.map font.glyphIndex codes) |> Set.toList

        atlasGlyphs =
            List.filterMap (atlasGlyph font scale padding) glyphIndices
    in
    case pack atlasGlyphs of
        Nothing ->
            Err "the glyphs don't fit in a 4096 × 4096 atlas; use fewer characters or a smaller glyph size"

        Just packed ->
            let
                base =
                    font.ascender * scale

                placedByGlyph =
                    Dict.fromList (List.map (\p -> ( p.atlasGlyph.glyph, p )) packed.placed)

                glyphFor code =
                    let
                        index =
                            font.glyphIndex code

                        xAdvance =
                            TrueType.advance font index * scale
                    in
                    case Dict.get index placedByGlyph of
                        Just p ->
                            { x = toFloat p.x
                            , y = toFloat p.y
                            , width = toFloat p.atlasGlyph.width
                            , height = toFloat p.atlasGlyph.height
                            , xOffset = p.atlasGlyph.left
                            , yOffset = base - p.atlasGlyph.top
                            , xAdvance = xAdvance
                            }

                        Nothing ->
                            -- nothing to draw, like a space
                            { x = 0, y = 0, width = 0, height = 0, xOffset = 0, yOffset = 0, xAdvance = xAdvance }

                -- the characters of each glyph
                charactersOf =
                    List.foldl
                        (\code -> Dict.update (font.glyphIndex code) (\existing -> Just (code :: Maybe.withDefault [] existing)))
                        Dict.empty
                        codes

                kernings =
                    Dict.foldl
                        (\pair amount acc ->
                            case ( Dict.get (pair // 65536) charactersOf, Dict.get (modBy 65536 pair) charactersOf ) of
                                ( Just lefts, Just rights ) ->
                                    List.foldl
                                        (\left inner ->
                                            List.foldl (\right -> Dict.insert ( left, right ) (toFloat amount * scale)) inner rights
                                        )
                                        acc
                                        lefts

                                _ ->
                                    acc
                        )
                        Dict.empty
                        font.kerningPairs
            in
            Ok
                { placed = packed.placed
                , width = packed.width
                , height = packed.height
                , size = toFloat options.glyphSize
                , lineHeight = (font.ascender - font.descender + font.lineGap) * scale
                , base = base
                , distanceRange = toFloat options.distanceRange
                , glyphs = Dict.fromList (List.map (\code -> ( code, glyphFor code )) codes)
                , kernings = kernings
                }


{-| A glyph's colored edges, in pixels relative to the bottom left corner of
its box, if it has an outline.
-}
atlasGlyph : TrueType.Font -> Float -> Int -> Int -> Maybe AtlasGlyph
atlasGlyph font scale padding glyph =
    let
        outlineContours =
            TrueType.outline font 0 glyph
                |> List.filter (not << List.isEmpty)

        -- clockwise around what's inside, like TrueType outlines should be
        contours =
            if List.sum (List.map signedArea outlineContours) > 0 then
                List.map reverseContour outlineContours

            else
                outlineContours

        points =
            List.concatMap (List.concatMap edgePoints) contours
    in
    case points of
        [] ->
            Nothing

        _ ->
            let
                xs =
                    List.map Tuple.first points

                ys =
                    List.map Tuple.second points

                minX =
                    List.minimum xs |> Maybe.withDefault 0

                maxX =
                    List.maximum xs |> Maybe.withDefault 0

                minY =
                    List.minimum ys |> Maybe.withDefault 0

                maxY =
                    List.maximum ys |> Maybe.withDefault 0

                pad =
                    toFloat padding

                -- font units to pixels relative to the box's bottom left
                toBox ( x, y ) =
                    ( (x - minX) * scale + pad, (y - minY) * scale + pad )
            in
            Just
                { glyph = glyph
                , edges = List.concatMap (\c -> colorContour (List.map (mapEdge toBox) c)) contours
                , width = ceiling ((maxX - minX) * scale) + 2 * padding
                , height = ceiling ((maxY - minY) * scale) + 2 * padding
                , left = minX * scale - pad
                , top = maxY * scale + pad
                }


{-| Twice the area of a contour (through its control points), positive when
it goes counterclockwise.
-}
signedArea : List Edge -> Float
signedArea contour =
    let
        points =
            List.concatMap (\edge -> List.drop 1 (edgePoints edge)) contour
    in
    List.map2 (\( ax, ay ) ( bx, by ) -> ax * by - bx * ay) points (List.drop 1 points ++ List.take 1 points)
        |> List.sum


reverseContour : List Edge -> List Edge
reverseContour contour =
    List.reverse contour
        |> List.map
            (\edge ->
                case edge of
                    Line a b ->
                        Line b a

                    Quadratic a b c ->
                        Quadratic c b a
            )


edgePoints : Edge -> List Point
edgePoints edge =
    case edge of
        Line a b ->
            [ a, b ]

        Quadratic a b c ->
            [ a, b, c ]


mapEdge : (Point -> Point) -> Edge -> Edge
mapEdge f edge =
    case edge of
        Line a b ->
            Line (f a) (f b)

        Quadratic a b c ->
            Quadratic (f a) (f b) (f c)



-- EDGE COLORING


sub : Point -> Point -> Point
sub ( ax, ay ) ( bx, by ) =
    ( ax - bx, ay - by )


normalize : Point -> Point
normalize ( x, y ) =
    let
        length =
            sqrt (x * x + y * y)
    in
    if length == 0 then
        ( 0, 0 )

    else
        ( x / length, y / length )


startDirection : Edge -> Point
startDirection edge =
    case edge of
        Line a b ->
            sub b a

        Quadratic a b c ->
            if a == b then
                sub c a

            else
                sub b a


endDirection : Edge -> Point
endDirection edge =
    case edge of
        Line a b ->
            sub b a

        Quadratic a b c ->
            if b == c then
                sub c a

            else
                sub c b


{-| Whether the outline turns sharply where one edge meets the next (msdfgen's
angle threshold of 3 radians).
-}
isCorner : Point -> Point -> Bool
isCorner incoming outgoing =
    let
        ( ax, ay ) =
            normalize incoming

        ( bx, by ) =
            normalize outgoing
    in
    ax * bx + ay * by <= 0 || abs (ax * by - ay * bx) > sin 3


{-| Split an edge into three.
-}
splitInThree : Edge -> List Edge
splitInThree edge =
    let
        lerp t ( ax, ay ) ( bx, by ) =
            ( ax + t * (bx - ax), ay + t * (by - ay) )
    in
    case edge of
        Line a b ->
            [ Line a (lerp (1 / 3) a b), Line (lerp (1 / 3) a b) (lerp (2 / 3) a b), Line (lerp (2 / 3) a b) b ]

        Quadratic a b c ->
            let
                at t =
                    lerp t (lerp t a b) (lerp t b c)

                -- the control point of the part from t0 to t1
                control t0 t1 =
                    let
                        derivative t =
                            sub (lerp t b c) (lerp t a b)

                        ( px, py ) =
                            at t0

                        ( dx, dy ) =
                            derivative t0

                        h =
                            t1 - t0
                    in
                    ( px + h * dx, py + h * dy )
            in
            [ Quadratic a (control 0 (1 / 3)) (at (1 / 3))
            , Quadratic (at (1 / 3)) (control (1 / 3) (2 / 3)) (at (2 / 3))
            , Quadratic (at (2 / 3)) (control (2 / 3) 1) c
            ]


{-| Color the edges of a contour so that the two edges at every corner share
only one channel: the edges between two corners (a spline) get one of cyan,
magenta and yellow, different from the splines next to it. A contour without
corners is white; one with a single corner is split into three parts (colored
like a teardrop).
-}
colorContour : List Edge -> List ( Edge, Int )
colorContour edges =
    let
        count =
            List.length edges

        previousEdges =
            List.drop (count - 1) edges ++ List.take (count - 1) edges

        corners =
            List.map2 (\previous edge -> isCorner (endDirection previous) (startDirection edge)) previousEdges edges
                |> List.indexedMap Tuple.pair
                |> List.filter Tuple.second
                |> List.map Tuple.first
    in
    case corners of
        [] ->
            List.map (\edge -> ( edge, white )) edges

        [ corner ] ->
            let
                rotated =
                    List.drop corner edges ++ List.take corner edges

                parts =
                    if count < 3 then
                        List.concatMap splitInThree rotated

                    else
                        rotated

                partCount =
                    List.length parts
            in
            List.indexedMap
                (\i edge ->
                    ( edge
                    , case (3 * i) // partCount of
                        0 ->
                            cyan

                        1 ->
                            white

                        _ ->
                            yellow
                    )
                )
                parts

        first :: _ ->
            let
                rotated =
                    List.drop first edges ++ List.take first edges

                cornerSet =
                    Set.fromList (List.map (\c -> modBy count (c - first)) corners)

                splineCount =
                    List.length corners

                colorOf spline =
                    if spline == splineCount - 1 && modBy 3 splineCount == 1 then
                        -- the last spline meets the first one too
                        magenta

                    else
                        case modBy 3 spline of
                            0 ->
                                cyan

                            1 ->
                                yellow

                            _ ->
                                magenta
            in
            List.indexedMap Tuple.pair rotated
                |> List.foldl
                    (\( i, edge ) ( spline, colored ) ->
                        let
                            current =
                                if i > 0 && Set.member i cornerSet then
                                    spline + 1

                                else
                                    spline
                        in
                        ( current, ( edge, colorOf current ) :: colored )
                    )
                    ( 0, [] )
                |> Tuple.second
                |> List.reverse



-- PACKING


{-| Pack glyphs into rows, tallest first, in the narrowest square-ish atlas
(a power of two wide, up to 4096) they fit in.
-}
pack : List AtlasGlyph -> Maybe { placed : List Placed, width : Int, height : Int }
pack atlasGlyphs =
    let
        sorted =
            List.sortBy (\g -> -g.height) atlasGlyphs

        gap =
            1

        tryWidth width =
            let
                step g state =
                    if state.x + g.width + gap > width then
                        { x = gap + g.width + gap
                        , y = state.y + state.rowHeight + gap
                        , rowHeight = g.height
                        , placed = { atlasGlyph = g, x = gap, y = state.y + state.rowHeight + gap } :: state.placed
                        }

                    else
                        { state
                            | x = state.x + g.width + gap
                            , rowHeight = max state.rowHeight g.height
                            , placed = { atlasGlyph = g, x = state.x, y = state.y } :: state.placed
                        }

                final =
                    List.foldl step { x = gap, y = gap, rowHeight = 0, placed = [] } sorted

                height =
                    final.y + final.rowHeight + gap
            in
            if List.any (\g -> g.width + 2 * gap > width) sorted then
                Nothing

            else
                Just { placed = final.placed, width = width, height = max 1 height }

        search width =
            case tryWidth width of
                Just packed ->
                    if packed.height <= width then
                        Just packed

                    else if width >= 4096 then
                        Nothing

                    else
                        search (2 * width)

                Nothing ->
                    if width >= 4096 then
                        Nothing

                    else
                        search (2 * width)
    in
    search 128



-- GPU


f32 : Float -> Encode.Encoder
f32 =
    Encode.float32 Bytes.LE


u32 : Int -> Encode.Encoder
u32 =
    Encode.unsignedInt32 Bytes.LE


{-| `Edge` in the shader.
-}
encodeEdge : ( Edge, Int ) -> Encode.Encoder
encodeEdge ( edge, color ) =
    let
        points ( ax, ay ) ( bx, by ) ( cx, cy ) kind =
            Encode.sequence [ f32 ax, f32 ay, f32 bx, f32 by, f32 cx, f32 cy, u32 color, u32 kind ]
    in
    case edge of
        Line a b ->
            points a b b 0

        Quadratic a b c ->
            points a b c 1


{-| Draw the atlas of a layout on the GPU.
-}
generate : WebGPU.Device -> String -> Layout -> Task WebGPU.Error Types.TextureData
generate device label atlasLayout =
    let
        -- the glyphs' edges, one after the other
        ( reversedGlyphData, reversedEdges, _ ) =
            List.foldl
                (\p ( glyphData, edgeData, first ) ->
                    let
                        count =
                            List.length p.atlasGlyph.edges
                    in
                    ( Encode.sequence
                        [ u32 p.x
                        , u32 p.y
                        , u32 p.atlasGlyph.width
                        , u32 p.atlasGlyph.height
                        , u32 first
                        , u32 count
                        , u32 0
                        , u32 0
                        ]
                        :: glyphData
                    , List.reverse (List.map encodeEdge p.atlasGlyph.edges) ++ edgeData
                    , first + count
                    )
                )
                ( [], [], 0 )
                atlasLayout.placed

        glyphCount =
            List.length atlasLayout.placed

        maxWidth =
            List.foldl (\p -> max p.atlasGlyph.width) 1 atlasLayout.placed

        maxHeight =
            List.foldl (\p -> max p.atlasGlyph.height) 1 atlasLayout.placed

        bytes encoders =
            Encode.encode (Encode.sequence encoders)

        -- (never empty)
        edgeBytes =
            bytes (List.reverse reversedEdges ++ [ encodeEdge ( Line ( 0, 0 ) ( 0, 0 ), 0 ) ])

        glyphBytes =
            bytes (List.reverse reversedGlyphData ++ [ Encode.sequence (List.repeat 8 (u32 0)) ])
    in
    Task.map5
        (\texture sampler pipeline edgeBuffer glyphBuffer ->
            { texture = texture, sampler = sampler, pipeline = pipeline, edgeBuffer = edgeBuffer, glyphBuffer = glyphBuffer }
        )
        (Texture.create device
            { label = label
            , size = { width = atlasLayout.width, height = atlasLayout.height, depthOrArrayLayers = 1 }
            , format = Texture.Rgba8Unorm
            , dimension = Texture.D2
            , mipLevelCount = 1
            , sampleCount = Texture.Samples1
            , usage = [ Texture.TextureBinding, Texture.StorageBinding ]
            , viewFormats = []
            }
        )
        (Sampler.create device
            { label = label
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
        (Shader.create device { label = "elm-3d-scene font atlas", code = source atlasLayout.distanceRange }
            |> Task.andThen
                (\shader ->
                    ComputePipeline.create device
                        { label = "elm-3d-scene font atlas"
                        , layout = PipelineLayout.Auto
                        , compute = { shader = shader, entryPoint = "csFontAtlas", constants = [] }
                        }
                )
        )
        (Buffer.createWithData device { label = label ++ " edges", usage = [ Buffer.Storage ] } edgeBytes)
        (Buffer.createWithData device { label = label ++ " glyphs", usage = [ Buffer.Storage ] } glyphBytes)
        |> Task.andThen
            (\created ->
                BindGroup.create device
                    { label = label
                    , layout = ComputePipeline.bindGroupLayout 0 created.pipeline
                    , entries =
                        [ { binding = 0, resource = BindGroup.bufferRange { buffer = created.edgeBuffer, offset = 0, size = Nothing } }
                        , { binding = 1, resource = BindGroup.bufferRange { buffer = created.glyphBuffer, offset = 0, size = Nothing } }
                        , { binding = 2, resource = BindGroup.textureView (Texture.defaultView created.texture) }
                        ]
                    }
                    |> Task.andThen
                        (\bindGroup ->
                            (if glyphCount == 0 then
                                Task.succeed ()

                             else
                                Command.submit device
                                    [ Command.computePass { label = label, timestampWrites = Nothing }
                                        [ ComputePass.setPipeline created.pipeline
                                        , ComputePass.setBindGroup 0 bindGroup
                                        , ComputePass.dispatch { x = (maxWidth + 7) // 8, y = (maxHeight + 7) // 8, z = glyphCount }
                                        ]
                                    ]
                            )
                                |> Task.andThen
                                    (\_ ->
                                        Task.sequence [ Buffer.destroy created.edgeBuffer, Buffer.destroy created.glyphBuffer ]
                                            |> Task.mapError never
                                            |> Task.map (\_ -> Types.textureData created.texture created.sampler)
                                    )
                        )
            )


{-| The compute shader that draws the atlas, see the module documentation.
-}
source : Float -> String
source distanceRange =
    "const kDistanceRange : f32 = " ++ String.fromInt (round distanceRange) ++ ".0;\n" ++ """
// An edge in pixels relative to its glyph's box (y up): a line from a to b,
// or a quadratic Bézier curve from a to c with control point b
struct Edge {
    ab : vec4f,
    c : vec2f,
    // bits: red 1, green 2, blue 4
    color : u32,
    // 0 for lines, 1 for curves
    kind : u32,
}

struct AtlasGlyph {
    // x, y (top left, in the atlas), width and height
    box : vec4u,
    // first edge and number of edges
    edges : vec4u,
}

@group(0) @binding(0) var<storage, read> edges : array<Edge>;
@group(0) @binding(1) var<storage, read> glyphs : array<AtlasGlyph>;
@group(0) @binding(2) var atlas : texture_storage_2d<rgba8unorm, write>;

fn cross2(a : vec2f, b : vec2f) -> f32 {
    return a.x * b.y - a.y * b.x;
}

fn nonZeroSign(x : f32) -> f32 {
    return select(-1.0, 1.0, x >= 0.0);
}

// How far a point is from an edge: the distance, how parallel the edge is to
// the direction to the point (0 inside the edge, for choosing between edges
// that are equally far, at corners), and the pseudo-distance (signed: positive
// on the left of the edge)
struct EdgeDistance {
    distance : f32,
    parallel : f32,
    pseudo : f32,
}

// The distance from the point at parameter t, with direction, and whether
// it's an end (t at 0 or 1) where the pseudo-distance continues along the
// tangent
fn distanceAt(p : vec2f, q : vec2f, direction : vec2f, t : f32) -> EdgeDistance {
    let toP = p - q;
    let distance = length(toP);
    let unit = normalize(direction);
    let side = nonZeroSign(cross2(direction, toP));
    var result = EdgeDistance(distance, 0.0, side * distance);
    if (distance > 0.0) {
        let along = dot(unit, toP);
        if ((t <= 0.0 && along < 0.0) || (t >= 1.0 && along > 0.0)) {
            result.parallel = abs(along) / distance;
            let perpendicular = cross2(unit, toP);
            if (abs(perpendicular) <= distance) {
                result.pseudo = perpendicular;
            }
        }
    }
    return result;
}

fn lineDistance(p : vec2f, a : vec2f, b : vec2f) -> EdgeDistance {
    let d = b - a;
    let t = clamp(dot(p - a, d) / max(dot(d, d), 1e-12), 0.0, 1.0);
    return distanceAt(p, a + t * d, d, t);
}

// Real roots of a t^2 + b t + c
fn solveQuadratic(a : f32, b : f32, c : f32) -> vec4f {
    // xyz: roots, w: how many
    if (abs(a) < 1e-9) {
        if (abs(b) < 1e-9) {
            return vec4f(0.0);
        }
        return vec4f(-c / b, 0.0, 0.0, 1.0);
    }
    let discriminant = b * b - 4.0 * a * c;
    if (discriminant < 0.0) {
        return vec4f(0.0);
    }
    let root = sqrt(discriminant);
    return vec4f((-b + root) / (2.0 * a), (-b - root) / (2.0 * a), 0.0, 2.0);
}

// Real roots of a t^3 + b t^2 + c t + d (as in msdfgen)
fn solveCubic(a : f32, b : f32, c : f32, d : f32) -> vec4f {
    if (abs(a) < 1e-6 * max(max(abs(b), abs(c)), 1.0)) {
        return solveQuadratic(b, c, d);
    }
    var a1 = b / a;
    let b1 = c / a;
    let c1 = d / a;
    let a2 = a1 * a1;
    var q = (a2 - 3.0 * b1) / 9.0;
    let r = (a1 * (2.0 * a2 - 9.0 * b1) + 27.0 * c1) / 54.0;
    let r2 = r * r;
    let q3 = q * q * q;
    if (r2 < q3) {
        let angle = acos(clamp(r / sqrt(q3), -1.0, 1.0));
        a1 /= 3.0;
        q = -2.0 * sqrt(q);
        let pi2 = 6.283185307179586;
        return vec4f(
            q * cos(angle / 3.0) - a1,
            q * cos((angle + pi2) / 3.0) - a1,
            q * cos((angle - pi2) / 3.0) - a1,
            3.0
        );
    }
    let big = -nonZeroSign(r) * pow(abs(r) + sqrt(r2 - q3), 1.0 / 3.0);
    let small = select(q / big, 0.0, big == 0.0);
    a1 /= 3.0;
    let x0 = big + small - a1;
    let x1 = -0.5 * (big + small) - a1;
    let x2 = 0.5 * sqrt(3.0) * (big - small);
    if (abs(x2) < 1e-6) {
        return vec4f(x0, x1, 0.0, 2.0);
    }
    return vec4f(x0, 0.0, 0.0, 1.0);
}

fn quadraticPoint(a : vec2f, b : vec2f, c : vec2f, t : f32) -> vec2f {
    return mix(mix(a, b, t), mix(b, c, t), t);
}

fn quadraticDirection(a : vec2f, b : vec2f, c : vec2f, t : f32) -> vec2f {
    let d = mix(b - a, c - b, t);
    if (dot(d, d) < 1e-12) {
        return c - a;
    }
    return d;
}

fn better(candidate : EdgeDistance, best : EdgeDistance) -> bool {
    let difference = candidate.distance - best.distance;
    if (abs(difference) > 1e-4) {
        return difference < 0.0;
    }
    return candidate.parallel < best.parallel;
}

fn quadraticDistance(p : vec2f, a : vec2f, b : vec2f, c : vec2f) -> EdgeDistance {
    let qa = a - p;
    let ab = b - a;
    let br = c - b - ab;
    let roots = solveCubic(dot(br, br), 3.0 * dot(ab, br), 2.0 * dot(ab, ab) + dot(qa, br), dot(qa, ab));
    var best = distanceAt(p, a, quadraticDirection(a, b, c, 0.0), 0.0);
    let atEnd = distanceAt(p, c, quadraticDirection(a, b, c, 1.0), 1.0);
    if (better(atEnd, best)) {
        best = atEnd;
    }
    for (var i = 0u; i < u32(roots.w); i++) {
        let t = roots[i];
        if (t > 0.0 && t < 1.0) {
            let inside = distanceAt(p, quadraticPoint(a, b, c, t), quadraticDirection(a, b, c, t), t);
            if (better(inside, best)) {
                best = inside;
            }
        }
    }
    return best;
}

fn edgeDistance(p : vec2f, edge : Edge) -> EdgeDistance {
    if (edge.kind == 0u) {
        return lineDistance(p, edge.ab.xy, edge.ab.zw);
    }
    return quadraticDistance(p, edge.ab.xy, edge.ab.zw, edge.c);
}

// How many times a line crosses the ray from p to the right, upwards
// positive
fn lineWinding(p : vec2f, a : vec2f, b : vec2f) -> i32 {
    if ((a.y <= p.y) == (b.y <= p.y)) {
        return 0;
    }
    let x = a.x + (p.y - a.y) / (b.y - a.y) * (b.x - a.x);
    if (x <= p.x) {
        return 0;
    }
    return select(-1, 1, b.y > a.y);
}

fn edgeWinding(p : vec2f, edge : Edge) -> i32 {
    if (edge.kind == 0u) {
        return lineWinding(p, edge.ab.xy, edge.ab.zw);
    }
    // curves as 8 lines (only the sign of the distance depends on this)
    var winding = 0;
    var previous = edge.ab.xy;
    for (var i = 1u; i <= 8u; i++) {
        let next = quadraticPoint(edge.ab.xy, edge.ab.zw, edge.c, f32(i) / 8.0);
        winding += lineWinding(p, previous, next);
        previous = next;
    }
    return winding;
}

fn median(r : f32, g : f32, b : f32) -> f32 {
    return max(min(r, g), min(max(r, g), b));
}

@compute @workgroup_size(8, 8)
fn csFontAtlas(@builtin(global_invocation_id) id : vec3u) {
    let glyph = glyphs[id.z];
    if (id.x >= glyph.box.z || id.y >= glyph.box.w) {
        return;
    }
    // the texel's center, y up from the bottom of the box
    let p = vec2f(f32(id.x) + 0.5, f32(glyph.box.w - id.y) - 0.5);
    let far = EdgeDistance(1e9, 1.0, -1e9);
    var channels = array<EdgeDistance, 3>(far, far, far);
    var nearest = far;
    var winding = 0;
    for (var i = glyph.edges.x; i < glyph.edges.x + glyph.edges.y; i++) {
        let edge = edges[i];
        let distance = edgeDistance(p, edge);
        if (better(distance, nearest)) {
            nearest = distance;
        }
        for (var k = 0u; k < 3u; k++) {
            if ((edge.color & (1u << k)) != 0u && better(distance, channels[k])) {
                channels[k] = distance;
            }
        }
        winding += edgeWinding(p, edge);
    }
    // inside positive; TrueType outlines go clockwise around what's inside,
    // which is on the right of the edges, so the pseudo-distances are negated
    let inside = winding != 0;
    let trueDistance = select(-nearest.distance, nearest.distance, inside);
    var field = vec3f(-channels[0].pseudo, -channels[1].pseudo, -channels[2].pseudo);
    let m = median(field.x, field.y, field.z);
    if ((m > 0.0) != inside || abs(m) > 1e8) {
        field = vec3f(trueDistance);
    }
    let value = clamp(vec4f(field, trueDistance) / kDistanceRange + 0.5, vec4f(0.0), vec4f(1.0));
    textureStore(atlas, vec2u(glyph.box.x + id.x, glyph.box.y + id.y), value);
}
"""
