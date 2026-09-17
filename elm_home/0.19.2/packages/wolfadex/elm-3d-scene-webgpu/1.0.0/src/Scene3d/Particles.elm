module Scene3d.Particles exposing
    ( Particles, create, restart, destroy
    , Effect, effect, withCollisions, prewarm, pauseOffScreen
    , simulatedIn, Space(..)
    , Style, glowing, blended, lit, withSoftness
    )

{-| Particle effects simulated on the GPU, like fire, sparks, smoke, dust and
magic: up to millions of particles, described in Elm by what they start as,
what moves them and how they change as they age. Draw one with
[`Scene3d.particles`](Scene3d#particles).

A flame, for example:

    flame : Point3d Meters WorldCoordinates -> Effect WorldCoordinates
    flame base =
        Particles.effect
            { rate = 900
            , emitter = Emit.disc (Circle3d.withRadius (Length.centimeters 20) Direction3d.positiveZ base)
            , start =
                [ Start.lifetime (Value.between (Duration.seconds 0.5) (Duration.seconds 1))
                , Start.size (Value.between (Length.centimeters 18) (Length.centimeters 28))
                , Start.velocityInCone
                    { direction = Direction3d.positiveZ
                    , angle = Angle.degrees 10
                    , speed = Value.between (Speed.metersPerSecond 0.8) (Speed.metersPerSecond 1.4)
                    }
                ]
            , forces = [ Force.turbulence { strength = 1.5, scale = Length.centimeters 30 } ]
            , overLifetime =
                [ Life.color [ ( 0, Color.rgb 1 0.8 0.5 ), ( 1, Color.rgb 1 0.45 0.2 ) ]
                , Life.opacity [ ( 0, 0 ), ( 0.1, 1 ), ( 1, 0 ) ]
                , Life.size [ ( 0, 1 ), ( 1, 0.5 ) ]
                ]
            }
            |> Particles.prewarm (Duration.seconds 1)

Create a particle system for it once, which compiles the effect to a compute
shader:

    Particles.create context { maxParticles = 6000, effect = flame torchPosition }

and draw it every frame, with the effect again:

    Scene3d.particles (Particles.glowing (Luminance.nits 150))
        flames
        { deltaTime = frameTime, effect = flame torchPosition }

Every number in an effect can change from frame to frame (like the rate, where
it is, or the wind) without compiling anything; its _structure_ (which
emitter, start, force and lifetime modules, in what order, and how many
keyframes each lifetime module has) has to stay the one it was created with,
or nothing is drawn.


# The particles

Every particle is a WGSL struct, which matters for the
[`custom`](Scene3d-Particles-Start#custom) modules that let you write parts of
an effect in WGSL:

    struct Particle {
      position : vec3f,   // in the effect's coordinates (meters)
      age : f32,          // seconds since it was spawned
      velocity : vec3f,   // meters per second
      lifetime : f32,     // seconds; it's gone once its age reaches this
      color : vec4f,      // linear RGB and opacity, as drawn
      baseColor : vec4f,  // the color it started with
      size : f32,         // diameter in meters, as drawn
      baseSize : f32,     // the size it started with
      random : f32,       // a random number from 0 to 1, fixed for its life
      data : f32,         // free for your own use
    }

Every frame, each particle that is alive gets older and is moved by the
forces (then by its velocity), and its color and size are worked out from
the lifetime modules. Then as many particles as the rate asks for take the
places of those that aren't alive. Spawned particles are spread over the
frame's time, so they don't come out in bunches when frames are long.

Custom modules can also use:

  - `random() -> f32`: a random number from 0 to 1, different every call,
    for every particle and every frame. `randomDirection() -> vec3f` is a random
    unit vector, and `randomInSphere() -> vec3f` a random point in a sphere of
    radius 1.
  - `time() -> f32`: the seconds simulated so far.
  - `turbulence(position : vec3f, time : f32) -> vec3f`: a swirling flow
    (see [`Force.turbulence`](Scene3d-Particles-Force#turbulence)).

@docs Particles, create, restart, destroy


# Effects

@docs Effect, effect, withCollisions, prewarm, pauseOffScreen


## Moving entities

An effect is in the coordinates of the entity that draws it, so a torch's
flame can be part of the torch: place, rotate or scale the entity and its
effect goes with it. What happens to particles that are already flying depends
on where they're simulated:

@docs simulatedIn, Space


# Styles

@docs Style, glowing, blended, lit, withSoftness

-}

import BoundingBox3d exposing (BoundingBox3d)
import Duration exposing (Duration)
import Length exposing (Length, Meters)
import Luminance exposing (Luminance)
import Scene3d.BitonicSort as BitonicSort
import Scene3d.Context exposing (Context)
import Scene3d.Particles.Emit exposing (Emitter)
import Scene3d.Particles.Force exposing (Force)
import Scene3d.Particles.Life exposing (Life)
import Scene3d.Particles.Start exposing (Start)
import Scene3d.Types as Types
import Task exposing (Task)
import WebGPU
import WebGPU.BindGroup as BindGroup
import WebGPU.Buffer as Buffer
import WebGPU.Command as Command
import WebGPU.ComputePipeline as ComputePipeline
import WebGPU.PipelineLayout as PipelineLayout
import WebGPU.Shader as Shader


{-| A particle system: the GPU buffers and compute pipelines that simulate an
effect. Keep it in your model.
-}
type alias Particles coordinates =
    Types.Particles coordinates


{-| Create a particle system for an effect (see [`Particles`](#Particles)):
`maxParticles` is how many particles can be alive at once (at most
4,194,304). All of them are simulated and drawn every frame, alive or not, so
it's best not much more than the rate times the longest lifetime. Creating it
compiles the effect, so fails if a custom module's WGSL doesn't compile.
-}
create :
    Context
    -> { maxParticles : Int, effect : Effect coordinates }
    -> Task WebGPU.Error (Particles coordinates)
create (Types.Context context) arguments =
    case context.particles of
        Nothing ->
            Task.fail (WebGPU.Validation "elm-3d-scene particles aren't available")

        Just resources ->
            let
                device =
                    context.device

                (Types.ParticleEffect givenEffect) =
                    arguments.effect

                maxParticles =
                    clamp 1 BitonicSort.maxSize arguments.maxParticles

                sortSize =
                    powerOfTwoAtLeast (max 256 maxParticles) 256

                valueCount =
                    List.sum (List.map (.values >> List.length) (Types.particleModules givenEffect))

                storage label size =
                    Buffer.create device { label = label, size = size, usage = [ Buffer.Storage, Buffer.CopyDestination ] }

                code =
                    effectSource givenEffect

                pipeline label depthTexture entryPoint =
                    Shader.create device { label = label, code = simulationSource depthTexture code }
                        |> Task.andThen
                            (\shader ->
                                ComputePipeline.create device
                                    { label = label
                                    , layout = PipelineLayout.Auto
                                    , compute = { shader = shader, entryPoint = entryPoint, constants = [] }
                                    }
                            )
            in
            Task.map3
                (\buffers ( simulatePipeline, multisampledSimulatePipeline ) preparePipeline ->
                    { buffers = buffers, simulatePipeline = simulatePipeline, multisampledSimulatePipeline = multisampledSimulatePipeline, preparePipeline = preparePipeline }
                )
                (Task.map5 (\particles frame state keys order -> { particles = particles, frame = frame, state = state, keys = keys, order = order })
                    (storage "elm-3d-scene particles" (particleSize * maxParticles))
                    (storage "elm-3d-scene particle frame" (frameHeaderSize + 4 * max 1 valueCount))
                    (storage "elm-3d-scene particle state" 32)
                    (storage "elm-3d-scene particle sort keys" (4 * sortSize))
                    (storage "elm-3d-scene particle order" (4 * sortSize))
                )
                (Task.map2 Tuple.pair
                    (pipeline "elm-3d-scene particle simulation" "texture_depth_2d" "simulate")
                    (pipeline "elm-3d-scene particle simulation (multisampled)" "texture_depth_multisampled_2d" "simulate")
                )
                (pipeline "elm-3d-scene particle spawning" "texture_depth_2d" "prepare")
                |> Task.andThen
                    (\created ->
                        let
                            buffers =
                                created.buffers
                        in
                        BindGroup.create device
                            { label = "elm-3d-scene particle sort"
                            , layout = ComputePipeline.bindGroupLayout 0 resources.sortPipeline
                            , entries =
                                [ { binding = 0, resource = BindGroup.bufferRange { buffer = resources.sortSteps, offset = 0, size = Just 8 } }
                                , { binding = 1, resource = BindGroup.buffer buffers.keys }
                                , { binding = 2, resource = BindGroup.buffer buffers.order }
                                ]
                            }
                            |> Task.map
                                (\sortBindGroup ->
                                    Types.Particles
                                        { device = device
                                        , maxParticles = maxParticles
                                        , sortSize = sortSize
                                        , shape = Types.particleShape givenEffect
                                        , particles = buffers.particles
                                        , frame = buffers.frame
                                        , state = buffers.state
                                        , keys = buffers.keys
                                        , order = buffers.order
                                        , preparePipeline = created.preparePipeline
                                        , simulatePipeline = created.simulatePipeline
                                        , multisampledSimulatePipeline = created.multisampledSimulatePipeline
                                        , sortBindGroup = sortBindGroup
                                        }
                                )
                    )


powerOfTwoAtLeast : Int -> Int -> Int
powerOfTwoAtLeast n candidate =
    if candidate >= n then
        candidate

    else
        powerOfTwoAtLeast n (2 * candidate)


{-| Start over: remove all particles, as if the system had just been created
(so it's [prewarmed](#prewarm) again), like relighting a fire.
-}
restart : Particles coordinates -> Task WebGPU.Error ()
restart (Types.Particles system) =
    Command.submit system.device
        [ Command.clearBuffer { buffer = system.particles, offset = 0, size = Nothing }
        , Command.clearBuffer { buffer = system.state, offset = 0, size = Nothing }
        ]


{-| Free the GPU memory of a particle system. It can't be drawn afterwards.
-}
destroy : Particles coordinates -> Task Never ()
destroy (Types.Particles system) =
    Task.sequence (List.map Buffer.destroy [ system.particles, system.frame, system.state, system.keys, system.order ])
        |> Task.map (\_ -> ())



-- EFFECTS


{-| A description of a particle effect.
-}
type alias Effect coordinates =
    Types.ParticleEffect coordinates


{-| An effect:

  - `rate` is how many particles are spawned per second (where there's room).
  - `emitter` is where they start, see
    [`Scene3d.Particles.Emit`](Scene3d-Particles-Emit).
  - `start` is what they start as, see
    [`Scene3d.Particles.Start`](Scene3d-Particles-Start).
  - `forces` move them, see [`Scene3d.Particles.Force`](Scene3d-Particles-Force).
  - `overLifetime` is how their color and size change as they age, see
    [`Scene3d.Particles.Life`](Scene3d-Particles-Life).

-}
effect :
    { rate : Float
    , emitter : Emitter coordinates
    , start : List (Start coordinates)
    , forces : List (Force coordinates)
    , overLifetime : List Life
    }
    -> Effect coordinates
effect config =
    let
        (Types.ParticleEmitter emitter) =
            config.emitter
    in
    Types.ParticleEffect
        { rate = max 0 config.rate
        , emitter = emitter
        , start = List.map (\(Types.ParticleStart m) -> m) config.start
        , forces = List.map (\(Types.ParticleForce m) -> m) config.forces
        , overLifetime = List.map (\(Types.ParticleLife m) -> m) config.overLifetime
        , collisions = Nothing
        , prewarm = 0
        , pauseOffScreen = Nothing
        , local = False
        }


{-| Make particles bounce off what the camera sees of the opaque objects:
`bounciness` is how much of their speed into a surface they keep (0 to 1),
`friction` how much of their speed along it they lose each bounce (0 to 1).
Collisions only happen where the camera can see the surface, so particles can
pass through the backs and undersides of objects and anything off screen.
-}
withCollisions : { bounciness : Float, friction : Float } -> Effect coordinates -> Effect coordinates
withCollisions { bounciness, friction } (Types.ParticleEffect data) =
    Types.ParticleEffect { data | collisions = Just { bounciness = clamp 0 1 bounciness, friction = clamp 0 1 friction } }


{-| Start out as if the effect had already been going for this long (up to a
minute), instead of from nothing, so a torch that comes into view looks like
it's been burning. It's best about the longest lifetime of its particles. The
time is simulated in steps of up to 1/30 second in the first frame (and after
[`restart`](#restart)), with the effect as it is then.
-}
prewarm : Duration -> Effect coordinates -> Effect coordinates
prewarm duration (Types.ParticleEffect data) =
    Types.ParticleEffect { data | prewarm = clamp 0 60 (Duration.inSeconds duration) }


{-| Stop simulating while `bounds` is off screen, to save time, and catch up
on up to `catchUp` of the time missed (up to a minute) when it comes back
into view, so it doesn't look frozen. `bounds` (in the effect's coordinates)
should contain everywhere the particles go. Keep drawing the effect while it's off screen: that's how the
time missed is known (only the system itself is skipped).
-}
pauseOffScreen : { bounds : BoundingBox3d Meters coordinates, catchUp : Duration } -> Effect coordinates -> Effect coordinates
pauseOffScreen { bounds, catchUp } (Types.ParticleEffect data) =
    let
        { minX, minY, minZ, maxX, maxY, maxZ } =
            BoundingBox3d.extrema bounds
    in
    Types.ParticleEffect
        { data
            | pauseOffScreen =
                Just
                    { minX = Length.inMeters minX
                    , minY = Length.inMeters minY
                    , minZ = Length.inMeters minZ
                    , maxX = Length.inMeters maxX
                    , maxY = Length.inMeters maxY
                    , maxZ = Length.inMeters maxZ
                    , catchUp = clamp 0 60 (Duration.inSeconds catchUp)
                    }
        }


{-| Where particles are simulated:

  - `World`: particles are spawned where the entity is, and then they're on
    their own. Moving the torch leaves a trail of flames and smoke behind it, and
    sparks thrown off a spinning wheel fly off in straight lines. Forces still act
    in the effect's coordinates, so turning the entity over turns its gravity
    over too.
  - `Local`: particles stay in the entity's coordinates, so moving the entity
    moves them all, as if they were painted onto it: the glow around a
    magic orb, or bubbles in a bottle being carried around.

-}
type Space
    = World
    | Local


{-| Choose where the particles of an effect are simulated (`World` by default).
-}
simulatedIn : Space -> Effect coordinates -> Effect coordinates
simulatedIn space (Types.ParticleEffect data) =
    Types.ParticleEffect { data | local = space == Local }



-- STYLES


{-| How particles look. Particles are round, fading towards their edges, and
always face the camera.
-}
type alias Style =
    Types.ParticleStyle


{-| Glowing particles: their color times this luminance (times their opacity)
is added to what's behind them, like sparks, fire and magic. They don't need
sorting.
-}
glowing : Luminance -> Style
glowing luminance =
    Types.ParticleStyle { kind = 0, luminance = Luminance.inNits luminance, softness = defaultSoftness }


{-| Particles that cover what's behind them by their opacity, in their exact
color (not lit, like [`Material.color`](Scene3d-Material#color)). They're
sorted on the GPU every frame and drawn back to front.
-}
blended : Style
blended =
    Types.ParticleStyle { kind = 1, luminance = 0, softness = defaultSoftness }


{-| Particles lit by the scene's lights (with shadows) and environment, like
smoke, dust and snow: their color is how much light they reflect. Light
coming from behind them shines through, as through a thin cloud. Like
[`blended`](#blended) particles, they're sorted.
-}
lit : Style
lit =
    Types.ParticleStyle { kind = 2, luminance = 0, softness = defaultSoftness }


{-| Fade particles out over this distance in front of whatever is behind them,
instead of cutting them off where they pass into surfaces ('soft particles').
The default is 10 cm; 0 turns it off.
-}
withSoftness : Length -> Style -> Style
withSoftness distance (Types.ParticleStyle style) =
    Types.ParticleStyle { style | softness = max 0 (Length.inMeters distance) }


defaultSoftness : Float
defaultSoftness =
    0.1



-- SHADERS


particleSize : Int
particleSize =
    80


frameHeaderSize : Int
frameHeaderSize =
    144


{-| The WGSL functions an effect compiles to: `spawn`, `overLifetime` and
`update`, with every module's numbers read from the frame's values.
-}
effectSource : Types.ParticleEffectData -> String
effectSource givenEffect =
    let
        withOffsets modules start =
            List.foldl
                (\m ( offset, codes ) -> ( offset + List.length m.values, codes ++ [ m.code offset ] ))
                ( start, [] )
                modules

        ( afterEmitter, emitterCode ) =
            withOffsets [ givenEffect.emitter ] 0

        ( afterStart, startCode ) =
            withOffsets givenEffect.start afterEmitter

        ( afterForces, forceCode ) =
            withOffsets givenEffect.forces afterStart

        ( _, lifeCode ) =
            withOffsets givenEffect.overLifetime afterForces

        statements codes =
            String.concat (List.map (\c -> "  " ++ c) codes)
    in
    "// in the effect's coordinates\nfn spawn(index : u32) -> Particle {\n  var p : Particle;\n  p.lifetime = 1.0;\n  p.size = 0.1;\n  p.color = vec4f(1.0);\n  p.random = random();\n"
        ++ statements emitterCode
        ++ statements startCode
        ++ "  p.baseColor = p.color;\n  p.baseSize = p.size;\n  return p;\n}\n\n"
        ++ "// in the effect's coordinates\nfn effectOverLifetime(particle : Particle) -> Particle {\n  var p = particle;\n"
        ++ (if List.isEmpty lifeCode then
                ""

            else
                "  let t = clamp(p.age / max(p.lifetime, 1.0e-6), 0.0, 1.0);\n  p.color = p.baseColor;\n  p.size = p.baseSize;\n"
                    ++ statements lifeCode
           )
        ++ "  return p;\n}\n\n"
        ++ "// in world coordinates, unless the effect is simulated locally\nfn update(particle : Particle, deltaTime : f32) -> Particle {\n  var p = particle;\n"
        ++ (if List.isEmpty forceCode then
                ""

            else
                "  let world = frame.placement.local == 0u;\n  if (world) { p = unplaceParticle(frame.placement, p); }\n"
                    ++ statements forceCode
                    ++ "  if (world) { p = placeParticle(frame.placement, p); }\n"
           )
        ++ "  p.position += p.velocity * deltaTime;\n  return overLifetime(p);\n}\n"
        ++ "\nfn overLifetime(particle : Particle) -> Particle {\n  if (frame.placement.local == 1u) { return effectOverLifetime(particle); }\n  return placeParticle(frame.placement, effectOverLifetime(unplaceParticle(frame.placement, particle)));\n}\n"
        ++ "\nfn spawned(index : u32) -> Particle {\n  let p = effectOverLifetime(spawn(index));\n  if (frame.placement.local == 1u) { return p; }\n  return placeParticle(frame.placement, p);\n}\n"


{-| The simulation: `prepare` works out how long to simulate (catching up on
time missed) and how many particles to spawn, then `simulate` moves, spawns
and collides every particle and writes the sort keys (`keys` and `order` cover
the whole sort, beyond `maxParticles`).
-}
simulationSource : String -> String -> String
simulationSource depthTexture code =
    Types.particleStructs
        ++ """
struct Camera {
  sceneProperties : mat4x4f,
  viewMatrix : mat4x4f,
  projectionMatrix : mat4x4f,
}

struct ParticleState {
  spawnBudget : f32,
  spawnCount : u32,
  spawned : atomic<u32>,
  frame : u32,
  time : f32,
  // the time to simulate this frame
  elapsed : f32,
  // time to catch up on: the prewarming, or time off screen
  missed : f32,
  // 0 when off screen
  running : u32,
}

@group(0) @binding(0) var<uniform> camera : Camera;
@group(0) @binding(1) var<storage, read_write> particles : array<Particle>;
@group(0) @binding(2) var<storage, read> frame : ParticleFrame;
@group(0) @binding(3) var<storage, read_write> state : ParticleState;
@group(0) @binding(4) var<storage, read_write> keys : array<f32>;
@group(0) @binding(5) var<storage, read_write> order : array<u32>;
@group(0) @binding(6) var depthTexture : """
        ++ depthTexture
        ++ """;

const maxStep = 1.0 / 30.0;

fn value(i : u32) -> f32 {
  return frame.values[i];
}

// where a custom module's parameters start
var<private> parameterBase : u32;

fn parameter(i : u32) -> f32 {
  return frame.values[parameterBase + i];
}

var<private> simulationTime : f32;

fn time() -> f32 {
  return simulationTime;
}

var<private> emitterCenter : vec3f;

var<private> seed : u32;

fn hash(value : u32) -> u32 {
  // PCG
  let h = value * 747796405u + 2891336453u;
  let word = ((h >> ((h >> 28u) + 4u)) ^ h) * 277803737u;
  return (word >> 22u) ^ word;
}

fn random() -> f32 {
  seed = hash(seed);
  return f32(seed >> 8u) / 16777216.0;
}

fn randomDirection() -> vec3f {
  let z = 2.0 * random() - 1.0;
  let angle = 6.28318530718 * random();
  let r = sqrt(max(0.0, 1.0 - z * z));
  return vec3f(r * cos(angle), r * sin(angle), z);
}

fn randomInSphere() -> vec3f {
  return randomDirection() * pow(random(), 1.0 / 3.0);
}

// A swirling flow, up to about 1 in size, without sources or sinks: each
// component only changes along the other two axes
fn turbulence(position : vec3f, t : f32) -> vec3f {
  let x = position;
  let large = vec3f(
    sin(1.7 * x.y + 0.9 * t) + sin(2.3 * x.z + 1.3 + 0.6 * t),
    sin(1.9 * x.z + 2.1 + 0.7 * t) + sin(2.1 * x.x + 0.4 + 1.1 * t),
    sin(1.3 * x.x + 4.2 + 0.8 * t) + sin(2.7 * x.y + 2.9 + 0.5 * t)
  );
  let small = vec3f(
    sin(4.1 * x.y + 5.3 * x.z + 1.7 * t + 0.3),
    sin(4.7 * x.z + 3.9 * x.x + 1.3 * t + 1.9),
    sin(3.7 * x.x + 4.3 * x.y + 1.9 * t + 3.1)
  );
  return 0.35 * large + 0.3 * small;
}

"""
        ++ code
        ++ """

// Whether any of the bounds can be on screen
fn boundsVisible() -> bool {
  let m = camera.projectionMatrix * camera.viewMatrix;
  var left = true;
  var right = true;
  var below = true;
  var above = true;
  var behind = true;
  for (var i = 0u; i < 8u; i++) {
    let corner = select(frame.boundsMin, frame.boundsMax, vec3<bool>((i & 1u) != 0u, (i & 2u) != 0u, (i & 4u) != 0u));
    let clip = m * vec4f(placePoint(frame.placement, corner), 1.0);
    left = left && clip.x < -clip.w;
    right = right && clip.x > clip.w;
    below = below && clip.y < -clip.w;
    above = above && clip.y > clip.w;
    behind = behind && clip.w <= 0.0;
  }
  return !(left || right || below || above || behind);
}

@compute @workgroup_size(1)
fn prepare() {
  if (state.frame == 0u) {
    state.missed = frame.prewarm;
  }
  state.frame += 1u;
  atomicStore(&state.spawned, 0u);
  let deltaTime = frame.deltaTime;
  if (frame.pauseOffScreen == 1u && !boundsVisible()) {
    // never losing the prewarming
    state.missed = max(state.missed, min(state.missed + deltaTime, frame.catchUp));
    state.running = 0u;
    state.elapsed = 0.0;
    state.spawnCount = 0u;
    return;
  }
  let elapsed = deltaTime + state.missed;
  state.missed = 0.0;
  state.running = 1u;
  state.elapsed = elapsed;
  let budget = state.spawnBudget + frame.spawnRate * elapsed;
  let count = floor(min(budget, f32(frame.maxParticles)));
  state.spawnBudget = min(budget - count, 1.0);
  state.spawnCount = u32(count);
  state.time += elapsed;
}

// From reversed WebGPU depth to the distance in front of the camera
fn viewDistance(depth : f32) -> f32 {
  let ndcZ = 1.0 - 2.0 * depth;
  let p = camera.projectionMatrix;
  let denominator = ndcZ * p[2][3] - p[2][2];
  if (abs(denominator) < 1.0e-9) {
    return 0.0;
  }
  return -(p[3][2] - ndcZ * p[3][3]) / denominator;
}

// The view space point at a pixel of the depth texture, at its depth
fn viewPointAt(pixel : vec2i, size : vec2f) -> vec4f {
  let depth = textureLoad(depthTexture, pixel, 0);
  let along = viewDistance(depth);
  let ndc = vec2f(2.0, -2.0) * ((vec2f(pixel) + 0.5) / size) + vec2f(-1.0, 1.0);
  let p = camera.projectionMatrix;
  let z = -along;
  let w = p[2][3] * z + p[3][3];
  let x = (ndc.x * w - p[2][0] * z - p[3][0]) / p[0][0];
  let y = (ndc.y * w - p[2][1] * z - p[3][1]) / p[1][1];
  return vec4f(x, y, z, depth);
}

fn toWorld(viewPoint : vec3f) -> vec3f {
  let rotation = mat3x3f(camera.viewMatrix[0].xyz, camera.viewMatrix[1].xyz, camera.viewMatrix[2].xyz);
  return transpose(rotation) * (viewPoint - camera.viewMatrix[3].xyz);
}

// Bounce off the opaque surfaces in the depth buffer: where a particle is
// behind the surface at its pixel but not far behind (so not behind an
// object), it's pushed back out in front of the surface along the view ray,
// and its velocity is reflected off the surface's normal.
fn collide(particle : Particle, deltaTime : f32) -> Particle {
  var p = particle;
  let view = camera.viewMatrix * vec4f(p.position, 1.0);
  let ahead = -view.z;
  let radius = 0.5 * p.size;
  if (ahead <= radius) { return p; }
  let clip = camera.projectionMatrix * view;
  if (clip.w <= 0.0) { return p; }
  let ndc = clip.xy / clip.w;
  if (any(abs(ndc) >= vec2f(1.0))) { return p; }
  let size = vec2f(textureDimensions(depthTexture));
  let pixel = vec2i((vec2f(0.5, -0.5) * ndc + 0.5) * size);
  let center = viewPointAt(pixel, size);
  if (center.w <= 0.0) { return p; }
  let surface = -center.z;
  let depthBelow = ahead + radius - surface;
  let thickness = max(4.0 * radius, 0.1 + length(p.velocity) * deltaTime);
  if (depthBelow <= 0.0 || depthBelow > thickness) { return p; }

  let maxPixel = vec2i(size) - 1;
  let right = viewPointAt(min(pixel + vec2i(1, 0), maxPixel), size).xyz;
  let left = viewPointAt(max(pixel - vec2i(1, 0), vec2i(0)), size).xyz;
  let up = viewPointAt(max(pixel - vec2i(0, 1), vec2i(0)), size).xyz;
  let down = viewPointAt(min(pixel + vec2i(0, 1), maxPixel), size).xyz;
  // the nearer neighbors along each axis, so edges don't tilt the normal
  let alongX = select(center.xyz - left, right - center.xyz, abs(right.z - center.z) < abs(left.z - center.z));
  let alongY = select(down - center.xyz, center.xyz - up, abs(up.z - center.z) < abs(down.z - center.z));
  var viewNormal = cross(alongX, alongY);
  if (dot(viewNormal, viewNormal) < 1.0e-20) { return p; }
  viewNormal = normalize(viewNormal);
  if (viewNormal.z < 0.0) { viewNormal = -viewNormal; }
  let rotation = mat3x3f(camera.viewMatrix[0].xyz, camera.viewMatrix[1].xyz, camera.viewMatrix[2].xyz);
  let normal = transpose(rotation) * viewNormal;

  // back along the view ray to the surface, then off it by the radius
  let onSurface = view.xyz * ((surface - radius) / ahead);
  p.position = toWorld(onSurface) + normal * (0.25 * radius);
  let speedIntoSurface = dot(p.velocity, normal);
  if (speedIntoSurface < 0.0) {
    let normalVelocity = speedIntoSurface * normal;
    let tangentVelocity = p.velocity - normalVelocity;
    p.velocity = tangentVelocity * (1.0 - frame.friction) - normalVelocity * frame.bounciness;
  }
  return p;
}

fn isAlive(p : Particle) -> bool {
  return p.age < p.lifetime;
}

// Simulate a particle for `duration` seconds up to `endTime`, in steps of at
// most `maxStep`
fn advance(particle : Particle, duration : f32, endTime : f32) -> Particle {
  var p = particle;
  let steps = clamp(u32(ceil(duration / maxStep)), 1u, 4096u);
  let h = duration / f32(steps);
  for (var i = 0u; i < steps; i++) {
    simulationTime = endTime - duration + f32(i + 1u) * h;
    p.age += h;
    if (!isAlive(p)) {
      break;
    }
    p = update(p, h);
    if (frame.collide == 1u) {
      if (frame.placement.local == 1u) {
        p = unplaceParticle(frame.placement, collide(placeParticle(frame.placement, p), h));
      } else {
        p = collide(p, h);
      }
    }
  }
  return p;
}

@compute @workgroup_size(64)
fn simulate(@builtin(global_invocation_id) id : vec3u) {
  let index = id.x;
  // off screen, everything stays as it was (keys and order included)
  if (index >= arrayLength(&keys) || state.running == 0u) { return; }
  order[index] = index;
  if (index >= frame.maxParticles) {
    keys[index] = 3.0e38;
    return;
  }
  seed = hash(index ^ hash(state.frame));
  var p = particles[index];
  let elapsed = state.elapsed;
  if (isAlive(p) && elapsed > 0.0) {
    p = advance(p, elapsed, state.time);
  }
  if (!isAlive(p)) {
    let k = atomicAdd(&state.spawned, 1u);
    if (k < state.spawnCount) {
      // spread over the time simulated, the first ones spawned last (so
      // when there isn't room for all, the oldest are left out)
      let age = elapsed * (f32(k) + random()) / f32(state.spawnCount);
      simulationTime = state.time - age;
      p = spawned(index);
      if (age > 0.0) {
        p = advance(p, age, state.time);
      }
    }
  }
  particles[index] = p;
  if (isAlive(p)) {
    // far particles first
    var position = p.position;
    if (frame.placement.local == 1u) {
      position = placePoint(frame.placement, position);
    }
    keys[index] = (camera.viewMatrix * vec4f(position, 1.0)).z;
  } else {
    keys[index] = 3.0e38;
  }
}
"""
