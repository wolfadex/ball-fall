module Scene3d.Context exposing (Context)

{-| The context that creating GPU resources (meshes, textures, fonts,
environments, particle systems and so on) takes.

@docs Context

-}

import Scene3d.Types as Types


{-| The GPU resources shared by every scene: the device, compiled pipelines,
uniform buffers, and the meshes used by the basic shapes. Create one with
[`Scene3d.init`](Scene3d#init) when your program starts and keep it in your
model. It's the same as [`Scene3d.Context`](Scene3d#Context).
-}
type alias Context =
    Types.Context
