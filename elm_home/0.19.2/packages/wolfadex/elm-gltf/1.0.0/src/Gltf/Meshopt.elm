module Gltf.Meshopt exposing (Filter(..), Mode(..), decode)

{-| Decoding buffer views compressed with `EXT_meshopt_compression` or
`KHR_meshopt_compression` (the [meshoptimizer](https://github.com/zeux/meshoptimizer)
codecs): vertex attributes (versions 0 and 1 of the vertex codec, with the
octahedral, quaternion, exponential and color filters), triangle indices and
index sequences. A straight port of meshoptimizer's scalar decoders.
-}

import Array exposing (Array)
import Bitwise exposing (and, or, shiftLeftBy, shiftRightBy, shiftRightZfBy)
import Bytes exposing (Bytes)
import Bytes.Decode as BD
import Bytes.Encode as BE


type Mode
    = Attributes
    | Triangles
    | Indices


type Filter
    = NoFilter
    | Octahedral
    | Quaternion
    | Exponential
    | ColorFilter


{-| Decode `count` elements of `byteStride` bytes each.
-}
decode : { mode : Mode, filter : Filter, count : Int, byteStride : Int } -> Bytes -> Result String Bytes
decode { mode, filter, count, byteStride } compressed =
    let
        data =
            toByteArray compressed
    in
    case mode of
        Attributes ->
            decodeVertexBuffer count byteStride data
                |> Result.map (applyFilter filter count byteStride >> BE.sequence >> BE.encode)

        Triangles ->
            decodeIndexBuffer count data
                |> Result.map (encodeIndices byteStride)

        Indices ->
            decodeIndexSequence count data
                |> Result.map (encodeIndices byteStride)


toByteArray : Bytes -> Array Int
toByteArray bytes =
    let
        width =
            Bytes.width bytes

        step ( remaining, acc ) =
            if remaining == 0 then
                BD.succeed (BD.Done acc)

            else
                BD.map (\byte -> BD.Loop ( remaining - 1, Array.push byte acc )) BD.unsignedInt8
    in
    BD.decode (BD.loop ( width, Array.empty ) step) bytes
        |> Maybe.withDefault Array.empty


byteAt : Array Int -> Int -> Int
byteAt data index =
    Maybe.withDefault 0 (Array.get index data)


encodeIndices : Int -> List Int -> Bytes
encodeIndices byteStride indices =
    BE.encode
        (BE.sequence
            (List.map
                (\index ->
                    if byteStride == 2 then
                        BE.unsignedInt16 Bytes.LE (and 0xFFFF index)

                    else
                        BE.unsignedInt32 Bytes.LE (shiftRightZfBy 0 index)
                )
                indices
            )
        )



-- VERTEX CODEC


vertexBlockSize : Int -> Int
vertexBlockSize stride =
    min 256 (and (8192 // stride) (Bitwise.complement 15))


decodeVertexBuffer : Int -> Int -> Array Int -> Result String (Array Int)
decodeVertexBuffer count stride data =
    let
        header =
            byteAt data 0

        version =
            and header 15

        length =
            Array.length data

        tailSize =
            if version == 0 then
                stride

            else
                stride + stride // 4

        tailSizePadded =
            max tailSize
                (if version == 0 then
                    32

                 else
                    24
                )

        tailStart =
            length - tailSize

        lastVertex =
            Array.slice tailStart (tailStart + stride) data

        channels =
            Array.slice (tailStart + stride) length data

        blockSize =
            vertexBlockSize stride

        loop offset position last blocks =
            if offset >= count then
                if length - position == tailSizePadded then
                    Ok (List.foldl (\block acc -> Array.append acc block) Array.empty (List.reverse blocks))

                else
                    Err "meshopt vertex data has the wrong length"

            else
                let
                    size =
                        min blockSize (count - offset)
                in
                case decodeVertexBlock data position size stride last channels version of
                    Just ( block, nextPosition ) ->
                        loop (offset + size)
                            nextPosition
                            (Array.slice ((size - 1) * stride) (size * stride) block)
                            (block :: blocks)

                    Nothing ->
                        Err "invalid meshopt vertex data"
    in
    if and header 0xF0 /= 0xA0 || version > 1 then
        Err "unsupported meshopt vertex codec version"

    else if stride <= 0 || modBy 4 stride /= 0 || stride > 256 then
        Err "invalid meshopt byte stride"

    else if length - 1 < tailSizePadded then
        Err "meshopt vertex data is too short"

    else
        loop 0 1 lastVertex []


{-| Decode a block of `count` vertices: the bytes of each vertex, one after
another, and where the next block starts.
-}
decodeVertexBlock : Array Int -> Int -> Int -> Int -> Array Int -> Array Int -> Int -> Maybe ( Array Int, Int )
decodeVertexBlock data start count stride lastVertex channels version =
    let
        aligned =
            and (count + 15) (Bitwise.complement 15)

        controlSize =
            if version == 0 then
                0

            else
                stride // 4

        -- each group of four bytes of the vertices: the four bytes of each
        -- vertex in order
        decodeChannel k ( position, decodedChannels ) =
            let
                controlByte =
                    if version == 0 then
                        0

                    else
                        byteAt data (start + k // 4)

                decodeLane j ( lanePosition, decodedLanes ) =
                    let
                        control =
                            and (shiftRightBy (j * 2) controlByte) 3
                    in
                    case control of
                        3 ->
                            ( lanePosition + count, Array.slice lanePosition (lanePosition + count) data :: decodedLanes )

                        2 ->
                            ( lanePosition, Array.repeat count 0 :: decodedLanes )

                        _ ->
                            let
                                bits =
                                    if version == 0 then
                                        [ 0, 2, 4, 8 ]

                                    else if control == 0 then
                                        [ 0, 1, 2, 4 ]

                                    else
                                        [ 1, 2, 4, 8 ]

                                ( values, next ) =
                                    decodeBytes data lanePosition aligned (Array.fromList bits)
                            in
                            ( next, Array.slice 0 count values :: decodedLanes )

                ( afterLanes, reversedLanes ) =
                    List.foldl decodeLane ( position, [] ) [ 0, 1, 2, 3 ]

                lanes =
                    Array.fromList (List.reverse reversedLanes)

                channel =
                    if version == 0 then
                        0

                    else
                        byteAt channels (k // 4)

                lane j =
                    Maybe.withDefault Array.empty (Array.get j lanes)

                last j =
                    byteAt lastVertex (k + j)

                decoded =
                    case and channel 3 of
                        0 ->
                            Just (List.map (\j -> byteDeltas (lane j) (last j)) [ 0, 1, 2, 3 ])

                        1 ->
                            let
                                halves =
                                    List.map
                                        (\h ->
                                            shortDeltas (lane (2 * h)) (lane (2 * h + 1)) (or (last (2 * h)) (shiftLeftBy 8 (last (2 * h + 1))))
                                        )
                                        [ 0, 1 ]
                            in
                            Just
                                (List.concatMap
                                    (\values -> [ Array.map (and 255) values, Array.map (shiftRightBy 8) values ])
                                    halves
                                )

                        2 ->
                            let
                                rotation =
                                    and (32 - shiftRightBy 4 channel) 31

                                previous =
                                    or (or (last 0) (shiftLeftBy 8 (last 1))) (or (shiftLeftBy 16 (last 2)) (shiftLeftBy 24 (last 3)))

                                values =
                                    xorDeltas (lane 0) (lane 1) (lane 2) (lane 3) rotation previous
                            in
                            Just
                                [ Array.map (and 255) values
                                , Array.map (\v -> and 255 (shiftRightZfBy 8 v)) values
                                , Array.map (\v -> and 255 (shiftRightZfBy 16 v)) values
                                , Array.map (\v -> and 255 (shiftRightZfBy 24 v)) values
                                ]

                        _ ->
                            Nothing
            in
            case ( decoded, decodedChannels ) of
                ( Just byteLanes, Just soFar ) ->
                    ( afterLanes, Just (soFar ++ byteLanes) )

                _ ->
                    ( afterLanes, Nothing )

        ( end, maybeByteLanes ) =
            List.foldl decodeChannel ( start + controlSize, Just [] ) (List.range 0 (stride // 4 - 1) |> List.map ((*) 4))
    in
    maybeByteLanes
        |> Maybe.andThen
            (\byteLanes ->
                if end > Array.length data then
                    Nothing

                else
                    let
                        laneArray =
                            Array.fromList byteLanes
                    in
                    Just
                        ( Array.initialize (count * stride)
                            (\index ->
                                Maybe.withDefault 0 (Array.get (index // stride) (Maybe.withDefault Array.empty (Array.get (modBy stride index) laneArray)))
                            )
                        , end
                        )
            )


unzigzag8 : Int -> Int
unzigzag8 v =
    if and v 1 == 1 then
        and 255 (Bitwise.complement (shiftRightBy 1 v))

    else
        shiftRightBy 1 v


unzigzag16 : Int -> Int
unzigzag16 v =
    if and v 1 == 1 then
        and 0xFFFF (Bitwise.complement (shiftRightBy 1 v))

    else
        shiftRightBy 1 v


accumulate : (Int -> Int -> Int) -> Int -> Array Int -> Array Int
accumulate step initial values =
    Array.foldl
        (\value ( previous, acc ) ->
            let
                next =
                    step value previous
            in
            ( next, Array.push next acc )
        )
        ( initial, Array.empty )
        values
        |> Tuple.second


byteDeltas : Array Int -> Int -> Array Int
byteDeltas values initial =
    accumulate (\v p -> and 255 (unzigzag8 v + p)) initial values


shortDeltas : Array Int -> Array Int -> Int -> Array Int
shortDeltas low high initial =
    accumulate (\v p -> and 0xFFFF (unzigzag16 v + p))
        initial
        (Array.indexedMap (\i l -> or l (shiftLeftBy 8 (Maybe.withDefault 0 (Array.get i high)))) low)


xorDeltas : Array Int -> Array Int -> Array Int -> Array Int -> Int -> Int -> Array Int
xorDeltas b0 b1 b2 b3 rotation initial =
    let
        rotate v =
            if rotation == 0 then
                v

            else
                or (shiftLeftBy rotation v) (shiftRightZfBy (32 - rotation) v)

        get lane i =
            Maybe.withDefault 0 (Array.get i lane)

        words =
            Array.indexedMap
                (\i v0 -> or (or v0 (shiftLeftBy 8 (get b1 i))) (or (shiftLeftBy 16 (get b2 i)) (shiftLeftBy 24 (get b3 i))))
                b0
    in
    accumulate (\v p -> Bitwise.xor (rotate v) p) initial words


{-| Decode one byte of each of `size` vertices (a multiple of 16), using the
bit lengths in `bits` for the four kinds of group.
-}
decodeBytes : Array Int -> Int -> Int -> Array Int -> ( Array Int, Int )
decodeBytes data start size bits =
    let
        groups =
            size // 16

        headerSize =
            (groups + 3) // 4

        step group ( position, acc ) =
            let
                headerByte =
                    byteAt data (start + group // 4)

                kind =
                    and (shiftRightBy (modBy 4 group * 2) headerByte) 3

                ( values, next ) =
                    decodeBytesGroup data position (Maybe.withDefault 0 (Array.get kind bits))
            in
            ( next, Array.append acc values )

        ( end, result ) =
            List.foldl step ( start + headerSize, Array.empty ) (List.range 0 (groups - 1))
    in
    ( result, end )


{-| Decode a group of 16 bytes stored with the given number of bits each (all
ones meaning that the byte follows in full).
-}
decodeBytesGroup : Array Int -> Int -> Int -> ( Array Int, Int )
decodeBytesGroup data position bits =
    case bits of
        0 ->
            ( Array.repeat 16 0, position )

        8 ->
            ( Array.slice position (position + 16) data, position + 16 )

        _ ->
            let
                packedSize =
                    2 * bits

                sentinel =
                    shiftLeftBy bits 1 - 1

                perByte =
                    8 // bits

                -- the encoded value of each of the 16 bytes
                encoded i =
                    let
                        byte =
                            byteAt data (position + i // perByte)

                        indexInByte =
                            modBy perByte i
                    in
                    if bits == 1 then
                        -- least significant bit first
                        and (shiftRightBy indexInByte byte) 1

                    else
                        -- most significant bits first
                        and (shiftRightBy (8 - bits * (indexInByte + 1)) byte) sentinel

                step i ( extra, acc ) =
                    let
                        value =
                            encoded i
                    in
                    if value == sentinel then
                        ( extra + 1, Array.push (byteAt data extra) acc )

                    else
                        ( extra, Array.push value acc )

                ( end, values ) =
                    List.foldl step ( position + packedSize, Array.empty ) (List.range 0 15)
            in
            ( values, end )



-- FILTERS


applyFilter : Filter -> Int -> Int -> Array Int -> List BE.Encoder
applyFilter filter count stride bytes =
    let
        byte i =
            byteAt bytes i

        int8 i =
            let
                b =
                    byte i
            in
            if b >= 128 then
                b - 256

            else
                b

        uint16 i =
            or (byte i) (shiftLeftBy 8 (byte (i + 1)))

        int16 i =
            let
                v =
                    uint16 i
            in
            if v >= 32768 then
                v - 65536

            else
                v

        uint32 i =
            or (uint16 i) (shiftLeftBy 16 (uint16 (i + 2)))

        rounded x =
            if x >= 0 then
                truncate (x + 0.5)

            else
                truncate (x - 0.5)

        elements =
            List.range 0 (count - 1)

        plain =
            List.map BE.unsignedInt8 (Array.toList bytes)
    in
    case filter of
        NoFilter ->
            plain

        Octahedral ->
            let
                ( read, write ) =
                    if stride == 4 then
                        ( int8, BE.signedInt8 )

                    else
                        ( int16, BE.signedInt16 Bytes.LE )

                ( size, maxValue ) =
                    if stride == 4 then
                        ( 1, 127 )

                    else
                        ( 2, 32767 )
            in
            elements
                |> List.concatMap
                    (\i ->
                        let
                            base =
                                i * stride

                            x0 =
                                toFloat (read base)

                            y0 =
                                toFloat (read (base + size))

                            z =
                                toFloat (read (base + 2 * size)) - abs x0 - abs y0

                            t =
                                min z 0

                            x =
                                if x0 >= 0 then
                                    x0 + t

                                else
                                    x0 - t

                            y =
                                if y0 >= 0 then
                                    y0 + t

                                else
                                    y0 - t

                            l =
                                sqrt (x * x + y * y + z * z)

                            s =
                                if l == 0 then
                                    0

                                else
                                    maxValue / l
                        in
                        [ write (rounded (x * s))
                        , write (rounded (y * s))
                        , write (rounded (z * s))
                        , write (read (base + 3 * size))
                        ]
                    )

        Quaternion ->
            elements
                |> List.concatMap
                    (\i ->
                        let
                            base =
                                i * stride

                            last =
                                int16 (base + 6)

                            s =
                                toFloat (or last 3)

                            x =
                                toFloat (int16 base)

                            y =
                                toFloat (int16 (base + 2))

                            z =
                                toFloat (int16 (base + 4))

                            ww =
                                s * s * 2 - x * x - y * y - z * z

                            w =
                                sqrt (max ww 0)

                            ss =
                                32767 / sqrt 2 / s

                            component =
                                and last 3

                            values =
                                Array.fromList [ 0, 0, 0, 0 ]
                                    |> Array.set (modBy 4 (component + 1)) (rounded (x * ss))
                                    |> Array.set (modBy 4 (component + 2)) (rounded (y * ss))
                                    |> Array.set (modBy 4 (component + 3)) (rounded (z * ss))
                                    |> Array.set component (truncate (w * ss + 0.5))
                        in
                        List.map (BE.signedInt16 Bytes.LE) (Array.toList values)
                    )

        Exponential ->
            List.range 0 (count * stride // 4 - 1)
                |> List.map
                    (\i ->
                        let
                            v =
                                uint32 (4 * i)

                            mantissa =
                                shiftRightBy 8 (shiftLeftBy 8 v)

                            exponent =
                                shiftRightBy 24 v
                        in
                        BE.float32 Bytes.LE (toFloat mantissa * (2 ^ toFloat exponent))
                    )

        ColorFilter ->
            let
                ( read, write, size ) =
                    if stride == 4 then
                        ( byte, BE.unsignedInt8, 1 )

                    else
                        ( uint16, BE.unsignedInt16 Bytes.LE, 2 )

                signed v =
                    if stride == 4 then
                        if v >= 128 then
                            v - 256

                        else
                            v

                    else if v >= 32768 then
                        v - 65536

                    else
                        v

                maxValue =
                    if stride == 4 then
                        255

                    else
                        65535
            in
            elements
                |> List.concatMap
                    (\i ->
                        let
                            base =
                                i * stride

                            alphaRaw =
                                read (base + 3 * size)

                            alphaScale =
                                List.foldl (\shift v -> or v (shiftRightBy shift v)) alphaRaw [ 1, 2, 4, 8 ]

                            y =
                                read base

                            co =
                                signed (read (base + size))

                            cg =
                                signed (read (base + 2 * size))

                            a =
                                or (and (shiftLeftBy 1 alphaRaw) alphaScale) (and alphaRaw 1)

                            ss =
                                maxValue / toFloat (max alphaScale 1)

                            out v =
                                write (clamp 0 maxValue (truncate (toFloat v * ss + 0.5)))
                        in
                        [ out (y + co - cg), out (y + cg), out (y - co - cg), out a ]
                    )



-- INDEX CODECS


decodeVByte : Array Int -> Int -> ( Int, Int )
decodeVByte data position =
    let
        lead =
            byteAt data position
    in
    if lead < 128 then
        ( lead, position + 1 )

    else
        let
            go i shift result pos =
                if i >= 4 then
                    ( result, pos )

                else
                    let
                        group =
                            byteAt data pos

                        updated =
                            or result (shiftLeftBy shift (and group 127))
                    in
                    if group < 128 then
                        ( updated, pos + 1 )

                    else
                        go (i + 1) (shift + 7) updated (pos + 1)
        in
        go 0 7 (and lead 127) (position + 1)


{-| Decode a zigzag delta and add it to `last`.
-}
decodeIndex : Array Int -> Int -> Int -> ( Int, Int )
decodeIndex data position last =
    let
        ( v, next ) =
            decodeVByte data position

        delta =
            Bitwise.xor (shiftRightZfBy 1 v) (negate (and v 1))
    in
    ( shiftRightZfBy 0 (last + delta), next )


type alias Fifos =
    { edges : Array ( Int, Int )
    , edgeOffset : Int
    , vertices : Array Int
    , vertexOffset : Int
    }


pushEdge : Int -> Int -> Fifos -> Fifos
pushEdge a b fifos =
    { fifos | edges = Array.set fifos.edgeOffset ( a, b ) fifos.edges, edgeOffset = and (fifos.edgeOffset + 1) 15 }


pushVertex : Int -> Bool -> Fifos -> Fifos
pushVertex v advance fifos =
    { fifos
        | vertices = Array.set fifos.vertexOffset v fifos.vertices
        , vertexOffset =
            if advance then
                and (fifos.vertexOffset + 1) 15

            else
                fifos.vertexOffset
    }


edgeAt : Fifos -> Int -> ( Int, Int )
edgeAt fifos fe =
    Maybe.withDefault ( -1, -1 ) (Array.get (and (fifos.edgeOffset - 1 - fe) 15) fifos.edges)


vertexAt : Fifos -> Int -> Int
vertexAt fifos back =
    Maybe.withDefault -1 (Array.get (and (fifos.vertexOffset - back) 15) fifos.vertices)


type alias IndexState =
    { fifos : Fifos
    , next : Int
    , last : Int
    , data : Int
    , output : List Int
    }


decodeIndexBuffer : Int -> Array Int -> Result String (List Int)
decodeIndexBuffer count data =
    let
        length =
            Array.length data

        header =
            byteAt data 0

        version =
            and header 15

        fecMax =
            if version >= 1 then
                13

            else
                15

        triangles =
            count // 3

        codeauxStart =
            length - 16

        initial =
            { fifos =
                { edges = Array.repeat 16 ( -1, -1 )
                , edgeOffset = 0
                , vertices = Array.repeat 16 -1
                , vertexOffset = 0
                }
            , next = 0
            , last = 0
            , data = 1 + triangles
            , output = []
            }

        emit a b c state =
            { state | output = c :: b :: a :: state.output }

        step i state =
            let
                codetri =
                    byteAt data (1 + i)
            in
            if codetri < 0xF0 then
                let
                    fe =
                        shiftRightBy 4 codetri

                    ( a, b ) =
                        edgeAt state.fifos fe

                    fec =
                        and codetri 15
                in
                if fec < fecMax then
                    let
                        c =
                            if fec == 0 then
                                state.next

                            else
                                vertexAt state.fifos (1 + fec)

                        fifos =
                            state.fifos
                                |> pushVertex c (fec == 0)
                                |> pushEdge c b
                                |> pushEdge a c
                    in
                    emit a
                        b
                        c
                        { state
                            | fifos = fifos
                            , next =
                                if fec == 0 then
                                    state.next + 1

                                else
                                    state.next
                        }

                else
                    let
                        ( c, dataPosition ) =
                            if fec /= 15 then
                                ( shiftRightZfBy 0 (state.last + (fec * 2 - 27)), state.data )

                            else
                                decodeIndex data state.data state.last

                        fifos =
                            state.fifos
                                |> pushVertex c True
                                |> pushEdge c b
                                |> pushEdge a c
                    in
                    emit a b c { state | fifos = fifos, last = c, data = dataPosition }

            else if codetri < 0xFE then
                let
                    codeaux =
                        byteAt data (codeauxStart + and codetri 15)

                    feb =
                        shiftRightBy 4 codeaux

                    fec =
                        and codeaux 15

                    a =
                        state.next

                    next1 =
                        state.next + 1

                    b =
                        if feb == 0 then
                            next1

                        else
                            vertexAt state.fifos feb

                    next2 =
                        if feb == 0 then
                            next1 + 1

                        else
                            next1

                    c =
                        if fec == 0 then
                            next2

                        else
                            vertexAt state.fifos fec

                    next3 =
                        if fec == 0 then
                            next2 + 1

                        else
                            next2

                    fifos =
                        state.fifos
                            |> pushVertex a True
                            |> pushVertex b (feb == 0)
                            |> pushVertex c (fec == 0)
                            |> pushEdge b a
                            |> pushEdge c b
                            |> pushEdge a c
                in
                emit a b c { state | fifos = fifos, next = next3 }

            else
                let
                    codeaux =
                        byteAt data state.data

                    fea =
                        if codetri == 0xFE then
                            0

                        else
                            15

                    feb =
                        shiftRightBy 4 codeaux

                    fec =
                        and codeaux 15

                    start =
                        if codeaux == 0 then
                            0

                        else
                            state.next

                    -- vertices that are new take the next indices, in order
                    ( a0, n1 ) =
                        if fea == 0 then
                            ( start, start + 1 )

                        else
                            ( 0, start )

                    ( b0, n2 ) =
                        if feb == 0 then
                            ( n1, n1 + 1 )

                        else
                            ( vertexAt state.fifos feb, n1 )

                    ( c0, n3 ) =
                        if fec == 0 then
                            ( n2, n2 + 1 )

                        else
                            ( vertexAt state.fifos fec, n2 )

                    explicit fe value ( last, position ) =
                        if fe == 15 then
                            let
                                ( decoded, next ) =
                                    decodeIndex data position last
                            in
                            ( decoded, ( decoded, next ) )

                        else
                            ( value, ( last, position ) )

                    ( a, afterA ) =
                        explicit fea a0 ( state.last, state.data + 1 )

                    ( b, afterB ) =
                        explicit feb b0 afterA

                    ( c, ( lastIndex, dataPosition ) ) =
                        explicit fec c0 afterB

                    fifos =
                        state.fifos
                            |> pushVertex a True
                            |> pushVertex b (feb == 0 || feb == 15)
                            |> pushVertex c (fec == 0 || fec == 15)
                            |> pushEdge b a
                            |> pushEdge c b
                            |> pushEdge a c
                in
                emit a b c { state | fifos = fifos, next = n3, last = lastIndex, data = dataPosition }

        final =
            List.foldl step initial (List.range 0 (triangles - 1))
    in
    if and header 0xF0 /= 0xE0 || version > 1 then
        Err "unsupported meshopt index codec version"

    else if length < 1 + triangles + 16 then
        Err "meshopt index data is too short"

    else if final.data /= codeauxStart then
        Err "invalid meshopt index data"

    else
        Ok (List.reverse final.output)


decodeIndexSequence : Int -> Array Int -> Result String (List Int)
decodeIndexSequence count data =
    let
        header =
            byteAt data 0

        end =
            Array.length data - 4

        step _ ( position, ( last0, last1 ), output ) =
            let
                ( v, next ) =
                    decodeVByte data position

                baseline =
                    and v 1

                rest =
                    shiftRightZfBy 1 v

                delta =
                    Bitwise.xor (shiftRightZfBy 1 rest) (negate (and rest 1))
            in
            if baseline == 0 then
                let
                    index =
                        shiftRightZfBy 0 (last0 + delta)
                in
                ( next, ( index, last1 ), index :: output )

            else
                let
                    index =
                        shiftRightZfBy 0 (last1 + delta)
                in
                ( next, ( last0, index ), index :: output )

        ( finalPosition, _, reversed ) =
            List.foldl step ( 1, ( 0, 0 ), [] ) (List.range 0 (count - 1))
    in
    if and header 0xF0 /= 0xD0 || and header 15 > 1 then
        Err "unsupported meshopt index sequence version"

    else if finalPosition /= end then
        Err "invalid meshopt index sequence"

    else
        Ok (List.reverse reversed)
