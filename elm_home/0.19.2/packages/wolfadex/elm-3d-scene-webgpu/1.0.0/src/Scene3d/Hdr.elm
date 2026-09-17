module Scene3d.Hdr exposing (Image, decode)

{-| Decoding Radiance HDR (`.hdr`, RGBE) images, as used for environment maps.

Pixels are left in the RGBE encoding (red, green and blue mantissas sharing an
exponent), decoded on the GPU (see `csConvertRgbe` in `Shaders`). Run-length
encoded files (nearly all of them) decode each scanline into four rows, one per
component, which is just a matter of copying slices of the file and repeating
bytes, so even large images decode quickly. Flat files keep the components of a
pixel together.

-}

import Bytes exposing (Bytes)
import Bytes.Decode as Decode exposing (Decoder, Step(..))
import Bytes.Encode as Encode


{-| A decoded image: for run-length encoded images (`planar`), `data` holds
`4 * height` rows of `width` bytes (the red, green, blue and exponent rows of
each scanline, top to bottom); otherwise `height` rows of `width` RGBE pixels.
-}
type alias Image =
    { width : Int
    , height : Int
    , planar : Bool
    , data : Bytes
    }


decode : Bytes -> Result String Image
decode bytes =
    case Decode.decode (header (Bytes.width bytes)) bytes of
        Nothing ->
            Err "Not a Radiance HDR file"

        Just (Err message) ->
            Err message

        Just (Ok { width, height, dataOffset }) ->
            let
                pixels =
                    Decode.decode (Decode.andThen (\_ -> Decode.bytes (Bytes.width bytes - dataOffset)) (Decode.bytes dataOffset)) bytes
                        |> Maybe.withDefault bytes
            in
            if isRunLengthEncoded width pixels then
                case Decode.decode (scanlines width height) pixels of
                    Just data ->
                        Ok { width = width, height = height, planar = True, data = data }

                    Nothing ->
                        Err "Invalid run-length encoded pixel data"

            else if Bytes.width pixels >= 4 * width * height then
                Ok { width = width, height = height, planar = False, data = pixels }

            else
                Err "The file is too short for its size"



-- HEADER


type alias Header =
    { width : Int, height : Int, dataOffset : Int }


{-| The header: text lines up to an empty line, then the resolution line.
-}
header : Int -> Decoder (Result String Header)
header fileSize =
    line
        |> Decode.andThen
            (\( magic, magicLength ) ->
                if magic /= "#?RADIANCE" && magic /= "#?RGBE" then
                    Decode.succeed (Err "Not a Radiance HDR file")

                else
                    Decode.loop { offset = magicLength, format = "" }
                        (\state ->
                            if state.offset > min fileSize 65536 then
                                Decode.succeed (Done (Err "Header too long"))

                            else
                                line
                                    |> Decode.map
                                        (\( text, length ) ->
                                            if text == "" then
                                                Done (Ok { offset = state.offset + length, format = state.format })

                                            else if String.startsWith "FORMAT=" text then
                                                Loop { offset = state.offset + length, format = String.dropLeft 7 text }

                                            else
                                                Loop { state | offset = state.offset + length }
                                        )
                        )
                        |> Decode.andThen
                            (\result ->
                                case result of
                                    Err message ->
                                        Decode.succeed (Err message)

                                    Ok { offset, format } ->
                                        if format /= "" && format /= "32-bit_rle_rgbe" then
                                            Decode.succeed (Err ("Unsupported format " ++ format))

                                        else
                                            line
                                                |> Decode.map
                                                    (\( resolution, length ) ->
                                                        case String.words resolution of
                                                            [ "-Y", height, "+X", width ] ->
                                                                case ( String.toInt width, String.toInt height ) of
                                                                    ( Just w, Just h ) ->
                                                                        if w > 0 && h > 0 then
                                                                            Ok { width = w, height = h, dataOffset = offset + length }

                                                                        else
                                                                            Err "Invalid image size"

                                                                    _ ->
                                                                        Err "Invalid image size"

                                                            _ ->
                                                                Err ("Unsupported orientation " ++ resolution)
                                                    )
                            )
            )


{-| A line of text (without the newline) and its length in bytes (with it).
-}
line : Decoder ( String, Int )
line =
    Decode.loop ( [], 0 )
        (\( chars, length ) ->
            if length > 4096 then
                Decode.fail

            else
                Decode.unsignedInt8
                    |> Decode.map
                        (\byte ->
                            if byte == 10 then
                                Done ( String.fromList (List.reverse chars), length + 1 )

                            else
                                Loop ( Char.fromCode byte :: chars, length + 1 )
                        )
        )



-- PIXELS


{-| New style run-length encoding starts every scanline with 2, 2 and the
width (and is only used for widths from 8 to 32767).
-}
isRunLengthEncoded : Int -> Bytes -> Bool
isRunLengthEncoded width pixels =
    width
        >= 8
        && width
        < 32768
        && (Decode.decode (Decode.map4 (\a b c d -> [ a, b, c, d ]) Decode.unsignedInt8 Decode.unsignedInt8 Decode.unsignedInt8 Decode.unsignedInt8) pixels
                == Just [ 2, 2, width // 256, modBy 256 width ]
           )


scanlines : Int -> Int -> Decoder Bytes
scanlines width height =
    Decode.loop ( height, [] )
        (\( remaining, encoders ) ->
            if remaining == 0 then
                Decode.succeed (Done (Encode.encode (Encode.sequence (List.reverse encoders))))

            else
                scanlineStart width
                    |> Decode.andThen (\_ -> component width encoders)
                    |> Decode.andThen (component width)
                    |> Decode.andThen (component width)
                    |> Decode.andThen (component width)
                    |> Decode.map (\more -> Loop ( remaining - 1, more ))
        )


scanlineStart : Int -> Decoder ()
scanlineStart width =
    Decode.map4
        (\a b c d ->
            a == 2 && b == 2 && c * 256 + d == width
        )
        Decode.unsignedInt8
        Decode.unsignedInt8
        Decode.unsignedInt8
        Decode.unsignedInt8
        |> Decode.andThen
            (\valid ->
                if valid then
                    Decode.succeed ()

                else
                    Decode.fail
            )


{-| One component of a scanline: runs of a repeated byte (a count above 128)
and copied bytes, adding encoders for them to `encoders` (in reverse).
-}
component : Int -> List Encode.Encoder -> Decoder (List Encode.Encoder)
component width encoders =
    Decode.loop ( 0, encoders )
        (\( count, soFar ) ->
            if count == width then
                Decode.succeed (Done soFar)

            else if count > width then
                Decode.fail

            else
                Decode.unsignedInt8
                    |> Decode.andThen
                        (\code ->
                            if code > 128 then
                                Decode.unsignedInt8
                                    |> Decode.map
                                        (\value ->
                                            Loop ( count + code - 128, repeated (code - 128) value :: soFar )
                                        )

                            else if code == 0 then
                                Decode.fail

                            else
                                Decode.bytes code
                                    |> Decode.map (\copied -> Loop ( count + code, Encode.bytes copied :: soFar ))
                        )
        )


repeated : Int -> Int -> Encode.Encoder
repeated count value =
    Encode.sequence (List.repeat count (Encode.unsignedInt8 value))
