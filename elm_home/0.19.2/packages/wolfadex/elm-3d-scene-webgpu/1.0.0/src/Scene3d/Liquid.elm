module Scene3d.Liquid exposing
    ( Liquid, create, restart, destroy
    , Settings
    , Collider, sphere, block, halfSpace
    , particleCount
    )

{-| Liquid made of particles simulated on the GPU, like water poured into a
basin, sloshing in a tank or stirred with a spoon, drawn with
[`Scene3d.liquid`](Scene3d#liquid) as a smooth surface with any uniform
material (a [transmissive](Scene3d-Material#withTransmission) one with
[volume](Scene3d-Material#withVolume) for water).

A block of water that falls over in a basin:

    Liquid.create context
        { bounds = BoundingBox3d.from (Point3d.meters -1 -0.5 0) (Point3d.meters 1 0.5 1)
        , fill = [ Block3d.from (Point3d.meters -1 -0.5 0) (Point3d.meters -0.4 0.5 0.8) ]
        , spacing = Length.centimeters 2.5
        }

and every frame:

    Scene3d.liquid water
        basin
        { deltaTime = frameTime
        , gravity = Vector3d.metersPerSecondSquared 0 0 -9.81
        , viscosity = 0.02
        , colliders = [ Liquid.sphere ball ]
        }

The particles are simulated with position based fluids (Macklin and
Müller, "Position Based Fluids", 2013): every step, each particle moves on
with its velocity, then the particles are pushed apart until the liquid has
its rest density everywhere, so it doesn't compress, and their velocities are
what moved them (smoothed out a little by viscosity). Particles find their
neighbours in a grid that's sorted by cell every step, all on the GPU.

The surface is made every frame from the particles' density on a grid as far
apart as the particles, with [marching
cubes](https://paulbourke.net/geometry/polygonise/) like an
[isosurface](Scene3d-Isosurface), after the particles near the surface are
smoothed towards their neighbours (as in Yu and Turk, "Reconstructing Surfaces
of Particle-Based Fluids Using Anisotropic Kernels", 2010), so it isn't bumpy
where the particles are.

@docs Liquid, create, restart, destroy


# Simulating

@docs Settings


# Colliders

@docs Collider, sphere, block, halfSpace


# Properties

@docs particleCount

-}

import Acceleration exposing (MetersPerSecondSquared)
import Block3d exposing (Block3d)
import BoundingBox3d exposing (BoundingBox3d)
import Bytes exposing (Endianness(..))
import Bytes.Encode as Encode
import Duration exposing (Duration)
import Length exposing (Length, Meters)
import Plane3d exposing (Plane3d)
import Point3d
import Quantity exposing (Quantity(..))
import Scene3d.Context exposing (Context)
import Scene3d.MarchingCubes as MarchingCubes
import Scene3d.SoftBody as SoftBody
import Scene3d.Types as Types
import Sphere3d exposing (Sphere3d)
import Task exposing (Task)
import Vector3d exposing (Vector3d)
import WebGPU
import WebGPU.BindGroup as BindGroup
import WebGPU.Buffer as Buffer exposing (Buffer)
import WebGPU.Command as Command
import WebGPU.ComputePass as ComputePass
import WebGPU.ComputePipeline as ComputePipeline exposing (ComputePipeline)
import WebGPU.PipelineLayout as PipelineLayout
import WebGPU.Shader as Shader exposing (Shader)


{-| Liquid on the GPU, with its particles, the buffers and pipelines that
simulate them and the surface around them. Keep it in your model, like an
uploaded [`Mesh`](Scene3d-Mesh).
-}
type alias Liquid coordinates =
    Types.Liquid coordinates


{-| Something solid that the liquid can't go into, given in the liquid's
coordinates every frame: moving colliders push the liquid around.
-}
type alias Collider coordinates =
    Types.SoftBodyCollider coordinates


{-| A solid sphere.
-}
sphere : Sphere3d Meters coordinates -> Collider coordinates
sphere =
    SoftBody.sphere


{-| A solid block (it can be rotated).
-}
block : Block3d Meters coordinates -> Collider coordinates
block =
    SoftBody.block


{-| Everything on the back of a plane (opposite its normal) is solid.
-}
halfSpace : Plane3d Meters coordinates -> Collider coordinates
halfSpace =
    SoftBody.halfSpace


{-| How liquid is simulated each frame (see
[`Scene3d.liquid`](Scene3d#liquid)):

  - `deltaTime` is how much time passes (at most a thirtieth of a second; 0
    pauses it).
  - `gravity` is the acceleration of the liquid. Turning it tilts the liquid
    as if its container was tilted.
  - `viscosity` is how thick the liquid is, from 0 (runny, like water at
    about 0.02) to 1 (thick, like honey): how much each particle moves along
    with its neighbours.
  - `colliders` are what the liquid can't go into (at most 16), besides
    the sides of its bounds.

Everything is in the liquid's coordinates.

-}
type alias Settings coordinates =
    { deltaTime : Duration
    , gravity : Vector3d MetersPerSecondSquared coordinates
    , viscosity : Float
    , colliders : List (Collider coordinates)
    }


{-| The number of particles of some liquid.
-}
particleCount : Liquid coordinates -> Int
particleCount (Types.Liquid liquid) =
    liquid.particleCount


{-| The most colliders a frame can have.
-}
maxColliders : Int
maxColliders =
    16


{-| Steps each frame is simulated in.
-}
substeps : Int
substeps =
    3


{-| Rounds of pushing particles apart each step (an even number: each round
goes from one buffer of predicted positions to the other).
-}
iterations : Int
iterations =
    2


{-| The most cells in the grid the particles are sorted in (the cells are
counted in blocks of 512, whose totals are added up by one workgroup).
-}
maxCells : Int
maxCells =
    512 * 512


{-| Create the particles, pipelines and buffers for some liquid:

  - `bounds` is where the liquid stays: its sides are walls. The liquid's
    surface is made within them.
  - `fill` is where the liquid starts, at rest: the particles fill these
    blocks (which can be rotated), `spacing` apart, within the bounds.
  - `spacing` is the distance between particles, which is also how finely
    the surface is made. The number of particles goes up with the cube of how
    much smaller it is: a cubic meter of liquid is 64 000 particles 2.5
    centimeters apart.

-}
create :
    Context
    ->
        { bounds : BoundingBox3d Meters coordinates
        , fill : List (Block3d Meters coordinates)
        , spacing : Length
        }
    -> Task WebGPU.Error (Liquid coordinates)
create (Types.Context context) arguments =
    let
        device =
            context.device

        spacing =
            max 1.0e-4 (Length.inMeters arguments.spacing)

        kernel =
            2 * spacing

        radius =
            spacing / 2

        extrema =
            BoundingBox3d.extrema arguments.bounds

        lower =
            { x = Length.inMeters extrema.minX, y = Length.inMeters extrema.minY, z = Length.inMeters extrema.minZ }

        upper =
            { x = Length.inMeters extrema.maxX, y = Length.inMeters extrema.maxY, z = Length.inMeters extrema.maxZ }

        size =
            { x = upper.x - lower.x, y = upper.y - lower.y, z = upper.z - lower.z }

        cellsAlong side length =
            max 1 (ceiling (length / side))

        cellCountFor side =
            cellsAlong side size.x * cellsAlong side size.y * cellsAlong side size.z

        -- at least the kernel radius, larger if there would be too many
        cellSize =
            fitCellSize cellCountFor kernel

        cells =
            { x = cellsAlong cellSize size.x, y = cellsAlong cellSize size.y, z = cellsAlong cellSize size.z }

        cellCount =
            cells.x * cells.y * cells.z

        -- the surface's grid goes a step past the bounds on every side, so
        -- that it's closed just outside them and meets their sides
        surfacePoints length =
            clamp 2 4096 (ceiling ((length + 2 * spacing) / spacing) + 1)

        surface =
            { x = surfacePoints size.x, y = surfacePoints size.y, z = surfacePoints size.z }

        surfaceBounds =
            BoundingBox3d.fromExtrema
                { minX = Length.meters (lower.x - spacing)
                , maxX = Length.meters (upper.x + spacing)
                , minY = Length.meters (lower.y - spacing)
                , maxY = Length.meters (upper.y + spacing)
                , minZ = Length.meters (lower.z - spacing)
                , maxZ = Length.meters (upper.z + spacing)
                }

        positions =
            List.concatMap (fillBlock spacing radius lower upper) arguments.fill

        count =
            max 1 (List.length positions)

        f32 =
            Encode.float32 LE

        positionBytes =
            Encode.encode
                (Encode.sequence
                    (case positions of
                        [] ->
                            -- room for a particle (that isn't simulated), so
                            -- that the buffers aren't empty
                            [ f32 lower.x, f32 lower.y, f32 lower.z, f32 0 ]

                        _ ->
                            List.concatMap (\p -> [ f32 p.x, f32 p.y, f32 p.z, f32 0 ]) positions
                    )
                )

        rest =
            restValues spacing kernel

        constants =
            { particles = List.length positions
            , cells = cells
            , cellCount = cellCount
            , cellSize = cellSize
            , lower = lower
            , upper = upper
            , radius = radius
            , kernel = kernel
            , restDensity = rest.density
            , relaxation = 0.05 * rest.gradients
            , splatRest = rest.splat
            , surface = surface
            , spacing = spacing
            }

        storage label bytes usage =
            Buffer.create device { label = "elm-3d-scene liquid " ++ label, size = bytes, usage = Buffer.Storage :: usage }

        withData label usage bytes =
            Buffer.createWithData device { label = "elm-3d-scene liquid " ++ label, usage = usage } bytes

        vectors label =
            storage label (16 * count) []

        maxTriangles =
            clamp 20000 2000000 (8 * (surface.x * surface.y + surface.y * surface.z + surface.x * surface.z))
    in
    Task.map4
        (\shader ( parameters, positionsBuffer, velocities ) ( sortedPositions, sortedVelocities, ( predicted, predictedB ) ) ( ( lambdas, particleCells ), ( cellCounts, cellStarts, blockSums ), ( smoothed, field, initial ) ) ->
            { shader = shader
            , parameters = parameters
            , positions = positionsBuffer
            , velocities = velocities
            , sortedPositions = sortedPositions
            , sortedVelocities = sortedVelocities
            , predicted = predicted
            , predictedB = predictedB
            , lambdas = lambdas
            , particleCells = particleCells
            , cellCounts = cellCounts
            , cellStarts = cellStarts
            , blockSums = blockSums
            , smoothed = smoothed
            , field = field
            , initial = initial
            }
        )
        (Shader.create device { label = "elm-3d-scene liquid", code = source constants })
        (Task.map3 (\a b c -> ( a, b, c ))
            (storage "parameters" (32 + 64 * maxColliders) [ Buffer.CopyDestination ])
            (withData "positions" [ Buffer.Storage, Buffer.CopyDestination ] positionBytes)
            (storage "velocities" (16 * count) [ Buffer.CopyDestination ])
        )
        (Task.map3 (\a b c -> ( a, b, c ))
            (vectors "sorted positions")
            (vectors "sorted velocities")
            (Task.map2 Tuple.pair (vectors "predicted positions") (vectors "predicted positions B"))
        )
        (Task.map3 (\a b c -> ( a, b, c ))
            (Task.map2 Tuple.pair
                (storage "lambdas" (4 * count) [])
                (storage "particle cells" (8 * count) [])
            )
            (Task.map3 (\a b c -> ( a, b, c ))
                (storage "cell counts" (4 * cellCount) [])
                (storage "cell starts" (4 * (cellCount + 1)) [])
                (storage "block sums" (4 * 512) [])
            )
            (Task.map3 (\a b c -> ( a, b, c ))
                (vectors "smoothed positions")
                (storage "field" (4 * surface.x * surface.y * surface.z) [])
                (withData "initial positions" [ Buffer.CopySource ] positionBytes)
            )
        )
        |> Task.andThen
            (\made ->
                Task.map2
                    (\passes surfaceData ->
                        Types.Liquid
                            { device = device
                            , surface = surfaceData
                            , particleCount = List.length positions
                            , spacing = spacing
                            , substeps = substeps
                            , parameters = made.parameters
                            , maxColliders = maxColliders
                            , resets = [ { source = made.initial, destination = made.positions } ]
                            , clears = [ made.velocities ]
                            , buffers =
                                [ made.parameters
                                , made.positions
                                , made.velocities
                                , made.sortedPositions
                                , made.sortedVelocities
                                , made.predicted
                                , made.predictedB
                                , made.lambdas
                                , made.particleCells
                                , made.cellCounts
                                , made.cellStarts
                                , made.blockSums
                                , made.smoothed
                                , made.field
                                , made.initial
                                ]
                            , simulate = simulateCommands constants passes
                            , splat = splatCommands constants passes
                            }
                    )
                    (createPasses device made.shader made)
                    (MarchingCubes.create device
                        { field =
                            { source = fieldSource
                            , bindings = [ ( 11, made.field ) ]
                            , valueCount = 0
                            , occlusion = False
                            , shape = "liquid"
                            }
                        , bounds = surfaceBounds
                        , step = spacing
                        , maxTriangles = maxTriangles
                        }
                    )
            )


{-| The smallest cell size, from the given one up, for which there are at
most `maxCells` cells.
-}
fitCellSize : (Float -> Int) -> Float -> Float
fitCellSize cellCountFor cellSize =
    if cellCountFor cellSize <= maxCells then
        cellSize

    else
        fitCellSize cellCountFor (cellSize * 1.05)


{-| The particles filling a block, `spacing` apart, that are within the
bounds (at least a particle radius from their sides), a tiny bit out of
line so that the liquid isn't perfectly symmetric.
-}
fillBlock :
    Float
    -> Float
    -> { x : Float, y : Float, z : Float }
    -> { x : Float, y : Float, z : Float }
    -> Block3d Meters coordinates
    -> List { x : Float, y : Float, z : Float }
fillBlock spacing radius lower upper givenBlock =
    let
        frame =
            Block3d.axes givenBlock

        ( Quantity sizeX, Quantity sizeY, Quantity sizeZ ) =
            Block3d.dimensions givenBlock

        along length =
            max 0 (floor (length / spacing + 1.0e-6))

        counts =
            { x = along sizeX, y = along sizeY, z = along sizeZ }

        -- centered in the block
        start count =
            -(toFloat count * spacing) / 2 + spacing / 2

        inside p =
            p.x >= lower.x + radius && p.x <= upper.x - radius && p.y >= lower.y + radius && p.y <= upper.y - radius && p.z >= lower.z + radius && p.z <= upper.z - radius

        jitter i =
            let
                q =
                    sin (toFloat i * 12.9898) * 43758.5453
            in
            (q - toFloat (floor q) - 0.5) * 0.02 * spacing
    in
    List.range 0 (counts.z - 1)
        |> List.concatMap
            (\k ->
                List.range 0 (counts.y - 1)
                    |> List.concatMap
                        (\j ->
                            List.range 0 (counts.x - 1)
                                |> List.filterMap
                                    (\i ->
                                        let
                                            index =
                                                i + counts.x * (j + counts.y * k)

                                            p =
                                                Point3d.xyzIn frame
                                                    (Length.meters (start counts.x + toFloat i * spacing + jitter (3 * index)))
                                                    (Length.meters (start counts.y + toFloat j * spacing + jitter (3 * index + 1)))
                                                    (Length.meters (start counts.z + toFloat k * spacing + jitter (3 * index + 2)))
                                                    |> Point3d.toMeters
                                        in
                                        if inside p then
                                            Just p

                                        else
                                            Nothing
                                    )
                        )
            )


{-| The density of particles at rest, `spacing` apart (with a mass of 1 and
the poly6 kernel), the sum of the squared density gradients of a particle's
neighbours at rest, and the field at a particle at rest (with the kernel the
surface is made with).
-}
restValues : Float -> Float -> { density : Float, gradients : Float, splat : Float }
restValues spacing kernel =
    let
        offsets =
            List.range -3 3
                |> List.concatMap (\i -> List.range -3 3 |> List.concatMap (\j -> List.range -3 3 |> List.map (\k -> spacing * sqrt (toFloat (i * i + j * j + k * k)))))
                |> List.filter (\r -> r < kernel)

        density =
            List.sum (List.map (\r -> poly6 kernel r) offsets)

        gradients =
            List.sum
                (List.map
                    (\r ->
                        if r > 0 then
                            (spikyGradient kernel r / density) ^ 2

                        else
                            0
                    )
                    offsets
                )

        splat =
            List.sum (List.map (\r -> (1 - (r * r) / (kernel * kernel)) ^ 3) offsets)
    in
    { density = density, gradients = gradients, splat = splat }


poly6 : Float -> Float -> Float
poly6 h r =
    315 / (64 * pi * h ^ 9) * (h * h - r * r) ^ 3


spikyGradient : Float -> Float -> Float
spikyGradient h r =
    -45 / (pi * h ^ 6) * (h - r) ^ 2


{-| Start over: put the particles back where they started, at rest.
-}
restart : Liquid coordinates -> Task WebGPU.Error ()
restart (Types.Liquid liquid) =
    Command.submit liquid.device
        (List.map
            (\copy ->
                Command.copyBufferToBuffer
                    { source = copy.source
                    , sourceOffset = 0
                    , destination = copy.destination
                    , destinationOffset = 0
                    , size = Buffer.size copy.source
                    }
            )
            liquid.resets
            ++ List.map (\buffer -> Command.clearBuffer { buffer = buffer, offset = 0, size = Nothing }) liquid.clears
        )


{-| Free the GPU memory of some liquid. It can't be drawn afterwards.
-}
destroy : Liquid coordinates -> Task Never ()
destroy (Types.Liquid liquid) =
    Task.sequence
        (List.map Buffer.destroy
            (liquid.buffers
                ++ [ liquid.surface.parameters
                   , liquid.surface.counters
                   , liquid.surface.indirect
                   , liquid.surface.geometry.vertexBuffer
                   ]
                ++ liquid.surface.scratch
                ++ List.filterMap identity [ liquid.surface.geometry.indexBuffer ]
            )
        )
        |> Task.map (\_ -> ())



-- PASSES


type alias Constants =
    { particles : Int
    , cells : { x : Int, y : Int, z : Int }
    , cellCount : Int
    , cellSize : Float
    , lower : { x : Float, y : Float, z : Float }
    , upper : { x : Float, y : Float, z : Float }
    , radius : Float
    , kernel : Float
    , restDensity : Float
    , relaxation : Float
    , splatRest : Float
    , surface : { x : Int, y : Int, z : Int }
    , spacing : Float
    }


type alias Pass =
    ( ComputePipeline, BindGroup.BindGroup )


type alias Passes =
    { clearCells : Pass
    , predict : Pass
    , scanBlocks : Pass
    , scanSums : Pass
    , addSums : Pass
    , reorder : Pass
    , densityForward : Pass
    , densityBackward : Pass
    , pushForward : Pass
    , pushBackward : Pass
    , finishStep : Pass
    , viscosity : Pass
    , smooth : Pass
    , splat : Pass
    }


createPasses :
    WebGPU.Device
    -> Shader
    ->
        { a
            | parameters : Buffer
            , positions : Buffer
            , velocities : Buffer
            , sortedPositions : Buffer
            , sortedVelocities : Buffer
            , predicted : Buffer
            , predictedB : Buffer
            , lambdas : Buffer
            , particleCells : Buffer
            , cellCounts : Buffer
            , cellStarts : Buffer
            , blockSums : Buffer
            , smoothed : Buffer
            , field : Buffer
        }
    -> Task WebGPU.Error Passes
createPasses device shader made =
    let
        pipeline entryPoint =
            ComputePipeline.create device
                { label = "elm-3d-scene liquid " ++ entryPoint
                , layout = PipelineLayout.Auto
                , compute = { shader = shader, entryPoint = entryPoint, constants = [] }
                }

        bindGroup entryPoint bindings computePipeline =
            BindGroup.create device
                { label = "elm-3d-scene liquid " ++ entryPoint
                , layout = ComputePipeline.bindGroupLayout 0 computePipeline
                , entries = List.map (\( binding, buffer ) -> { binding = binding, resource = BindGroup.buffer buffer }) bindings
                }
                |> Task.map (Tuple.pair computePipeline)

        pass entryPoint bindings =
            pipeline entryPoint |> Task.andThen (bindGroup entryPoint bindings)

        -- the same pipeline with predicted positions going from A to B and
        -- from B to A (or just read from A and B)
        twoWays entryPoint writes bindings =
            let
                out buffer =
                    if writes then
                        [ ( 6, buffer ) ]

                    else
                        []
            in
            pipeline entryPoint
                |> Task.andThen
                    (\computePipeline ->
                        Task.map2 Tuple.pair
                            (bindGroup entryPoint (( 5, made.predicted ) :: out made.predictedB ++ bindings) computePipeline)
                            (bindGroup entryPoint (( 5, made.predictedB ) :: out made.predicted ++ bindings) computePipeline)
                    )

        p =
            ( 0, made.parameters )

        grid =
            [ ( 11, made.cellStarts ) ]
    in
    Task.map4
        (\( clearCells, predict, scanBlocks ) ( scanSums, addSums, reorder ) ( ( densityForward, densityBackward ), ( pushForward, pushBackward ) ) ( finishStep, viscosity, ( smooth, splat ) ) ->
            { clearCells = clearCells
            , predict = predict
            , scanBlocks = scanBlocks
            , scanSums = scanSums
            , addSums = addSums
            , reorder = reorder
            , densityForward = densityForward
            , densityBackward = densityBackward
            , pushForward = pushForward
            , pushBackward = pushBackward
            , finishStep = finishStep
            , viscosity = viscosity
            , smooth = smooth
            , splat = splat
            }
        )
        (Task.map3 (\a b c -> ( a, b, c ))
            (pass "clearCells" [ ( 10, made.cellCounts ) ])
            (pass "predict" [ p, ( 1, made.positions ), ( 2, made.velocities ), ( 6, made.predictedB ), ( 8, made.particleCells ), ( 10, made.cellCounts ) ])
            (pass "scanBlocks" [ ( 10, made.cellCounts ), ( 11, made.cellStarts ), ( 12, made.blockSums ) ])
        )
        (Task.map3 (\a b c -> ( a, b, c ))
            (pass "scanSums" [ ( 12, made.blockSums ) ])
            (pass "addSums" [ ( 11, made.cellStarts ), ( 12, made.blockSums ) ])
            (pass "reorder"
                [ ( 1, made.positions )
                , ( 2, made.velocities )
                , ( 3, made.sortedPositions )
                , ( 4, made.sortedVelocities )
                , ( 5, made.predicted )
                , ( 6, made.predictedB )
                , ( 8, made.particleCells )
                , ( 11, made.cellStarts )
                ]
            )
        )
        (Task.map2 Tuple.pair
            (twoWays "density" False (( 7, made.lambdas ) :: grid))
            (twoWays "push" True (p :: ( 3, made.sortedPositions ) :: ( 7, made.lambdas ) :: grid))
        )
        (Task.map3 (\a b c -> ( a, b, c ))
            (pass "finishStep" [ p, ( 3, made.sortedPositions ), ( 4, made.sortedVelocities ), ( 5, made.predicted ) ])
            (pass "viscosity" ([ p, ( 1, made.positions ), ( 2, made.velocities ), ( 4, made.sortedVelocities ), ( 5, made.predicted ) ] ++ grid))
            (Task.map2 Tuple.pair
                (pass "smoothParticles" ([ ( 1, made.positions ), ( 13, made.smoothed ) ] ++ grid))
                (pass "splat" ([ ( 13, made.smoothed ), ( 14, made.field ) ] ++ grid))
            )
        )


{-| A frame: each step sorts the particles by cell (counting them, adding up
the counts and moving them to their places), then pushes them apart for a few
rounds and works out their velocities.
-}
simulateCommands : Constants -> Passes -> List ComputePass.Command
simulateCommands constants passes =
    let
        use ( pipeline, bindGroup ) groups =
            [ ComputePass.setPipeline pipeline
            , ComputePass.setBindGroup 0 bindGroup
            , ComputePass.dispatch { x = groups, y = 1, z = 1 }
            ]

        overParticles =
            (constants.particles + 63) // 64

        overCells =
            (constants.cellCount + 63) // 64

        blocks =
            (constants.cellCount + 511) // 512

        round =
            List.concat
                [ use passes.densityForward overParticles
                , use passes.pushForward overParticles
                , use passes.densityBackward overParticles
                , use passes.pushBackward overParticles
                ]

        step =
            List.concat
                [ use passes.clearCells overCells
                , use passes.predict overParticles
                , use passes.scanBlocks blocks
                , use passes.scanSums 1
                , use passes.addSums overCells
                , use passes.reorder overParticles
                , List.concat (List.repeat (iterations // 2) round)
                , use passes.finishStep overParticles
                , use passes.viscosity overParticles
                ]
    in
    List.concat (List.repeat substeps step)


{-| The field the surface is made from: the particles smoothed towards their
neighbours, then their density at the surface's grid points.
-}
splatCommands : Constants -> Passes -> List ComputePass.Command
splatCommands constants passes =
    let
        groups n =
            (n + 3) // 4

        ( smoothPipeline, smoothBindGroup ) =
            passes.smooth

        ( splatPipeline, splatBindGroup ) =
            passes.splat
    in
    [ ComputePass.setPipeline smoothPipeline
    , ComputePass.setBindGroup 0 smoothBindGroup
    , ComputePass.dispatch { x = (constants.particles + 63) // 64, y = 1, z = 1 }
    , ComputePass.setPipeline splatPipeline
    , ComputePass.setBindGroup 0 splatBindGroup
    , ComputePass.dispatch { x = groups constants.surface.x, y = groups constants.surface.y, z = groups constants.surface.z }
    ]



-- SHADERS


{-| The surface's field (see `Scene3d.MarchingCubes`): the field made by
`splat`, on the same grid, interpolated between grid points.
-}
fieldSource : String
fieldSource =
    """
@group(0) @binding(11) var<storage, read> liquidField : array<f32>;

fn liquidFieldAt(point : vec3i) -> f32 {
  let q = vec3u(clamp(point, vec3i(0), vec3i(isosurfacePoints) - 1));
  return liquidField[q.x + isosurfacePoints.x * (q.y + isosurfacePoints.y * q.z)];
}

fn field(position : vec3f) -> f32 {
  let g = (position - isosurfaceOrigin) / isosurfaceStep;
  let base = floor(g);
  let t = g - base;
  let i = vec3i(base);
  let x00 = mix(liquidFieldAt(i), liquidFieldAt(i + vec3i(1, 0, 0)), t.x);
  let x10 = mix(liquidFieldAt(i + vec3i(0, 1, 0)), liquidFieldAt(i + vec3i(1, 1, 0)), t.x);
  let x01 = mix(liquidFieldAt(i + vec3i(0, 0, 1)), liquidFieldAt(i + vec3i(1, 0, 1)), t.x);
  let x11 = mix(liquidFieldAt(i + vec3i(0, 1, 1)), liquidFieldAt(i + vec3i(1, 1, 1)), t.x);
  return mix(mix(x00, x10, t.y), mix(x01, x11, t.y), t.z);
}
"""


source : Constants -> String
source constants =
    let
        float x =
            let
                text =
                    String.fromFloat x
            in
            if String.contains "." text || String.contains "e" text then
                text

            else
                text ++ ".0"

        uint n =
            String.fromInt n ++ "u"

        vec3f v =
            "vec3f(" ++ float v.x ++ ", " ++ float v.y ++ ", " ++ float v.z ++ ")"

        vec3u v =
            "vec3u(" ++ uint v.x ++ ", " ++ uint v.y ++ ", " ++ uint v.z ++ ")"

        h =
            constants.kernel
    in
    String.join "\n"
        [ "const liquidParticles : u32 = " ++ uint constants.particles ++ ";"
        , "const liquidCells = " ++ vec3u constants.cells ++ ";"
        , "const liquidCellCount : u32 = " ++ uint constants.cellCount ++ ";"
        , "const liquidCellSize : f32 = " ++ float constants.cellSize ++ ";"
        , "const liquidLower = " ++ vec3f constants.lower ++ ";"
        , "const liquidUpper = " ++ vec3f constants.upper ++ ";"
        , "const liquidRadius : f32 = " ++ float constants.radius ++ ";"
        , "const liquidKernel : f32 = " ++ float h ++ ";"
        , "const liquidPoly6 : f32 = " ++ float (315 / (64 * pi * h ^ 9)) ++ ";"
        , "const liquidSpiky : f32 = " ++ float (-45 / (pi * h ^ 6)) ++ ";"
        , "const liquidRestDensity : f32 = " ++ float constants.restDensity ++ ";"
        , "const liquidRelaxation : f32 = " ++ float constants.relaxation ++ ";"
        , "const liquidSplatRest : f32 = " ++ float constants.splatRest ++ ";"
        , "const liquidSurfacePoints = " ++ vec3u constants.surface ++ ";"
        , "const liquidSpacing : f32 = " ++ float constants.spacing ++ ";"
        , shaderSource
        ]


shaderSource : String
shaderSource =
    """
// how far particles near the surface are smoothed towards their neighbours
const liquidSmoothing : f32 = 0.5;
const liquidFriction : f32 = 0.1;

struct LiquidCollider {
  // w: 0 sphere, 1 block, 2 half space
  origin : vec4f,
  // sphere: radius in w; block: axes with half sizes in w; half space: normal
  x : vec4f,
  y : vec4f,
  z : vec4f,
}

struct LiquidParameters {
  gravity : vec3f,
  stepTime : f32,
  viscosity : f32,
  colliderCount : u32,
  maxSpeed : f32,
  padding : f32,
  colliders : array<LiquidCollider>,
}

@group(0) @binding(0) var<storage, read> parameters : LiquidParameters;
// positions and velocities between steps, sorted by cell (as of the last
// step)
@group(0) @binding(1) var<storage, read_write> positions : array<vec4f>;
@group(0) @binding(2) var<storage, read_write> velocities : array<vec4f>;
// where particles were at the start of the step, and their velocities, in
// the order of the grid
@group(0) @binding(3) var<storage, read_write> sortedPositions : array<vec4f>;
@group(0) @binding(4) var<storage, read_write> sortedVelocities : array<vec4f>;
// where particles are going this step, from one round to the next
@group(0) @binding(5) var<storage, read_write> predictedIn : array<vec4f>;
@group(0) @binding(6) var<storage, read_write> predictedOut : array<vec4f>;
@group(0) @binding(7) var<storage, read_write> lambdas : array<f32>;
// the cell of each particle, and its place among the particles in it
@group(0) @binding(8) var<storage, read_write> particleCells : array<vec2u>;
@group(0) @binding(10) var<storage, read_write> cellCounts : array<atomic<u32>>;
// where each cell's particles start, and the number of particles at the end
@group(0) @binding(11) var<storage, read_write> cellStarts : array<u32>;
@group(0) @binding(12) var<storage, read_write> blockSums : array<u32>;
@group(0) @binding(13) var<storage, read_write> smoothed : array<vec4f>;
@group(0) @binding(14) var<storage, read_write> liquidField : array<f32>;

fn cellOf(position : vec3f) -> vec3i {
  return clamp(vec3i(floor((position - liquidLower) / liquidCellSize)), vec3i(0), vec3i(liquidCells) - 1);
}

fn cellIndex(cell : vec3i) -> u32 {
  return u32(cell.x) + liquidCells.x * (u32(cell.y) + liquidCells.y * u32(cell.z));
}

// The particles of the 3 cells along X centered at `cell`, a row of the 3 by
// 3 rows around it (`row` from 0 to 8): they're next to each other in the
// grid's order. Empty if the row is outside the grid.
fn rowRange(cell : vec3i, row : u32) -> vec2u {
  let y = cell.y + i32(row % 3u) - 1;
  let z = cell.z + i32(row / 3u) - 1;
  if (y < 0 || z < 0 || y >= i32(liquidCells.y) || z >= i32(liquidCells.z)) {
    return vec2u(0u, 0u);
  }
  let first = cellIndex(vec3i(max(cell.x - 1, 0), y, z));
  let last = cellIndex(vec3i(min(cell.x + 1, i32(liquidCells.x) - 1), y, z));
  return vec2u(cellStarts[first], cellStarts[last + 1u]);
}

fn collide(start : vec3f, before : vec3f) -> vec3f {
  var position = start;
  for (var c = 0u; c < parameters.colliderCount; c++) {
    let collider = parameters.colliders[c];
    let kind = u32(collider.origin.w + 0.5);
    var normal = vec3f(0.0);
    var hit = false;
    if (kind == 0u) {
      let offset = position - collider.origin.xyz;
      let reach = collider.x.w + liquidRadius;
      let size = length(offset);
      if (size < reach && size > 0.0) {
        normal = offset / size;
        position = collider.origin.xyz + normal * reach;
        hit = true;
      }
    } else if (kind == 1u) {
      let offset = position - collider.origin.xyz;
      let local = vec3f(dot(offset, collider.x.xyz), dot(offset, collider.y.xyz), dot(offset, collider.z.xyz));
      let depth = vec3f(collider.x.w, collider.y.w, collider.z.w) + liquidRadius - abs(local);
      if (all(depth > vec3f(0.0))) {
        if (depth.x <= depth.y && depth.x <= depth.z) {
          normal = collider.x.xyz * sign(local.x);
          position += normal * depth.x;
        } else if (depth.y <= depth.z) {
          normal = collider.y.xyz * sign(local.y);
          position += normal * depth.y;
        } else {
          normal = collider.z.xyz * sign(local.z);
          position += normal * depth.z;
        }
        hit = true;
      }
    } else {
      normal = collider.x.xyz;
      let height = dot(position - collider.origin.xyz, normal) - liquidRadius;
      if (height < 0.0) {
        position -= normal * height;
        hit = true;
      }
    }
    if (hit) {
      let moved = position - before;
      position -= (moved - dot(moved, normal) * normal) * liquidFriction;
    }
  }
  return clamp(position, liquidLower + liquidRadius, liquidUpper - liquidRadius);
}

fn limitSpeed(velocity : vec3f) -> vec3f {
  let speed = length(velocity);
  if (speed > parameters.maxSpeed) {
    return velocity * (parameters.maxSpeed / speed);
  }
  return velocity;
}

@compute @workgroup_size(64)
fn clearCells(@builtin(global_invocation_id) id : vec3u) {
  if (id.x < liquidCellCount) {
    atomicStore(&cellCounts[id.x], 0u);
  }
}

// Each particle moves on with its velocity (and gravity), and is counted in
// the cell it ends up in.
@compute @workgroup_size(64)
fn predict(@builtin(global_invocation_id) id : vec3u) {
  let i = id.x;
  if (i >= liquidParticles) {
    return;
  }
  let dt = parameters.stepTime;
  let velocity = limitSpeed(velocities[i].xyz + parameters.gravity * dt);
  let start = positions[i].xyz;
  let target_ = collide(start + velocity * dt, start);
  velocities[i] = vec4f(velocity, 0.0);
  predictedOut[i] = vec4f(target_, 0.0);
  let cell = cellIndex(cellOf(target_));
  particleCells[i] = vec2u(cell, atomicAdd(&cellCounts[cell], 1u));
}

var<workgroup> scanShared : array<u32, 256>;

// The sums of the counts of the 512 cells of a workgroup up to each cell,
// with each workgroup's total
@compute @workgroup_size(256)
fn scanBlocks(@builtin(workgroup_id) workgroup : vec3u, @builtin(local_invocation_index) local : u32) {
  let first = workgroup.x * 512u + 2u * local;
  var a = 0u;
  var b = 0u;
  if (first < liquidCellCount) {
    a = atomicLoad(&cellCounts[first]);
  }
  if (first + 1u < liquidCellCount) {
    b = atomicLoad(&cellCounts[first + 1u]);
  }
  scanShared[local] = a + b;
  workgroupBarrier();
  for (var offset = 1u; offset < 256u; offset *= 2u) {
    var before = 0u;
    if (local >= offset) {
      before = scanShared[local - offset];
    }
    workgroupBarrier();
    scanShared[local] += before;
    workgroupBarrier();
  }
  let exclusive = scanShared[local] - a - b;
  if (first < liquidCellCount) {
    cellStarts[first] = exclusive;
  }
  if (first + 1u < liquidCellCount) {
    cellStarts[first + 1u] = exclusive + a;
  }
  if (local == 255u) {
    blockSums[workgroup.x] = scanShared[255];
  }
}

// The sums of the workgroups' totals before each workgroup
@compute @workgroup_size(256)
fn scanSums(@builtin(local_invocation_index) local : u32) {
  let a = blockSums[2u * local];
  let b = blockSums[2u * local + 1u];
  scanShared[local] = a + b;
  workgroupBarrier();
  for (var offset = 1u; offset < 256u; offset *= 2u) {
    var before = 0u;
    if (local >= offset) {
      before = scanShared[local - offset];
    }
    workgroupBarrier();
    scanShared[local] += before;
    workgroupBarrier();
  }
  let exclusive = scanShared[local] - a - b;
  blockSums[2u * local] = exclusive;
  blockSums[2u * local + 1u] = exclusive + a;
}

@compute @workgroup_size(64)
fn addSums(@builtin(global_invocation_id) id : vec3u) {
  if (id.x < liquidCellCount) {
    cellStarts[id.x] += blockSums[id.x / 512u];
  }
  if (id.x == 0u) {
    cellStarts[liquidCellCount] = liquidParticles;
  }
}

// Particles to their places in the grid's order
@compute @workgroup_size(64)
fn reorder(@builtin(global_invocation_id) id : vec3u) {
  let i = id.x;
  if (i >= liquidParticles) {
    return;
  }
  let place = particleCells[i];
  let slot = cellStarts[place.x] + place.y;
  sortedPositions[slot] = positions[i];
  sortedVelocities[slot] = velocities[i];
  predictedIn[slot] = predictedOut[i];
}

// How much each particle has to move (with its neighbours) for the liquid
// to have its rest density there, if it's denser
@compute @workgroup_size(64)
fn density(@builtin(global_invocation_id) id : vec3u) {
  let i = id.x;
  if (i >= liquidParticles) {
    return;
  }
  let position = predictedIn[i].xyz;
  let cell = cellOf(position);
  let h2 = liquidKernel * liquidKernel;
  var rho = 0.0;
  var gradientSum = vec3f(0.0);
  var squares = 0.0;
  for (var row = 0u; row < 9u; row++) {
    let range = rowRange(cell, row);
    for (var j = range.x; j < range.y; j++) {
      let offset = position - predictedIn[j].xyz;
      let r2 = dot(offset, offset);
      if (r2 < h2) {
        let w = h2 - r2;
        rho += liquidPoly6 * w * w * w;
        if (j != i && r2 > 1e-12) {
          let r = sqrt(r2);
          let gradient = (liquidSpiky * (liquidKernel - r) * (liquidKernel - r) / liquidRestDensity) * (offset / r);
          gradientSum += gradient;
          squares += dot(gradient, gradient);
        }
      }
    }
  }
  let constraint = max(rho / liquidRestDensity - 1.0, 0.0);
  lambdas[i] = -constraint / (squares + dot(gradientSum, gradientSum) + liquidRelaxation);
}

// Each particle pushed away from its neighbours by its and their lambdas
@compute @workgroup_size(64)
fn push(@builtin(global_invocation_id) id : vec3u) {
  let i = id.x;
  if (i >= liquidParticles) {
    return;
  }
  let position = predictedIn[i].xyz;
  let lambda = lambdas[i];
  let cell = cellOf(position);
  let h2 = liquidKernel * liquidKernel;
  var delta = vec3f(0.0);
  for (var row = 0u; row < 9u; row++) {
    let range = rowRange(cell, row);
    for (var j = range.x; j < range.y; j++) {
      let offset = position - predictedIn[j].xyz;
      let r2 = dot(offset, offset);
      if (r2 < h2 && j != i && r2 > 1e-12) {
        let r = sqrt(r2);
        delta += (lambda + lambdas[j]) * (liquidSpiky * (liquidKernel - r) * (liquidKernel - r)) * (offset / r);
      }
    }
  }
  delta /= liquidRestDensity;
  let size = length(delta);
  if (size > liquidRadius) {
    delta *= liquidRadius / size;
  }
  predictedOut[i] = vec4f(collide(position + delta, sortedPositions[i].xyz), 0.0);
}

@compute @workgroup_size(64)
fn finishStep(@builtin(global_invocation_id) id : vec3u) {
  let i = id.x;
  if (i >= liquidParticles) {
    return;
  }
  let velocity = (predictedIn[i].xyz - sortedPositions[i].xyz) / max(parameters.stepTime, 1e-6);
  sortedVelocities[i] = vec4f(limitSpeed(velocity), 0.0);
}

// Each particle's velocity moves towards its neighbours' (XSPH viscosity),
// and the step is done.
@compute @workgroup_size(64)
fn viscosity(@builtin(global_invocation_id) id : vec3u) {
  let i = id.x;
  if (i >= liquidParticles) {
    return;
  }
  let position = predictedIn[i].xyz;
  let velocity = sortedVelocities[i].xyz;
  let cell = cellOf(position);
  let h2 = liquidKernel * liquidKernel;
  var change = vec3f(0.0);
  for (var row = 0u; row < 9u; row++) {
    let range = rowRange(cell, row);
    for (var j = range.x; j < range.y; j++) {
      let offset = position - predictedIn[j].xyz;
      let r2 = dot(offset, offset);
      if (r2 < h2 && j != i) {
        let w = h2 - r2;
        change += (sortedVelocities[j].xyz - velocity) * (liquidPoly6 * w * w * w / liquidRestDensity);
      }
    }
  }
  positions[i] = vec4f(position, 0.0);
  velocities[i] = vec4f(velocity + parameters.viscosity * change, 0.0);
}

// Particles smoothed towards the average of their neighbours, which moves
// those near the surface the most
@compute @workgroup_size(64)
fn smoothParticles(@builtin(global_invocation_id) id : vec3u) {
  let i = id.x;
  if (i >= liquidParticles) {
    return;
  }
  let position = positions[i].xyz;
  let cell = cellOf(position);
  var sum = vec3f(0.0);
  var total = 0.0;
  for (var row = 0u; row < 9u; row++) {
    let range = rowRange(cell, row);
    for (var j = range.x; j < range.y; j++) {
      let other = positions[j].xyz;
      let r = distance(position, other) / liquidKernel;
      if (r < 1.0) {
        let w = 1.0 - r * r * r;
        sum += w * other;
        total += w;
      }
    }
  }
  smoothed[i] = vec4f(mix(position, sum / max(total, 1e-6), liquidSmoothing), 0.0);
}

// The density of the smoothed particles at the surface's grid points (from a
// step before the bounds' lower corner), relative to their density at rest,
// zero on the sides so that the surface is closed
@compute @workgroup_size(4, 4, 4)
fn splat(@builtin(global_invocation_id) id : vec3u) {
  if (any(id >= liquidSurfacePoints)) {
    return;
  }
  let index = id.x + liquidSurfacePoints.x * (id.y + liquidSurfacePoints.y * id.z);
  if (any(id == vec3u(0u)) || any(id == liquidSurfacePoints - 1u)) {
    liquidField[index] = 0.0;
    return;
  }
  let position = liquidLower + (vec3f(id) - 1.0) * liquidSpacing;
  let cell = cellOf(position);
  let h2 = liquidKernel * liquidKernel;
  var sum = 0.0;
  for (var row = 0u; row < 9u; row++) {
    let range = rowRange(cell, row);
    for (var j = range.x; j < range.y; j++) {
      let offset = position - smoothed[j].xyz;
      let q = 1.0 - dot(offset, offset) / h2;
      if (q > 0.0) {
        sum += q * q * q;
      }
    }
  }
  liquidField[index] = sum / liquidSplatRest;
}
"""
