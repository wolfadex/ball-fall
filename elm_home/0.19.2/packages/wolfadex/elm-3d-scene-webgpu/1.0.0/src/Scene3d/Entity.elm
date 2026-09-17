module Scene3d.Entity exposing
    ( Entity, empty, group, Selection, shadow, withoutIds, withId, mapId
    , point, lineSegment, triangle, quad, sphere, block, cylinder, cone, mesh
    , sprite, text, Alignment(..), thickLines, billboard, decal
    , isosurface, softBody, liquid, particles
    , rotateAround, translateBy, translateIn, scaleAbout, mirrorAcross, placeIn, relativeTo
    , preScale, preScaleBounds, multiplyScales, clip
    , instances, encodeInstance, morph, skin
    , debugView, debugBoundingBoxes, debugSkeleton, debugLight, statistics, nodeRadius
    )

{-| Building entities: the tree of nodes (`Types.Node`) that `Scene3d`
re-exports as its entity functions, and that `Scene3d.render` walks to collect
draws (see `collectDraws` there).

Each shape resolves its material once (`resolveMaterial`) into a `Types.Draw`:
the draw uniforms, textures and vertex kind that pick its pipeline, together
with its bounds in the node's coordinates for culling. Transformations,
pre-scaling (non-uniform scaling of the meshes inside), instancing, pick ids,
clipping, morphing, skinning and decals wrap nodes rather than changing the
draws inside, so they compose and stay cheap to build every frame.

Also here: text and sprites (laid out into batched quads), thick lines, the
debug views (bounding boxes, skeletons, lights, statistics), and the GPU work
of isosurfaces, soft bodies, liquids and particles, attached to their nodes as
compute jobs.


# Entities

@docs Entity, empty, group, Selection, shadow, withoutIds, withId, mapId


# Shapes

@docs point, lineSegment, triangle, quad, sphere, block, cylinder, cone, mesh
@docs sprite, text, Alignment, thickLines, billboard, decal


# Simulations

@docs isosurface, softBody, liquid, particles


# Transformations

@docs rotateAround, translateBy, translateIn, scaleAbout, mirrorAcross, placeIn, relativeTo
@docs preScale, preScaleBounds, multiplyScales, clip


# Instancing, morphing and skinning

@docs instances, encodeInstance, morph, skin


# Debugging

@docs debugView, debugBoundingBoxes, debugSkeleton, debugLight, statistics, nodeRadius

-}

import Acceleration exposing (MetersPerSecondSquared)
import Angle exposing (Angle)
import Axis3d exposing (Axis3d)
import Block3d exposing (Block3d)
import BoundingBox3d exposing (BoundingBox3d)
import Bytes exposing (Endianness(..))
import Bytes.Encode as Encode
import Color exposing (Color)
import Cone3d exposing (Cone3d)
import Cylinder3d exposing (Cylinder3d)
import Density exposing (Density)
import Dict
import Direction3d exposing (Direction3d)
import Duration exposing (Duration)
import Frame3d exposing (Frame3d)
import Length exposing (Length, Meters)
import LineSegment3d exposing (LineSegment3d)
import Luminance
import Math.Matrix4 exposing (Mat4)
import Math.Vector4 exposing (Vec4)
import Pixels exposing (Pixels)
import Plane3d exposing (Plane3d)
import Point3d exposing (Point3d)
import Quantity exposing (Quantity(..))
import Scene3d.DrawMaterial as DrawMaterial
import Scene3d.Material as Material exposing (Material)
import Scene3d.Mesh exposing (Mesh)
import Scene3d.Primitives as Primitives
import Scene3d.Transformation as Transformation exposing (Transformation)
import Scene3d.Types as Types
    exposing
        ( BackFaceSetting(..)
        , Bounds
        , Draw
        , DrawTextures
        , GeometryRef(..)
        , LinearRgb(..)
        , MaterialType(..)
        , Node(..)
        , TextureData
        , VertexKind(..)
        , noDrawTextures
        )
import Speed exposing (MetersPerSecond)
import Sphere3d exposing (Sphere3d)
import Triangle3d exposing (Triangle3d)
import Vector3d exposing (Vector3d)
import WebGPU.Command as Command
import WebGPU.ComputePass as ComputePass


type alias Entity id coordinates =
    Types.Entity id coordinates


empty : Entity id coordinates
empty =
    Types.Entity EmptyNode



-- MATERIALS


{-| A material reduced to what the fragment shader needs, plus which vertex
attributes it requires.
-}
type alias ResolvedMaterial =
    { materialType : MaterialType
    , color : Vec4
    , roughness : Float
    , metallic : Float
    , ambientOcclusion : Float
    , textures : DrawTextures
    , normalMap : Maybe ( TextureData, Float )
    , needsNormals : Bool
    , needsUvs : Bool
    , layers : Types.Layers

    -- see `Material.triplanar`
    , triplanar : Maybe Types.Triplanar

    -- textured and emissive materials are always drawn as opaque
    , opacity : Opacity

    -- see `Material.withAlphaCutoff`
    , alphaCutoff : Float
    }


type Opacity
    = FromColorAlpha
    | AlwaysOpaque


resolveMaterial : Material coordinates attributes -> ResolvedMaterial
resolveMaterial givenMaterial =
    case givenMaterial of
        Types.CutoutMaterial cutoff underlying ->
            let
                base =
                    resolveMaterial underlying
            in
            { base | alphaCutoff = cutoff, opacity = AlwaysOpaque }

        Types.UnlitMaterial _ (Types.Constant color) ->
            constantMaterial ConstantMaterial (premultiplyColor color) FromColorAlpha

        Types.UnlitMaterial _ (Types.Texture { data }) ->
            let
                -- the texture's tint (see `Material.tintTexture`), in linear
                -- RGBA
                base =
                    constantMaterial ConstantMaterial data.factor AlwaysOpaque
            in
            { base | textures = { noDrawTextures | color = Just data }, needsUvs = True }

        Types.EmissiveMaterial _ (Types.Constant (LinearRgb emissiveColor)) backlight ->
            -- scale the color but keep alpha at 1
            let
                scaled =
                    Math.Vector4.scale (Luminance.inNits backlight) emissiveColor
            in
            constantMaterial EmissiveMaterialType { scaled | w = 1 } AlwaysOpaque

        Types.EmissiveMaterial _ (Types.Texture { data }) backlight ->
            let
                nits =
                    Luminance.inNits backlight

                base =
                    constantMaterial EmissiveMaterialType (Vec4 nits nits nits 1) AlwaysOpaque
            in
            { base | textures = { noDrawTextures | color = Just data }, needsUvs = True }

        Types.LambertianMaterial _ colorTexture ambientOcclusionTexture normalMap ->
            let
                ( color, colorData ) =
                    resolveColor colorTexture

                ( ambientOcclusion, ambientOcclusionData ) =
                    resolveFloat ambientOcclusionTexture
            in
            litMaterial LambertianMaterialType
                { color = color
                , roughness = 0
                , metallic = 0
                , ambientOcclusion = ambientOcclusion
                , textures =
                    { noDrawTextures
                        | color = colorData
                        , ambientOcclusion = ambientOcclusionData
                    }
                , normalMap = normalMap
                , layers = Types.noLayers
                }

        Types.PbrMaterial _ colorTexture roughnessTexture metallicTexture ambientOcclusionTexture normalMap layers ->
            let
                ( color, colorData ) =
                    resolveColor colorTexture

                ( roughness, roughnessData ) =
                    resolveFloat roughnessTexture

                ( metallic, metallicData ) =
                    resolveFloat metallicTexture

                ( ambientOcclusion, ambientOcclusionData ) =
                    resolveFloat ambientOcclusionTexture
            in
            litMaterial PhysicalMaterialType
                { color = color
                , roughness = roughness
                , metallic = metallic
                , ambientOcclusion = ambientOcclusion
                , textures =
                    { color = colorData
                    , roughness = roughnessData
                    , metallic = metallicData
                    , ambientOcclusion = ambientOcclusionData
                    , normalMap = Nothing
                    }
                , normalMap = normalMap
                , layers = layers
                }

        Types.TriplanarMaterial triplanar ->
            let
                base =
                    constantMaterial TriplanarMaterialType (Vec4 1 1 1 1) AlwaysOpaque
            in
            { base | needsNormals = True, triplanar = Just triplanar }


constantMaterial : MaterialType -> Vec4 -> Opacity -> ResolvedMaterial
constantMaterial materialType color opacity =
    { materialType = materialType
    , color = color
    , roughness = 0
    , metallic = 0
    , ambientOcclusion = 1
    , textures = noDrawTextures
    , normalMap = Nothing
    , needsNormals = False
    , needsUvs = False
    , layers = Types.noLayers
    , triplanar = Nothing
    , opacity = opacity
    , alphaCutoff = 0
    }


litMaterial :
    MaterialType
    ->
        { color : Vec4
        , roughness : Float
        , metallic : Float
        , ambientOcclusion : Float
        , textures : DrawTextures
        , normalMap : Types.NormalMap
        , layers : Types.Layers
        }
    -> ResolvedMaterial
litMaterial materialType properties =
    let
        normalMap =
            case properties.normalMap of
                Types.NoNormalMap ->
                    Nothing

                Types.NormalMap { data, format } ->
                    case format of
                        Types.OpenglFormat ->
                            Just ( data, 1 )

                        Types.DirectxFormat ->
                            Just ( data, -1 )

        textures =
            properties.textures

        layerTextures =
            properties.layers.textures

        isTextured =
            (normalMap /= Nothing)
                || (layerTextures.clearcoatNormal /= Types.NoNormalMap)
                || List.any ((/=) Nothing)
                    [ textures.color
                    , textures.roughness
                    , textures.metallic
                    , textures.ambientOcclusion
                    , layerTextures.emission
                    , layerTextures.clearcoat
                    , layerTextures.clearcoatRoughness
                    , layerTextures.sheenColor
                    , layerTextures.sheenRoughness
                    , layerTextures.specular
                    , layerTextures.specularColor
                    , layerTextures.transmission
                    , layerTextures.thickness
                    , layerTextures.anisotropy
                    ]
    in
    { materialType = materialType
    , color = properties.color
    , roughness = properties.roughness
    , metallic = properties.metallic
    , ambientOcclusion = properties.ambientOcclusion
    , textures = textures
    , normalMap = normalMap
    , needsNormals = True
    , needsUvs = isTextured
    , layers = properties.layers
    , triplanar = Nothing
    , opacity =
        if textures.color == Nothing then
            FromColorAlpha

        else
            AlwaysOpaque
    , alphaCutoff = 0
    }


resolveColor : Types.Texture (LinearRgb units) -> ( Vec4, Maybe TextureData )
resolveColor texture =
    case texture of
        Types.Constant (LinearRgb color) ->
            ( premultiplyColor color, Nothing )

        Types.Texture { data } ->
            ( premultiplyColor data.factor, Just data )


resolveFloat : Types.Texture Float -> ( Float, Maybe TextureData )
resolveFloat texture =
    case texture of
        Types.Constant value ->
            ( value, Nothing )

        Types.Texture { data } ->
            ( data.factor.x, Just data )


meshNode : ResolvedMaterial -> Bounds -> Draw -> Node id
meshNode material bounds draw =
    case material.opacity of
        AlwaysOpaque ->
            OpaqueMeshNode bounds draw

        FromColorAlpha ->
            let
                alpha =
                    material.color.w
            in
            if alpha == 1 then
                OpaqueMeshNode bounds draw

            else if alpha == 0 then
                EmptyNode

            else
                TransparentMeshNode bounds draw


{-| `supportsNormalMaps` is true for meshes with tangent vectors (and quads,
which compute them); other meshes ignore the material's normal map.
-}
baseDraw : ResolvedMaterial -> Bool -> GeometryRef -> VertexKind -> BackFaceSetting -> Draw
baseDraw material supportsNormalMaps geometry vertexKind backFaces =
    let
        ( normalMapData, normalMapType ) =
            case ( material.normalMap, supportsNormalMaps ) of
                ( Just ( data, mapType ), True ) ->
                    ( Just data, mapType )

                _ ->
                    ( Nothing, 0 )

        textures =
            material.textures

        layers =
            material.layers

        layerTextures =
            layers.textures
    in
    { geometry = geometry
    , vertexKind = vertexKind
    , backFaces = backFaces
    , materialType = material.materialType
    , color = material.color
    , roughness = material.roughness
    , metallic = material.metallic
    , ambientOcclusion = material.ambientOcclusion
    , textures = { textures | normalMap = normalMapData }
    , normalMapType = normalMapType
    , alphaCutoff = material.alphaCutoff
    , triplanar = material.triplanar
    , pointRadius = 0
    , distanceRange = 0
    , layers =
        if supportsNormalMaps then
            layers

        else
            { layers | textures = { layerTextures | clearcoatNormal = Types.NoNormalMap } }
    , vertexPositions = Math.Matrix4.identity
    , morphWeights = []
    , joints = []
    , dualQuaternionSkinning = False
    , skeleton = []
    , debugView = 0
    , overlay = False
    , material = DrawMaterial.empty
    }
        |> DrawMaterial.withMaterial



-- MESHES


type alias MeshInfo coordinates =
    { boundingBox : BoundingBox3d Meters coordinates
    , buffers : Types.MeshBuffers
    , backFaces : BackFaceSetting
    , hasNormals : Bool
    , hasUvs : Bool
    , hasTangents : Bool
    }


meshInfo : Mesh coordinates attributes -> Maybe (MeshInfo coordinates)
meshInfo givenMesh =
    case givenMesh of
        Types.EmptyMesh ->
            Nothing

        Types.Triangles boundingBox _ buffers backFaces ->
            Just { boundingBox = boundingBox, buffers = buffers, backFaces = backFaces, hasNormals = False, hasUvs = False, hasTangents = False }

        Types.Facets boundingBox _ buffers backFaces ->
            Just { boundingBox = boundingBox, buffers = buffers, backFaces = backFaces, hasNormals = True, hasUvs = False, hasTangents = False }

        Types.Indexed boundingBox _ buffers backFaces ->
            Just { boundingBox = boundingBox, buffers = buffers, backFaces = backFaces, hasNormals = False, hasUvs = False, hasTangents = False }

        Types.MeshWithNormals boundingBox _ buffers backFaces ->
            Just { boundingBox = boundingBox, buffers = buffers, backFaces = backFaces, hasNormals = True, hasUvs = False, hasTangents = False }

        Types.MeshWithUvs boundingBox _ buffers backFaces ->
            Just { boundingBox = boundingBox, buffers = buffers, backFaces = backFaces, hasNormals = False, hasUvs = True, hasTangents = False }

        Types.MeshWithNormalsAndUvs boundingBox _ buffers backFaces ->
            Just { boundingBox = boundingBox, buffers = buffers, backFaces = backFaces, hasNormals = True, hasUvs = True, hasTangents = False }

        Types.MeshWithTangents boundingBox _ buffers backFaces ->
            Just { boundingBox = boundingBox, buffers = buffers, backFaces = backFaces, hasNormals = True, hasUvs = True, hasTangents = True }

        Types.LineSegments boundingBox _ buffers ->
            Just { boundingBox = boundingBox, buffers = buffers, backFaces = KeepBackFaces, hasNormals = False, hasUvs = False, hasTangents = False }

        Types.Polyline boundingBox _ buffers ->
            Just { boundingBox = boundingBox, buffers = buffers, backFaces = KeepBackFaces, hasNormals = False, hasUvs = False, hasTangents = False }

        Types.Points boundingBox _ _ buffers ->
            Just { boundingBox = boundingBox, buffers = buffers, backFaces = KeepBackFaces, hasNormals = False, hasUvs = False, hasTangents = False }


mesh : Material coordinates attributes -> Mesh coordinates attributes -> Entity id coordinates
mesh givenMaterial givenMesh =
    case givenMesh of
        Types.Points boundingBox radius _ buffers ->
            pointsEntity (resolveMaterial givenMaterial) radius (toBounds boundingBox) (MeshGeometry buffers)

        _ ->
            meshWithGeometry Nothing givenMaterial givenMesh


{-| Points can only use constant or emissive colors, like in the original.
Points are always drawn in a final pass, regardless of transparency.
-}
pointsEntity : ResolvedMaterial -> Float -> Bounds -> GeometryRef -> Entity id coordinates
pointsEntity material radius bounds geometry =
    if isPlainMaterial material then
        let
            draw =
                baseDraw material False geometry PointVertex KeepBackFaces
        in
        Types.Entity (PointNode bounds { draw | pointRadius = radius })

    else
        empty


isPlainMaterial : ResolvedMaterial -> Bool
isPlainMaterial material =
    not material.needsNormals
        && not material.needsUvs
        && (material.materialType == ConstantMaterial || material.materialType == EmissiveMaterialType)


point : Quantity Float Pixels -> Material.Plain coordinates -> Point3d Meters coordinates -> Entity id coordinates
point radius givenMaterial givenPoint =
    -- The built-in point geometry is a single point at the origin
    pointsEntity (resolveMaterial givenMaterial)
        (Pixels.toFloat radius)
        (toBounds (BoundingBox3d.singleton Point3d.origin))
        BuiltInPoint
        |> translateBy (Vector3d.from Point3d.origin givenPoint)


lineSegment : Material.Plain coordinates -> LineSegment3d Meters coordinates -> Entity id coordinates
lineSegment givenMaterial givenLineSegment =
    let
        material =
            resolveMaterial givenMaterial

        ( startPoint, endPoint ) =
            LineSegment3d.endpoints givenLineSegment

        p1 =
            Point3d.toMeters startPoint

        p2 =
            Point3d.toMeters endPoint

        draw =
            baseDraw material False BuiltInLineSegment LineSegmentVertex KeepBackFaces
    in
    if isPlainMaterial material then
        Types.Entity <|
            meshNode material
                (toBounds (LineSegment3d.boundingBox givenLineSegment))
                { draw
                    | vertexPositions =
                        { m11 = p1.x
                        , m21 = p1.y
                        , m31 = p1.z
                        , m41 = 0
                        , m12 = p2.x
                        , m22 = p2.y
                        , m32 = p2.z
                        , m42 = 0
                        , m13 = 0
                        , m23 = 0
                        , m33 = 0
                        , m43 = 0
                        , m14 = 0
                        , m24 = 0
                        , m34 = 0
                        , m44 = 0
                        }
                }

    else
        empty


{-| Draw a mesh, optionally replacing its buffers with built-in geometry that
`Scene3d.init` uploaded (used for spheres, blocks etc.).
-}
meshWithGeometry : Maybe GeometryRef -> Material coordinates materialAttributes -> Mesh coordinates meshAttributes -> Entity id coordinates
meshWithGeometry geometryOverride givenMaterial givenMesh =
    case meshInfo givenMesh of
        Nothing ->
            empty

        Just info ->
            let
                material =
                    resolveMaterial givenMaterial
            in
            if (material.needsNormals && not info.hasNormals) || (material.needsUvs && not info.hasUvs) then
                empty

            else
                let
                    geometry =
                        Maybe.withDefault (MeshGeometry info.buffers) geometryOverride
                in
                Types.Entity <|
                    meshNode material
                        (toBounds info.boundingBox)
                        (baseDraw material info.hasTangents geometry MeshVertex info.backFaces)



-- TRIANGLES AND QUADS


triangle : Selection -> Material.Uniform coordinates -> Triangle3d Meters coordinates -> Entity id coordinates
triangle selection givenMaterial givenTriangle =
    let
        material =
            resolveMaterial givenMaterial

        vertexPositions =
            triangleVertexPositions givenTriangle

        draw =
            baseDraw material False BuiltInTriangle TriangleVertex KeepBackFaces

        object =
            if material.needsUvs then
                empty

            else
                Types.Entity <|
                    meshNode material
                        (toBounds (Triangle3d.boundingBox givenTriangle))
                        { draw | vertexPositions = vertexPositions }
    in
    withShadow selection object <|
        shadowEntity (toBounds (Triangle3d.boundingBox givenTriangle)) BuiltInTriangleShadow TriangleShadowVertex vertexPositions


triangleVertexPositions : Triangle3d Meters coordinates -> Mat4
triangleVertexPositions givenTriangle =
    let
        ( firstPoint, secondPoint, thirdPoint ) =
            Triangle3d.vertices givenTriangle

        p1 =
            Point3d.toMeters firstPoint

        p2 =
            Point3d.toMeters secondPoint

        p3 =
            Point3d.toMeters thirdPoint
    in
    { m11 = p1.x
    , m21 = p1.y
    , m31 = p1.z
    , m41 = 0
    , m12 = p2.x
    , m22 = p2.y
    , m32 = p2.z
    , m42 = 0
    , m13 = p3.x
    , m23 = p3.y
    , m33 = p3.z
    , m43 = 0
    , m14 = 0
    , m24 = 0
    , m34 = 0
    , m44 = 0
    }


quad :
    Selection
    -> Material.Textured coordinates
    -> Point3d Meters coordinates
    -> Point3d Meters coordinates
    -> Point3d Meters coordinates
    -> Point3d Meters coordinates
    -> Entity id coordinates
quad selection givenMaterial firstPoint secondPoint thirdPoint fourthPoint =
    let
        material =
            resolveMaterial givenMaterial

        vertexPositions =
            quadVertexPositions firstPoint secondPoint thirdPoint fourthPoint

        draw =
            baseDraw material True BuiltInQuad QuadVertex KeepBackFaces

        object =
            Types.Entity <|
                meshNode material
                    (toBounds (BoundingBox3d.hull firstPoint [ secondPoint, thirdPoint, fourthPoint ]))
                    { draw | vertexPositions = vertexPositions }
    in
    withShadow selection object <|
        if material.alphaCutoff > 0 then
            cutoutQuadShadow (toBounds (BoundingBox3d.hull firstPoint [ secondPoint, thirdPoint, fourthPoint ])) { draw | vertexPositions = vertexPositions }

        else
            shadowEntity (toBounds (BoundingBox3d.hull firstPoint [ secondPoint, thirdPoint, fourthPoint ])) BuiltInQuadShadow QuadShadowVertex vertexPositions


{-| The shadow of a quad whose material's see-through parts (below its alpha
cutoff, or below 0.5 without one) don't cast shadows, drawn from the regular
quad mesh with the quad's material.
-}
cutoutQuadShadow : Bounds -> Draw -> Entity id coordinates
cutoutQuadShadow bounds draw =
    Types.Entity (ShadowNode bounds { draw | vertexKind = CutoutQuadShadowVertex, geometry = BuiltInQuad })


quadVertexPositions :
    Point3d Meters coordinates
    -> Point3d Meters coordinates
    -> Point3d Meters coordinates
    -> Point3d Meters coordinates
    -> Mat4
quadVertexPositions firstPoint secondPoint thirdPoint fourthPoint =
    let
        p1 =
            Point3d.toMeters firstPoint

        p2 =
            Point3d.toMeters secondPoint

        p3 =
            Point3d.toMeters thirdPoint

        p4 =
            Point3d.toMeters fourthPoint
    in
    { m11 = p1.x
    , m21 = p1.y
    , m31 = p1.z
    , m41 = 0
    , m12 = p2.x
    , m22 = p2.y
    , m32 = p2.z
    , m42 = 0
    , m13 = p3.x
    , m23 = p3.y
    , m33 = p3.z
    , m43 = 0
    , m14 = p4.x
    , m24 = p4.y
    , m34 = p4.z
    , m44 = 0
    }


toBounds : BoundingBox3d units coordinates -> Bounds
toBounds boundingBox =
    let
        ( Quantity xDimension, Quantity yDimension, Quantity zDimension ) =
            BoundingBox3d.dimensions boundingBox
    in
    { centerPoint = Point3d.unwrap (BoundingBox3d.centerPoint boundingBox)
    , halfX = xDimension / 2
    , halfY = yDimension / 2
    , halfZ = zDimension / 2
    }



-- BUILT-IN SHAPES


sphere : Selection -> Material.Bumpy coordinates -> Sphere3d Meters coordinates -> Entity id coordinates
sphere selection givenMaterial givenSphere =
    let
        (Quantity r) =
            Sphere3d.radius givenSphere
    in
    withShadow selection
        (meshWithGeometry (Just BuiltInSphere) givenMaterial Primitives.sphere)
        -- Note that the way the sphere shadow mesh is constructed in the vertex
        -- shader, it always forms proper right-handed triangles regardless of
        -- the current model matrix handedness
        (shadowEntity (primitiveBounds Primitives.sphere) BuiltInSphereShadow SphereShadowVertex Math.Matrix4.identity)
        |> preScale ( r, r, r )
        |> translateBy (Vector3d.from Point3d.origin (Sphere3d.centerPoint givenSphere))


block : Selection -> Material.Uniform coordinates -> Block3d Meters coordinates -> Entity id coordinates
block selection givenMaterial givenBlock =
    let
        ( Quantity scaleX, Quantity scaleY, Quantity scaleZ ) =
            Block3d.dimensions givenBlock
    in
    withShadow selection
        (meshWithGeometry (Just BuiltInBlock) givenMaterial Primitives.block)
        (shadowEntity (primitiveBounds Primitives.block) BuiltInBlockShadow ShadowMeshVertex Math.Matrix4.identity)
        |> preScale ( scaleX, scaleY, scaleZ )
        |> placeIn (Block3d.axes givenBlock)


{-| A decal: a unit block mesh (whose texture coordinates and tangents come
from the box, see `fsDecal`), scaled and placed like the block.
-}
decal : Material coordinates attributes -> Block3d Meters coordinates -> Entity id coordinates
decal givenMaterial givenBlock =
    let
        ( Quantity scaleX, Quantity scaleY, Quantity scaleZ ) =
            Block3d.dimensions givenBlock

        material =
            resolveMaterial givenMaterial
    in
    Types.Entity
        (Decal
            (meshNode material
                (primitiveBounds Primitives.block)
                (baseDraw material True BuiltInBlock MeshVertex CullBackFaces)
            )
        )
        |> preScale ( scaleX, scaleY, scaleZ )
        |> placeIn (Block3d.axes givenBlock)


cylinder : Selection -> Material.Uniform coordinates -> Cylinder3d Meters coordinates -> Entity id coordinates
cylinder selection givenMaterial givenCylinder =
    let
        (Quantity radius) =
            Cylinder3d.radius givenCylinder

        (Quantity length) =
            Cylinder3d.length givenCylinder
    in
    withShadow selection
        (meshWithGeometry (Just BuiltInCylinder) givenMaterial Primitives.cylinder)
        (shadowEntity (primitiveBounds Primitives.cylinder) BuiltInCylinderShadow ShadowMeshVertex Math.Matrix4.identity)
        |> preScale ( radius, radius, length )
        |> placeIn (Frame3d.fromZAxis (Cylinder3d.axis givenCylinder))


cone : Selection -> Material.Uniform coordinates -> Cone3d Meters coordinates -> Entity id coordinates
cone selection givenMaterial givenCone =
    let
        (Quantity radius) =
            Cone3d.radius givenCone

        (Quantity length) =
            Cone3d.length givenCone
    in
    withShadow selection
        (meshWithGeometry (Just BuiltInCone) givenMaterial Primitives.cone)
        (shadowEntity (primitiveBounds Primitives.cone) BuiltInConeShadow ShadowMeshVertex Math.Matrix4.identity)
        |> preScale ( radius, radius, length )
        |> placeIn (Frame3d.fromZAxis (Cone3d.axis givenCone))



-- ISOSURFACES


{-| An isosurface's draw (and shadow), with the compute work that makes its
geometry for the frame.
-}
isosurface : Selection -> Material.Uniform coordinates -> Types.Isosurface coordinates -> { threshold : Float, field : Types.IsosurfaceField coordinates } -> Entity id coordinates
isosurface selection givenMaterial (Types.Isosurface surface) { threshold, field } =
    let
        (Types.IsosurfaceField givenField) =
            field

        material =
            resolveMaterial givenMaterial

        geometry =
            MeshGeometry (Types.Uploaded surface.geometry)

        object =
            Types.Entity (meshNode material surface.bounds (baseDraw material False geometry MeshVertex KeepBackFaces))

        given =
            givenField.values

        zeros =
            Encode.encode (Encode.sequence (List.repeat 4 (Encode.unsignedInt32 LE 0)))

        job =
            { key = surface.indirect
            , commands =
                [ Command.writeBuffer
                    { buffer = surface.parameters
                    , offset = 0
                    , data =
                        Encode.encode
                            (Encode.sequence
                                (Encode.float32 LE threshold
                                    :: Encode.unsignedInt32 LE (List.length given)
                                    :: List.map (Encode.float32 LE) given
                                )
                            )
                    }
                , Command.writeBuffer { buffer = surface.indirect, offset = 0, data = zeros }
                , Command.writeBuffer { buffer = surface.counters, offset = 0, data = zeros }
                , Command.computePass { label = "elm-3d-scene isosurface", timestampWrites = Nothing } surface.commands
                ]
            }
    in
    if givenField.shape /= surface.shape then
        empty

    else
        case withShadow selection object (shadowEntity surface.bounds geometry ShadowMeshVertex Math.Matrix4.identity) of
            Types.Entity EmptyNode ->
                empty

            Types.Entity node ->
                Types.Entity (Computed job node)



-- SOFT BODIES


{-| A soft body's draw (and shadow), with the compute work that simulates it
for the frame (none when `deltaTime` is 0).
-}
softBody :
    Selection
    -> Material.Textured coordinates
    -> Types.SoftBody coordinates
    ->
        { deltaTime : Duration
        , gravity : Vector3d MetersPerSecondSquared coordinates
        , wind : Vector3d MetersPerSecond coordinates
        , air : Density
        , stretching : Float
        , bending : Float
        , pressure : Float
        , tearing : Maybe Float
        , colliders : List (Types.SoftBodyCollider coordinates)
        , grab : Maybe { from : Point3d Meters coordinates, to : Point3d Meters coordinates }
        }
    -> Entity id coordinates
softBody selection givenMaterial (Types.SoftBody body) settings =
    let
        material =
            resolveMaterial givenMaterial

        geometry =
            MeshGeometry (Types.Uploaded body.geometry)

        object =
            Types.Entity (meshNode material body.bounds (baseDraw material True geometry MeshVertex KeepBackFaces))

        seconds =
            clamp 0 0.05 (Duration.inSeconds settings.deltaTime)

        f32 =
            Encode.float32 LE

        u32 =
            Encode.unsignedInt32 LE

        vector v =
            let
                { x, y, z } =
                    Vector3d.unwrap v
            in
            [ f32 x, f32 y, f32 z ]

        position p =
            let
                { x, y, z } =
                    Point3d.toMeters p
            in
            [ f32 x, f32 y, f32 z ]

        colliders =
            List.take body.maxColliders settings.colliders

        ( grabTo, grabbing, grabFrom ) =
            case settings.grab of
                Just { from, to } ->
                    ( position to, 1, position from )

                Nothing ->
                    ( [ f32 0, f32 0, f32 0 ], 0, [ f32 0, f32 0, f32 0 ] )

        perRound stiffness =
            clamp 0 1 stiffness

        bytes =
            Encode.encode
                (Encode.sequence
                    (List.concat
                        [ vector settings.gravity
                        , [ f32 (seconds / 16) ]
                        , vector settings.wind
                        , [ f32 (max 0 (Density.inKilogramsPerCubicMeter settings.air)) ]
                        , grabTo
                        , [ u32 grabbing ]
                        , grabFrom
                        , [ f32 (perRound settings.stretching)
                          , f32 (perRound settings.bending)
                          , f32 (max 0 settings.pressure)
                          , f32 (Maybe.withDefault 0 (Maybe.map (max 1) settings.tearing))
                          , u32 (List.length colliders)
                          ]
                        , List.concatMap (\(Types.SoftBodyCollider floats) -> List.map f32 floats) colliders
                        ]
                    )
                )

        job =
            { key = body.parameters
            , commands =
                [ Command.writeBuffer { buffer = body.parameters, offset = 0, data = bytes }
                , Command.computePass { label = "elm-3d-scene soft body", timestampWrites = Nothing } body.commands
                ]
            }
    in
    case withShadow selection object (shadowEntity body.bounds geometry ShadowMeshVertex Math.Matrix4.identity) of
        Types.Entity EmptyNode ->
            empty

        Types.Entity node ->
            if seconds > 0 then
                Types.Entity (Computed job node)

            else
                Types.Entity node



-- LIQUIDS


{-| Liquid's draw (and shadow), with the compute work that simulates it for
the frame (when `deltaTime` isn't 0) and makes its surface.
-}
liquid :
    Selection
    -> Material.Uniform coordinates
    -> Types.Liquid coordinates
    ->
        { deltaTime : Duration
        , gravity : Vector3d MetersPerSecondSquared coordinates
        , viscosity : Float
        , colliders : List (Types.SoftBodyCollider coordinates)
        }
    -> Entity id coordinates
liquid selection givenMaterial (Types.Liquid givenLiquid) settings =
    let
        surface =
            givenLiquid.surface

        material =
            resolveMaterial givenMaterial

        geometry =
            MeshGeometry (Types.Uploaded surface.geometry)

        object =
            Types.Entity (meshNode material surface.bounds (baseDraw material False geometry MeshVertex KeepBackFaces))

        seconds =
            clamp 0 (1 / 30) (Duration.inSeconds settings.deltaTime)

        stepTime =
            seconds / toFloat givenLiquid.substeps

        f32 =
            Encode.float32 LE

        u32 =
            Encode.unsignedInt32 LE

        colliders =
            List.take givenLiquid.maxColliders settings.colliders

        gravity =
            Vector3d.unwrap settings.gravity

        -- the particles' kernel radius (see `Scene3d.Liquid`)
        kernel =
            2 * givenLiquid.spacing

        bytes =
            Encode.encode
                (Encode.sequence
                    (List.concat
                        [ [ f32 gravity.x, f32 gravity.y, f32 gravity.z, f32 stepTime ]
                        , [ f32 (clamp 0 1 settings.viscosity)
                          , u32 (List.length colliders)
                          , -- at most the kernel radius each step
                            f32 (kernel / max 1.0e-6 stepTime)
                          , f32 0
                          ]
                        , List.concatMap (\(Types.SoftBodyCollider floats) -> List.map f32 floats) colliders
                        ]
                    )
                )

        zeros =
            Encode.encode (Encode.sequence (List.repeat 4 (Encode.unsignedInt32 LE 0)))

        simulation =
            if seconds > 0 then
                [ Command.writeBuffer { buffer = givenLiquid.parameters, offset = 0, data = bytes }
                , Command.computePass { label = "elm-3d-scene liquid", timestampWrites = Nothing } givenLiquid.simulate
                ]

            else
                []

        job =
            { key = givenLiquid.parameters
            , commands =
                simulation
                    ++ [ Command.writeBuffer { buffer = surface.parameters, offset = 0, data = Encode.encode (Encode.sequence [ f32 0.5, u32 0 ]) }
                       , Command.writeBuffer { buffer = surface.indirect, offset = 0, data = zeros }
                       , Command.writeBuffer { buffer = surface.counters, offset = 0, data = zeros }
                       , Command.computePass { label = "elm-3d-scene liquid surface", timestampWrites = Nothing } (givenLiquid.splat ++ surface.commands)
                       ]
            }
    in
    case withShadow selection object (shadowEntity surface.bounds geometry ShadowMeshVertex Math.Matrix4.identity) of
        Types.Entity EmptyNode ->
            empty

        Types.Entity node ->
            Types.Entity (Computed job node)



-- PARTICLES


{-| A particle system's draw for this frame, with its settings encoded for its
frame buffer (see `ParticleFrame` in `Types.particleStructs`). Nothing if the
effect isn't of the structure the system was created for.
-}
particles :
    Types.ParticleStyle
    -> Types.Particles coordinates
    -> { deltaTime : Duration, effect : Types.ParticleEffect coordinates }
    -> Entity id coordinates
particles (Types.ParticleStyle style) (Types.Particles system) arguments =
    let
        (Types.ParticleEffect effect) =
            arguments.effect

        f32 =
            Encode.float32 LE

        u32 =
            Encode.unsignedInt32 LE

        sorted =
            style.kind /= 0

        values =
            List.concatMap .values (Types.particleModules effect)

        ( collide, bounciness, friction ) =
            case effect.collisions of
                Just collisions ->
                    ( 1, collisions.bounciness, collisions.friction )

                Nothing ->
                    ( 0, 0, 0 )

        bounds =
            case effect.pauseOffScreen of
                Just given ->
                    [ f32 given.minX, f32 given.minY, f32 given.minZ, f32 given.catchUp, f32 given.maxX, f32 given.maxY, f32 given.maxZ, u32 1 ]

                Nothing ->
                    [ f32 0, f32 0, f32 0, f32 0, f32 0, f32 0, f32 0, u32 0 ]

        placement : Types.Transformation -> List Encode.Encoder
        placement t =
            [ f32 t.ix
            , f32 t.iy
            , f32 t.iz
            , f32 t.scale
            , f32 t.jx
            , f32 t.jy
            , f32 t.jz
            , u32
                (if effect.local then
                    1

                 else
                    0
                )
            , f32 t.kx
            , f32 t.ky
            , f32 t.kz
            , f32 0
            , f32 t.px
            , f32 t.py
            , f32 t.pz
            , f32 0
            ]
    in
    if Types.particleShape effect /= system.shape then
        Types.Entity EmptyNode

    else
        Types.Entity
            (ParticleNode
                { system = system
                , sorted = sorted
                , frame =
                    \transformation ->
                        Encode.encode
                            (Encode.sequence
                                ([ f32 (clamp 0 0.1 (Duration.inSeconds arguments.deltaTime))
                                 , f32 effect.rate
                                 , u32 collide
                                 , f32 bounciness
                                 , f32 friction
                                 , u32 (List.length values)
                                 , u32 style.kind
                                 , f32 style.softness
                                 , u32 system.maxParticles
                                 , u32
                                    (if sorted then
                                        1

                                     else
                                        0
                                    )
                                 , f32 style.luminance
                                 , f32 effect.prewarm
                                 ]
                                    ++ bounds
                                    ++ placement transformation
                                    ++ List.map f32 values
                                )
                            )
                }
            )



-- SHADOWS


{-| Which parts of an object to draw: the object itself, its shadow, or both.
-}
type alias Selection =
    { object : Bool
    , shadow : Bool
    }


withShadow : Selection -> Entity id coordinates -> Entity id coordinates -> Entity id coordinates
withShadow selection object shadowOfObject =
    case ( selection.object, selection.shadow ) of
        ( True, True ) ->
            group [ object, shadowOfObject ]

        ( True, False ) ->
            object

        ( False, True ) ->
            shadowOfObject

        ( False, False ) ->
            empty


shadowEntity : Bounds -> GeometryRef -> VertexKind -> Mat4 -> Entity id coordinates
shadowEntity bounds geometry vertexKind vertexPositions =
    let
        draw =
            baseDraw (constantMaterial ConstantMaterial (Vec4 0 0 0 1) AlwaysOpaque) False geometry vertexKind KeepBackFaces
    in
    Types.Entity (ShadowNode bounds { draw | vertexPositions = vertexPositions })


{-| The bounds of one of the built-in meshes, before scaling.
-}
primitiveBounds : Mesh coordinates attributes -> Bounds
primitiveBounds givenMesh =
    case meshInfo givenMesh of
        Just info ->
            toBounds info.boundingBox

        Nothing ->
            { centerPoint = { x = 0, y = 0, z = 0 }, halfX = 0, halfY = 0, halfZ = 0 }


shadow : Types.Shadow coordinates -> Entity id coordinates
shadow givenShadow =
    case givenShadow of
        Types.EmptyShadow ->
            empty

        Types.Shadow boundingBox _ buffers ->
            shadowEntity (toBounds boundingBox) (MeshGeometry buffers) ShadowMeshVertex Math.Matrix4.identity



-- GROUPING AND TRANSFORMING


collectNodes : List (Entity id coordinates) -> List (Node id) -> List (Node id)
collectNodes drawables accumulated =
    case drawables of
        [] ->
            accumulated

        (Types.Entity node) :: rest ->
            collectNodes rest (node :: accumulated)


group : List (Entity id coordinates) -> Entity id coordinates
group drawables =
    Types.Entity (Group (collectNodes drawables []))


morph : List Float -> Entity id coordinates -> Entity id coordinates
morph weights (Types.Entity node) =
    Types.Entity (morphNode weights node)


morphNode : List Float -> Node id -> Node id
morphNode weights node =
    let
        withWeights draw =
            { draw | morphWeights = weights }
    in
    case node of
        EmptyNode ->
            EmptyNode

        Transformed transformation underlyingNode ->
            Transformed transformation (morphNode weights underlyingNode)

        PreScaled scalingFactors underlyingNode ->
            PreScaled scalingFactors (morphNode weights underlyingNode)

        OpaqueMeshNode bounds draw ->
            OpaqueMeshNode bounds (withWeights draw)

        TransparentMeshNode bounds draw ->
            TransparentMeshNode bounds (withWeights draw)

        PointNode bounds draw ->
            PointNode bounds draw

        LateNode bounds draw batch ->
            LateNode bounds draw batch

        FacingCamera givenBillboard childNode ->
            FacingCamera givenBillboard (morphNode weights childNode)

        ShadowNode bounds draw ->
            ShadowNode bounds (withWeights draw)

        Group childNodes ->
            Group (List.map (morphNode weights) childNodes)

        Instanced givenInstances childNode ->
            Instanced givenInstances (morphNode weights childNode)

        Pickable name childNode ->
            Pickable name (morphNode weights childNode)

        Clipped plane childNode ->
            Clipped plane (morphNode weights childNode)

        ScreenSurface surface childNode ->
            ScreenSurface surface (morphNode weights childNode)

        Outlined style childNode ->
            Outlined style (morphNode weights childNode)

        Decal childNode ->
            Decal (morphNode weights childNode)

        RenderToTexture view ->
            RenderToTexture view

        ReflectionProbeNode probe ->
            ReflectionProbeNode probe

        Computed job childNode ->
            Computed job (morphNode weights childNode)

        StatisticsNode ->
            StatisticsNode

        ParticleNode draw ->
            ParticleNode draw

        FogNode fog ->
            FogNode fog

        CloudsNode givenClouds ->
            CloudsNode givenClouds

        WaterNode givenWater ->
            WaterNode givenWater

        GlobalIlluminationNode settings ->
            GlobalIlluminationNode settings


skin : Bool -> List Mat4 -> List (Maybe Types.SkeletonJoint) -> Entity id coordinates -> Entity id coordinates
skin dualQuaternion joints skeleton (Types.Entity node) =
    Types.Entity (skinNode dualQuaternion joints skeleton node)


{-| Give the draws of skinnable meshes their joints, and grow their bounds to
contain the mesh moved by any of the joints (each vertex ends up within the
bounds moved by one of its joints, since it's a weighted average of those).
-}
skinNode : Bool -> List Mat4 -> List (Maybe Types.SkeletonJoint) -> Node id -> Node id
skinNode dualQuaternion joints skeleton node =
    let
        withJoints draw =
            { draw | joints = joints, dualQuaternionSkinning = dualQuaternion, skeleton = skeleton }

        skinnedBounds bounds =
            case joints of
                [] ->
                    bounds

                first :: rest ->
                    List.foldl (\joint acc -> unionBounds acc (transformBounds joint bounds)) (transformBounds first bounds) rest
    in
    case node of
        EmptyNode ->
            EmptyNode

        Transformed transformation underlyingNode ->
            Transformed transformation (skinNode dualQuaternion joints skeleton underlyingNode)

        PreScaled scalingFactors underlyingNode ->
            PreScaled scalingFactors (skinNode dualQuaternion joints skeleton underlyingNode)

        OpaqueMeshNode bounds draw ->
            OpaqueMeshNode (skinnedBounds bounds) (withJoints draw)

        TransparentMeshNode bounds draw ->
            TransparentMeshNode (skinnedBounds bounds) (withJoints draw)

        PointNode bounds draw ->
            PointNode bounds draw

        LateNode bounds draw batch ->
            LateNode bounds draw batch

        FacingCamera givenBillboard childNode ->
            FacingCamera givenBillboard (skinNode dualQuaternion joints skeleton childNode)

        ShadowNode bounds draw ->
            ShadowNode (skinnedBounds bounds) (withJoints draw)

        Group childNodes ->
            Group (List.map (skinNode dualQuaternion joints skeleton) childNodes)

        Instanced givenInstances childNode ->
            Instanced givenInstances (skinNode dualQuaternion joints skeleton childNode)

        Pickable name childNode ->
            Pickable name (skinNode dualQuaternion joints skeleton childNode)

        Clipped plane childNode ->
            Clipped plane (skinNode dualQuaternion joints skeleton childNode)

        ScreenSurface surface childNode ->
            ScreenSurface surface (skinNode dualQuaternion joints skeleton childNode)

        Outlined style childNode ->
            Outlined style (skinNode dualQuaternion joints skeleton childNode)

        Decal childNode ->
            Decal (skinNode dualQuaternion joints skeleton childNode)

        RenderToTexture view ->
            RenderToTexture view

        ReflectionProbeNode probe ->
            ReflectionProbeNode probe

        Computed job childNode ->
            Computed job (skinNode dualQuaternion joints skeleton childNode)

        StatisticsNode ->
            StatisticsNode

        ParticleNode draw ->
            ParticleNode draw

        FogNode fog ->
            FogNode fog

        CloudsNode givenClouds ->
            CloudsNode givenClouds

        WaterNode givenWater ->
            WaterNode givenWater

        GlobalIlluminationNode settings ->
            GlobalIlluminationNode settings


transformBounds : Mat4 -> Bounds -> Bounds
transformBounds matrix bounds =
    let
        m =
            matrix

        c =
            bounds.centerPoint
    in
    { centerPoint =
        { x = m.m11 * c.x + m.m12 * c.y + m.m13 * c.z + m.m14
        , y = m.m21 * c.x + m.m22 * c.y + m.m23 * c.z + m.m24
        , z = m.m31 * c.x + m.m32 * c.y + m.m33 * c.z + m.m34
        }
    , halfX = abs m.m11 * bounds.halfX + abs m.m12 * bounds.halfY + abs m.m13 * bounds.halfZ
    , halfY = abs m.m21 * bounds.halfX + abs m.m22 * bounds.halfY + abs m.m23 * bounds.halfZ
    , halfZ = abs m.m31 * bounds.halfX + abs m.m32 * bounds.halfY + abs m.m33 * bounds.halfZ
    }


unionBounds : Bounds -> Bounds -> Bounds
unionBounds a b =
    let
        range center halfA otherCenter halfB =
            let
                low =
                    min (center - halfA) (otherCenter - halfB)

                high =
                    max (center + halfA) (otherCenter + halfB)
            in
            ( 0.5 * (low + high), 0.5 * (high - low) )

        ( x, hx ) =
            range a.centerPoint.x a.halfX b.centerPoint.x b.halfX

        ( y, hy ) =
            range a.centerPoint.y a.halfY b.centerPoint.y b.halfY

        ( z, hz ) =
            range a.centerPoint.z a.halfZ b.centerPoint.z b.halfZ
    in
    { centerPoint = { x = x, y = y, z = z }, halfX = hx, halfY = hy, halfZ = hz }


preScale : ( Float, Float, Float ) -> Entity id coordinates -> Entity id coordinates
preScale scalingFactors (Types.Entity node) =
    Types.Entity (preScaleNode scalingFactors node)


{-| Scale a node along the axes of the meshes inside it, before any
transformation. The scaling is applied to the meshes' bounds and draws as the
scene is collected (see `Scene3d.collectDraws`), rather than by rebuilding the
node, since glTF scenes scale thousands of meshes this way in every frame.
-}
preScaleNode : ( Float, Float, Float ) -> Node id -> Node id
preScaleNode scalingFactors node =
    case node of
        EmptyNode ->
            EmptyNode

        PreScaled existing childNode ->
            PreScaled (multiplyScales scalingFactors existing) childNode

        _ ->
            PreScaled scalingFactors node


multiplyScales : ( Float, Float, Float ) -> ( Float, Float, Float ) -> ( Float, Float, Float )
multiplyScales ( a, b, c ) ( x, y, z ) =
    ( a * x, b * y, c * z )


preScaleBounds : ( Float, Float, Float ) -> Bounds -> Bounds
preScaleBounds ( scaleX, scaleY, scaleZ ) bounds =
    if scaleX == 1 && scaleY == 1 && scaleZ == 1 then
        bounds

    else
        let
            originalCenterPoint =
                bounds.centerPoint
        in
        { centerPoint =
            { x = scaleX * originalCenterPoint.x
            , y = scaleY * originalCenterPoint.y
            , z = scaleZ * originalCenterPoint.z
            }
        , halfX = scaleX * bounds.halfX
        , halfY = scaleY * bounds.halfY
        , halfZ = scaleZ * bounds.halfZ
        }


transformBy : Transformation -> Entity id coordinates1 -> Entity id coordinates2
transformBy transformation (Types.Entity node) =
    case node of
        EmptyNode ->
            empty

        Transformed existingTransformation underlyingNode ->
            Types.Entity (Transformed (Transformation.compose existingTransformation transformation) underlyingNode)

        _ ->
            Types.Entity (Transformed transformation node)


rotateAround : Axis3d Meters coordinates -> Angle -> Entity id coordinates -> Entity id coordinates
rotateAround axis angle givenDrawable =
    transformBy (Transformation.rotateAround axis angle) givenDrawable


translateBy : Vector3d Meters coordinates -> Entity id coordinates -> Entity id coordinates
translateBy displacement givenDrawable =
    transformBy (Transformation.translateBy displacement) givenDrawable


translateIn : Direction3d coordinates -> Length -> Entity id coordinates -> Entity id coordinates
translateIn direction distance drawable =
    translateBy (Vector3d.withLength distance direction) drawable


mirrorAcross : Plane3d Meters coordinates -> Entity id coordinates -> Entity id coordinates
mirrorAcross plane givenDrawable =
    transformBy (Transformation.mirrorAcross plane) givenDrawable


{-| Keep the part of an entity on the side of a plane its normal points to
(see `Scene3d.clip`).
-}
clip : Plane3d Meters coordinates -> Entity id coordinates -> Entity id coordinates
clip plane (Types.Entity node) =
    case node of
        EmptyNode ->
            empty

        _ ->
            let
                origin =
                    Point3d.toMeters (Plane3d.originPoint plane)

                normal =
                    Direction3d.unwrap (Plane3d.normalDirection plane)
            in
            Types.Entity
                (Clipped
                    { px = origin.x
                    , py = origin.y
                    , pz = origin.z
                    , nx = normal.x
                    , ny = normal.y
                    , nz = normal.z
                    }
                    node
                )


relativeTo : Frame3d Meters globalCoordinates { defines : localCoordinates } -> Entity id globalCoordinates -> Entity id localCoordinates
relativeTo frame givenDrawable =
    transformBy (Transformation.relativeTo frame) givenDrawable


placeIn : Frame3d Meters globalCoordinates { defines : localCoordinates } -> Entity id localCoordinates -> Entity id globalCoordinates
placeIn frame givenDrawable =
    transformBy (Transformation.placeIn frame) givenDrawable


scaleAbout : Point3d Meters coordinates -> Float -> Entity id coordinates -> Entity id coordinates
scaleAbout centerPoint scale givenDrawable =
    transformBy (Transformation.scaleAbout centerPoint scale) givenDrawable


premultiplyColor : Vec4 -> Vec4
premultiplyColor color =
    let
        { x, y, z, w } =
            color
    in
    Vec4 (x * w) (y * w) (z * w) w


{-| Copies of an entity, one per transformation, drawn with instancing.
-}
instances : List Transformation -> Entity id localCoordinates -> Entity id coordinates
instances transformations (Types.Entity node) =
    case ( transformations, node ) of
        ( [], _ ) ->
            empty

        ( _, EmptyNode ) ->
            empty

        _ ->
            let
                count =
                    min Types.maxInstances (List.length transformations)

                used =
                    List.take count transformations
            in
            Types.Entity
                (Instanced
                    { count = count
                    , transformations = used
                    , data = Encode.encode (Encode.sequence (List.map encodeInstance used))
                    , bounds = instancesBounds used (nodeRadius Transformation.identity node)
                    }
                    node
                )


{-| An instance's transformation as a column-major matrix, including scale.
-}
encodeInstance : Transformation -> Encode.Encoder
encodeInstance t =
    let
        f value =
            Encode.float32 LE value

        s =
            t.scale
    in
    Encode.sequence
        [ f (s * t.ix)
        , f (s * t.iy)
        , f (s * t.iz)
        , f 0
        , f (s * t.jx)
        , f (s * t.jy)
        , f (s * t.jz)
        , f 0
        , f (s * t.kx)
        , f (s * t.ky)
        , f (s * t.kz)
        , f 0
        , f t.px
        , f t.py
        , f t.pz
        , f 1
        ]


{-| Bounds enclosing every copy: the box around the copies' origins, grown by
the farthest the entity reaches from its own origin.
-}
instancesBounds : List Transformation -> Float -> Bounds
instancesBounds transformations radius =
    let
        step t current =
            { minX = min current.minX t.px
            , maxX = max current.maxX t.px
            , minY = min current.minY t.py
            , maxY = max current.maxY t.py
            , minZ = min current.minZ t.pz
            , maxZ = max current.maxZ t.pz
            , maxScale = max current.maxScale (abs t.scale)
            }

        initial =
            { minX = 1 / 0, maxX = -1 / 0, minY = 1 / 0, maxY = -1 / 0, minZ = 1 / 0, maxZ = -1 / 0, maxScale = 0 }

        box =
            List.foldl step initial transformations

        reach =
            box.maxScale * radius
    in
    { centerPoint = { x = (box.minX + box.maxX) / 2, y = (box.minY + box.maxY) / 2, z = (box.minZ + box.maxZ) / 2 }
    , halfX = (box.maxX - box.minX) / 2 + reach
    , halfY = (box.maxY - box.minY) / 2 + reach
    , halfZ = (box.maxZ - box.minZ) / 2 + reach
    }


{-| How far from its origin a node reaches (through the bounding spheres of
its meshes).
-}
nodeRadius : Transformation -> Node id -> Float
nodeRadius =
    nodeRadiusWith ( 1, 1, 1 )


nodeRadiusWith : ( Float, Float, Float ) -> Transformation -> Node id -> Float
nodeRadiusWith scalingFactors t node =
    let
        sphereReach bounds =
            scaledSphereReach (preScaleBounds scalingFactors bounds)

        scaledSphereReach bounds =
            let
                c =
                    bounds.centerPoint

                x =
                    t.px + t.scale * (c.x * t.ix + c.y * t.jx + c.z * t.kx)

                y =
                    t.py + t.scale * (c.x * t.iy + c.y * t.jy + c.z * t.ky)

                z =
                    t.pz + t.scale * (c.x * t.iz + c.y * t.jz + c.z * t.kz)
            in
            sqrt (x * x + y * y + z * z) + abs t.scale * sqrt (bounds.halfX * bounds.halfX + bounds.halfY * bounds.halfY + bounds.halfZ * bounds.halfZ)
    in
    case node of
        EmptyNode ->
            0

        OpaqueMeshNode bounds _ ->
            sphereReach bounds

        TransparentMeshNode bounds _ ->
            sphereReach bounds

        PointNode bounds _ ->
            sphereReach bounds

        LateNode bounds _ _ ->
            sphereReach bounds

        FacingCamera givenBillboard childNode ->
            -- turned to face any direction (for billboards sized in pixels,
            -- this treats a pixel as a meter)
            sphereReach { centerPoint = givenBillboard.anchor, halfX = 0, halfY = 0, halfZ = 0 }
                + abs t.scale
                * nodeRadiusWith scalingFactors Transformation.identity childNode

        ShadowNode bounds _ ->
            sphereReach bounds

        Group childNodes ->
            List.foldl (\child reach -> max reach (nodeRadiusWith scalingFactors t child)) 0 childNodes

        Transformed transformation childNode ->
            nodeRadiusWith scalingFactors (Transformation.compose transformation t) childNode

        PreScaled innerScalingFactors childNode ->
            nodeRadiusWith (multiplyScales scalingFactors innerScalingFactors) t childNode

        Instanced givenInstances _ ->
            scaledSphereReach givenInstances.bounds

        Pickable _ childNode ->
            nodeRadiusWith scalingFactors t childNode

        Clipped _ childNode ->
            nodeRadiusWith scalingFactors t childNode

        ScreenSurface _ childNode ->
            nodeRadiusWith scalingFactors t childNode

        Outlined _ childNode ->
            nodeRadiusWith scalingFactors t childNode

        Decal childNode ->
            nodeRadiusWith scalingFactors t childNode

        -- (a render target's view isn't in the scene)
        RenderToTexture _ ->
            0

        ReflectionProbeNode _ ->
            0

        Computed _ childNode ->
            nodeRadiusWith scalingFactors t childNode

        StatisticsNode ->
            0

        ParticleNode _ ->
            0

        FogNode _ ->
            0

        CloudsNode _ ->
            0

        WaterNode _ ->
            0

        GlobalIlluminationNode _ ->
            0


{-| Give an entity an id for picking (see `Scene3d.withId`). Empty entities
stay empty, since there's nothing in them to hit.
-}
withId : id -> Entity id coordinates -> Entity id coordinates
withId id (Types.Entity node) =
    case node of
        EmptyNode ->
            empty

        _ ->
            Types.Entity (Pickable id node)


{-| Change the ids of an entity (see `Scene3d.mapId`).
-}
mapId : (a -> b) -> Entity a coordinates -> Entity b coordinates
mapId f (Types.Entity node) =
    Types.Entity (mapNodeId f node)


{-| An entity with its ids left out, so of any id type (for entities made
without ids, like glTF models, kept in types without an id type).
-}
withoutIds : Entity a coordinates -> Entity b coordinates
withoutIds (Types.Entity node) =
    Types.Entity (retypeNode Nothing node)


mapNodeId : (a -> b) -> Node a -> Node b
mapNodeId f node =
    retypeNode (Just f) node


{-| Change the ids of a node, or (with `Nothing`) leave them out.
-}
retypeNode : Maybe (a -> b) -> Node a -> Node b
retypeNode maybeF node =
    case node of
        EmptyNode ->
            EmptyNode

        OpaqueMeshNode bounds draw ->
            OpaqueMeshNode bounds draw

        TransparentMeshNode bounds draw ->
            TransparentMeshNode bounds draw

        PointNode bounds draw ->
            PointNode bounds draw

        LateNode bounds draw batch ->
            LateNode bounds draw batch

        FacingCamera facing childNode ->
            FacingCamera facing (retypeNode maybeF childNode)

        ShadowNode bounds draw ->
            ShadowNode bounds draw

        Group childNodes ->
            Group (List.map (retypeNode maybeF) childNodes)

        Transformed transformation childNode ->
            Transformed transformation (retypeNode maybeF childNode)

        PreScaled scales childNode ->
            PreScaled scales (retypeNode maybeF childNode)

        Instanced givenInstances childNode ->
            Instanced givenInstances (retypeNode maybeF childNode)

        Clipped plane childNode ->
            Clipped plane (retypeNode maybeF childNode)

        ScreenSurface surface childNode ->
            ScreenSurface surface (retypeNode maybeF childNode)

        Outlined style childNode ->
            Outlined style (retypeNode maybeF childNode)

        Decal childNode ->
            Decal (retypeNode maybeF childNode)

        RenderToTexture view ->
            RenderToTexture
                { target = view.target
                , camera = view.camera
                , clipDepth = view.clipDepth
                , lights = view.lights
                , numShadowCasters = view.numShadowCasters
                , environment = view.environment
                , exposure = view.exposure
                , toneMapping = view.toneMapping
                , whiteBalance = view.whiteBalance
                , background = view.background
                , entities = retypeNode maybeF view.entities
                }

        ReflectionProbeNode probe ->
            ReflectionProbeNode probe

        Pickable id childNode ->
            case maybeF of
                Just f ->
                    Pickable (f id) (retypeNode maybeF childNode)

                Nothing ->
                    retypeNode maybeF childNode

        Computed job childNode ->
            Computed job (retypeNode maybeF childNode)

        ParticleNode draw ->
            ParticleNode draw

        StatisticsNode ->
            StatisticsNode

        FogNode fog ->
            FogNode fog

        CloudsNode givenClouds ->
            CloudsNode givenClouds

        WaterNode givenWater ->
            WaterNode givenWater

        GlobalIlluminationNode settings ->
            GlobalIlluminationNode settings



-- SPRITES, TEXT AND THICK LINES


{-| A rectangle in the XY plane centered on the origin, with texture
coordinates from (0, 0) at its bottom left to (1, 1) at its top right, drawn
after opaque objects so that see-through parts of its texture blend.
-}
sprite : { shadow : Bool } -> Material.Textured coordinates -> { width : Length, height : Length } -> Entity id coordinates
sprite selection givenMaterial { width, height } =
    let
        material =
            resolveMaterial givenMaterial

        halfWidth =
            Length.inMeters width / 2

        halfHeight =
            Length.inMeters height / 2

        corners =
            [ Point3d.meters -halfWidth -halfHeight 0
            , Point3d.meters halfWidth -halfHeight 0
            , Point3d.meters halfWidth halfHeight 0
            , Point3d.meters -halfWidth halfHeight 0
            ]

        draw =
            baseDraw material True BuiltInQuad QuadVertex KeepBackFaces
    in
    case corners of
        [ p1, p2, p3, p4 ] ->
            if halfWidth == 0 || halfHeight == 0 || isInvisible material then
                empty

            else
                let
                    bounds =
                        toBounds (BoundingBox3d.hull p1 [ p2, p3, p4 ])

                    placedDraw =
                        { draw | vertexPositions = quadVertexPositions p1 p2 p3 p4 }

                    object =
                        if material.alphaCutoff > 0 then
                            -- cut out sprites are opaque, so they can be
                            -- drawn (and hide things) like any opaque object
                            Types.Entity (OpaqueMeshNode bounds placedDraw)

                        else
                            Types.Entity (LateNode bounds placedDraw Nothing)
                in
                withShadow { object = True, shadow = selection.shadow } object (cutoutQuadShadow bounds placedDraw)

        _ ->
            empty


isInvisible : ResolvedMaterial -> Bool
isInvisible material =
    material.opacity == FromColorAlpha && material.color.w == 0


type Alignment
    = AlignLeft
    | AlignCenter
    | AlignRight


{-| Lay out text in the XY plane: lines (separated by newlines) go down from
the first line's baseline along the X axis, aligned to the left of, around, or
to the right of the origin. `size` is the font size (the em size).
-}
text :
    Types.Font
    -> { material : Material.Uniform coordinates, size : Length, alignment : Alignment }
    -> String
    -> Entity id coordinates
text (Types.Font font) { material, size, alignment } string =
    let
        scale =
            Length.inMeters size / font.size

        layoutLine lineIndex line ( glyphs, count, box ) =
            let
                baseline =
                    -scale * font.lineHeight * toFloat lineIndex

                ( lineGlyphs, width ) =
                    String.foldl
                        (\char ( placed, ( penX, previous ) ) ->
                            let
                                code =
                                    Char.toCode char

                                kerning =
                                    previous
                                        |> Maybe.andThen (\previousCode -> Dict.get ( previousCode, code ) font.kernings)
                                        |> Maybe.withDefault 0
                            in
                            case Dict.get code font.glyphs of
                                Just glyph ->
                                    ( if glyph.width > 0 && glyph.height > 0 then
                                        ( penX + kerning, glyph ) :: placed

                                      else
                                        placed
                                    , ( penX + kerning + glyph.xAdvance, Just code )
                                    )

                                Nothing ->
                                    -- unknown characters are skipped
                                    ( placed, ( penX, previous ) )
                        )
                        ( [], ( 0, Nothing ) )
                        line
                        |> (\( placed, ( penX, _ ) ) -> ( List.reverse placed, penX ))

                shift =
                    case alignment of
                        AlignLeft ->
                            0

                        AlignCenter ->
                            -width / 2

                        AlignRight ->
                            -width
            in
            List.foldl
                (\( penX, glyph ) ( accumulated, n, current ) ->
                    let
                        x0 =
                            scale * (shift + penX + glyph.xOffset)

                        x1 =
                            x0 + scale * glyph.width

                        y1 =
                            baseline + scale * (font.base - glyph.yOffset)

                        y0 =
                            y1 - scale * glyph.height

                        u0 =
                            glyph.x / font.atlasWidth

                        u1 =
                            (glyph.x + glyph.width) / font.atlasWidth

                        -- the atlas has v = 0 at the top
                        vTop =
                            glyph.y / font.atlasHeight

                        vBottom =
                            (glyph.y + glyph.height) / font.atlasHeight
                    in
                    ( encodeBatchItem [ x0, y0, x1, y1, u0, vBottom, u1, vTop ] :: accumulated
                    , n + 1
                    , { minX = min current.minX x0
                      , maxX = max current.maxX x1
                      , minY = min current.minY y0
                      , maxY = max current.maxY y1
                      }
                    )
                )
                ( glyphs, count, box )
                lineGlyphs

        ( items, glyphCount, bounds ) =
            String.lines string
                |> List.indexedMap Tuple.pair
                |> List.foldl (\( index, line ) state -> layoutLine index line state)
                    ( [], 0, { minX = 1 / 0, maxX = -1 / 0, minY = 1 / 0, maxY = -1 / 0 } )

        resolved =
            resolveMaterial material

        draw =
            baseDraw resolved False BuiltInPoint GlyphVertex KeepBackFaces

        textures =
            draw.textures
    in
    if glyphCount == 0 || scale == 0 || isInvisible resolved then
        empty

    else
        Types.Entity
            (LateNode
                { centerPoint = { x = (bounds.minX + bounds.maxX) / 2, y = (bounds.minY + bounds.maxY) / 2, z = 0 }
                , halfX = (bounds.maxX - bounds.minX) / 2
                , halfY = (bounds.maxY - bounds.minY) / 2
                , halfZ = 0
                }
                (DrawMaterial.withMaterial
                    { draw
                        | textures = { textures | normalMap = Just font.atlas }
                        , normalMapType = 0
                        , distanceRange = font.distanceRange
                    }
                )
                (Just
                    { count = glyphCount
                    , data = Encode.encode (Encode.sequence (List.reverse items))
                    }
                )
            )


{-| A batch item (see `vsGlyph` and `vsThickLine`): up to four vec4s, padded
to `Types.batchItemSize`.
-}
encodeBatchItem : List Float -> Encode.Encoder
encodeBatchItem values =
    List.map (Encode.float32 LE) (List.take 16 (values ++ List.repeat 16 0))
        |> Encode.sequence


{-| Line segments of the given width in pixels, with round caps. Consecutive
segments that join (the end of one is the start of the next, including the
last and first segments) get round joins, without blending twice where they
overlap. Only plain materials are supported, like for points.
-}
thickLines : Quantity Float Pixels -> Material.Plain coordinates -> List (LineSegment3d Meters coordinates) -> Entity id coordinates
thickLines width givenMaterial segments =
    let
        material =
            resolveMaterial givenMaterial

        used =
            List.take Types.maxInstances segments
                |> List.map (LineSegment3d.endpoints >> Tuple.mapBoth Point3d.toMeters Point3d.toMeters)

        -- the segment before and after each one (wrapping around), if it joins
        neighbors =
            case ( List.head used, List.head (List.reverse used) ) of
                ( Just first, Just last ) ->
                    List.map3 (\previous current next -> ( previous, current, next ))
                        (last :: used)
                        used
                        (List.drop 1 used ++ [ first ])

                _ ->
                    []

        encodeSegment ( ( previousStart, previousEnd ), ( start, end ), ( nextStart, nextEnd ) ) =
            let
                joinsPrevious =
                    previousEnd == start

                joinsNext =
                    end == nextStart

                flag joins =
                    if joins then
                        1

                    else
                        0
            in
            encodeBatchItem
                [ start.x
                , start.y
                , start.z
                , flag joinsPrevious
                , end.x
                , end.y
                , end.z
                , flag joinsNext
                , previousStart.x
                , previousStart.y
                , previousStart.z
                , 1
                , nextEnd.x
                , nextEnd.y
                , nextEnd.z
                , 1
                ]

        points =
            List.concatMap (\( start, end ) -> [ Point3d.fromMeters start, Point3d.fromMeters end ]) used
    in
    case points of
        first :: rest ->
            if isPlainMaterial material && Pixels.toFloat width > 0 && not (isInvisible material) then
                let
                    draw =
                        baseDraw material False BuiltInPoint ThickLineVertex KeepBackFaces
                in
                Types.Entity
                    (LateNode (toBounds (BoundingBox3d.hull first rest))
                        { draw | pointRadius = Pixels.toFloat width / 2 }
                        (Just
                            { count = List.length used
                            , data = Encode.encode (Encode.sequence (List.map encodeSegment neighbors))
                            }
                        )
                    )

            else
                empty

        [] ->
            empty


{-| Turn an entity to face the camera, with its origin at the given point.
-}
billboard : Bool -> Maybe (Direction3d coordinates) -> Point3d Meters coordinates -> Entity id localCoordinates -> Entity id coordinates
billboard inPixels up anchor (Types.Entity node) =
    case node of
        EmptyNode ->
            empty

        _ ->
            Types.Entity (FacingCamera { anchor = Point3d.toMeters anchor, inPixels = inPixels, up = Maybe.map Direction3d.unwrap up } node)



-- DEBUG


{-| Show every mesh with a debug view instead of its shading (see
`Draw.debugView`).
-}
debugView : Int -> Entity id coordinates -> Entity id coordinates
debugView view (Types.Entity node) =
    Types.Entity (mapMeshDraws (\draw -> { draw | debugView = view }) node)


mapMeshDraws : (Draw -> Draw) -> Node id -> Node id
mapMeshDraws f node =
    case node of
        OpaqueMeshNode bounds draw ->
            OpaqueMeshNode bounds (f draw)

        TransparentMeshNode bounds draw ->
            TransparentMeshNode bounds (f draw)

        FacingCamera givenBillboard childNode ->
            FacingCamera givenBillboard (mapMeshDraws f childNode)

        Group childNodes ->
            Group (List.map (mapMeshDraws f) childNodes)

        Transformed transformation childNode ->
            Transformed transformation (mapMeshDraws f childNode)

        PreScaled scalingFactors childNode ->
            PreScaled scalingFactors (mapMeshDraws f childNode)

        Instanced givenInstances childNode ->
            Instanced givenInstances (mapMeshDraws f childNode)

        Pickable name childNode ->
            Pickable name (mapMeshDraws f childNode)

        Clipped plane childNode ->
            Clipped plane (mapMeshDraws f childNode)

        Computed job childNode ->
            Computed job (mapMeshDraws f childNode)

        ScreenSurface surface childNode ->
            ScreenSurface surface (mapMeshDraws f childNode)

        Outlined style childNode ->
            Outlined style (mapMeshDraws f childNode)

        Decal childNode ->
            Decal (mapMeshDraws f childNode)

        _ ->
            node


{-| Lines and points drawn over everything else (see `Draw.overlay`).
-}
overlay : Entity id coordinates -> Entity id coordinates
overlay (Types.Entity node) =
    let
        overlayNode current =
            case current of
                PointNode bounds draw ->
                    PointNode bounds { draw | overlay = True }

                LateNode bounds draw batch ->
                    LateNode bounds { draw | overlay = True } batch

                Group childNodes ->
                    Group (List.map overlayNode childNodes)

                Transformed transformation childNode ->
                    Transformed transformation (overlayNode childNode)

                PreScaled scalingFactors childNode ->
                    PreScaled scalingFactors (overlayNode childNode)

                _ ->
                    current
    in
    Types.Entity (overlayNode node)


debugLines : Float -> Color -> List (LineSegment3d Meters coordinates) -> Node id
debugLines width color segments =
    let
        (Types.Entity node) =
            thickLines (Pixels.float width) (Material.color color) segments
    in
    node


{-| The entity, with the bounding box of each of its meshes, points, lines and
text (green for opaque meshes, blue for transparent ones, orange for points,
lines and text), and of each set of instances (purple).
-}
debugBoundingBoxes : Entity id coordinates -> Entity id coordinates
debugBoundingBoxes (Types.Entity node) =
    Types.Entity (Group [ boundingBoxesOf node, node ])


boundingBoxesOf : Node id -> Node id
boundingBoxesOf =
    boundingBoxesWith ( 1, 1, 1 )


boundingBoxesWith : ( Float, Float, Float ) -> Node id -> Node id
boundingBoxesWith scalingFactors node =
    let
        box color bounds =
            debugLines 1.5 color (boxEdges (preScaleBounds scalingFactors bounds))

        recurse =
            boundingBoxesWith scalingFactors
    in
    case node of
        EmptyNode ->
            EmptyNode

        OpaqueMeshNode bounds _ ->
            box (Color.rgb 0.2 0.9 0.3) bounds

        TransparentMeshNode bounds _ ->
            box (Color.rgb 0.2 0.6 1) bounds

        PointNode bounds _ ->
            box (Color.rgb 1 0.6 0.1) bounds

        LateNode bounds _ _ ->
            box (Color.rgb 1 0.6 0.1) bounds

        FacingCamera givenBillboard childNode ->
            FacingCamera givenBillboard (recurse childNode)

        ShadowNode _ _ ->
            EmptyNode

        Group childNodes ->
            Group (List.map recurse childNodes)

        Transformed transformation childNode ->
            Transformed transformation (recurse childNode)

        PreScaled innerScalingFactors childNode ->
            boundingBoxesWith (multiplyScales scalingFactors innerScalingFactors) childNode

        Instanced givenInstances childNode ->
            Group
                [ Instanced givenInstances (recurse childNode)
                , debugLines 1.5 (Color.rgb 0.75 0.35 1) (boxEdges givenInstances.bounds)
                ]

        Pickable _ childNode ->
            -- the boxes can't be picked
            recurse childNode

        Clipped _ childNode ->
            recurse childNode

        ScreenSurface _ childNode ->
            recurse childNode

        Outlined _ childNode ->
            recurse childNode

        Decal childNode ->
            recurse childNode

        RenderToTexture _ ->
            EmptyNode

        ReflectionProbeNode _ ->
            EmptyNode

        Computed _ childNode ->
            recurse childNode

        StatisticsNode ->
            EmptyNode

        ParticleNode _ ->
            EmptyNode

        FogNode _ ->
            EmptyNode

        CloudsNode _ ->
            EmptyNode

        WaterNode _ ->
            EmptyNode

        GlobalIlluminationNode _ ->
            EmptyNode


boxEdges : Bounds -> List (LineSegment3d Meters coordinates)
boxEdges { centerPoint, halfX, halfY, halfZ } =
    let
        corner sx sy sz =
            Point3d.meters (centerPoint.x + sx * halfX) (centerPoint.y + sy * halfY) (centerPoint.z + sz * halfZ)

        edge ( a, b, c ) ( d, e, f ) =
            LineSegment3d.from (corner a b c) (corner d e f)
    in
    List.map (\( from, to ) -> edge from to)
        [ ( ( -1, -1, -1 ), ( 1, -1, -1 ) )
        , ( ( 1, -1, -1 ), ( 1, 1, -1 ) )
        , ( ( 1, 1, -1 ), ( -1, 1, -1 ) )
        , ( ( -1, 1, -1 ), ( -1, -1, -1 ) )
        , ( ( -1, -1, 1 ), ( 1, -1, 1 ) )
        , ( ( 1, -1, 1 ), ( 1, 1, 1 ) )
        , ( ( 1, 1, 1 ), ( -1, 1, 1 ) )
        , ( ( -1, 1, 1 ), ( -1, -1, 1 ) )
        , ( ( -1, -1, -1 ), ( -1, -1, 1 ) )
        , ( ( 1, -1, -1 ), ( 1, -1, 1 ) )
        , ( ( 1, 1, -1 ), ( 1, 1, 1 ) )
        , ( ( -1, 1, -1 ), ( -1, 1, 1 ) )
        ]


{-| The entity, with the skeleton of each skinned mesh drawn over it: a line
from each joint to its parent, and the joint's axes (X red, Y green, Z blue).
Joints made with `Scene3d.jointFromMatrix` don't say where they are, so they
are left out.
-}
debugSkeleton : Entity id coordinates -> Entity id coordinates
debugSkeleton (Types.Entity node) =
    Types.Entity (Group [ node, skeletonsOf node ])


skeletonsOf : Node id -> Node id
skeletonsOf node =
    case node of
        OpaqueMeshNode _ draw ->
            skeletonNode draw.skeleton

        TransparentMeshNode _ draw ->
            skeletonNode draw.skeleton

        FacingCamera givenBillboard childNode ->
            FacingCamera givenBillboard (skeletonsOf childNode)

        Group childNodes ->
            let
                -- the meshes of a group often share a skeleton, draw it once
                meshSkeleton child =
                    case child of
                        OpaqueMeshNode _ draw ->
                            Just draw.skeleton

                        TransparentMeshNode _ draw ->
                            Just draw.skeleton

                        _ ->
                            Nothing

                skeletons =
                    List.foldl
                        (\child found ->
                            case meshSkeleton child of
                                Just skeleton ->
                                    if List.any (sameSkeleton skeleton) found then
                                        found

                                    else
                                        skeleton :: found

                                Nothing ->
                                    found
                        )
                        []
                        childNodes

                others =
                    List.filter (\child -> meshSkeleton child == Nothing) childNodes
            in
            Group (List.map skeletonNode skeletons ++ List.map skeletonsOf others)

        Transformed transformation childNode ->
            Transformed transformation (skeletonsOf childNode)

        PreScaled _ childNode ->
            -- the joints are where the joint matrices put them, unscaled
            skeletonsOf childNode

        Instanced givenInstances childNode ->
            Instanced givenInstances (skeletonsOf childNode)

        Pickable _ childNode ->
            skeletonsOf childNode

        Clipped _ childNode ->
            skeletonsOf childNode

        Computed _ childNode ->
            skeletonsOf childNode

        _ ->
            EmptyNode


sameSkeleton : List (Maybe Types.SkeletonJoint) -> List (Maybe Types.SkeletonJoint) -> Bool
sameSkeleton a b =
    let
        summary skeleton =
            List.map (Maybe.map (\joint -> ( joint.frame, joint.parent ))) skeleton
    in
    List.length a == List.length b && summary a == summary b


type alias XYZ =
    { x : Float, y : Float, z : Float }


skeletonNode : List (Maybe Types.SkeletonJoint) -> Node id
skeletonNode skeleton =
    let
        joints =
            List.filterMap identity skeleton

        indexed =
            Dict.fromList (List.indexedMap Tuple.pair skeleton)

        origin frame =
            let
                m =
                    frame
            in
            { x = m.m14, y = m.m24, z = m.m34 }

        bones =
            List.filterMap
                (\joint ->
                    case joint.parent |> Maybe.andThen (\parent -> Dict.get parent indexed) |> Maybe.andThen identity of
                        Just parent ->
                            Just ( origin parent.frame, origin joint.frame )

                        Nothing ->
                            Nothing
                )
                joints

        boneLengths =
            List.map (\( a, b ) -> pointDistance a b) bones
                |> List.filter (\length -> length > 0)

        origins =
            List.map (.frame >> origin) joints

        extent =
            case origins of
                first :: rest ->
                    let
                        span f =
                            List.foldl (\p ( low, high ) -> ( min low (f p), max high (f p) )) ( f first, f first ) rest
                                |> (\( low, high ) -> high - low)
                    in
                    max (span .x) (max (span .y) (span .z))

                [] ->
                    0

        -- how long the drawn axes are
        size =
            if not (List.isEmpty boneLengths) then
                0.3 * List.sum boneLengths / toFloat (List.length boneLengths)

            else if extent > 0 then
                0.2 * extent

            else
                0.1

        -- one of each joint's axes (column 1, 2 or 3 of its frame)
        axes column =
            List.map
                (\joint ->
                    let
                        m =
                            joint.frame

                        o =
                            origin joint.frame

                        direction =
                            case column of
                                1 ->
                                    { x = m.m11, y = m.m21, z = m.m31 }

                                2 ->
                                    { x = m.m12, y = m.m22, z = m.m32 }

                                _ ->
                                    { x = m.m13, y = m.m23, z = m.m33 }
                    in
                    segment o (add o (scaleTo size direction))
                )
                joints

        (Types.Entity points) =
            overlay
                (group
                    (List.map (\p -> point (Pixels.float 3) (Material.color Color.white) (Point3d.fromMeters p)) (List.take 256 origins))
                )

        (Types.Entity lines) =
            overlay
                (Types.Entity
                    (Group
                        [ debugLines 2.5 (Color.rgb 1 0.8 0.1) (List.map (\( a, b ) -> segment a b) bones)
                        , debugLines 1.5 (Color.rgb 1 0.2 0.2) (axes 1)
                        , debugLines 1.5 (Color.rgb 0.2 1 0.2) (axes 2)
                        , debugLines 1.5 (Color.rgb 0.3 0.5 1) (axes 3)
                        ]
                    )
                )
    in
    if List.isEmpty joints then
        EmptyNode

    else
        Group [ lines, points ]


segment : XYZ -> XYZ -> LineSegment3d Meters coordinates
segment a b =
    LineSegment3d.from (Point3d.fromMeters a) (Point3d.fromMeters b)


add : XYZ -> XYZ -> XYZ
add a b =
    { x = a.x + b.x, y = a.y + b.y, z = a.z + b.z }


scaleBy : Float -> XYZ -> XYZ
scaleBy k a =
    { x = k * a.x, y = k * a.y, z = k * a.z }


scaleTo : Float -> XYZ -> XYZ
scaleTo length a =
    let
        norm =
            sqrt (a.x * a.x + a.y * a.y + a.z * a.z)
    in
    if norm > 0 then
        scaleBy (length / norm) a

    else
        a


pointDistance : XYZ -> XYZ -> Float
pointDistance a b =
    sqrt ((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2 + (a.z - b.z) ^ 2)


cross : XYZ -> XYZ -> XYZ
cross a b =
    { x = a.y * b.z - a.z * b.y, y = a.z * b.x - a.x * b.z, z = a.x * b.y - a.y * b.x }


{-| Two unit vectors perpendicular to a unit vector and each other.
-}
perpendiculars : XYZ -> ( XYZ, XYZ )
perpendiculars d =
    let
        helper =
            if abs d.z < 0.9 then
                { x = 0, y = 0, z = 1 }

            else
                { x = 1, y = 0, z = 0 }

        u =
            scaleTo 1 (cross d helper)
    in
    ( u, cross d u )


{-| A circle of line segments around `center`, in the plane of `u` and `v`.
-}
circle : XYZ -> Float -> ( XYZ, XYZ ) -> List (LineSegment3d Meters coordinates)
circle center radius ( u, v ) =
    let
        at i =
            let
                angle =
                    2 * pi * toFloat i / 32
            in
            add center (add (scaleBy (radius * cos angle) u) (scaleBy (radius * sin angle) v))
    in
    List.map (\i -> segment (at i) (at (i + 1))) (List.range 0 31)


{-| A drawing of a light, drawn over everything else in the light's color
(thicker for lights that cast shadows): a point light as a ball of circles, a
spot light as its cone and a directional light as arrows (at the origin,
pointing the way the light shines). `size` is the radius of the ball, the
length of the cone's sides and the length of the arrows. Soft lighting isn't
drawn.
-}
debugLight : Length -> Types.Light coordinates castsShadows -> Entity id coordinates
debugLight givenSize (Types.Light light) =
    let
        size =
            Length.inMeters givenSize

        brightest =
            max light.r (max light.g light.b)

        color =
            if brightest > 0 then
                Color.rgb (light.r / brightest) (light.g / brightest) (light.b / brightest)

            else
                Color.white

        width =
            if light.castsShadows then
                3

            else
                1.5

        position =
            { x = light.x, y = light.y, z = light.z }

        x =
            { x = 1, y = 0, z = 0 }

        y =
            { x = 0, y = 1, z = 0 }

        z =
            { x = 0, y = 0, z = 1 }

        lines segments =
            overlay (Types.Entity (debugLines width color segments))
    in
    if light.type_ == 2 then
        -- point light
        lines
            (circle position (0.5 * size) ( x, y )
                ++ circle position (0.5 * size) ( y, z )
                ++ circle position (0.5 * size) ( z, x )
                ++ List.map
                    (\direction -> segment (add position (scaleBy (0.6 * size) direction)) (add position (scaleBy size direction)))
                    [ x, y, z, scaleBy -1 x, scaleBy -1 y, scaleBy -1 z ]
            )

    else if light.type_ == 1 then
        -- directional light, stored as the direction towards the light
        let
            direction =
                scaleTo 1 { x = -light.x, y = -light.y, z = -light.z }

            ( u, v ) =
                perpendiculars direction

            arrow start =
                let
                    tip =
                        add start (scaleBy size direction)

                    back =
                        add tip (scaleBy (-0.2 * size) direction)
                in
                [ segment start tip
                , segment tip (add back (scaleBy (0.08 * size) u))
                , segment tip (add back (scaleBy (-0.08 * size) u))
                , segment tip (add back (scaleBy (0.08 * size) v))
                , segment tip (add back (scaleBy (-0.08 * size) v))
                ]

            ring =
                0.3 * size

            origin =
                { x = 0, y = 0, z = 0 }
        in
        lines
            (circle origin ring ( u, v )
                ++ List.concatMap arrow
                    [ origin
                    , scaleBy ring u
                    , scaleBy -ring u
                    , scaleBy ring v
                    , scaleBy -ring v
                    ]
            )

    else if light.type_ == 4 then
        -- spot light: the edge of its cone, and where it starts to fade out
        let
            direction =
                scaleTo 1 { x = light.dx, y = light.dy, z = light.dz }

            ( u, v ) =
                perpendiculars direction

            coneCircle cosine =
                let
                    sine =
                        sqrt (max 0 (1 - cosine * cosine))
                in
                ( add position (scaleBy (size * cosine) direction), size * sine )

            ( edgeCenter, edgeRadius ) =
                coneCircle light.cosCone

            ( innerCenter, innerRadius ) =
                coneCircle light.parameter

            rim angle =
                add edgeCenter (add (scaleBy (edgeRadius * cos angle) u) (scaleBy (edgeRadius * sin angle) v))
        in
        Types.Entity
            (Group
                [ debugLines width
                    color
                    (circle edgeCenter edgeRadius ( u, v )
                        ++ List.map (\i -> segment position (rim (toFloat i * pi / 2))) (List.range 0 3)
                        ++ [ segment position edgeCenter ]
                    )
                , debugLines 1 color (circle innerCenter innerRadius ( u, v ))
                ]
            )
            |> overlay

    else if light.type_ == 5 then
        -- tube light: its outline
        let
            halfAxis =
                { x = light.dx, y = light.dy, z = light.dz }

            ( u, v ) =
                perpendiculars (scaleTo 1 halfAxis)

            start =
                add position (scaleBy -1 halfAxis)

            end =
                add position halfAxis

            r =
                light.size
        in
        lines
            (circle start r ( u, v )
                ++ circle end r ( u, v )
                ++ List.map
                    (\offset -> segment (add start offset) (add end offset))
                    [ scaleBy r u, scaleBy -r u, scaleBy r v, scaleBy -r v ]
            )

    else if light.type_ == 6 then
        -- rectangle light: its outline, and the direction it shines in
        let
            u =
                { x = light.dx, y = light.dy, z = light.dz }

            v =
                { x = light.ex, y = light.ey, z = light.ez }

            corner a b =
                add position (add (scaleBy a u) (scaleBy b v))

            normal =
                scaleTo (0.5 * size) (cross u v)
        in
        lines
            [ segment (corner -1 -1) (corner 1 -1)
            , segment (corner 1 -1) (corner 1 1)
            , segment (corner 1 1) (corner -1 1)
            , segment (corner -1 1) (corner -1 -1)
            , segment (corner -1 -1) (corner 1 1)
            , segment (corner 1 -1) (corner -1 1)
            , segment position (add position normal)
            ]

    else if light.type_ == 7 then
        -- disc light: its outline, and the direction it shines in
        let
            normal =
                { x = light.dx, y = light.dy, z = light.dz }

            ( u, v ) =
                perpendiculars normal
        in
        lines
            (circle position light.size ( u, v )
                ++ [ segment position (add position (scaleBy (0.5 * size) normal)) ]
            )

    else
        empty


{-| Shows the statistics panel when it's in a scene (see
`Scene3d.debugStatistics`).
-}
statistics : Entity id coordinates
statistics =
    Types.Entity StatisticsNode
