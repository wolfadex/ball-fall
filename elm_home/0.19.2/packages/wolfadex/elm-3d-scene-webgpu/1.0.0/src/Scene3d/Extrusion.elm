module Scene3d.Extrusion exposing (Options, glyph)

{-| Solid glyphs from TrueType outlines (for `Scene3d.ExtrudedFont`): the
outline is flattened into polygons, which are extruded backwards from z = 0
with rounded (or, with one segment, chamfered) bevels around the front and
back faces, and the faces themselves are triangulated by ear clipping, with
holes joined to the outline around them first (Eberly, "Triangulation by Ear
Clipping").

Outlines follow TrueType's convention: the filled region is on the right of
each contour, so outer contours go clockwise and holes counterclockwise (y
up). Outlines going the other way are turned around first.

-}

import Array exposing (Array)
import Length exposing (Meters)
import Point3d exposing (Point3d)
import Quantity exposing (Unitless)
import Scene3d.TrueType as TrueType
import TriangularMesh exposing (TriangularMesh)
import Vector3d exposing (Vector3d)


{-| In ems: how deep glyphs are, how wide and deep their bevels are (0 for
none), and how many flat pieces make up a bevel's rounded profile (1 for a
chamfer).
-}
type alias Options =
    { depth : Float
    , bevel : Float
    , bevelSegments : Int
    }


type alias Vertex coordinates =
    { position : Point3d Meters coordinates
    , normal : Vector3d Unitless coordinates
    }


type alias Point =
    { x : Float, y : Float }


{-| The mesh of a glyph, from its outline in font units, `scale` ems per font
unit; `Nothing` for glyphs without an outline (like spaces).
-}
glyph : Options -> Float -> List TrueType.Contour -> Maybe (TriangularMesh (Vertex coordinates))
glyph options scale contours =
    let
        flattened =
            contours
                |> List.map (flattenContour scale)
                |> List.filter (\points -> List.length points >= 3 && abs (signedArea points) > 1.0e-8)

        oriented =
            if List.sum (List.map signedArea flattened) > 0 then
                List.map List.reverse flattened

            else
                flattened

        ( bevel, _ ) =
            ringPairs options
    in
    if List.isEmpty oriented then
        Nothing

    else
        Just (extrude options (List.map (\points -> contourGeometry (simplifyForBevel bevel points)) oriented))



-- FLATTENING


flattenContour : Float -> TrueType.Contour -> List Point
flattenContour scale contour =
    List.concatMap (flattenEdge scale) contour
        |> removeDuplicates
        |> removeCollinear


{-| An edge's points, leaving out its end (the start of the next edge).
Curves get a point for every 10° or so that they turn.
-}
flattenEdge : Float -> TrueType.Edge -> List Point
flattenEdge scale edge =
    case edge of
        TrueType.Line ( x0, y0 ) _ ->
            [ Point (scale * x0) (scale * y0) ]

        TrueType.Quadratic ( x0, y0 ) ( cx, cy ) ( x1, y1 ) ->
            let
                turn =
                    angleBetween (Point (cx - x0) (cy - y0)) (Point (x1 - cx) (y1 - cy))

                count =
                    clamp 1 16 (ceiling (turn / degrees 10))

                pointAt k =
                    let
                        t =
                            toFloat k / toFloat count

                        u =
                            1 - t
                    in
                    Point
                        (scale * (u * u * x0 + 2 * u * t * cx + t * t * x1))
                        (scale * (u * u * y0 + 2 * u * t * cy + t * t * y1))
            in
            List.map pointAt (List.range 0 (count - 1))


angleBetween : Point -> Point -> Float
angleBetween a b =
    if (a.x == 0 && a.y == 0) || (b.x == 0 && b.y == 0) then
        0

    else
        abs (atan2 (a.x * b.y - a.y * b.x) (a.x * b.x + a.y * b.y))


removeDuplicates : List Point -> List Point
removeDuplicates points =
    let
        close p q =
            abs (p.x - q.x) < 1.0e-6 && abs (p.y - q.y) < 1.0e-6

        kept =
            List.foldl
                (\point accumulated ->
                    case accumulated of
                        previous :: _ ->
                            if close point previous then
                                accumulated

                            else
                                point :: accumulated

                        [] ->
                            [ point ]
                )
                []
                points
    in
    case ( kept, List.reverse kept ) of
        ( last :: rest, first :: _ ) ->
            if close last first then
                List.reverse rest

            else
                List.reverse kept

        _ ->
            []


{-| Leave out points in the middle of straight lines (and spikes back along
the same line), which ear clipping can't use as corners of triangles.
-}
removeCollinear : List Point -> List Point
removeCollinear points =
    let
        array =
            Array.fromList points

        count =
            Array.length array
    in
    List.range 0 (count - 1)
        |> List.filterMap
            (\i ->
                let
                    previous =
                        at array (i - 1)

                    current =
                        at array i

                    next =
                        at array (i + 1)

                    cross =
                        (current.x - previous.x) * (next.y - current.y) - (current.y - previous.y) * (next.x - current.x)
                in
                if abs cross > 1.0e-12 then
                    Just current

                else
                    Nothing
            )


{-| Positive for counterclockwise polygons (y up).
-}
signedArea : List Point -> Float
signedArea points =
    case points of
        first :: _ ->
            let
                step point ( previous, sum ) =
                    ( point, sum + previous.x * point.y - point.x * previous.y )

                ( last, total ) =
                    List.foldl step ( first, 0 ) (List.drop 1 points)
            in
            0.5 * (total + last.x * first.y - first.x * last.y)

        [] ->
            0


at : Array Point -> Int -> Point
at array i =
    Array.get (modBy (Array.length array) i) array
        |> Maybe.withDefault (Point 0 0)



-- CONTOURS


{-| Sharpen corners where the outline shrunk by the bevel would fold over
itself: around rounded corners smaller than the bevel, the shrunk edges get
shorter until they turn around. Both ends of such an edge are replaced by
where the edges on either side of it meet (the sharp corner that the rounded
one stands for, which changes the outline by less than the bevel), until none
are left; sharp corners shrink cleanly.
-}
simplifyForBevel : Float -> List Point -> List Point
simplifyForBevel bevel points =
    if bevel <= 0 then
        points

    else
        simplifyStep bevel 0 points


simplifyStep : Float -> Int -> List Point -> List Point
simplifyStep bevel iteration points =
    let
        contour =
            contourGeometry points

        count =
            Array.length contour.points

        point i =
            at contour.points i

        shrunk i =
            let
                inset =
                    at contour.insets i
            in
            Point ((point i).x + bevel * inset.x) ((point i).y + bevel * inset.y)

        folds i =
            let
                d =
                    sub (point (i + 1)) (point i)

                e =
                    sub (shrunk (i + 1)) (shrunk i)
            in
            d.x * e.x + d.y * e.y < 0.05 * (d.x * d.x + d.y * d.y)

        -- folding edges, by their first point, no two sharing a point
        folding =
            List.foldl
                (\i ( chosen, previousChosen ) ->
                    if not previousChosen && folds i && not (i == count - 1 && List.member 0 chosen) then
                        ( i :: chosen, True )

                    else
                        ( chosen, False )
                )
                ( [], False )
                (List.range 0 (count - 1))
                |> Tuple.first

        -- where the edges before and after edge i meet
        corner i =
            let
                a =
                    point (i - 1)

                b =
                    point i

                c =
                    point (i + 1)

                d =
                    point (i + 2)

                u =
                    sub b a

                v =
                    sub d c

                denominator =
                    u.x * v.y - u.y * v.x

                middle =
                    Point (0.5 * (b.x + c.x)) (0.5 * (b.y + c.y))
            in
            if abs denominator < 1.0e-12 then
                middle

            else
                let
                    t =
                        ((c.x - a.x) * v.y - (c.y - a.y) * v.x) / denominator

                    meet =
                        Point (a.x + t * u.x) (a.y + t * u.y)
                in
                if length (sub meet middle) > 4 * bevel then
                    middle

                else
                    meet

        replaced =
            List.range 0 (count - 1)
                |> List.filterMap
                    (\i ->
                        if List.member i folding then
                            Just (corner i)

                        else if List.member (modBy count (i - 1)) folding then
                            Nothing

                        else
                            Just (point i)
                    )
    in
    if List.isEmpty folding || List.length replaced < 3 || iteration > 100 then
        points

    else
        simplifyStep bevel (iteration + 1) replaced


type alias ContourGeometry =
    { points : Array Point

    -- which way each point moves when the outline is shrunk by one em, into
    -- the filled region (along the bisector of the corner, further at
    -- sharper corners)
    , insets : Array Point

    -- the outward normal of each edge (from each point to the next)
    , edgeNormals : Array Point

    -- the outward normal at each point, between those of its edges
    , pointNormals : Array Point

    -- whether a point is a corner (where shading isn't smooth)
    , corners : Array Bool
    , area : Float
    }


contourGeometry : List Point -> ContourGeometry
contourGeometry pointList =
    let
        points =
            Array.fromList pointList

        count =
            Array.length points

        direction i =
            normalize (sub (at points (i + 1)) (at points i))

        -- the filled region is on the right
        rightOf d =
            Point d.y -d.x

        perPoint i =
            let
                incoming =
                    direction (i - 1)

                outgoing =
                    direction i

                a =
                    rightOf incoming

                b =
                    rightOf outgoing

                sum =
                    Point (a.x + b.x) (a.y + b.y)

                ( bisector, miter ) =
                    if length sum < 1.0e-6 then
                        ( a, 1 )

                    else
                        let
                            m =
                                normalize sum
                        in
                        ( m, 1 / max 0.4 (m.x * a.x + m.y * a.y) )
            in
            { inset = Point (miter * bisector.x) (miter * bisector.y)
            , normal = Point -bisector.x -bisector.y
            , corner = incoming.x * outgoing.x + incoming.y * outgoing.y < cos (degrees 30)
            }

        computed =
            Array.initialize count perPoint
    in
    { points = points
    , insets = Array.map .inset computed
    , edgeNormals = Array.initialize count (\i -> rightOf (direction i) |> (\r -> Point -r.x -r.y))
    , pointNormals = Array.map .normal computed
    , corners = Array.map .corner computed
    , area = signedArea pointList
    }


sub : Point -> Point -> Point
sub a b =
    Point (a.x - b.x) (a.y - b.y)


length : Point -> Float
length p =
    sqrt (p.x * p.x + p.y * p.y)


normalize : Point -> Point
normalize p =
    let
        l =
            length p
    in
    if l == 0 then
        Point 0 0

    else
        Point (p.x / l) (p.y / l)



-- EXTRUDING


{-| A ring of vertices around a contour: how far it's shrunk (in ems), at
what depth, and its normal as a mix of the outward normal (`c`) and the Z
axis (`s`).
-}
type alias Ring =
    { offset : Float, z : Float, c : Float, s : Float }


{-| Pairs of rings to join with triangles, from the back to the front.
-}
ringPairs : Options -> ( Float, List ( Ring, Ring ) )
ringPairs options =
    let
        depth =
            max 1.0e-4 options.depth

        bevel =
            clamp 0 (depth / 2) options.bevel

        segments =
            options.bevelSegments

        wallRing z =
            { offset = 0, z = z, c = 1, s = 0 }
    in
    if bevel <= 0 || segments < 1 then
        ( 0, [ ( wallRing -depth, wallRing 0 ) ] )

    else
        let
            angle k =
                toFloat k / toFloat segments * (pi / 2)

            frontRing k =
                { offset = bevel * (1 - cos (angle k)), z = -bevel + bevel * sin (angle k), c = cos (angle k), s = sin (angle k) }

            backRing k =
                { offset = bevel * (1 - cos (angle k)), z = -(depth - bevel) - bevel * sin (angle k), c = cos (angle k), s = -(sin (angle k)) }

            pairs rings =
                List.map2 Tuple.pair rings (List.drop 1 rings)
                    |> List.map flatChamfer

            -- a chamfer is flat, with the normal halfway between
            flatChamfer ( r0, r1 ) =
                if segments == 1 then
                    let
                        s =
                            if r0.s + r1.s >= 0 then
                                sqrt 0.5

                            else
                                -(sqrt 0.5)
                    in
                    ( { r0 | c = sqrt 0.5, s = s }, { r1 | c = sqrt 0.5, s = s } )

                else
                    ( r0, r1 )

            wall =
                if depth - 2 * bevel > 1.0e-6 then
                    [ ( wallRing -(depth - bevel), wallRing -bevel ) ]

                else
                    []
        in
        ( bevel
        , pairs (List.map backRing (List.reverse (List.range 0 segments)))
            ++ wall
            ++ pairs (List.map frontRing (List.range 0 segments))
        )


type alias Built coordinates =
    { vertices : List (Vertex coordinates)
    , faces : List ( Int, Int, Int )
    , count : Int
    }


extrude : Options -> List ContourGeometry -> TriangularMesh (Vertex coordinates)
extrude options contours =
    let
        depth =
            max 1.0e-4 options.depth

        ( capOffset, pairs ) =
            ringPairs options

        -- the front and back faces: the outline shrunk by the bevel
        capPoints =
            List.map
                (\contour ->
                    Array.toList
                        (Array.indexedMap
                            (\i point ->
                                let
                                    inset =
                                        at contour.insets i
                                in
                                Point (point.x + capOffset * inset.x) (point.y + capOffset * inset.y)
                            )
                            contour.points
                        )
                )
                contours

        capCount =
            List.sum (List.map List.length capPoints)

        frontCap =
            List.concatMap (List.map (\p -> { position = Point3d.meters p.x p.y 0, normal = Vector3d.unitless 0 0 1 })) capPoints

        backCap =
            List.concatMap (List.map (\p -> { position = Point3d.meters p.x p.y -depth, normal = Vector3d.unitless 0 0 -1 })) capPoints

        capTriangles =
            triangulateCaps (List.map2 Tuple.pair contours capPoints)

        capFaces =
            List.map identity capTriangles
                ++ List.map (\( a, b, c ) -> ( a + capCount, c + capCount, b + capCount )) capTriangles

        walls =
            List.foldl (addWalls pairs)
                { vertices = [], faces = [], count = 2 * capCount }
                contours
    in
    TriangularMesh.indexed
        (Array.fromList (frontCap ++ backCap ++ List.reverse walls.vertices))
        (capFaces ++ walls.faces)


{-| The sides of a contour: a strip of quads for each pair of rings, with
vertices of their own for each edge (so that corners are sharp).
-}
addWalls : List ( Ring, Ring ) -> ContourGeometry -> Built coordinates -> Built coordinates
addWalls pairs contour built =
    let
        count =
            Array.length contour.points

        vertexAt edge k ring =
            let
                point =
                    at contour.points k

                inset =
                    at contour.insets k

                outward =
                    if Array.get (modBy count k) contour.corners |> Maybe.withDefault False then
                        at contour.edgeNormals edge

                    else
                        at contour.pointNormals k
            in
            { position = Point3d.meters (point.x + ring.offset * inset.x) (point.y + ring.offset * inset.y) ring.z
            , normal = Vector3d.unitless (ring.c * outward.x) (ring.c * outward.y) ring.s
            }

        addQuad edge ( r0, r1 ) current =
            let
                base =
                    current.count

                -- a and b along the edge on the back ring, d and c in front
                -- of them; outward faces wind counterclockwise
                a =
                    base

                b =
                    base + 1

                c =
                    base + 2

                d =
                    base + 3
            in
            -- (the list is reversed at the end, so cons them in reverse)
            { vertices =
                vertexAt edge edge r1
                    :: vertexAt edge (edge + 1) r1
                    :: vertexAt edge (edge + 1) r0
                    :: vertexAt edge edge r0
                    :: current.vertices
            , faces = ( a, d, c ) :: ( a, c, b ) :: current.faces
            , count = base + 4
            }
    in
    List.foldl
        (\edge current -> List.foldl (addQuad edge) current pairs)
        built
        (List.range 0 (count - 1))



-- TRIANGULATION


type alias V =
    { x : Float, y : Float, id : Int }


{-| Triangles (counterclockwise seen from +Z) filling the front face, by
index into the front face's vertices.
-}
triangulateCaps : List ( ContourGeometry, List Point ) -> List ( Int, Int, Int )
triangulateCaps contours =
    let
        withIds =
            List.foldl
                (\( contour, points ) ( accumulated, nextId ) ->
                    ( { contour = contour
                      , polygon = List.indexedMap (\i p -> { x = p.x, y = p.y, id = nextId + i }) points
                      }
                        :: accumulated
                    , nextId + List.length points
                    )
                )
                ( [], 0 )
                contours
                |> Tuple.first
                |> List.reverse

        outers =
            List.filter (\c -> c.contour.area < 0) withIds

        holes =
            List.filter (\c -> c.contour.area > 0) withIds

        -- the smallest outer contour around a hole
        owner hole =
            let
                probe =
                    at hole.contour.points 0
            in
            outers
                |> List.indexedMap Tuple.pair
                |> List.filter (\( _, outer ) -> contains outer.contour.points probe)
                |> List.sortBy (\( _, outer ) -> abs outer.contour.area)
                |> List.head
                |> Maybe.map Tuple.first
    in
    outers
        |> List.indexedMap
            (\index outer ->
                let
                    ownHoles =
                        List.filter (\hole -> owner hole == Just index) holes
                            |> List.map (\hole -> Array.fromList (List.reverse hole.polygon))
                            |> List.sortBy (\hole -> -(maxX hole))

                    merged =
                        List.foldl bridgeHole (Array.fromList (List.reverse outer.polygon)) ownHoles
                in
                earClip merged 0 0 []
            )
        |> List.concat


maxX : Array V -> Float
maxX polygon =
    Array.foldl (\v m -> max v.x m) (-1 / 0) polygon


{-| Whether a point is inside a polygon (even-odd rule).
-}
contains : Array Point -> Point -> Bool
contains polygon p =
    let
        count =
            Array.length polygon
    in
    List.foldl
        (\i inside ->
            let
                a =
                    at polygon i

                b =
                    at polygon (i + 1)
            in
            if (a.y > p.y) /= (b.y > p.y) && p.x < a.x + (p.y - a.y) * (b.x - a.x) / (b.y - a.y) then
                not inside

            else
                inside
        )
        False
        (List.range 0 (count - 1))


orient : V -> V -> V -> Float
orient a b c =
    (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)


vAt : Array V -> Int -> V
vAt array i =
    Array.get (modBy (Array.length array) i) array
        |> Maybe.withDefault { x = 0, y = 0, id = 0 }


{-| Join a hole (clockwise) to the polygon around it (counterclockwise), by
two edges between the hole's rightmost point and a point of the polygon it
can see, so that the two make a single polygon.
-}
bridgeHole : Array V -> Array V -> Array V
bridgeHole hole polygon =
    let
        holeCount =
            Array.length hole

        count =
            Array.length polygon

        ( mIndex, m ) =
            Array.foldl
                (\v ( ( bestIndex, best ), i ) ->
                    if v.x > best.x then
                        ( ( i, v ), i + 1 )

                    else
                        ( ( bestIndex, best ), i + 1 )
                )
                ( ( 0, vAt hole 0 ), 0 )
                hole
                |> Tuple.first

        -- the nearest edge hit by a ray from m along +X
        hit =
            List.foldl
                (\j best ->
                    let
                        a =
                            vAt polygon j

                        b =
                            vAt polygon (j + 1)
                    in
                    if (a.y <= m.y && m.y < b.y) || (b.y <= m.y && m.y < a.y) then
                        let
                            ix =
                                a.x + (m.y - a.y) * (b.x - a.x) / (b.y - a.y)
                        in
                        case best of
                            Just ( bestX, _ ) ->
                                if ix >= m.x && ix < bestX then
                                    Just ( ix, j )

                                else
                                    best

                            Nothing ->
                                if ix >= m.x then
                                    Just ( ix, j )

                                else
                                    best

                    else
                        best
                )
                Nothing
                (List.range 0 (count - 1))
    in
    case hit of
        Nothing ->
            polygon

        Just ( ix, j ) ->
            let
                pIndex =
                    if (vAt polygon j).x > (vAt polygon (j + 1)).x then
                        j

                    else
                        modBy count (j + 1)

                p =
                    vAt polygon pIndex

                i =
                    { x = ix, y = m.y, id = -1 }

                strictlyInside r =
                    let
                        d1 =
                            orient m i r

                        d2 =
                            orient i p r

                        d3 =
                            orient p m r
                    in
                    (d1 > 0 && d2 > 0 && d3 > 0) || (d1 < 0 && d2 < 0 && d3 < 0)

                reflex k =
                    orient (vAt polygon (k - 1)) (vAt polygon k) (vAt polygon (k + 1)) <= 0

                -- reflex points inside the triangle block the view of p;
                -- then the one at the smallest angle from the ray is visible
                visible =
                    List.range 0 (count - 1)
                        |> List.filter (\k -> k /= pIndex && reflex k && strictlyInside (vAt polygon k))
                        |> List.map
                            (\k ->
                                let
                                    r =
                                        vAt polygon k
                                in
                                ( k, ( atan2 (abs (r.y - m.y)) (r.x - m.x), r.x - m.x ) )
                            )
                        |> List.sortBy Tuple.second
                        |> List.head
                        |> Maybe.map Tuple.first
                        |> Maybe.withDefault pIndex

                rotatedHole =
                    Array.append (Array.slice mIndex holeCount hole) (Array.slice 0 mIndex hole)
            in
            Array.slice 0 (visible + 1) polygon
                |> (\start -> Array.append start rotatedHole)
                |> Array.push m
                |> Array.push (vAt polygon visible)
                |> (\start -> Array.append start (Array.slice (visible + 1) count polygon))


{-| Cut off ears (triangles of three consecutive points, convex and with no
other point inside) until three points are left. A polygon with no ear left
(which only happens with degenerate outlines) loses a point without a
triangle.
-}
earClip : Array V -> Int -> Int -> List ( Int, Int, Int ) -> List ( Int, Int, Int )
earClip polygon i attempts accumulated =
    let
        count =
            Array.length polygon
    in
    if count < 3 then
        accumulated

    else
        let
            a =
                vAt polygon (i - 1)

            b =
                vAt polygon i

            c =
                vAt polygon (i + 1)

            area =
                orient a b c

            minX =
                min a.x (min b.x c.x)

            maxX_ =
                max a.x (max b.x c.x)

            minY =
                min a.y (min b.y c.y)

            maxY =
                max a.y (max b.y c.y)

            blocked =
                Array.foldl
                    (\v found ->
                        found
                            || (v.x
                                    >= minX
                                    && v.x
                                    <= maxX_
                                    && v.y
                                    >= minY
                                    && v.y
                                    <= maxY
                                    && not ((v.x == a.x && v.y == a.y) || (v.x == b.x && v.y == b.y) || (v.x == c.x && v.y == c.y))
                                    && orient a b v
                                    >= 0
                                    && orient b c v
                                    >= 0
                                    && orient c a v
                                    >= 0
                               )
                    )
                    False
                    polygon

            isEar =
                area > 1.0e-14 && not blocked
        in
        if count == 3 then
            if area > 0 then
                ( a.id, b.id, c.id ) :: accumulated

            else
                accumulated

        else if isEar || attempts > count then
            earClip
                (Array.append (Array.slice 0 (modBy count i) polygon) (Array.slice (modBy count i + 1) count polygon))
                (modBy (count - 1) (modBy count i - 1))
                0
                (if isEar then
                    ( a.id, b.id, c.id ) :: accumulated

                 else
                    accumulated
                )

        else
            earClip polygon (modBy count (i + 1)) (attempts + 1) accumulated
