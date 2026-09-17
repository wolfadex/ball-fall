module WebGPU.Shader exposing
    ( Shader, ShaderInfo
    , create, compilationMessages
    )

{-| Shader modules written in [WGSL](https://www.w3.org/TR/WGSL/).

A single module may contain several entry points (vertex, fragment, and
compute), which pipelines select by name.

    Shader.create device
        { label = "triangle"
        , code = """
            @vertex
            fn vs(@builtin(vertex_index) i : u32) -> @builtin(position) vec4f {
                var pos = array<vec2f, 3>(vec2(0.0, 0.5), vec2(-0.5, -0.5), vec2(0.5, -0.5));
                return vec4f(pos[i], 0.0, 1.0);
            }

            @fragment
            fn fs() -> @location(0) vec4f {
                return vec4(1.0, 0.0, 0.0, 1.0);
            }
            """
        }

@docs Shader, ShaderInfo
@docs create, compilationMessages

-}

import Elm.Kernel.WebGPU
import Task exposing (Task)
import WebGPU


{-| A compiled WGSL module.
-}
type Shader
    = Shader


{-| -}
type alias ShaderInfo =
    { label : String
    , code : String
    }


{-| Compile a shader module. Fails with [`ShaderCompilation`](WebGPU#Error)
listing every message from the compiler when there is at least one error.
-}
create : WebGPU.Device -> ShaderInfo -> Task WebGPU.Error Shader
create =
    Elm.Kernel.WebGPU.createShader


{-| The compiler's warnings and other messages for a shader that compiled
(errors fail [`create`](#create) instead), for example to show them during
development:

    Shader.compilationMessages shader
        |> List.map WebGPU.compilationMessageToString

-}
compilationMessages : Shader -> List WebGPU.CompilationMessage
compilationMessages =
    Elm.Kernel.WebGPU.shaderMessages
