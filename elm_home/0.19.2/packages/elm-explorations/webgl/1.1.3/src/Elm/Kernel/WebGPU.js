/*

import Elm.Kernel.Json exposing (unwrap)
import Elm.Kernel.List exposing (Nil, Cons, toArray, fromArray)
import Elm.Kernel.Scheduler exposing (binding, succeed, fail)
import Elm.Kernel.Utils exposing (Tuple0)
import Elm.Kernel.VirtualDom exposing (custom, doc)
import Maybe exposing (Just, Nothing)
import WebGPU as GPU exposing (NoPreference, LowPower, HighPerformance, CoreFeaturesAndLimits, DepthClipControl, Depth32FloatStencil8, TextureCompressionBc, TextureCompressionBcSliced3d, TextureCompressionEtc2, TextureCompressionAstc, TextureCompressionAstcSliced3d, TimestampQuery, IndirectFirstInstance, ShaderF16, Rg11b10UfloatRenderable, Bgra8UnormStorage, Float32Filterable, Float32Blendable, ClipDistances, DualSourceBlending, Subgroups, TextureFormatsTier1, TextureFormatsTier2, PrimitiveIndex, UnknownFeature, Never, Less, Equal, LessEqual, Greater, NotEqual, GreaterEqual, Always, defaultLimits, Destroyed, Unknown, ErrorMessage, WarningMessage, InfoMessage, NotSupported, AdapterUnavailable, DeviceUnavailable, Validation, OutOfMemory, Internal, ShaderCompilation, BufferMapFailed, ImageDecodeFailed)
import WebGPU.Buffer as GBuffer exposing (Vertex, Index, Uniform, Storage, Indirect, CopySource, CopyDestination, MapRead, MapWrite, QueryResolve)
import WebGPU.Texture as GTexture exposing (D1, D2, D3, CopySource, CopyDestination, TextureBinding, StorageBinding, RenderAttachment, Samples1, Samples4, View1D, View2D, View2DArray, ViewCube, ViewCubeArray, View3D, All, DepthOnly, StencilOnly, R8Unorm, R8Snorm, R8Uint, R8Sint, R16Unorm, R16Snorm, R16Uint, R16Sint, R16Float, Rg8Unorm, Rg8Snorm, Rg8Uint, Rg8Sint, R32Uint, R32Sint, R32Float, Rg16Unorm, Rg16Snorm, Rg16Uint, Rg16Sint, Rg16Float, Rgba8Unorm, Rgba8UnormSrgb, Rgba8Snorm, Rgba8Uint, Rgba8Sint, Bgra8Unorm, Bgra8UnormSrgb, Rgb9e5Ufloat, Rgb10a2Uint, Rgb10a2Unorm, Rg11b10Ufloat, Rg32Uint, Rg32Sint, Rg32Float, Rgba16Unorm, Rgba16Snorm, Rgba16Uint, Rgba16Sint, Rgba16Float, Rgba32Uint, Rgba32Sint, Rgba32Float, Stencil8, Depth16Unorm, Depth24Plus, Depth24PlusStencil8, Depth32Float, Depth32FloatStencil8, Bc1RgbaUnorm, Bc1RgbaUnormSrgb, Bc2RgbaUnorm, Bc2RgbaUnormSrgb, Bc3RgbaUnorm, Bc3RgbaUnormSrgb, Bc4RUnorm, Bc4RSnorm, Bc5RgUnorm, Bc5RgSnorm, Bc6hRgbUfloat, Bc6hRgbFloat, Bc7RgbaUnorm, Bc7RgbaUnormSrgb, Etc2Rgb8Unorm, Etc2Rgb8UnormSrgb, Etc2Rgb8a1Unorm, Etc2Rgb8a1UnormSrgb, Etc2Rgba8Unorm, Etc2Rgba8UnormSrgb, EacR11Unorm, EacR11Snorm, EacRg11Unorm, EacRg11Snorm, Astc4x4Unorm, Astc4x4UnormSrgb, Astc5x4Unorm, Astc5x4UnormSrgb, Astc5x5Unorm, Astc5x5UnormSrgb, Astc6x5Unorm, Astc6x5UnormSrgb, Astc6x6Unorm, Astc6x6UnormSrgb, Astc8x5Unorm, Astc8x5UnormSrgb, Astc8x6Unorm, Astc8x6UnormSrgb, Astc8x8Unorm, Astc8x8UnormSrgb, Astc10x5Unorm, Astc10x5UnormSrgb, Astc10x6Unorm, Astc10x6UnormSrgb, Astc10x8Unorm, Astc10x8UnormSrgb, Astc10x10Unorm, Astc10x10UnormSrgb, Astc12x10Unorm, Astc12x10UnormSrgb, Astc12x12Unorm, Astc12x12UnormSrgb)
import WebGPU.Sampler as GSampler exposing (ClampToEdge, Repeat, MirrorRepeat, Nearest, Linear)
import WebGPU.BindGroupLayout as GBindGroupLayout exposing (Vertex, Fragment, Compute, Buffer, Sampler, Texture, StorageTexture, ExternalTexture, Uniform, Storage, ReadOnlyStorage, Filtering, NonFiltering, Comparison, FloatSample, UnfilterableFloatSample, DepthSample, SintSample, UintSample, WriteOnly, ReadOnly, ReadWrite)
import WebGPU.BindGroup as GBindGroup exposing (BufferResource, SamplerResource, TextureViewResource, ExternalTextureResource)
import WebGPU.PipelineLayout as GPipelineLayout exposing (Auto, Explicit)
import WebGPU.RenderPipeline as GRenderPipeline exposing (PerVertex, PerInstance, Uint8, Uint8x2, Uint8x4, Sint8, Sint8x2, Sint8x4, Unorm8, Unorm8x2, Unorm8x4, Snorm8, Snorm8x2, Snorm8x4, Uint16, Uint16x2, Uint16x4, Sint16, Sint16x2, Sint16x4, Unorm16, Unorm16x2, Unorm16x4, Snorm16, Snorm16x2, Snorm16x4, Float16, Float16x2, Float16x4, Float32, Float32x2, Float32x3, Float32x4, Uint32, Uint32x2, Uint32x3, Uint32x4, Sint32, Sint32x2, Sint32x3, Sint32x4, Unorm10_10_10_2, Unorm8x4Bgra, PointList, LineList, LineStrip, TriangleList, TriangleStrip, Uint16Index, Uint32Index, Ccw, Cw, CullNone, CullFront, CullBack, Keep, Zero, Replace, Invert, IncrementClamp, DecrementClamp, IncrementWrap, DecrementWrap, Red, Green, Blue, Alpha, Add, Subtract, ReverseSubtract, Min, Max, FactorZero, FactorOne, Src, OneMinusSrc, SrcAlpha, OneMinusSrcAlpha, Dst, OneMinusDst, DstAlpha, OneMinusDstAlpha, SrcAlphaSaturated, Constant, OneMinusConstant, Src1, OneMinusSrc1, Src1Alpha, OneMinusSrc1Alpha)
import WebGPU.QuerySet as GQuerySet exposing (Occlusion, Timestamp)
import WebGPU.RenderPass as GRenderPass exposing (Clear, Load, Store, Discard, ReadWrite, ReadOnly, Unused, SetPipeline, SetBindGroup, SetVertexBuffer, SetIndexBuffer, SetViewport, SetScissorRect, SetBlendConstant, SetStencilReference, Draw, DrawIndexed, DrawIndirect, DrawIndexedIndirect, ExecuteBundles, OcclusionQuery, Batch, DebugGroup, DebugMarker)
import WebGPU.ComputePass as GComputePass exposing (SetPipeline, SetBindGroup, Dispatch, DispatchIndirect, Batch, DebugGroup, DebugMarker)
import WebGPU.RenderBundle as GRenderBundle exposing (SetPipeline, SetBindGroup, SetVertexBuffer, SetIndexBuffer, Draw, DrawIndexed, DrawIndirect, DrawIndexedIndirect, Batch, DebugGroup, DebugMarker)
import WebGPU.Command as GCommand exposing (RenderPass, ComputePass, WriteBuffer, WriteTexture, CopyImageToTexture, CopyBufferToBuffer, CopyBufferToTexture, CopyTextureToBuffer, CopyTextureToTexture, ClearBuffer, ResolveQuerySet, GenerateMipmaps, Blit, Batch, DebugGroup, NoFlip, FlipHorizontal, FlipVertical, FlipBoth)
import WebGPU.Canvas as GCanvas exposing (Opaque, Premultiplied, Srgb, DisplayP3, Standard, Extended)

*/

// WebGPU kernel.
//
// The Elm modules hand their records and custom types straight to this file,
// which translates them into WebGPU descriptors and method calls, and builds
// Elm values (records, Lists, `WebGPU.Error`) for anything coming back.
//
// Custom types are matched by their runtime tag, which differs per build:
//
//   dev:        every constructor is an object, `{ $: 'Bgra8Unorm' }`
//   --optimize: constructors with arguments are objects, `{ $: 0, a: ... }`,
//               but types whose constructors are all nullary become plain
//               integers, `Bgra8Unorm = 26`
//
// `_WebGPU_tagOf` handles both, and the tables below are keyed by tags read
// off the real constructors, so they are correct in either build.

// HELPERS

function _WebGPU_tagOf(value) {
  return typeof value === "object" ? value.$ : value;
}

function _WebGPU_table(pairs) {
  var table = {};
  for (var i = 0; i < pairs.length; i++) {
    table[pairs[i][0]] = pairs[i][1];
  }
  return table;
}

var _WebGPU_tablesCache;

function _WebGPU_T() {
  return _WebGPU_tablesCache || (_WebGPU_tablesCache = _WebGPU_buildTables());
}

function _WebGPU_enum(table, value) {
  return _WebGPU_T()[table][_WebGPU_tagOf(value)];
}

function _WebGPU_flags(table, list) {
  var values = __List_toArray(list);
  var mask = 0;
  for (var i = 0; i < values.length; i++) {
    mask |= _WebGPU_enum(table, values[i]);
  }
  return mask;
}

function _WebGPU_maybe(maybe) {
  return _WebGPU_tagOf(maybe) === _WebGPU_tagOf(__Maybe_Nothing) ? undefined : maybe.a;
}

function _WebGPU_or(value, fallback) {
  return value === undefined ? fallback : value;
}

/** Copy an object, leaving out members that are `undefined`. */
function _WebGPU_defined(object) {
  var out = {};
  for (var key in object) {
    if (object[key] !== undefined) {
      out[key] = object[key];
    }
  }
  return out;
}

function _WebGPU_constants(list) {
  var pairs = __List_toArray(list);
  var out = {};
  for (var i = 0; i < pairs.length; i++) {
    out[pairs[i].a] = pairs[i].b;
  }
  return out;
}

function _WebGPU_map(list, fn) {
  return __List_toArray(list).map(fn);
}

// ERRORS

function _WebGPU_toError(error) {
  var message = error && error.message !== undefined ? String(error.message) : String(error);

  if (typeof GPUValidationError !== "undefined" && error instanceof GPUValidationError) {
    return __GPU_Validation(message);
  }
  if (typeof GPUOutOfMemoryError !== "undefined" && error instanceof GPUOutOfMemoryError) {
    return __GPU_OutOfMemory(message);
  }
  if (typeof GPUPipelineError !== "undefined" && error instanceof GPUPipelineError) {
    return error.reason === "validation" ? __GPU_Validation(message) : __GPU_Internal(message);
  }
  if (error instanceof TypeError) {
    // A descriptor the browser could not even parse.
    return __GPU_Validation(message);
  }
  return __GPU_Internal(message);
}

/**
 * Run `fn` inside validation, out-of-memory, and internal error scopes. Calls
 * `onSuccess` with its result (`fn` may return a promise), or `onError` with
 * a `WebGPU.Error`.
 */
function _WebGPU_scoped(device, fn, onSuccess, onError) {
  device.pushErrorScope("internal");
  device.pushErrorScope("out-of-memory");
  device.pushErrorScope("validation");

  var outcome;
  var outerCreated = _WebGPU_lazyCreated;
  var created = (_WebGPU_lazyCreated = []);
  try {
    outcome = Promise.resolve(fn()).then(
      function (value) { return { ok: value }; },
      function (error) { return { error: error }; }
    );
  } catch (error) {
    outcome = Promise.resolve({ error: error });
  } finally {
    _WebGPU_lazyCreated = outerCreated;
  }
  function discardCreated() {
    created.forEach(function (c) {
      _WebGPU_destroyLazy(c.device, c.key, c.entry);
    });
  }

  var scopes = Promise.all([device.popErrorScope(), device.popErrorScope(), device.popErrorScope()]);

  Promise.all([outcome, scopes]).then(
    function (results) {
      var result = results[0];
      var scoped = results[1][0] || results[1][1] || results[1][2];
      if (scoped) {
        discardCreated();
        onError(_WebGPU_toError(scoped));
      } else if ("error" in result) {
        discardCreated();
        onError(_WebGPU_toError(result.error));
      } else {
        onSuccess(result.ok);
      }
    },
    function (error) {
      onError(_WebGPU_toError(error));
    }
  );
}

/** An Elm task that runs `fn` with `_WebGPU_scoped`. */
function _WebGPU_create(device, fn) {
  return __Scheduler_binding(function (callback) {
    _WebGPU_scoped(
      device,
      fn,
      function (value) {
        _WebGPU_track(value);
        callback(__Scheduler_succeed(_WebGPU_isGpuObject(value) ? _WebGPU_identify(value) : value));
      },
      function (error) {
        callback(__Scheduler_fail(error));
      }
    );
  });
}

// ADAPTER AND DEVICE

function _WebGPU_requestAdapter(options) {
  return __Scheduler_binding(function (callback) {
    if (typeof navigator === "undefined" || !navigator.gpu) {
      callback(__Scheduler_fail(__GPU_NotSupported));
      return;
    }
    navigator.gpu
      .requestAdapter(
        _WebGPU_defined({
          powerPreference: _WebGPU_enum("powerPreference", options.__$powerPreference),
          forceFallbackAdapter: options.__$forceFallbackAdapter,
        })
      )
      .then(
        function (adapter) {
          callback(adapter ? __Scheduler_succeed(_WebGPU_identify(adapter)) : __Scheduler_fail(__GPU_AdapterUnavailable));
        },
        function (error) {
          callback(__Scheduler_fail(__GPU_Internal(String(error && error.message))));
        }
      );
  });
}

function _WebGPU_adapterInfo(adapter) {
  var info = adapter.info || {};
  return {
    __$vendor: info.vendor || "",
    __$architecture: info.architecture || "",
    __$device: info.device || "",
    __$description: info.description || "",
    __$subgroupMinSize: info.subgroupMinSize || 0,
    __$subgroupMaxSize: info.subgroupMaxSize || 0,
    __$isFallbackAdapter: !!(info.isFallbackAdapter || adapter.isFallbackAdapter),
  };
}

function _WebGPU_features(object) {
  var names = Array.from(object.features);
  return __List_fromArray(
    names.map(function (name) {
      return _WebGPU_featureFromString()[name] || __GPU_UnknownFeature(name);
    })
  );
}

var _WebGPU_adapterFeatures = _WebGPU_features;
var _WebGPU_deviceFeatures = _WebGPU_features;

function _WebGPU_featureName(feature) {
  var features = _WebGPU_featureFromString();
  for (var name in features) {
    if (_WebGPU_tagOf(features[name]) === _WebGPU_tagOf(feature)) {
      return name;
    }
  }
  return undefined;
}

function _WebGPU_adapterLimits(adapter) {
  return _WebGPU_limitsFromJs(adapter.limits);
}

function _WebGPU_deviceLimits(device) {
  return _WebGPU_limitsFromJs(device.limits);
}

var _WebGPU_requestDevice = F2(function (info, adapter) {
  return __Scheduler_binding(function (callback) {
    adapter
      .requestDevice({
        label: info.__$label,
        requiredFeatures: _WebGPU_map(info.__$requiredFeatures, _WebGPU_featureNameOrUnknown),
        // Only ask for limits the browser knows about, older browsers reject
        // unknown names.
        requiredLimits: _WebGPU_limitsToJs(info.__$requiredLimits, adapter.limits),
      })
      .then(
        function (device) {
          _WebGPU_deviceState(device);
          callback(__Scheduler_succeed(_WebGPU_identify(device)));
        },
        function (error) {
          callback(__Scheduler_fail(__GPU_DeviceUnavailable(String(error && error.message))));
        }
      );
  });
});

function _WebGPU_featureNameOrUnknown(feature) {
  return _WebGPU_tagOf(feature) === _WebGPU_tagOf(__GPU_UnknownFeature("")) ? feature.a : _WebGPU_featureName(feature);
}

// Every device is watched from the start: canvases stop drawing once it is
// lost, and errors outside any error scope (none of this package's tasks or
// frames) are queued for `WebGPU.uncapturedError`, up to a limit, until read.

var _WebGPU_devices = new WeakMap();
var _WebGPU_uncapturedLimit = 100;

function _WebGPU_deviceState(device) {
  var state = _WebGPU_devices.get(device);
  if (!state) {
    state = { lost: false, errors: [], waiters: [] };
    _WebGPU_devices.set(device, state);
    device.lost.then(function () {
      state.lost = true;
    });
    device.addEventListener("uncapturederror", function (event) {
      var error = _WebGPU_toError(event.error);
      if (state.waiters.length) {
        state.waiters.shift()(error);
      } else if (state.errors.length < _WebGPU_uncapturedLimit) {
        state.errors.push(error);
      }
    });
  }
  return state;
}

function _WebGPU_uncapturedError(device) {
  return __Scheduler_binding(function (callback) {
    var state = _WebGPU_deviceState(device);
    if (state.errors.length) {
      callback(__Scheduler_succeed(state.errors.shift()));
      return;
    }
    function waiter(error) {
      callback(__Scheduler_succeed(error));
    }
    state.waiters.push(waiter);
    return function () {
      var index = state.waiters.indexOf(waiter);
      if (index >= 0) state.waiters.splice(index, 1);
    };
  });
}

function _WebGPU_lost(device) {
  return __Scheduler_binding(function (callback) {
    device.lost.then(function (info) {
      callback(
        __Scheduler_succeed({
          __$reason: info.reason === "destroyed" ? __GPU_Destroyed : __GPU_Unknown,
          __$message: info.message || "",
        })
      );
    });
  });
}

// GENERIC

function _WebGPU_destroy(object) {
  return __Scheduler_binding(function (callback) {
    // lazy textures belong to their cache (see `_WebGPU_lazyTexture`), canvas
    // textures and attachments to their canvas (see `_WebGPU_kernelOwned`)
    if (!object.__lazyTexture && !object.__kernelOwned) {
      _WebGPU_untrack(object);
      object.destroy();
    }
    callback(__Scheduler_succeed(__Utils_Tuple0));
  });
}

// `bindGroupLayout` is a plain function, so like views it returns a stand-in
// that becomes the real layout where it is used, inside a task's error scopes
// (an index without a group is reported there). Memoized, so that the same
// pipeline and index always give the same layout (browsers return a new
// wrapper object for every call), which keeps `==` and the lazy bind group
// cache working.
var _WebGPU_bindGroupLayouts = new WeakMap();

var _WebGPU_getBindGroupLayout = F2(function (index, pipeline) {
  var layouts = _WebGPU_bindGroupLayouts.get(pipeline);
  if (!layouts) {
    layouts = [];
    _WebGPU_bindGroupLayouts.set(pipeline, layouts);
  }
  return (
    layouts[index] ||
    (layouts[index] = _WebGPU_identify(
      _WebGPU_hidden({}, { __autoLayout: true, __pipeline: pipeline, __index: index, __layout: null })
    ))
  );
});

function _WebGPU_resolveLayout(layout) {
  if (!layout || !layout.__autoLayout) {
    return layout;
  }
  return layout.__layout || (layout.__layout = layout.__pipeline.getBindGroupLayout(layout.__index));
}

// BUFFER

var _WebGPU_createBuffer = F2(function (device, info) {
  return _WebGPU_create(device, function () {
    return device.createBuffer({
      label: info.__$label,
      size: info.__$size,
      usage: _WebGPU_flags("bufferUsage", info.__$usage),
    });
  });
});

var _WebGPU_createBufferWithData = F3(function (device, info, data) {
  return _WebGPU_create(device, function () {
    // Buffers mapped at creation must have a size that is a multiple of 4.
    var buffer = device.createBuffer({
      label: info.__$label,
      size: Math.ceil(data.byteLength / 4) * 4,
      usage: _WebGPU_flags("bufferUsage", info.__$usage),
      mappedAtCreation: true,
    });
    new Uint8Array(buffer.getMappedRange()).set(new Uint8Array(data.buffer, data.byteOffset, data.byteLength));
    buffer.unmap();
    return buffer;
  });
});

function _WebGPU_bufferSize(buffer) {
  return buffer.size;
}

function _WebGPU_bufferUsage(buffer) {
  return _WebGPU_bufferUsageList(buffer.usage);
}

function _WebGPU_readBuffer(options) {
  return __Scheduler_binding(function (callback) {
    var buffer = options.__$buffer;
    var offset = options.__$offset;
    var size = _WebGPU_maybe(options.__$size);
    if (size === undefined) size = buffer.size - offset;
    buffer.mapAsync(1 /* GPUMapMode.READ */, offset, size).then(
      function () {
        var copy = buffer.getMappedRange(offset, size).slice(0);
        buffer.unmap();
        callback(__Scheduler_succeed(new DataView(copy)));
      },
      function (error) {
        callback(__Scheduler_fail(__GPU_BufferMapFailed(String(error && error.message))));
      }
    );
  });
}

// Map a buffer created with `MapWrite` usage, fill a range of it and unmap it
// again, so it can be copied from in the next submit. Mapped ranges must be a
// multiple of 4 bytes long.
function _WebGPU_writeMappedBuffer(options) {
  return __Scheduler_binding(function (callback) {
    var buffer = options.__$buffer;
    var offset = options.__$offset;
    var data = options.__$data;
    var size = Math.ceil(data.byteLength / 4) * 4;
    buffer.mapAsync(2 /* GPUMapMode.WRITE */, offset, size).then(
      function () {
        new Uint8Array(buffer.getMappedRange(offset, size)).set(new Uint8Array(data.buffer, data.byteOffset, data.byteLength));
        buffer.unmap();
        callback(__Scheduler_succeed(__Utils_Tuple0));
      },
      function (error) {
        callback(__Scheduler_fail(__GPU_BufferMapFailed(String(error && error.message))));
      }
    );
  });
}

// TEXTURE

var _WebGPU_createTexture = F2(function (device, info) {
  return _WebGPU_create(device, function () {
    return device.createTexture(_WebGPU_textureDescriptor(info));
  });
});

// Textures that are filled in when they are created, so that a texture value
// never exists without its contents.

var _WebGPU_COPY_DST = 0x02;
var _WebGPU_RENDER_ATTACHMENT = 0x10;

var _WebGPU_createTextureWithData = F3(function (device, info, data) {
  return _WebGPU_create(device, function () {
    var descriptor = _WebGPU_textureDescriptor(info);
    descriptor.usage |= _WebGPU_COPY_DST;
    if (descriptor.mipLevelCount > 1) descriptor.usage |= _WebGPU_RENDER_ATTACHMENT;
    var texture = device.createTexture(descriptor);
    var size = descriptor.size;
    // tightly packed rows of the first mip level, for every layer
    var rows = size.height * size.depthOrArrayLayers;
    device.queue.writeTexture(
      { texture: texture },
      data,
      { bytesPerRow: rows > 0 ? data.byteLength / rows : 0, rowsPerImage: size.height },
      size
    );
    _WebGPU_mipmapsNow(device, texture);
    return texture;
  });
});

var _WebGPU_textureFromImages = F3(function (device, info, images) {
  return _WebGPU_create(device, function () {
    var list = __List_toArray(images);
    if (list.length === 0) {
      throw new TypeError("Texture.fromImages needs at least one image");
    }
    var width = list[0].width;
    var height = list[0].height;
    var texture = device.createTexture({
      label: info.__$label,
      size: { width: width, height: height, depthOrArrayLayers: list.length },
      format: _WebGPU_enum("format", info.__$format),
      dimension: "2d",
      mipLevelCount: info.__$mipmaps ? Math.floor(Math.log2(Math.max(width, height))) + 1 : 1,
      // copying images needs both
      usage: _WebGPU_flags("textureUsage", info.__$usage) | _WebGPU_COPY_DST | _WebGPU_RENDER_ATTACHMENT,
    });
    for (var i = 0; i < list.length; i++) {
      device.queue.copyExternalImageToTexture(
        { source: list[i], flipY: info.__$flipY },
        { texture: texture, origin: { x: 0, y: 0, z: i }, premultipliedAlpha: info.__$premultipliedAlpha },
        { width: width, height: height, depthOrArrayLayers: 1 }
      );
    }
    _WebGPU_mipmapsNow(device, texture);
    return texture;
  });
});

/** Generate all mip levels of a texture from its first, right away. */
function _WebGPU_mipmapsNow(device, texture) {
  if (texture.mipLevelCount > 1) {
    var state = { device: device, encoder: null, groups: [] };
    _WebGPU_generateMipmaps(state, texture);
    _WebGPU_flush(state);
  }
}

// LAZY TEXTURES
//
// A lazy texture is a pure description: a key, a texture descriptor and the
// commands that fill it in. It is created and filled the first time it is
// used (when a view of it is bound or attached, or it is copied to or from),
// in its own submission ahead of the commands using it, then cached by key.
// Since its contents only depend on the key, the same description built every
// frame keeps using the same texture. The least recently used textures are
// destroyed once there are more than `_WebGPU_lazyTextureLimit`, but never
// ones used in the current submission; one that is used again afterwards is
// simply recreated.

var _WebGPU_lazyTextureLimit = 64;

var _WebGPU_lazyTexture = F2(function (device, description) {
  var info = description.__$texture;
  return _WebGPU_hidden(
    {
      __lazyTexture: true,
      __device: device,
      __key: description.__$key,
      __info: info,
    },
    {
      // a function, which `==` would crash on; the key stands for it
      __initialize: description.__$initialize,
      // the same key with a different descriptor is a different texture
      __cacheKey: description.__$key + "\u0000" + JSON.stringify(_WebGPU_textureDescriptor(info)),
    }
  );
});

// Lazy textures destroyed so far (evicted, or failed to initialize), so that
// memoized lazy bind groups know when to look themselves up again.
var _WebGPU_lazyGeneration = 0;

// Lazy textures created during the current `_WebGPU_scoped` call, destroyed
// again if it fails, so that a failed initialization isn't cached.
var _WebGPU_lazyCreated = null;

// Set while resolving resources that outlive the current submission (in
// `BindGroup.create` and `RenderBundle.create`), which can't use lazy
// textures since those may be destroyed and recreated.
var _WebGPU_permanent = false;

function _WebGPU_destroyLazy(device, key, entry) {
  var cache = _WebGPU_lazyTextureCache(device);
  if (cache.get(key) === entry) cache.delete(key);
  _WebGPU_untrack(entry.texture);
  entry.texture.destroy();
  _WebGPU_lazyGeneration++;
}

var _WebGPU_lazyTextures = new WeakMap();

function _WebGPU_lazyTextureCache(device) {
  var cache = _WebGPU_lazyTextures.get(device);
  if (!cache) {
    cache = new Map();
    _WebGPU_lazyTextures.set(device, cache);
  }
  return cache;
}

function _WebGPU_resolveTexture(texture) {
  if (!texture || !texture.__lazyTexture) {
    return texture;
  }
  if (_WebGPU_permanent) {
    throw new TypeError(
      "A view of a lazy texture can only be used in commands and lazy bind groups, since the texture may be recreated; use BindGroup.lazy"
    );
  }
  var device = texture.__device;
  var key = texture.__cacheKey;
  var cache = _WebGPU_lazyTextureCache(device);
  var entry = cache.get(key);
  if (entry) {
    // move to the end, as the most recently used
    cache.delete(key);
  } else {
    entry = { texture: _WebGPU_identify(device.createTexture(_WebGPU_textureDescriptor(texture.__info))), views: new Map() };
    _WebGPU_track(entry.texture);
    if (_WebGPU_lazyCreated) _WebGPU_lazyCreated.push({ device: device, key: key, entry: entry });
    var state = { device: device, encoder: null, groups: [] };
    _WebGPU_runCommands(state, texture.__initialize(entry.texture));
    _WebGPU_flush(state);
  }
  entry.frame = _WebGPU_frame;
  cache.set(key, entry);
  if (cache.size > _WebGPU_lazyTextureLimit) {
    var excess = cache.size - _WebGPU_lazyTextureLimit;
    cache.forEach(function (old, oldKey) {
      if (excess > 0 && old.frame !== _WebGPU_frame) {
        _WebGPU_destroyLazy(device, oldKey, old);
        excess--;
      }
    });
  }
  return entry.texture;
}

function _WebGPU_resolveView(view) {
  if (!view || !view.__lazyView) {
    return view;
  }
  if (view.__texture.__lazyTexture) {
    // the texture may have been recreated since
    return _WebGPU_viewOf(_WebGPU_resolveTexture(view.__texture), view.__info);
  }
  // Elm code usually keeps its views (in a model or a material), so remember
  // the real view on the stand-in, out of sight of `==`
  if (!view.__view) {
    _WebGPU_hidden(view, { __view: _WebGPU_viewOf(view.__texture, view.__info) });
  }
  return view.__view;
}

function _WebGPU_textureDescriptor(info) {
  return {
    label: info.__$label,
    size: _WebGPU_size(info.__$size),
    format: _WebGPU_enum("format", info.__$format),
    dimension: _WebGPU_enum("textureDimension", info.__$dimension),
    mipLevelCount: info.__$mipLevelCount,
    sampleCount: _WebGPU_enum("sampleCount", info.__$sampleCount),
    usage: _WebGPU_flags("textureUsage", info.__$usage),
    viewFormats: _WebGPU_map(info.__$viewFormats, function (format) {
      return _WebGPU_enum("format", format);
    }),
  };
}

function _WebGPU_size(size) {
  return {
    width: size.__$width,
    height: size.__$height,
    depthOrArrayLayers: size.__$depthOrArrayLayers,
  };
}

function _WebGPU_textureWidth(texture) {
  return texture.__lazyTexture ? texture.__info.__$size.__$width : texture.width;
}

function _WebGPU_textureHeight(texture) {
  return texture.__lazyTexture ? texture.__info.__$size.__$height : texture.height;
}

function _WebGPU_textureDepthOrArrayLayers(texture) {
  return texture.__lazyTexture ? texture.__info.__$size.__$depthOrArrayLayers : texture.depthOrArrayLayers;
}

function _WebGPU_textureFormat(texture) {
  return texture.__lazyTexture ? texture.__info.__$format : _WebGPU_formatFromName(texture.format) || __GTexture_Rgba8Unorm;
}

// `Texture.view` is a plain function, so it returns a stand-in that becomes a
// real `GPUTextureView` where it is used: in a task or a frame, whose error
// scopes then report an invalid view. Two stand-ins are `==` when they
// describe the same view of the same texture. The real views are memoized per
// texture and view description, so that building the same view every frame
// gives the same `GPUTextureView` (and lazy bind groups using it stay cached).

var _WebGPU_createView = F2(function (info, texture) {
  return { __lazyView: true, __texture: texture, __info: info };
});

var _WebGPU_views = new WeakMap();

function _WebGPU_viewOf(texture, info) {
  var format = _WebGPU_maybe(info.__$format);
  var dimension = _WebGPU_maybe(info.__$dimension);
  var descriptor = _WebGPU_defined({
    label: info.__$label,
    format: format && _WebGPU_enum("format", format),
    dimension: dimension && _WebGPU_enum("viewDimension", dimension),
    aspect: _WebGPU_enum("aspect", info.__$aspect),
    baseMipLevel: info.__$baseMipLevel,
    mipLevelCount: _WebGPU_maybe(info.__$mipLevelCount),
    baseArrayLayer: info.__$baseArrayLayer,
    arrayLayerCount: _WebGPU_maybe(info.__$arrayLayerCount),
  });
  var views = _WebGPU_views.get(texture);
  if (!views) {
    views = new Map();
    _WebGPU_views.set(texture, views);
  }
  var key = JSON.stringify(descriptor);
  var view = views.get(key);
  if (!view) {
    view = _WebGPU_identify(texture.createView(descriptor));
    views.set(key, view);
  }
  return view;
}

// Elm's `==` compares objects by their enumerable properties, which for
// WebGPU objects are only inherited ones like `label` and `size`, so two
// different buffers with the same description would be equal. Every WebGPU
// object handed to Elm gets an own `elmId` (enumerated before the inherited
// properties), so that `==` tells whether two values are the same GPU object.
// Pure descriptions (lazy textures, views of them and lazy bind groups) are
// compared by their description instead; their kernel-only fields are hidden
// from `==`, see `_WebGPU_hidden`.

var _WebGPU_nextId = 0;

function _WebGPU_identify(object) {
  if (
    object !== null &&
    typeof object === "object" &&
    !Object.prototype.hasOwnProperty.call(object, "elmId") &&
    Object.isExtensible(object)
  ) {
    object.elmId = ++_WebGPU_nextId;
  }
  return object;
}

function _WebGPU_isGpuObject(value) {
  return (
    value !== null &&
    typeof value === "object" &&
    typeof value.constructor === "function" &&
    /^GPU/.test(value.constructor.name)
  );
}

/** Add fields that Elm's `==` (and `Debug.toString`) don't see. */
function _WebGPU_hidden(object, fields) {
  for (var name in fields) {
    Object.defineProperty(object, name, { value: fields[name], writable: true, enumerable: false });
  }
  return object;
}

function _WebGPU_formatToString(format) {
  return _WebGPU_enum("format", format);
}

function _WebGPU_formatFromString(name) {
  var format = _WebGPU_formatFromName(name);
  return format ? __Maybe_Just(format) : __Maybe_Nothing;
}

// SAMPLER

var _WebGPU_createSampler = F2(function (device, info) {
  return _WebGPU_create(device, function () {
    var compare = _WebGPU_maybe(info.__$compare);
    return _WebGPU_identify(device.createSampler(
      _WebGPU_defined({
        label: info.__$label,
        addressModeU: _WebGPU_enum("addressMode", info.__$addressModeU),
        addressModeV: _WebGPU_enum("addressMode", info.__$addressModeV),
        addressModeW: _WebGPU_enum("addressMode", info.__$addressModeW),
        magFilter: _WebGPU_enum("filterMode", info.__$magFilter),
        minFilter: _WebGPU_enum("filterMode", info.__$minFilter),
        mipmapFilter: _WebGPU_enum("filterMode", info.__$mipmapFilter),
        lodMinClamp: info.__$lodMinClamp,
        lodMaxClamp: info.__$lodMaxClamp,
        compare: compare && _WebGPU_enum("compare", compare),
        maxAnisotropy: info.__$maxAnisotropy,
      })
    ));
  });
});

// SHADER

var _WebGPU_createShader = F2(function (device, info) {
  return __Scheduler_binding(function (callback) {
    var module;
    var compilation;
    // A failed compilation also raises a generic validation error, prefer
    // the compiler's messages when there are any errors among them.
    var finish = function (error) {
      var messages = compilation ? Array.from(compilation.messages) : [];
      if (messages.some(function (m) { return m.type === "error"; })) {
        callback(__Scheduler_fail(__GPU_ShaderCompilation(__List_fromArray(messages.map(_WebGPU_compilationMessage)))));
      } else if (error) {
        callback(__Scheduler_fail(error));
      } else {
        _WebGPU_hidden(module, { __messages: __List_fromArray(messages.map(_WebGPU_compilationMessage)) });
        callback(__Scheduler_succeed(_WebGPU_identify(module)));
      }
    };
    _WebGPU_scoped(
      device,
      function () {
        module = device.createShaderModule({ label: info.__$label, code: info.__$code });
        return module.getCompilationInfo().then(function (info) {
          compilation = info;
        });
      },
      function () {
        finish(null);
      },
      finish
    );
  });
});

function _WebGPU_compilationMessage(message) {
  return {
    __$severity:
      message.type === "error"
        ? __GPU_ErrorMessage
        : message.type === "warning"
          ? __GPU_WarningMessage
          : __GPU_InfoMessage,
    __$message: message.message,
    __$line: message.lineNum,
    __$column: message.linePos,
    __$offset: message.offset,
    __$length: message.length,
  };
}

function _WebGPU_shaderMessages(module) {
  return module.__messages || __List_Nil;
}

// IMAGE

function _WebGPU_loadImage(url) {
  return __Scheduler_binding(function (callback) {
    fetch(url)
      .then(function (response) {
        if (!response.ok) {
          throw new Error("HTTP " + response.status + " for " + url);
        }
        return response.blob();
      })
      .then(function (blob) {
        return createImageBitmap(blob, { colorSpaceConversion: "none" });
      })
      .then(
        function (image) {
          callback(__Scheduler_succeed(image));
        },
        function (error) {
          callback(__Scheduler_fail(__GPU_ImageDecodeFailed(String(error && error.message))));
        }
      );
  });
}

var _WebGPU_imageFromBytes = F2(function (mimeType, data) {
  return __Scheduler_binding(function (callback) {
    createImageBitmap(new Blob([data], { type: mimeType }), { colorSpaceConversion: "none" }).then(
      function (image) {
        callback(__Scheduler_succeed(image));
      },
      function (error) {
        callback(__Scheduler_fail(__GPU_ImageDecodeFailed(String(error && error.message))));
      }
    );
  });
});

function _WebGPU_imageWidth(image) {
  return image.width;
}

function _WebGPU_imageHeight(image) {
  return image.height;
}

// BIND GROUP LAYOUT

var _WebGPU_createBindGroupLayout = F2(function (device, info) {
  return _WebGPU_create(device, function () {
    return device.createBindGroupLayout({
      label: info.__$label,
      entries: _WebGPU_map(info.__$entries, _WebGPU_bindGroupLayoutEntry),
    });
  });
});

function _WebGPU_bindGroupLayoutEntry(entry) {
  var out = {
    binding: entry.__$binding,
    visibility: _WebGPU_flags("shaderStage", entry.__$visibility),
  };
  var resource = entry.__$resource;
  var r = resource.a;
  switch (_WebGPU_enum("binding", resource)) {
    case "Buffer":
      out.buffer = {
        type: _WebGPU_enum("bufferBindingType", r.__$bufferType),
        hasDynamicOffset: r.__$hasDynamicOffset,
        minBindingSize: r.__$minBindingSize,
      };
      break;
    case "Sampler":
      out.sampler = { type: _WebGPU_enum("samplerBindingType", r) };
      break;
    case "Texture":
      out.texture = {
        sampleType: _WebGPU_enum("textureSampleType", r.__$sampleType),
        viewDimension: _WebGPU_enum("viewDimension", r.__$viewDimension),
        multisampled: r.__$multisampled,
      };
      break;
    case "StorageTexture":
      out.storageTexture = {
        access: _WebGPU_enum("storageTextureAccess", r.__$access),
        format: _WebGPU_enum("format", r.__$format),
        viewDimension: _WebGPU_enum("viewDimension", r.__$viewDimension),
      };
      break;
    case "ExternalTexture":
      out.externalTexture = {};
      break;
  }
  return out;
}

// BIND GROUP
//
// A bind group with an external texture can't be created up front, because
// `importExternalTexture` results expire at the end of the current task.
// Instead `createBindGroup` returns a stand-in that is turned into a real
// `GPUBindGroup` each time it is encoded, see `_WebGPU_resolveBindGroup`.

var _WebGPU_createBindGroup = F2(function (device, info) {
  var entries = info.__$entries;

  if (_WebGPU_hasExternal(entries)) {
    return __Scheduler_binding(function (callback) {
      callback(
        __Scheduler_succeed(
          _WebGPU_identify({
            __external: true,
            __device: device,
            __label: info.__$label,
            __layout: info.__$layout,
            __entries: entries,
          })
        )
      );
    });
  }

  return _WebGPU_create(device, function () {
    return _WebGPU_permanently(function () {
      return device.createBindGroup(_WebGPU_bindGroupDescriptor(device, info.__$label, info.__$layout, entries));
    });
  });
});

/** Whether a list of bind group entries has an external texture. */
function _WebGPU_hasExternal(entries) {
  for (; entries.b; entries = entries.b) {
    if (_WebGPU_enum("resource", entries.a.__$resource) === "ExternalTextureResource") return true;
  }
  return false;
}

// Kernel-only state of bind group stand-ins (the real bind group, and when it
// was made), under a symbol so that Elm's `==` (which only looks at string
// keys) doesn't see it, and set with a plain assignment, which is much cheaper
// than `Object.defineProperty` for the thousands made every frame.
var _WebGPU_cache = typeof Symbol === "function" ? Symbol("elm-webgpu") : "__elmWebGPUCache";

function _WebGPU_cacheOf(bindGroup) {
  return (
    bindGroup[_WebGPU_cache] ||
    (bindGroup[_WebGPU_cache] = { lazy: bindGroup.__lazy && !_WebGPU_hasExternal(bindGroup.__entries), frame: -1, group: null, generation: -1 })
  );
}

function _WebGPU_permanently(fn) {
  var outer = _WebGPU_permanent;
  _WebGPU_permanent = true;
  try {
    return fn();
  } finally {
    _WebGPU_permanent = outer;
  }
}

function _WebGPU_bindGroupDescriptor(device, label, layout, entries) {
  return {
    label: label,
    layout: _WebGPU_resolveLayout(layout),
    entries: __List_toArray(entries).map(function (entry) {
      return { binding: entry.__$binding, resource: _WebGPU_bindingResource(device, entry.__$resource) };
    }),
  };
}

function _WebGPU_bindingResource(device, resource) {
  switch (_WebGPU_enum("resource", resource)) {
    case "BufferResource":
      return _WebGPU_defined({
        buffer: resource.a.__$buffer,
        offset: resource.a.__$offset,
        size: _WebGPU_maybe(resource.a.__$size),
      });
    case "SamplerResource":
      return resource.a;
    case "TextureViewResource":
      return _WebGPU_resolveView(resource.a);
    case "ExternalTextureResource":
      var video = document.getElementById(resource.a);
      if (!video) {
        throw new TypeError('No <video> element with id "' + resource.a + '" for an external texture');
      }
      return device.importExternalTexture({ source: video });
  }
}

// A lazy bind group is a pure description, created when first encoded. Since
// Elm code may build the same description every frame, the real
// `GPUBindGroup` is memoized by layout and resources: a chain of `WeakMap`s
// keyed by the layout and each resource object, ending in a `Map` keyed by the
// bindings, buffer offsets and sizes. Entries go away with their resources.

var _WebGPU_lazyBindGroup = F2(function (device, info) {
  // with an external texture, it's made anew every frame instead (see
  // `_WebGPU_cacheOf`)
  return {
    __external: true,
    __lazy: true,
    __device: device,
    __label: info.__$label,
    __layout: info.__$layout,
    __entries: info.__$entries,
  };
});

var _WebGPU_lazyCache = new WeakMap();
var _WebGPU_lazyLeaf = {};

function _WebGPU_lazyLookup(bindGroup) {
  var node = _WebGPU_lazyCache;
  var key = "";
  var next;
  var object = bindGroup.__layout;
  for (var entries = bindGroup.__entries; ; entries = entries.b) {
    next = node.get(object);
    if (!next) {
      next = new WeakMap();
      node.set(object, next);
    }
    node = next;
    if (!entries.b) break;
    var entry = entries.a;
    var resource = entry.__$resource;
    key += entry.__$binding + ":";
    if (_WebGPU_enum("resource", resource) === "BufferResource") {
      object = resource.a.__$buffer;
      key += resource.a.__$offset + "," + _WebGPU_maybe(resource.a.__$size) + ";";
    } else {
      object = _WebGPU_resolveView(resource.a);
    }
  }
  var leaf = node.get(_WebGPU_lazyLeaf);
  if (!leaf) {
    leaf = new Map();
    node.set(_WebGPU_lazyLeaf, leaf);
  }
  var group = leaf.get(key);
  if (!group) {
    group = bindGroup.__device.createBindGroup(
      _WebGPU_bindGroupDescriptor(bindGroup.__device, bindGroup.__label, bindGroup.__layout, bindGroup.__entries)
    );
    leaf.set(key, group);
  }
  return group;
}

function _WebGPU_usesLazyTexture(bindGroup) {
  for (var entries = bindGroup.__entries; entries.b; entries = entries.b) {
    var resource = entries.a.__$resource;
    if (
      _WebGPU_enum("resource", resource) === "TextureViewResource" &&
      resource.a &&
      resource.a.__lazyView &&
      resource.a.__texture.__lazyTexture
    ) {
      return true;
    }
  }
  return false;
}

/** Incremented for every submission, so external bind groups are rebuilt once per submit. */
var _WebGPU_frame = 0;

function _WebGPU_resolveBindGroup(bindGroup) {
  if (!bindGroup.__external) {
    return bindGroup;
  }
  if (_WebGPU_permanent && _WebGPU_usesLazyTexture(bindGroup)) {
    throw new TypeError(
      "A render bundle can't use a bind group with a view of a lazy texture, since the texture may be recreated"
    );
  }
  var cache = _WebGPU_cacheOf(bindGroup);
  if (cache.lazy) {
    // look up again after any lazy texture was destroyed, it may have used one
    if (!cache.group || cache.generation !== _WebGPU_lazyGeneration) {
      cache.group = _WebGPU_lazyLookup(bindGroup);
      cache.generation = _WebGPU_lazyGeneration;
    }
    return cache.group;
  }
  if (cache.frame !== _WebGPU_frame) {
    cache.group = bindGroup.__device.createBindGroup(
      _WebGPU_bindGroupDescriptor(bindGroup.__device, bindGroup.__label, bindGroup.__layout, bindGroup.__entries)
    );
    cache.frame = _WebGPU_frame;
  }
  return cache.group;
}

// PIPELINE LAYOUT

var _WebGPU_createPipelineLayout = F2(function (device, info) {
  return _WebGPU_create(device, function () {
    return device.createPipelineLayout({
      label: info.__$label,
      bindGroupLayouts: __List_toArray(info.__$bindGroupLayouts).map(_WebGPU_resolveLayout),
    });
  });
});

function _WebGPU_layout(mode) {
  return _WebGPU_enum("layoutMode", mode) === "Auto" ? "auto" : mode.a;
}

// RENDER PIPELINE

var _WebGPU_createRenderPipeline = F2(function (device, info) {
  return _WebGPU_create(device, function () {
    var depthStencil = _WebGPU_maybe(info.__$depthStencil);
    var fragment = _WebGPU_maybe(info.__$fragment);
    return device.createRenderPipelineAsync(
      _WebGPU_defined({
        label: info.__$label,
        layout: _WebGPU_layout(info.__$layout),
        vertex: _WebGPU_vertexState(info.__$vertex),
        primitive: _WebGPU_primitiveState(info.__$primitive),
        depthStencil: depthStencil && _WebGPU_depthStencilState(depthStencil),
        multisample: {
          count: _WebGPU_enum("sampleCount", info.__$multisample.__$sampleCount),
          mask: info.__$multisample.__$mask,
          alphaToCoverageEnabled: info.__$multisample.__$alphaToCoverageEnabled,
        },
        fragment: fragment && _WebGPU_fragmentState(fragment),
      })
    );
  });
});

function _WebGPU_vertexState(vertex) {
  return {
    module: vertex.__$shader,
    entryPoint: vertex.__$entryPoint,
    constants: _WebGPU_constants(vertex.__$constants),
    buffers: _WebGPU_map(vertex.__$buffers, function (layout) {
      return {
        arrayStride: layout.__$arrayStride,
        stepMode: _WebGPU_enum("stepMode", layout.__$stepMode),
        attributes: _WebGPU_map(layout.__$attributes, function (attribute) {
          return {
            format: _WebGPU_enum("vertexFormat", attribute.__$format),
            offset: attribute.__$offset,
            shaderLocation: attribute.__$shaderLocation,
          };
        }),
      };
    }),
  };
}

function _WebGPU_primitiveState(primitive) {
  var stripIndexFormat = _WebGPU_maybe(primitive.__$stripIndexFormat);
  return _WebGPU_defined({
    topology: _WebGPU_enum("topology", primitive.__$topology),
    stripIndexFormat: stripIndexFormat && _WebGPU_enum("indexFormat", stripIndexFormat),
    frontFace: _WebGPU_enum("frontFace", primitive.__$frontFace),
    cullMode: _WebGPU_enum("cullMode", primitive.__$cullMode),
    // Only send it when set: it requires the depth-clip-control feature.
    unclippedDepth: primitive.__$unclippedDepth || undefined,
  });
}

function _WebGPU_depthStencilState(state) {
  return {
    format: _WebGPU_enum("format", state.__$format),
    depthWriteEnabled: state.__$depthWriteEnabled,
    depthCompare: _WebGPU_enum("compare", state.__$depthCompare),
    stencilFront: _WebGPU_stencilFace(state.__$stencilFront),
    stencilBack: _WebGPU_stencilFace(state.__$stencilBack),
    stencilReadMask: state.__$stencilReadMask,
    stencilWriteMask: state.__$stencilWriteMask,
    depthBias: state.__$depthBias,
    depthBiasSlopeScale: state.__$depthBiasSlopeScale,
    depthBiasClamp: state.__$depthBiasClamp,
  };
}

function _WebGPU_stencilFace(face) {
  return {
    compare: _WebGPU_enum("compare", face.__$compare),
    failOp: _WebGPU_enum("stencilOperation", face.__$failOp),
    depthFailOp: _WebGPU_enum("stencilOperation", face.__$depthFailOp),
    passOp: _WebGPU_enum("stencilOperation", face.__$passOp),
  };
}

function _WebGPU_fragmentState(fragment) {
  return {
    module: fragment.__$shader,
    entryPoint: fragment.__$entryPoint,
    constants: _WebGPU_constants(fragment.__$constants),
    targets: _WebGPU_map(fragment.__$targets, function (target) {
      var blend = _WebGPU_maybe(target.__$blend);
      return _WebGPU_defined({
        format: _WebGPU_enum("format", target.__$format),
        blend: blend && {
          color: _WebGPU_blendComponent(blend.__$color),
          alpha: _WebGPU_blendComponent(blend.__$alpha),
        },
        writeMask: _WebGPU_flags("colorChannel", target.__$writeMask),
      });
    }),
  };
}

function _WebGPU_blendComponent(component) {
  return {
    operation: _WebGPU_enum("blendOperation", component.__$operation),
    srcFactor: _WebGPU_enum("blendFactor", component.__$srcFactor),
    dstFactor: _WebGPU_enum("blendFactor", component.__$dstFactor),
  };
}

// COMPUTE PIPELINE

var _WebGPU_createComputePipeline = F2(function (device, info) {
  return _WebGPU_create(device, function () {
    return device.createComputePipelineAsync({
      label: info.__$label,
      layout: _WebGPU_layout(info.__$layout),
      compute: {
        module: info.__$compute.__$shader,
        entryPoint: info.__$compute.__$entryPoint,
        constants: _WebGPU_constants(info.__$compute.__$constants),
      },
    });
  });
});

// QUERY SET

var _WebGPU_createQuerySet = F2(function (device, info) {
  return _WebGPU_create(device, function () {
    return device.createQuerySet({
      label: info.__$label,
      type: _WebGPU_enum("queryType", info.__$queryType),
      count: info.__$count,
    });
  });
});

function _WebGPU_querySetCount(querySet) {
  return querySet.count;
}

// PASS COMMANDS
//
// Render passes, compute passes, and render bundles share most commands, but
// each is its own Elm type with its own tags, so each has its own table.
//
// Pipelines, bind groups and vertex and index buffers stay set until changed,
// so setting what is already set is skipped: calls into the browser are the
// most expensive part of encoding, and describing every draw completely (as
// a pure description of a frame tends to) repeats a lot of state.

function _WebGPU_passState() {
  return {
    pipeline: null,
    groups: [],
    offsets: [],
    vertexBuffers: [],
    vertexOffsets: [],
    vertexSizes: [],
    indexBuffer: null,
    indexFormat: null,
    indexOffset: 0,
    indexSize: undefined,
  };
}

/** Whether two Elm lists of numbers are equal. */
function _WebGPU_sameList(a, b) {
  for (; a.b && b.b; a = a.b, b = b.b) {
    if (a.a !== b.a) return false;
  }
  return !a.b && !b.b;
}

function _WebGPU_encodePassCommands(table, encoder, list, state) {
  state = state || _WebGPU_passState();
  for (; list.b; list = list.b) {
    var c = list.a;
    switch (_WebGPU_enum(table, c)) {
      case "SetPipeline":
        if (state.pipeline !== c.a) {
          state.pipeline = c.a;
          encoder.setPipeline(c.a);
        }
        break;
      case "SetBindGroup":
        var group = _WebGPU_resolveBindGroup(c.b);
        if (state.groups[c.a] !== group || !_WebGPU_sameList(state.offsets[c.a], c.c)) {
          state.groups[c.a] = group;
          state.offsets[c.a] = c.c;
          encoder.setBindGroup(c.a, group, __List_toArray(c.c));
        }
        break;
      case "SetVertexBuffer":
        var size = _WebGPU_maybe(c.d);
        if (state.vertexBuffers[c.a] !== c.b || state.vertexOffsets[c.a] !== c.c || state.vertexSizes[c.a] !== size) {
          state.vertexBuffers[c.a] = c.b;
          state.vertexOffsets[c.a] = c.c;
          state.vertexSizes[c.a] = size;
          encoder.setVertexBuffer(c.a, c.b, c.c, size);
        }
        break;
      case "SetIndexBuffer":
        var format = _WebGPU_enum("indexFormat", c.a);
        var indexSize = _WebGPU_maybe(c.d);
        if (state.indexBuffer !== c.b || state.indexFormat !== format || state.indexOffset !== c.c || state.indexSize !== indexSize) {
          state.indexBuffer = c.b;
          state.indexFormat = format;
          state.indexOffset = c.c;
          state.indexSize = indexSize;
          encoder.setIndexBuffer(c.b, format, c.c, indexSize);
        }
        break;
      case "SetViewport":
        encoder.setViewport(c.a.__$x, c.a.__$y, c.a.__$width, c.a.__$height, c.a.__$minDepth, c.a.__$maxDepth);
        break;
      case "SetScissorRect":
        encoder.setScissorRect(c.a.__$x, c.a.__$y, c.a.__$width, c.a.__$height);
        break;
      case "SetBlendConstant":
        encoder.setBlendConstant(_WebGPU_color(c.a));
        break;
      case "SetStencilReference":
        encoder.setStencilReference(c.a);
        break;
      case "Draw":
        encoder.draw(c.a.__$vertexCount, c.a.__$instanceCount, c.a.__$firstVertex, c.a.__$firstInstance);
        _WebGPU_counters.draws++;
        _WebGPU_counters.vertices += c.a.__$vertexCount * c.a.__$instanceCount;
        break;
      case "DrawIndexed":
        encoder.drawIndexed(c.a.__$indexCount, c.a.__$instanceCount, c.a.__$firstIndex, c.a.__$baseVertex, c.a.__$firstInstance);
        _WebGPU_counters.draws++;
        _WebGPU_counters.vertices += c.a.__$indexCount * c.a.__$instanceCount;
        break;
      case "DrawIndirect":
        encoder.drawIndirect(c.a, c.b);
        _WebGPU_counters.indirectDraws++;
        break;
      case "DrawIndexedIndirect":
        encoder.drawIndexedIndirect(c.a, c.b);
        _WebGPU_counters.indirectDraws++;
        break;
      case "ExecuteBundles":
        encoder.executeBundles(__List_toArray(c.a));
        // executing bundles clears the pass's state
        var cleared = _WebGPU_passState();
        for (var key in cleared) state[key] = cleared[key];
        break;
      case "OcclusionQuery":
        encoder.beginOcclusionQuery(c.a);
        _WebGPU_encodePassCommands(table, encoder, c.b, state);
        encoder.endOcclusionQuery();
        break;
      case "Dispatch":
        encoder.dispatchWorkgroups(c.a.__$x, c.a.__$y, c.a.__$z);
        break;
      case "DispatchIndirect":
        encoder.dispatchWorkgroupsIndirect(c.a, c.b);
        break;
      case "Batch":
        _WebGPU_encodePassCommands(table, encoder, c.a, state);
        break;
      case "DebugGroup":
        encoder.pushDebugGroup(c.a);
        _WebGPU_encodePassCommands(table, encoder, c.b, state);
        encoder.popDebugGroup();
        break;
      case "DebugMarker":
        encoder.insertDebugMarker(c.a);
        break;
    }
  }
}

function _WebGPU_color(color) {
  return { r: color.__$r, g: color.__$g, b: color.__$b, a: color.__$a };
}

function _WebGPU_isClear(load) {
  return _WebGPU_enum("loadOp", load) === "Clear";
}

function _WebGPU_renderPassDescriptor(info) {
  var depthStencil = _WebGPU_maybe(info.__$depthStencilAttachment);
  var timestampWrites = _WebGPU_maybe(info.__$timestampWrites);
  return _WebGPU_defined({
    label: info.__$label,
    colorAttachments: _WebGPU_map(info.__$colorAttachments, function (attachment) {
      var load = attachment.__$load;
      var resolveTarget = _WebGPU_maybe(attachment.__$resolveTarget);
      return _WebGPU_defined({
        view: _WebGPU_resolveView(attachment.__$view),
        resolveTarget: _WebGPU_resolveView(resolveTarget),
        depthSlice: _WebGPU_maybe(attachment.__$depthSlice),
        clearValue: _WebGPU_isClear(load) ? _WebGPU_color(load.a) : undefined,
        loadOp: _WebGPU_isClear(load) ? "clear" : "load",
        storeOp: _WebGPU_enum("storeOp", attachment.__$store),
      });
    }),
    depthStencilAttachment: depthStencil && _WebGPU_depthStencilAttachment(depthStencil),
    occlusionQuerySet: _WebGPU_maybe(info.__$occlusionQuerySet),
    timestampWrites: timestampWrites && _WebGPU_timestampWrites(timestampWrites),
  });
}

function _WebGPU_depthStencilAttachment(attachment) {
  var out = { view: _WebGPU_resolveView(attachment.__$view) };
  _WebGPU_aspectAccess(out, "depth", attachment.__$depth);
  _WebGPU_aspectAccess(out, "stencil", attachment.__$stencil);
  return out;
}

/** ReadWrite sets load/store ops, ReadOnly sets the read only flag, Unused sets nothing. */
function _WebGPU_aspectAccess(out, aspect, access) {
  switch (_WebGPU_enum("access", access)) {
    case "ReadWrite":
      var load = access.a.__$load;
      if (_WebGPU_isClear(load)) {
        out[aspect + "ClearValue"] = load.a;
      }
      out[aspect + "LoadOp"] = _WebGPU_isClear(load) ? "clear" : "load";
      out[aspect + "StoreOp"] = _WebGPU_enum("storeOp", access.a.__$store);
      break;
    case "ReadOnly":
      out[aspect + "ReadOnly"] = true;
      break;
  }
}

function _WebGPU_timestampWrites(writes) {
  return _WebGPU_defined({
    querySet: writes.__$querySet,
    beginningOfPassWriteIndex: _WebGPU_maybe(writes.__$beginningOfPassWriteIndex),
    endOfPassWriteIndex: _WebGPU_maybe(writes.__$endOfPassWriteIndex),
  });
}

// RENDER BUNDLE

var _WebGPU_createRenderBundle = F3(function (device, info, commands) {
  return _WebGPU_create(device, function () {
    var depthStencilFormat = _WebGPU_maybe(info.__$depthStencilFormat);
    var encoder = device.createRenderBundleEncoder(
      _WebGPU_defined({
        label: info.__$label,
        colorFormats: _WebGPU_map(info.__$colorFormats, function (format) {
          return _WebGPU_enum("format", format);
        }),
        depthStencilFormat: depthStencilFormat && _WebGPU_enum("format", depthStencilFormat),
        sampleCount: _WebGPU_enum("sampleCount", info.__$sampleCount),
        depthReadOnly: info.__$depthReadOnly,
        stencilReadOnly: info.__$stencilReadOnly,
      })
    );
    return _WebGPU_permanently(function () {
      _WebGPU_encodePassCommands("renderBundleCommand", encoder, commands);
      return encoder.finish({ label: info.__$label });
    });
  });
});

// COMMANDS
//
// A command list becomes as few command buffers as possible. Queue operations
// (writeBuffer, writeTexture, copyExternalImageToTexture) run on the queue
// timeline immediately, so the encoder recorded so far is submitted first to
// keep everything in list order. Open debug groups are closed before such a
// flush and reopened on the next encoder.

var _WebGPU_submit = F2(function (device, commands) {
  return _WebGPU_create(device, function () {
    _WebGPU_run(device, commands);
    return __Utils_Tuple0;
  });
});

function _WebGPU_run(device, commands) {
  _WebGPU_frame++;
  var state = { device: device, encoder: null, groups: [] };
  _WebGPU_runCommands(state, commands);
  _WebGPU_flush(state);
}

function _WebGPU_encoder(state) {
  if (!state.encoder) {
    state.encoder = state.device.createCommandEncoder();
    for (var i = 0; i < state.groups.length; i++) {
      state.encoder.pushDebugGroup(state.groups[i]);
    }
  }
  return state.encoder;
}

function _WebGPU_flush(state) {
  if (state.encoder) {
    for (var i = 0; i < state.groups.length; i++) {
      state.encoder.popDebugGroup();
    }
    state.device.queue.submit([state.encoder.finish()]);
    state.encoder = null;
  }
}

function _WebGPU_runCommands(state, list) {
  var commands = __List_toArray(list);
  for (var i = 0; i < commands.length; i++) {
    var c = commands[i];
    var a = c.a;
    switch (_WebGPU_enum("command", c)) {
      case "RenderPass":
        var renderPass = _WebGPU_encoder(state).beginRenderPass(_WebGPU_renderPassDescriptor(a));
        _WebGPU_counters.passes++;
        _WebGPU_encodePassCommands("renderPassCommand", renderPass, c.b);
        renderPass.end();
        break;
      case "ComputePass":
        var timestampWrites = _WebGPU_maybe(a.__$timestampWrites);
        var computePass = _WebGPU_encoder(state).beginComputePass(
          _WebGPU_defined({
            label: a.__$label,
            timestampWrites: timestampWrites && _WebGPU_timestampWrites(timestampWrites),
          })
        );
        _WebGPU_encodePassCommands("computePassCommand", computePass, c.b);
        computePass.end();
        break;
      case "WriteBuffer":
        _WebGPU_flush(state);
        state.device.queue.writeBuffer(a.__$buffer, a.__$offset, a.__$data);
        break;
      case "WriteTexture":
        _WebGPU_flush(state);
        state.device.queue.writeTexture(
          _WebGPU_textureLocation(a.__$destination),
          a.__$data,
          _WebGPU_dataLayout(a.__$layout),
          _WebGPU_size(a.__$size)
        );
        break;
      case "CopyImageToTexture":
        _WebGPU_flush(state);
        var destination = _WebGPU_textureLocation(a.__$destination);
        destination.premultipliedAlpha = a.__$premultipliedAlpha;
        state.device.queue.copyExternalImageToTexture(
          { source: a.__$source, flipY: a.__$flipY },
          destination,
          _WebGPU_size(a.__$size)
        );
        break;
      case "CopyBufferToBuffer":
        _WebGPU_encoder(state).copyBufferToBuffer(a.__$source, a.__$sourceOffset, a.__$destination, a.__$destinationOffset, a.__$size);
        break;
      case "CopyBufferToTexture":
        _WebGPU_encoder(state).copyBufferToTexture(
          _WebGPU_bufferLocation(a.__$source),
          _WebGPU_textureLocation(a.__$destination),
          _WebGPU_size(a.__$size)
        );
        break;
      case "CopyTextureToBuffer":
        _WebGPU_encoder(state).copyTextureToBuffer(
          _WebGPU_textureLocation(a.__$source),
          _WebGPU_bufferLocation(a.__$destination),
          _WebGPU_size(a.__$size)
        );
        break;
      case "CopyTextureToTexture":
        _WebGPU_encoder(state).copyTextureToTexture(
          _WebGPU_textureLocation(a.__$source),
          _WebGPU_textureLocation(a.__$destination),
          _WebGPU_size(a.__$size)
        );
        break;
      case "ClearBuffer":
        _WebGPU_encoder(state).clearBuffer(a.__$buffer, a.__$offset, _WebGPU_maybe(a.__$size));
        break;
      case "ResolveQuerySet":
        _WebGPU_encoder(state).resolveQuerySet(a.__$querySet, a.__$firstQuery, a.__$queryCount, a.__$destination, a.__$destinationOffset);
        break;
      case "GenerateMipmaps":
        _WebGPU_generateMipmaps(state, _WebGPU_resolveTexture(a));
        break;
      case "Blit":
        var flip = _WebGPU_enum("flip", a.__$flip);
        var load = a.__$load;
        _WebGPU_blit(state, {
          source: _WebGPU_blitRegion(a.__$source),
          destination: _WebGPU_blitRegion(a.__$destination),
          filter: _WebGPU_enum("filterMode", a.__$filter),
          flipX: flip === "FlipHorizontal" || flip === "FlipBoth",
          flipY: flip === "FlipVertical" || flip === "FlipBoth",
          clearValue: _WebGPU_isClear(load) ? _WebGPU_color(load.a) : null,
        });
        break;
      case "Batch":
        _WebGPU_runCommands(state, a);
        break;
      case "DebugGroup":
        _WebGPU_encoder(state).pushDebugGroup(a);
        state.groups.push(a);
        _WebGPU_runCommands(state, c.b);
        state.groups.pop();
        _WebGPU_encoder(state).popDebugGroup();
        break;
    }
  }
}

function _WebGPU_textureLocation(location) {
  return {
    texture: _WebGPU_resolveTexture(location.__$texture),
    mipLevel: location.__$mipLevel,
    origin: { x: location.__$origin.__$x, y: location.__$origin.__$y, z: location.__$origin.__$z },
    aspect: _WebGPU_enum("aspect", location.__$aspect),
  };
}

function _WebGPU_dataLayout(layout) {
  return _WebGPU_defined({
    offset: layout.__$offset,
    bytesPerRow: layout.__$bytesPerRow,
    rowsPerImage: _WebGPU_maybe(layout.__$rowsPerImage),
  });
}

function _WebGPU_bufferLocation(location) {
  var out = _WebGPU_dataLayout(location.__$layout);
  out.buffer = location.__$buffer;
  return out;
}

function _WebGPU_blitRegion(region) {
  return {
    texture: _WebGPU_resolveTexture(region.__$texture),
    mipLevel: region.__$mipLevel,
    layer: region.__$origin.__$z,
    x: region.__$origin.__$x,
    y: region.__$origin.__$y,
    width: region.__$width,
    height: region.__$height,
  };
}

// BLIT AND MIPMAPS
//
// Implemented as a render pass that draws one triangle covering the
// destination region and samples the source region. Pipelines, layouts, and
// samplers are cached per device.

var _WebGPU_blitShader = [
  "struct Params { rect : vec4f, flip : vec2f }",
  "@group(0) @binding(0) var source : texture_2d<f32>;",
  "@group(0) @binding(1) var sourceSampler : sampler;",
  "@group(0) @binding(2) var<uniform> params : Params;",
  "struct VertexOutput { @builtin(position) position : vec4f, @location(0) uv : vec2f }",
  "@vertex fn vs(@builtin(vertex_index) index : u32) -> VertexOutput {",
  "  var corners = array<vec2f, 3>(vec2f(-1.0, -1.0), vec2f(3.0, -1.0), vec2f(-1.0, 3.0));",
  "  var output : VertexOutput;",
  "  output.position = vec4f(corners[index], 0.0, 1.0);",
  "  var uv = corners[index] * vec2f(0.5, -0.5) + vec2f(0.5);",
  "  uv = mix(uv, vec2f(1.0) - uv, params.flip);",
  "  output.uv = params.rect.xy + uv * params.rect.zw;",
  "  return output;",
  "}",
  "@fragment fn fs(input : VertexOutput) -> @location(0) vec4f {",
  "  return textureSampleLevel(source, sourceSampler, input.uv, 0.0);",
  "}",
].join("\n");

var _WebGPU_deviceCaches = typeof WeakMap !== "undefined" ? new WeakMap() : null;

function _WebGPU_blitCache(device) {
  var cache = _WebGPU_deviceCaches.get(device);
  if (!cache) {
    var layout = function (filtering) {
      return device.createBindGroupLayout({
        label: "elm-webgpu blit (" + (filtering ? "linear" : "nearest") + ")",
        entries: [
          { binding: 0, visibility: 2, texture: { sampleType: filtering ? "float" : "unfilterable-float" } },
          { binding: 1, visibility: 2, sampler: { type: filtering ? "filtering" : "non-filtering" } },
          { binding: 2, visibility: 1, buffer: { type: "uniform" } },
        ],
      });
    };
    cache = {
      module: device.createShaderModule({ label: "elm-webgpu blit", code: _WebGPU_blitShader }),
      layouts: { linear: layout(true), nearest: layout(false) },
      samplers: {
        linear: device.createSampler({ label: "elm-webgpu blit linear", magFilter: "linear", minFilter: "linear" }),
        nearest: device.createSampler({ label: "elm-webgpu blit nearest" }),
      },
      pipelines: {},
    };
    _WebGPU_deviceCaches.set(device, cache);
  }
  return cache;
}

function _WebGPU_blitPipeline(device, cache, filter, format) {
  var key = filter + " " + format;
  if (!cache.pipelines[key]) {
    cache.pipelines[key] = device.createRenderPipeline({
      label: "elm-webgpu blit to " + format,
      layout: device.createPipelineLayout({ bindGroupLayouts: [cache.layouts[filter]] }),
      vertex: { module: cache.module, entryPoint: "vs" },
      fragment: { module: cache.module, entryPoint: "fs", targets: [{ format: format }] },
      primitive: { topology: "triangle-list" },
    });
  }
  return cache.pipelines[key];
}

function _WebGPU_blit(state, blit) {
  var device = state.device;
  var cache = _WebGPU_blitCache(device);
  var source = blit.source;
  var destination = blit.destination;
  var sourceWidth = Math.max(1, source.texture.width >> source.mipLevel);
  var sourceHeight = Math.max(1, source.texture.height >> source.mipLevel);

  var params = device.createBuffer({ label: "elm-webgpu blit params", size: 32, usage: 0x40, mappedAtCreation: true });
  new Float32Array(params.getMappedRange()).set([
    source.x / sourceWidth,
    source.y / sourceHeight,
    source.width / sourceWidth,
    source.height / sourceHeight,
    blit.flipX ? 1 : 0,
    blit.flipY ? 1 : 0,
    0,
    0,
  ]);
  params.unmap();

  var bindGroup = device.createBindGroup({
    layout: cache.layouts[blit.filter],
    entries: [
      {
        binding: 0,
        resource: source.texture.createView({
          dimension: "2d",
          baseMipLevel: source.mipLevel,
          mipLevelCount: 1,
          baseArrayLayer: source.layer,
          arrayLayerCount: 1,
        }),
      },
      { binding: 1, resource: cache.samplers[blit.filter] },
      { binding: 2, resource: { buffer: params } },
    ],
  });

  var pass = _WebGPU_encoder(state).beginRenderPass({
    label: "elm-webgpu blit",
    colorAttachments: [
      _WebGPU_defined({
        view: destination.texture.createView({
          dimension: "2d",
          baseMipLevel: destination.mipLevel,
          mipLevelCount: 1,
          baseArrayLayer: destination.layer,
          arrayLayerCount: 1,
        }),
        loadOp: blit.clearValue ? "clear" : "load",
        clearValue: blit.clearValue || undefined,
        storeOp: "store",
      }),
    ],
  });
  pass.setPipeline(_WebGPU_blitPipeline(device, cache, blit.filter, destination.texture.format));
  pass.setBindGroup(0, bindGroup);
  pass.setViewport(destination.x, destination.y, destination.width, destination.height, 0, 1);
  pass.setScissorRect(destination.x, destination.y, destination.width, destination.height);
  pass.draw(3);
  pass.end();
}

function _WebGPU_generateMipmaps(state, texture) {
  for (var layer = 0; layer < texture.depthOrArrayLayers; layer++) {
    for (var level = 1; level < texture.mipLevelCount; level++) {
      _WebGPU_blit(state, {
        source: {
          texture: texture,
          mipLevel: level - 1,
          layer: layer,
          x: 0,
          y: 0,
          width: Math.max(1, texture.width >> (level - 1)),
          height: Math.max(1, texture.height >> (level - 1)),
        },
        destination: {
          texture: texture,
          mipLevel: level,
          layer: layer,
          x: 0,
          y: 0,
          width: Math.max(1, texture.width >> level),
          height: Math.max(1, texture.height >> level),
        },
        filter: "linear",
        flipX: false,
        flipY: false,
        clearValue: null,
      });
    }
  }
}

// CANVAS
//
// A virtual dom node for a <canvas>. Every time the view is rendered the
// canvas is resized and configured if needed, the user's `render` function is
// called with the current texture, and the commands are submitted. Errors are
// dispatched as a "webgpuerror" event whose `detail` is a `WebGPU.Error`.

var _WebGPU_canvas = F2(function (factList, config) {
  return __VirtualDom_custom(factList, { __config: config, __state: null }, _WebGPU_canvasRender, _WebGPU_canvasDiff);
});

function _WebGPU_canvasRender(model) {
  var canvas = __VirtualDom_doc.createElement("canvas");
  model.__state = {
    context: canvas.getContext("webgpu"),
    configuration: null,
    attachments: new Map(),
    used: null,
    errors: new Set(),
    reported: false,
  };
  // The canvas isn't in the document yet, draw once it is.
  _WebGPU_requestAnimationFrame(function () {
    _WebGPU_canvasDrawChanged(model, canvas);
  });
  return canvas;
}

function _WebGPU_canvasDiff(oldModel, newModel) {
  newModel.__state = oldModel.__state;
  return function (canvas) {
    _WebGPU_canvasDrawChanged(newModel, canvas);
    return canvas;
  };
}

// A frame from `view`, after which `Canvas.settle` draws the same frame again
// on the following animation frames, while `view` doesn't draw.
function _WebGPU_canvasDrawChanged(model, canvas) {
  var state = model.__state;
  _WebGPU_canvasDraw(model, canvas);
  state.latest = model;
  state.lastChange = _WebGPU_now();
  var frames = canvas.elmWebGPUSettle;
  state.settle = typeof frames === "number" && frames > 0 ? frames : 0;
  if (state.settle > 0 && !state.settling) {
    state.settling = true;
    _WebGPU_requestAnimationFrame(function step() {
      if (state.settle <= 0 || !canvas.isConnected) {
        state.settling = false;
        return;
      }
      // Leave frames to `view` while it keeps drawing (an animation),
      // so that a frame isn't drawn twice
      if (_WebGPU_now() - state.lastChange > 24) {
        state.settle--;
        _WebGPU_canvasDraw(state.latest, canvas);
      }
      _WebGPU_requestAnimationFrame(step);
    });
  }
}

var _WebGPU_requestAnimationFrame =
  typeof requestAnimationFrame !== "undefined"
    ? requestAnimationFrame
    : function (callback) {
        return setTimeout(callback, 1000 / 60);
      };

function _WebGPU_canvasDraw(model, canvas) {
  var config = model.__config;
  var state = model.__state;
  var device = config.__$device;

  if (!state.context) {
    if (!state.reported) {
      state.reported = true;
      _WebGPU_dispatchError(canvas, __GPU_NotSupported);
    }
    return;
  }

  // A lost device draws nothing, so stop until the canvas gets a new one
  // (see `WebGPU.lost`).
  if (_WebGPU_deviceState(device).lost) {
    return;
  }

  if (canvas.width !== config.__$width) canvas.width = config.__$width;
  if (canvas.height !== config.__$height) canvas.height = config.__$height;

  var configuration = {
    device: device,
    format: _WebGPU_enum("format", config.__$format),
    alphaMode: _WebGPU_enum("alphaMode", config.__$alphaMode),
    colorSpace: _WebGPU_enum("colorSpace", config.__$colorSpace),
    toneMapping: { mode: _WebGPU_enum("toneMapping", config.__$toneMapping) },
    usage: 0x10 /* RENDER_ATTACHMENT */ | _WebGPU_flags("textureUsage", config.__$usage),
    viewFormats: _WebGPU_map(config.__$viewFormats, function (format) {
      return _WebGPU_enum("format", format);
    }),
  };
  var previous = state.configuration;
  if (
    !previous ||
    previous.device !== configuration.device ||
    previous.format !== configuration.format ||
    previous.alphaMode !== configuration.alphaMode ||
    previous.colorSpace !== configuration.colorSpace ||
    previous.toneMapping.mode !== configuration.toneMapping.mode ||
    previous.usage !== configuration.usage ||
    previous.viewFormats.join() !== configuration.viewFormats.join()
  ) {
    if (previous && previous.device !== device) {
      // the attachments belong to the old device
      _WebGPU_releaseAttachments(state, new Set());
    }
    state.context.configure(configuration);
    state.configuration = configuration;
  }

  var rows = canvas.elmWebGPUStatistics;
  var measure = Array.isArray(rows);
  var start = measure ? _WebGPU_now() : 0;
  if (measure) _WebGPU_resetCounters();

  var used = new Set();
  var rendered = false;
  _WebGPU_scoped(
    device,
    function () {
      var outer = _WebGPU_drawing;
      _WebGPU_drawing = state;
      state.used = used;
      try {
        var commands = config.__$render(_WebGPU_kernelOwned(state.context.getCurrentTexture()));
        rendered = true;
      } finally {
        _WebGPU_drawing = outer;
      }
      _WebGPU_run(device, commands);
    },
    function () {
      state.errors.clear();
    },
    function (error) {
      // A broken frame usually fails the same way every frame (sometimes
      // alternating between a few messages), so each error is reported once
      // until a frame succeeds. Past a limit, nothing more is reported.
      var key = JSON.stringify(error);
      if (!state.errors.has(key) && state.errors.size < 16) {
        state.errors.add(key);
        _WebGPU_dispatchError(canvas, error);
      }
    }
  );
  if (rendered) _WebGPU_releaseAttachments(state, used);

  if (measure) {
    _WebGPU_recordFrame(canvas, state, device, start, rows);
  } else if (state.statistics) {
    state.statistics.element.remove();
    state.statistics = null;
  }
}

// STATISTICS
//
// `Canvas.statistics` shows a panel over the canvas. GPU memory is estimated
// from the sizes of the buffers and textures this kernel creates, until they
// are destroyed or garbage collected; draw calls and passes are counted as
// they are encoded.

var _WebGPU_memory = { buffers: 0, bufferCount: 0, textures: 0, textureCount: 0 };
var _WebGPU_tracked = new WeakMap();
var _WebGPU_finalizer =
  typeof FinalizationRegistry !== "undefined" ? new FinalizationRegistry(_WebGPU_release) : null;

function _WebGPU_track(object) {
  var entry;
  if (typeof GPUBuffer !== "undefined" && object instanceof GPUBuffer) {
    entry = { buffer: true, bytes: object.size, live: true };
  } else if (typeof GPUTexture !== "undefined" && object instanceof GPUTexture) {
    entry = { buffer: false, bytes: _WebGPU_textureBytes(object), live: true };
  } else {
    return;
  }
  if (_WebGPU_tracked.has(object)) return;
  _WebGPU_tracked.set(object, entry);
  if (entry.buffer) {
    _WebGPU_memory.buffers += entry.bytes;
    _WebGPU_memory.bufferCount++;
  } else {
    _WebGPU_memory.textures += entry.bytes;
    _WebGPU_memory.textureCount++;
  }
  if (_WebGPU_finalizer) _WebGPU_finalizer.register(object, entry, entry);
}

function _WebGPU_release(entry) {
  if (!entry.live) return;
  entry.live = false;
  if (entry.buffer) {
    _WebGPU_memory.buffers -= entry.bytes;
    _WebGPU_memory.bufferCount--;
  } else {
    _WebGPU_memory.textures -= entry.bytes;
    _WebGPU_memory.textureCount--;
  }
}

function _WebGPU_untrack(object) {
  var entry = _WebGPU_tracked.get(object);
  if (entry) {
    _WebGPU_release(entry);
    if (_WebGPU_finalizer) _WebGPU_finalizer.unregister(entry);
  }
}

function _WebGPU_textureBytes(texture) {
  var perTexel = _WebGPU_texelBytes(texture.format);
  var layered = texture.dimension === "3d";
  var total = 0;
  for (var level = 0; level < texture.mipLevelCount; level++) {
    var width = Math.max(1, texture.width >> level);
    var height = Math.max(1, texture.height >> level);
    var depth = layered ? Math.max(1, texture.depthOrArrayLayers >> level) : texture.depthOrArrayLayers;
    total += width * height * depth;
  }
  return Math.ceil(total * perTexel * texture.sampleCount);
}

function _WebGPU_texelBytes(format) {
  // block compressed formats: 8 or 16 bytes per block
  if (/^(bc1|bc4|etc2-rgb8|eac-r11)/.test(format)) return 0.5;
  if (/^(bc|etc2|eac)/.test(format)) return 1;
  var astc = /^astc-(\d+)x(\d+)/.exec(format);
  if (astc) return 16 / (Number(astc[1]) * Number(astc[2]));
  switch (format) {
    case "stencil8":
      return 1;
    case "depth16unorm":
      return 2;
    case "depth32float-stencil8":
      return 5;
    case "depth24plus":
    case "depth24plus-stencil8":
    case "depth32float":
    case "rgb9e5ufloat":
    case "rgb10a2uint":
    case "rgb10a2unorm":
    case "rg11b10ufloat":
      return 4;
  }
  var plain = /^(r|rg|rgba|bgra)(8|16|32)/.exec(format);
  return plain ? (plain[1].length * Number(plain[2])) / 8 : 4;
}

var _WebGPU_counters = { draws: 0, indirectDraws: 0, vertices: 0, passes: 0 };

function _WebGPU_resetCounters() {
  _WebGPU_counters.draws = 0;
  _WebGPU_counters.indirectDraws = 0;
  _WebGPU_counters.vertices = 0;
  _WebGPU_counters.passes = 0;
}

function _WebGPU_now() {
  return typeof performance !== "undefined" ? performance.now() : Date.now();
}

var _WebGPU_history = 120;

function _WebGPU_recordFrame(canvas, state, device, start, rows) {
  var end = _WebGPU_now();
  var panel = state.statistics || (state.statistics = _WebGPU_statisticsPanel(canvas, state));
  panel.rows = rows;
  // Rendering happens in the animation frame where Elm runs `view` and patches
  // the DOM, so the time since the frame started is mostly Elm's
  var frameStart = typeof document !== "undefined" && document.timeline && typeof document.timeline.currentTime === "number" ? document.timeline.currentTime : start;
  var view = start - frameStart;
  panel.frames.push({
    time: start,
    interval: panel.last === null ? 0 : start - panel.last,
    view: view >= 0 && view < 1000 ? view : 0,
    cpu: end - start,
    gpu: null,
    draws: _WebGPU_counters.draws,
    indirectDraws: _WebGPU_counters.indirectDraws,
    vertices: _WebGPU_counters.vertices,
    passes: _WebGPU_counters.passes,
  });
  if (panel.frames.length > _WebGPU_history) panel.frames.shift();
  panel.last = start;
  var frame = panel.frames[panel.frames.length - 1];
  device.queue.onSubmittedWorkDone().then(function () {
    frame.gpu = _WebGPU_now() - end;
  });
}

function _WebGPU_statisticsPanel(canvas, state) {
  var element = __VirtualDom_doc.createElement("div");
  element.style.cssText =
    "position:fixed;z-index:2147483647;pointer-events:none;padding:6px 8px;border-radius:4px;" +
    "background:rgba(0,0,0,0.75);color:#eee;font:11px/1.45 ui-monospace,Menlo,Consolas,monospace;white-space:pre";
  var text = __VirtualDom_doc.createElement("div");
  var graph = __VirtualDom_doc.createElement("canvas");
  graph.width = _WebGPU_history * 2;
  graph.height = 40;
  graph.style.cssText = "display:block;margin-top:4px;width:" + _WebGPU_history * 2 + "px;height:40px";
  element.appendChild(text);
  element.appendChild(graph);
  __VirtualDom_doc.body.appendChild(element);
  var panel = { element: element, text: text, graph: graph, frames: [], last: null, rows: [], shown: 0 };
  // follow the canvas, and go away with it
  function update() {
    if (state.statistics !== panel) return;
    if (!canvas.isConnected) {
      element.remove();
      state.statistics = null;
      return;
    }
    var rect = canvas.getBoundingClientRect();
    element.style.left = rect.left + 4 + "px";
    element.style.top = rect.top + 4 + "px";
    var now = _WebGPU_now();
    if (now - panel.shown > 250) {
      panel.shown = now;
      _WebGPU_drawStatistics(panel, now);
    }
    _WebGPU_requestAnimationFrame(update);
  }
  _WebGPU_requestAnimationFrame(update);
  return panel;
}

function _WebGPU_drawStatistics(panel, now) {
  var frames = panel.frames;
  var recent = frames.filter(function (frame) {
    return now - frame.time <= 1000;
  });
  var latest = frames[frames.length - 1];
  var timed = recent.filter(function (frame) {
    return frame.interval > 0;
  });
  var gpuTimed = recent.filter(function (frame) {
    return frame.gpu !== null;
  });
  function average(list, f) {
    return list.length ? list.reduce(function (sum, x) { return sum + f(x); }, 0) / list.length : 0;
  }
  function maximum(list, f) {
    return list.reduce(function (most, x) { return Math.max(most, f(x)); }, 0);
  }
  function ms(value) {
    return value.toFixed(1) + " ms";
  }
  function count(value) {
    return value >= 1e6 ? (value / 1e6).toFixed(2) + " M" : value >= 1e4 ? (value / 1e3).toFixed(1) + " k" : String(value);
  }
  function megabytes(value) {
    return (value / 1048576).toFixed(1) + " MB";
  }
  var lines = [];
  lines.push(
    "FPS   " + recent.length + (recent.length ? "   frame " + ms(average(timed, function (f) { return f.interval; })) + " (max " + ms(maximum(timed, function (f) { return f.interval; })) + ")" : "   idle")
  );
  lines.push(
    "CPU   view " + ms(average(recent, function (f) { return f.view; })) + "   render " + ms(average(recent, function (f) { return f.cpu; })) + "   GPU " + (gpuTimed.length ? ms(average(gpuTimed, function (f) { return f.gpu; })) : "-")
  );
  if (latest) {
    lines.push(
      "draws " + latest.draws + (latest.indirectDraws ? " + " + latest.indirectDraws + " indirect" : "") + "   vertices " + count(latest.vertices) + "   passes " + latest.passes
    );
  }
  lines.push("GPU   buffers " + megabytes(_WebGPU_memory.buffers) + " (" + _WebGPU_memory.bufferCount + ")   textures " + megabytes(_WebGPU_memory.textures) + " (" + _WebGPU_memory.textureCount + ")");
  if (typeof performance !== "undefined" && performance.memory) {
    lines.push("JS    heap " + megabytes(performance.memory.usedJSHeapSize));
  }
  var rows = panel.rows;
  var width = rows.reduce(function (most, row) { return Math.max(most, String(row[0]).length); }, 0);
  rows.forEach(function (row) {
    lines.push(String(row[0]) + " ".repeat(Math.max(1, width + 1 - String(row[0]).length)) + String(row[1]));
  });
  panel.text.textContent = lines.join("\n");

  // frame intervals (bars) and CPU time (view and render, line), 2 px per
  // frame, 33 ms high
  var context = panel.graph.getContext("2d");
  var height = panel.graph.height;
  var scale = height / 33.3;
  context.clearRect(0, 0, panel.graph.width, height);
  context.fillStyle = "rgba(255,255,255,0.15)";
  context.fillRect(0, height - 16.7 * scale, panel.graph.width, 1);
  frames.forEach(function (frame, i) {
    var x = (i + _WebGPU_history - frames.length) * 2;
    var interval = frame.interval;
    context.fillStyle = interval <= 17.5 ? "#4c4" : interval <= 34 ? "#cc4" : "#e44";
    context.fillRect(x, height - Math.min(height, interval * scale), 2, Math.min(height, interval * scale));
    context.fillStyle = "#6af";
    context.fillRect(x, height - Math.min(height, (frame.view + frame.cpu) * scale) - 1, 2, 2);
  });
}

// Depth/stencil, multisampled color and extra target textures for
// `Canvas.viewWithAttachments`. Each canvas owns its own, one per `slot`
// (depth/stencil, multisampled, and each target), kept from frame to frame and
// replaced when the canvas size or the texture's description changes. They go
// away with the canvas.

/** The state of the canvas being drawn, while its `render` function runs. */
var _WebGPU_drawing = null;

/** Attachments for `render` functions called outside of a canvas draw. */
var _WebGPU_strayAttachments = new Map();

/** A texture the kernel manages, which `Texture.destroy` leaves alone. */
function _WebGPU_kernelOwned(texture) {
  return _WebGPU_identify(_WebGPU_hidden(texture, { __kernelOwned: true }));
}

function _WebGPU_attachment(device, width, height, format, sampleCount, usage, slot, layers, mipLevelCount) {
  layers = layers || 1;
  mipLevelCount = mipLevelCount || 1;
  var attachments = _WebGPU_drawing ? _WebGPU_drawing.attachments : _WebGPU_strayAttachments;
  if (_WebGPU_drawing) _WebGPU_drawing.used.add(slot);
  var key = [width, height, layers, mipLevelCount, format, sampleCount, usage].join(",");
  var entry = attachments.get(slot);
  if (entry && entry.device === device && entry.key === key) {
    return entry.texture;
  }
  if (entry) {
    _WebGPU_untrack(entry.texture);
    entry.texture.destroy();
  }
  var texture = device.createTexture({
    label: "canvas attachment " + slot,
    size: [width, height, layers],
    format: format,
    sampleCount: sampleCount,
    usage: usage,
    mipLevelCount: mipLevelCount,
  });
  _WebGPU_kernelOwned(texture);
  _WebGPU_track(texture);
  attachments.set(slot, { device: device, key: key, texture: texture });
  return texture;
}

/** Destroy the canvas's attachments whose slot isn't in `used`. */
function _WebGPU_releaseAttachments(state, used) {
  state.attachments.forEach(function (entry, slot) {
    if (!used.has(slot)) {
      _WebGPU_untrack(entry.texture);
      entry.texture.destroy();
      state.attachments.delete(slot);
    }
  });
}

var _WebGPU_canvasAttachments = F2(function (config, swapchain) {
  var device = config.__$device;
  var width = swapchain.width;
  var height = swapchain.height;
  var sampleCount = _WebGPU_enum("sampleCount", config.__$sampleCount);
  var depthStencil = _WebGPU_maybe(config.__$depthStencil);
  var renderAttachment = 0x10; /* RENDER_ATTACHMENT */
  // extra textures are made the first time a frame asks for them, one per
  // label, and released after a frame that doesn't ask for them
  var target = function (target) {
    var size = _WebGPU_maybe(target.__$size);
    var targetWidth = size ? size.__$width : width;
    var targetHeight = size ? size.__$height : height;
    return _WebGPU_attachment(
      device,
      targetWidth,
      targetHeight,
      _WebGPU_enum("format", target.__$format),
      _WebGPU_enum("sampleCount", target.__$sampleCount),
      renderAttachment | _WebGPU_flags("textureUsage", target.__$usage),
      "target:" + target.__$label,
      size ? size.__$depthOrArrayLayers : 1,
      target.__$mipmaps ? Math.floor(Math.log2(Math.max(targetWidth, targetHeight))) + 1 : 1
    );
  };
  return config.__$render({
    __$swapchain: swapchain,
    __$depthStencil:
      depthStencil === undefined
        ? __Maybe_Nothing
        : __Maybe_Just(
            _WebGPU_attachment(device, width, height, _WebGPU_enum("format", depthStencil), sampleCount, renderAttachment, "depthStencil")
          ),
    __$multisampled:
      sampleCount === 1
        ? __Maybe_Nothing
        : __Maybe_Just(_WebGPU_attachment(device, width, height, swapchain.format, sampleCount, renderAttachment, "multisampled")),
    __$target: target,
  });
});

function _WebGPU_dispatchError(canvas, error) {
  canvas.dispatchEvent(new CustomEvent("webgpuerror", { detail: error }));
}

function _WebGPU_errorFromEventDetail(value) {
  return __Json_unwrap(value);
}

function _WebGPU_preferredCanvasFormat(device) {
  return _WebGPU_formatFromName(navigator.gpu.getPreferredCanvasFormat()) || __GTexture_Bgra8Unorm;
}

// GENERATED
//
// Everything below is generated by scripts/generate-kernel.py from the
// constructors in the Elm modules, so that each constructor maps to the right
// WebGPU name. Do not edit it by hand; rerun the script after adding or
// renaming constructors.

var _WebGPU_featuresCache;

function _WebGPU_featureFromString() {
  return _WebGPU_featuresCache || (_WebGPU_featuresCache = {
    "core-features-and-limits": __GPU_CoreFeaturesAndLimits,
    "depth-clip-control": __GPU_DepthClipControl,
    "depth32float-stencil8": __GPU_Depth32FloatStencil8,
    "texture-compression-bc": __GPU_TextureCompressionBc,
    "texture-compression-bc-sliced-3d": __GPU_TextureCompressionBcSliced3d,
    "texture-compression-etc2": __GPU_TextureCompressionEtc2,
    "texture-compression-astc": __GPU_TextureCompressionAstc,
    "texture-compression-astc-sliced-3d": __GPU_TextureCompressionAstcSliced3d,
    "timestamp-query": __GPU_TimestampQuery,
    "indirect-first-instance": __GPU_IndirectFirstInstance,
    "shader-f16": __GPU_ShaderF16,
    "rg11b10ufloat-renderable": __GPU_Rg11b10UfloatRenderable,
    "bgra8unorm-storage": __GPU_Bgra8UnormStorage,
    "float32-filterable": __GPU_Float32Filterable,
    "float32-blendable": __GPU_Float32Blendable,
    "clip-distances": __GPU_ClipDistances,
    "dual-source-blending": __GPU_DualSourceBlending,
    "subgroups": __GPU_Subgroups,
    "texture-formats-tier1": __GPU_TextureFormatsTier1,
    "texture-formats-tier2": __GPU_TextureFormatsTier2,
    "primitive-index": __GPU_PrimitiveIndex
  });
}

function _WebGPU_limitsFromJs(limits) {
  var d = __GPU_defaultLimits;
  return {
    __$maxTextureDimension1D: _WebGPU_or(limits.maxTextureDimension1D, d.__$maxTextureDimension1D),
    __$maxTextureDimension2D: _WebGPU_or(limits.maxTextureDimension2D, d.__$maxTextureDimension2D),
    __$maxTextureDimension3D: _WebGPU_or(limits.maxTextureDimension3D, d.__$maxTextureDimension3D),
    __$maxTextureArrayLayers: _WebGPU_or(limits.maxTextureArrayLayers, d.__$maxTextureArrayLayers),
    __$maxBindGroups: _WebGPU_or(limits.maxBindGroups, d.__$maxBindGroups),
    __$maxBindGroupsPlusVertexBuffers: _WebGPU_or(limits.maxBindGroupsPlusVertexBuffers, d.__$maxBindGroupsPlusVertexBuffers),
    __$maxBindingsPerBindGroup: _WebGPU_or(limits.maxBindingsPerBindGroup, d.__$maxBindingsPerBindGroup),
    __$maxDynamicUniformBuffersPerPipelineLayout: _WebGPU_or(limits.maxDynamicUniformBuffersPerPipelineLayout, d.__$maxDynamicUniformBuffersPerPipelineLayout),
    __$maxDynamicStorageBuffersPerPipelineLayout: _WebGPU_or(limits.maxDynamicStorageBuffersPerPipelineLayout, d.__$maxDynamicStorageBuffersPerPipelineLayout),
    __$maxSampledTexturesPerShaderStage: _WebGPU_or(limits.maxSampledTexturesPerShaderStage, d.__$maxSampledTexturesPerShaderStage),
    __$maxSamplersPerShaderStage: _WebGPU_or(limits.maxSamplersPerShaderStage, d.__$maxSamplersPerShaderStage),
    __$maxStorageBuffersPerShaderStage: _WebGPU_or(limits.maxStorageBuffersPerShaderStage, d.__$maxStorageBuffersPerShaderStage),
    __$maxStorageBuffersInVertexStage: _WebGPU_or(limits.maxStorageBuffersInVertexStage, d.__$maxStorageBuffersInVertexStage),
    __$maxStorageBuffersInFragmentStage: _WebGPU_or(limits.maxStorageBuffersInFragmentStage, d.__$maxStorageBuffersInFragmentStage),
    __$maxStorageTexturesPerShaderStage: _WebGPU_or(limits.maxStorageTexturesPerShaderStage, d.__$maxStorageTexturesPerShaderStage),
    __$maxStorageTexturesInVertexStage: _WebGPU_or(limits.maxStorageTexturesInVertexStage, d.__$maxStorageTexturesInVertexStage),
    __$maxStorageTexturesInFragmentStage: _WebGPU_or(limits.maxStorageTexturesInFragmentStage, d.__$maxStorageTexturesInFragmentStage),
    __$maxUniformBuffersPerShaderStage: _WebGPU_or(limits.maxUniformBuffersPerShaderStage, d.__$maxUniformBuffersPerShaderStage),
    __$maxUniformBufferBindingSize: _WebGPU_or(limits.maxUniformBufferBindingSize, d.__$maxUniformBufferBindingSize),
    __$maxStorageBufferBindingSize: _WebGPU_or(limits.maxStorageBufferBindingSize, d.__$maxStorageBufferBindingSize),
    __$minUniformBufferOffsetAlignment: _WebGPU_or(limits.minUniformBufferOffsetAlignment, d.__$minUniformBufferOffsetAlignment),
    __$minStorageBufferOffsetAlignment: _WebGPU_or(limits.minStorageBufferOffsetAlignment, d.__$minStorageBufferOffsetAlignment),
    __$maxVertexBuffers: _WebGPU_or(limits.maxVertexBuffers, d.__$maxVertexBuffers),
    __$maxBufferSize: _WebGPU_or(limits.maxBufferSize, d.__$maxBufferSize),
    __$maxVertexAttributes: _WebGPU_or(limits.maxVertexAttributes, d.__$maxVertexAttributes),
    __$maxVertexBufferArrayStride: _WebGPU_or(limits.maxVertexBufferArrayStride, d.__$maxVertexBufferArrayStride),
    __$maxInterStageShaderVariables: _WebGPU_or(limits.maxInterStageShaderVariables, d.__$maxInterStageShaderVariables),
    __$maxColorAttachments: _WebGPU_or(limits.maxColorAttachments, d.__$maxColorAttachments),
    __$maxColorAttachmentBytesPerSample: _WebGPU_or(limits.maxColorAttachmentBytesPerSample, d.__$maxColorAttachmentBytesPerSample),
    __$maxComputeWorkgroupStorageSize: _WebGPU_or(limits.maxComputeWorkgroupStorageSize, d.__$maxComputeWorkgroupStorageSize),
    __$maxComputeInvocationsPerWorkgroup: _WebGPU_or(limits.maxComputeInvocationsPerWorkgroup, d.__$maxComputeInvocationsPerWorkgroup),
    __$maxComputeWorkgroupSizeX: _WebGPU_or(limits.maxComputeWorkgroupSizeX, d.__$maxComputeWorkgroupSizeX),
    __$maxComputeWorkgroupSizeY: _WebGPU_or(limits.maxComputeWorkgroupSizeY, d.__$maxComputeWorkgroupSizeY),
    __$maxComputeWorkgroupSizeZ: _WebGPU_or(limits.maxComputeWorkgroupSizeZ, d.__$maxComputeWorkgroupSizeZ),
    __$maxComputeWorkgroupsPerDimension: _WebGPU_or(limits.maxComputeWorkgroupsPerDimension, d.__$maxComputeWorkgroupsPerDimension)
  };
}

function _WebGPU_limitsToJs(limits, supported) {
  var out = {};
  if ("maxTextureDimension1D" in supported) out.maxTextureDimension1D = limits.__$maxTextureDimension1D;
  if ("maxTextureDimension2D" in supported) out.maxTextureDimension2D = limits.__$maxTextureDimension2D;
  if ("maxTextureDimension3D" in supported) out.maxTextureDimension3D = limits.__$maxTextureDimension3D;
  if ("maxTextureArrayLayers" in supported) out.maxTextureArrayLayers = limits.__$maxTextureArrayLayers;
  if ("maxBindGroups" in supported) out.maxBindGroups = limits.__$maxBindGroups;
  if ("maxBindGroupsPlusVertexBuffers" in supported) out.maxBindGroupsPlusVertexBuffers = limits.__$maxBindGroupsPlusVertexBuffers;
  if ("maxBindingsPerBindGroup" in supported) out.maxBindingsPerBindGroup = limits.__$maxBindingsPerBindGroup;
  if ("maxDynamicUniformBuffersPerPipelineLayout" in supported) out.maxDynamicUniformBuffersPerPipelineLayout = limits.__$maxDynamicUniformBuffersPerPipelineLayout;
  if ("maxDynamicStorageBuffersPerPipelineLayout" in supported) out.maxDynamicStorageBuffersPerPipelineLayout = limits.__$maxDynamicStorageBuffersPerPipelineLayout;
  if ("maxSampledTexturesPerShaderStage" in supported) out.maxSampledTexturesPerShaderStage = limits.__$maxSampledTexturesPerShaderStage;
  if ("maxSamplersPerShaderStage" in supported) out.maxSamplersPerShaderStage = limits.__$maxSamplersPerShaderStage;
  if ("maxStorageBuffersPerShaderStage" in supported) out.maxStorageBuffersPerShaderStage = limits.__$maxStorageBuffersPerShaderStage;
  if ("maxStorageBuffersInVertexStage" in supported) out.maxStorageBuffersInVertexStage = limits.__$maxStorageBuffersInVertexStage;
  if ("maxStorageBuffersInFragmentStage" in supported) out.maxStorageBuffersInFragmentStage = limits.__$maxStorageBuffersInFragmentStage;
  if ("maxStorageTexturesPerShaderStage" in supported) out.maxStorageTexturesPerShaderStage = limits.__$maxStorageTexturesPerShaderStage;
  if ("maxStorageTexturesInVertexStage" in supported) out.maxStorageTexturesInVertexStage = limits.__$maxStorageTexturesInVertexStage;
  if ("maxStorageTexturesInFragmentStage" in supported) out.maxStorageTexturesInFragmentStage = limits.__$maxStorageTexturesInFragmentStage;
  if ("maxUniformBuffersPerShaderStage" in supported) out.maxUniformBuffersPerShaderStage = limits.__$maxUniformBuffersPerShaderStage;
  if ("maxUniformBufferBindingSize" in supported) out.maxUniformBufferBindingSize = limits.__$maxUniformBufferBindingSize;
  if ("maxStorageBufferBindingSize" in supported) out.maxStorageBufferBindingSize = limits.__$maxStorageBufferBindingSize;
  if ("minUniformBufferOffsetAlignment" in supported) out.minUniformBufferOffsetAlignment = limits.__$minUniformBufferOffsetAlignment;
  if ("minStorageBufferOffsetAlignment" in supported) out.minStorageBufferOffsetAlignment = limits.__$minStorageBufferOffsetAlignment;
  if ("maxVertexBuffers" in supported) out.maxVertexBuffers = limits.__$maxVertexBuffers;
  if ("maxBufferSize" in supported) out.maxBufferSize = limits.__$maxBufferSize;
  if ("maxVertexAttributes" in supported) out.maxVertexAttributes = limits.__$maxVertexAttributes;
  if ("maxVertexBufferArrayStride" in supported) out.maxVertexBufferArrayStride = limits.__$maxVertexBufferArrayStride;
  if ("maxInterStageShaderVariables" in supported) out.maxInterStageShaderVariables = limits.__$maxInterStageShaderVariables;
  if ("maxColorAttachments" in supported) out.maxColorAttachments = limits.__$maxColorAttachments;
  if ("maxColorAttachmentBytesPerSample" in supported) out.maxColorAttachmentBytesPerSample = limits.__$maxColorAttachmentBytesPerSample;
  if ("maxComputeWorkgroupStorageSize" in supported) out.maxComputeWorkgroupStorageSize = limits.__$maxComputeWorkgroupStorageSize;
  if ("maxComputeInvocationsPerWorkgroup" in supported) out.maxComputeInvocationsPerWorkgroup = limits.__$maxComputeInvocationsPerWorkgroup;
  if ("maxComputeWorkgroupSizeX" in supported) out.maxComputeWorkgroupSizeX = limits.__$maxComputeWorkgroupSizeX;
  if ("maxComputeWorkgroupSizeY" in supported) out.maxComputeWorkgroupSizeY = limits.__$maxComputeWorkgroupSizeY;
  if ("maxComputeWorkgroupSizeZ" in supported) out.maxComputeWorkgroupSizeZ = limits.__$maxComputeWorkgroupSizeZ;
  if ("maxComputeWorkgroupsPerDimension" in supported) out.maxComputeWorkgroupsPerDimension = limits.__$maxComputeWorkgroupsPerDimension;
  return out;
}

function _WebGPU_bufferUsageList(mask) {
  var all = [[__GBuffer_Vertex, 32], [__GBuffer_Index, 16], [__GBuffer_Uniform, 64], [__GBuffer_Storage, 128], [__GBuffer_Indirect, 256], [__GBuffer_CopySource, 4], [__GBuffer_CopyDestination, 8], [__GBuffer_MapRead, 1], [__GBuffer_MapWrite, 2], [__GBuffer_QueryResolve, 512]];
  var out = [];
  for (var i = 0; i < all.length; i++) {
    if (mask & all[i][1]) out.push(all[i][0]);
  }
  return __List_fromArray(out);
}

function _WebGPU_formatFromName(name) {
  switch (name) {
    case "r8unorm": return __GTexture_R8Unorm;
    case "r8snorm": return __GTexture_R8Snorm;
    case "r8uint": return __GTexture_R8Uint;
    case "r8sint": return __GTexture_R8Sint;
    case "r16unorm": return __GTexture_R16Unorm;
    case "r16snorm": return __GTexture_R16Snorm;
    case "r16uint": return __GTexture_R16Uint;
    case "r16sint": return __GTexture_R16Sint;
    case "r16float": return __GTexture_R16Float;
    case "rg8unorm": return __GTexture_Rg8Unorm;
    case "rg8snorm": return __GTexture_Rg8Snorm;
    case "rg8uint": return __GTexture_Rg8Uint;
    case "rg8sint": return __GTexture_Rg8Sint;
    case "r32uint": return __GTexture_R32Uint;
    case "r32sint": return __GTexture_R32Sint;
    case "r32float": return __GTexture_R32Float;
    case "rg16unorm": return __GTexture_Rg16Unorm;
    case "rg16snorm": return __GTexture_Rg16Snorm;
    case "rg16uint": return __GTexture_Rg16Uint;
    case "rg16sint": return __GTexture_Rg16Sint;
    case "rg16float": return __GTexture_Rg16Float;
    case "rgba8unorm": return __GTexture_Rgba8Unorm;
    case "rgba8unorm-srgb": return __GTexture_Rgba8UnormSrgb;
    case "rgba8snorm": return __GTexture_Rgba8Snorm;
    case "rgba8uint": return __GTexture_Rgba8Uint;
    case "rgba8sint": return __GTexture_Rgba8Sint;
    case "bgra8unorm": return __GTexture_Bgra8Unorm;
    case "bgra8unorm-srgb": return __GTexture_Bgra8UnormSrgb;
    case "rgb9e5ufloat": return __GTexture_Rgb9e5Ufloat;
    case "rgb10a2uint": return __GTexture_Rgb10a2Uint;
    case "rgb10a2unorm": return __GTexture_Rgb10a2Unorm;
    case "rg11b10ufloat": return __GTexture_Rg11b10Ufloat;
    case "rg32uint": return __GTexture_Rg32Uint;
    case "rg32sint": return __GTexture_Rg32Sint;
    case "rg32float": return __GTexture_Rg32Float;
    case "rgba16unorm": return __GTexture_Rgba16Unorm;
    case "rgba16snorm": return __GTexture_Rgba16Snorm;
    case "rgba16uint": return __GTexture_Rgba16Uint;
    case "rgba16sint": return __GTexture_Rgba16Sint;
    case "rgba16float": return __GTexture_Rgba16Float;
    case "rgba32uint": return __GTexture_Rgba32Uint;
    case "rgba32sint": return __GTexture_Rgba32Sint;
    case "rgba32float": return __GTexture_Rgba32Float;
    case "stencil8": return __GTexture_Stencil8;
    case "depth16unorm": return __GTexture_Depth16Unorm;
    case "depth24plus": return __GTexture_Depth24Plus;
    case "depth24plus-stencil8": return __GTexture_Depth24PlusStencil8;
    case "depth32float": return __GTexture_Depth32Float;
    case "depth32float-stencil8": return __GTexture_Depth32FloatStencil8;
    case "bc1-rgba-unorm": return __GTexture_Bc1RgbaUnorm;
    case "bc1-rgba-unorm-srgb": return __GTexture_Bc1RgbaUnormSrgb;
    case "bc2-rgba-unorm": return __GTexture_Bc2RgbaUnorm;
    case "bc2-rgba-unorm-srgb": return __GTexture_Bc2RgbaUnormSrgb;
    case "bc3-rgba-unorm": return __GTexture_Bc3RgbaUnorm;
    case "bc3-rgba-unorm-srgb": return __GTexture_Bc3RgbaUnormSrgb;
    case "bc4-r-unorm": return __GTexture_Bc4RUnorm;
    case "bc4-r-snorm": return __GTexture_Bc4RSnorm;
    case "bc5-rg-unorm": return __GTexture_Bc5RgUnorm;
    case "bc5-rg-snorm": return __GTexture_Bc5RgSnorm;
    case "bc6h-rgb-ufloat": return __GTexture_Bc6hRgbUfloat;
    case "bc6h-rgb-float": return __GTexture_Bc6hRgbFloat;
    case "bc7-rgba-unorm": return __GTexture_Bc7RgbaUnorm;
    case "bc7-rgba-unorm-srgb": return __GTexture_Bc7RgbaUnormSrgb;
    case "etc2-rgb8unorm": return __GTexture_Etc2Rgb8Unorm;
    case "etc2-rgb8unorm-srgb": return __GTexture_Etc2Rgb8UnormSrgb;
    case "etc2-rgb8a1unorm": return __GTexture_Etc2Rgb8a1Unorm;
    case "etc2-rgb8a1unorm-srgb": return __GTexture_Etc2Rgb8a1UnormSrgb;
    case "etc2-rgba8unorm": return __GTexture_Etc2Rgba8Unorm;
    case "etc2-rgba8unorm-srgb": return __GTexture_Etc2Rgba8UnormSrgb;
    case "eac-r11unorm": return __GTexture_EacR11Unorm;
    case "eac-r11snorm": return __GTexture_EacR11Snorm;
    case "eac-rg11unorm": return __GTexture_EacRg11Unorm;
    case "eac-rg11snorm": return __GTexture_EacRg11Snorm;
    case "astc-4x4-unorm": return __GTexture_Astc4x4Unorm;
    case "astc-4x4-unorm-srgb": return __GTexture_Astc4x4UnormSrgb;
    case "astc-5x4-unorm": return __GTexture_Astc5x4Unorm;
    case "astc-5x4-unorm-srgb": return __GTexture_Astc5x4UnormSrgb;
    case "astc-5x5-unorm": return __GTexture_Astc5x5Unorm;
    case "astc-5x5-unorm-srgb": return __GTexture_Astc5x5UnormSrgb;
    case "astc-6x5-unorm": return __GTexture_Astc6x5Unorm;
    case "astc-6x5-unorm-srgb": return __GTexture_Astc6x5UnormSrgb;
    case "astc-6x6-unorm": return __GTexture_Astc6x6Unorm;
    case "astc-6x6-unorm-srgb": return __GTexture_Astc6x6UnormSrgb;
    case "astc-8x5-unorm": return __GTexture_Astc8x5Unorm;
    case "astc-8x5-unorm-srgb": return __GTexture_Astc8x5UnormSrgb;
    case "astc-8x6-unorm": return __GTexture_Astc8x6Unorm;
    case "astc-8x6-unorm-srgb": return __GTexture_Astc8x6UnormSrgb;
    case "astc-8x8-unorm": return __GTexture_Astc8x8Unorm;
    case "astc-8x8-unorm-srgb": return __GTexture_Astc8x8UnormSrgb;
    case "astc-10x5-unorm": return __GTexture_Astc10x5Unorm;
    case "astc-10x5-unorm-srgb": return __GTexture_Astc10x5UnormSrgb;
    case "astc-10x6-unorm": return __GTexture_Astc10x6Unorm;
    case "astc-10x6-unorm-srgb": return __GTexture_Astc10x6UnormSrgb;
    case "astc-10x8-unorm": return __GTexture_Astc10x8Unorm;
    case "astc-10x8-unorm-srgb": return __GTexture_Astc10x8UnormSrgb;
    case "astc-10x10-unorm": return __GTexture_Astc10x10Unorm;
    case "astc-10x10-unorm-srgb": return __GTexture_Astc10x10UnormSrgb;
    case "astc-12x10-unorm": return __GTexture_Astc12x10Unorm;
    case "astc-12x10-unorm-srgb": return __GTexture_Astc12x10UnormSrgb;
    case "astc-12x12-unorm": return __GTexture_Astc12x12Unorm;
    case "astc-12x12-unorm-srgb": return __GTexture_Astc12x12UnormSrgb;
    default: return undefined;
  }
}

function _WebGPU_buildTables() {
  return {
    powerPreference: _WebGPU_table([
      [_WebGPU_tagOf(__GPU_NoPreference), undefined],
      [_WebGPU_tagOf(__GPU_LowPower), "low-power"],
      [_WebGPU_tagOf(__GPU_HighPerformance), "high-performance"]
    ]),
    feature: _WebGPU_table([
      [_WebGPU_tagOf(__GPU_CoreFeaturesAndLimits), "CoreFeaturesAndLimits"],
      [_WebGPU_tagOf(__GPU_DepthClipControl), "DepthClipControl"],
      [_WebGPU_tagOf(__GPU_Depth32FloatStencil8), "Depth32FloatStencil8"],
      [_WebGPU_tagOf(__GPU_TextureCompressionBc), "TextureCompressionBc"],
      [_WebGPU_tagOf(__GPU_TextureCompressionBcSliced3d), "TextureCompressionBcSliced3d"],
      [_WebGPU_tagOf(__GPU_TextureCompressionEtc2), "TextureCompressionEtc2"],
      [_WebGPU_tagOf(__GPU_TextureCompressionAstc), "TextureCompressionAstc"],
      [_WebGPU_tagOf(__GPU_TextureCompressionAstcSliced3d), "TextureCompressionAstcSliced3d"],
      [_WebGPU_tagOf(__GPU_TimestampQuery), "TimestampQuery"],
      [_WebGPU_tagOf(__GPU_IndirectFirstInstance), "IndirectFirstInstance"],
      [_WebGPU_tagOf(__GPU_ShaderF16), "ShaderF16"],
      [_WebGPU_tagOf(__GPU_Rg11b10UfloatRenderable), "Rg11b10UfloatRenderable"],
      [_WebGPU_tagOf(__GPU_Bgra8UnormStorage), "Bgra8UnormStorage"],
      [_WebGPU_tagOf(__GPU_Float32Filterable), "Float32Filterable"],
      [_WebGPU_tagOf(__GPU_Float32Blendable), "Float32Blendable"],
      [_WebGPU_tagOf(__GPU_ClipDistances), "ClipDistances"],
      [_WebGPU_tagOf(__GPU_DualSourceBlending), "DualSourceBlending"],
      [_WebGPU_tagOf(__GPU_Subgroups), "Subgroups"],
      [_WebGPU_tagOf(__GPU_TextureFormatsTier1), "TextureFormatsTier1"],
      [_WebGPU_tagOf(__GPU_TextureFormatsTier2), "TextureFormatsTier2"],
      [_WebGPU_tagOf(__GPU_PrimitiveIndex), "PrimitiveIndex"],
      [__GPU_UnknownFeature(0).$, "UnknownFeature"]
    ]),
    compare: _WebGPU_table([
      [_WebGPU_tagOf(__GPU_Never), "never"],
      [_WebGPU_tagOf(__GPU_Less), "less"],
      [_WebGPU_tagOf(__GPU_Equal), "equal"],
      [_WebGPU_tagOf(__GPU_LessEqual), "less-equal"],
      [_WebGPU_tagOf(__GPU_Greater), "greater"],
      [_WebGPU_tagOf(__GPU_NotEqual), "not-equal"],
      [_WebGPU_tagOf(__GPU_GreaterEqual), "greater-equal"],
      [_WebGPU_tagOf(__GPU_Always), "always"]
    ]),
    bufferUsage: _WebGPU_table([
      [_WebGPU_tagOf(__GBuffer_Vertex), 32],
      [_WebGPU_tagOf(__GBuffer_Index), 16],
      [_WebGPU_tagOf(__GBuffer_Uniform), 64],
      [_WebGPU_tagOf(__GBuffer_Storage), 128],
      [_WebGPU_tagOf(__GBuffer_Indirect), 256],
      [_WebGPU_tagOf(__GBuffer_CopySource), 4],
      [_WebGPU_tagOf(__GBuffer_CopyDestination), 8],
      [_WebGPU_tagOf(__GBuffer_MapRead), 1],
      [_WebGPU_tagOf(__GBuffer_MapWrite), 2],
      [_WebGPU_tagOf(__GBuffer_QueryResolve), 512]
    ]),
    textureDimension: _WebGPU_table([
      [_WebGPU_tagOf(__GTexture_D1), "1d"],
      [_WebGPU_tagOf(__GTexture_D2), "2d"],
      [_WebGPU_tagOf(__GTexture_D3), "3d"]
    ]),
    textureUsage: _WebGPU_table([
      [_WebGPU_tagOf(__GTexture_CopySource), 1],
      [_WebGPU_tagOf(__GTexture_CopyDestination), 2],
      [_WebGPU_tagOf(__GTexture_TextureBinding), 4],
      [_WebGPU_tagOf(__GTexture_StorageBinding), 8],
      [_WebGPU_tagOf(__GTexture_RenderAttachment), 16]
    ]),
    sampleCount: _WebGPU_table([
      [_WebGPU_tagOf(__GTexture_Samples1), 1],
      [_WebGPU_tagOf(__GTexture_Samples4), 4]
    ]),
    viewDimension: _WebGPU_table([
      [_WebGPU_tagOf(__GTexture_View1D), "1d"],
      [_WebGPU_tagOf(__GTexture_View2D), "2d"],
      [_WebGPU_tagOf(__GTexture_View2DArray), "2d-array"],
      [_WebGPU_tagOf(__GTexture_ViewCube), "cube"],
      [_WebGPU_tagOf(__GTexture_ViewCubeArray), "cube-array"],
      [_WebGPU_tagOf(__GTexture_View3D), "3d"]
    ]),
    aspect: _WebGPU_table([
      [_WebGPU_tagOf(__GTexture_All), "all"],
      [_WebGPU_tagOf(__GTexture_DepthOnly), "depth-only"],
      [_WebGPU_tagOf(__GTexture_StencilOnly), "stencil-only"]
    ]),
    format: _WebGPU_table([
      [_WebGPU_tagOf(__GTexture_R8Unorm), "r8unorm"],
      [_WebGPU_tagOf(__GTexture_R8Snorm), "r8snorm"],
      [_WebGPU_tagOf(__GTexture_R8Uint), "r8uint"],
      [_WebGPU_tagOf(__GTexture_R8Sint), "r8sint"],
      [_WebGPU_tagOf(__GTexture_R16Unorm), "r16unorm"],
      [_WebGPU_tagOf(__GTexture_R16Snorm), "r16snorm"],
      [_WebGPU_tagOf(__GTexture_R16Uint), "r16uint"],
      [_WebGPU_tagOf(__GTexture_R16Sint), "r16sint"],
      [_WebGPU_tagOf(__GTexture_R16Float), "r16float"],
      [_WebGPU_tagOf(__GTexture_Rg8Unorm), "rg8unorm"],
      [_WebGPU_tagOf(__GTexture_Rg8Snorm), "rg8snorm"],
      [_WebGPU_tagOf(__GTexture_Rg8Uint), "rg8uint"],
      [_WebGPU_tagOf(__GTexture_Rg8Sint), "rg8sint"],
      [_WebGPU_tagOf(__GTexture_R32Uint), "r32uint"],
      [_WebGPU_tagOf(__GTexture_R32Sint), "r32sint"],
      [_WebGPU_tagOf(__GTexture_R32Float), "r32float"],
      [_WebGPU_tagOf(__GTexture_Rg16Unorm), "rg16unorm"],
      [_WebGPU_tagOf(__GTexture_Rg16Snorm), "rg16snorm"],
      [_WebGPU_tagOf(__GTexture_Rg16Uint), "rg16uint"],
      [_WebGPU_tagOf(__GTexture_Rg16Sint), "rg16sint"],
      [_WebGPU_tagOf(__GTexture_Rg16Float), "rg16float"],
      [_WebGPU_tagOf(__GTexture_Rgba8Unorm), "rgba8unorm"],
      [_WebGPU_tagOf(__GTexture_Rgba8UnormSrgb), "rgba8unorm-srgb"],
      [_WebGPU_tagOf(__GTexture_Rgba8Snorm), "rgba8snorm"],
      [_WebGPU_tagOf(__GTexture_Rgba8Uint), "rgba8uint"],
      [_WebGPU_tagOf(__GTexture_Rgba8Sint), "rgba8sint"],
      [_WebGPU_tagOf(__GTexture_Bgra8Unorm), "bgra8unorm"],
      [_WebGPU_tagOf(__GTexture_Bgra8UnormSrgb), "bgra8unorm-srgb"],
      [_WebGPU_tagOf(__GTexture_Rgb9e5Ufloat), "rgb9e5ufloat"],
      [_WebGPU_tagOf(__GTexture_Rgb10a2Uint), "rgb10a2uint"],
      [_WebGPU_tagOf(__GTexture_Rgb10a2Unorm), "rgb10a2unorm"],
      [_WebGPU_tagOf(__GTexture_Rg11b10Ufloat), "rg11b10ufloat"],
      [_WebGPU_tagOf(__GTexture_Rg32Uint), "rg32uint"],
      [_WebGPU_tagOf(__GTexture_Rg32Sint), "rg32sint"],
      [_WebGPU_tagOf(__GTexture_Rg32Float), "rg32float"],
      [_WebGPU_tagOf(__GTexture_Rgba16Unorm), "rgba16unorm"],
      [_WebGPU_tagOf(__GTexture_Rgba16Snorm), "rgba16snorm"],
      [_WebGPU_tagOf(__GTexture_Rgba16Uint), "rgba16uint"],
      [_WebGPU_tagOf(__GTexture_Rgba16Sint), "rgba16sint"],
      [_WebGPU_tagOf(__GTexture_Rgba16Float), "rgba16float"],
      [_WebGPU_tagOf(__GTexture_Rgba32Uint), "rgba32uint"],
      [_WebGPU_tagOf(__GTexture_Rgba32Sint), "rgba32sint"],
      [_WebGPU_tagOf(__GTexture_Rgba32Float), "rgba32float"],
      [_WebGPU_tagOf(__GTexture_Stencil8), "stencil8"],
      [_WebGPU_tagOf(__GTexture_Depth16Unorm), "depth16unorm"],
      [_WebGPU_tagOf(__GTexture_Depth24Plus), "depth24plus"],
      [_WebGPU_tagOf(__GTexture_Depth24PlusStencil8), "depth24plus-stencil8"],
      [_WebGPU_tagOf(__GTexture_Depth32Float), "depth32float"],
      [_WebGPU_tagOf(__GTexture_Depth32FloatStencil8), "depth32float-stencil8"],
      [_WebGPU_tagOf(__GTexture_Bc1RgbaUnorm), "bc1-rgba-unorm"],
      [_WebGPU_tagOf(__GTexture_Bc1RgbaUnormSrgb), "bc1-rgba-unorm-srgb"],
      [_WebGPU_tagOf(__GTexture_Bc2RgbaUnorm), "bc2-rgba-unorm"],
      [_WebGPU_tagOf(__GTexture_Bc2RgbaUnormSrgb), "bc2-rgba-unorm-srgb"],
      [_WebGPU_tagOf(__GTexture_Bc3RgbaUnorm), "bc3-rgba-unorm"],
      [_WebGPU_tagOf(__GTexture_Bc3RgbaUnormSrgb), "bc3-rgba-unorm-srgb"],
      [_WebGPU_tagOf(__GTexture_Bc4RUnorm), "bc4-r-unorm"],
      [_WebGPU_tagOf(__GTexture_Bc4RSnorm), "bc4-r-snorm"],
      [_WebGPU_tagOf(__GTexture_Bc5RgUnorm), "bc5-rg-unorm"],
      [_WebGPU_tagOf(__GTexture_Bc5RgSnorm), "bc5-rg-snorm"],
      [_WebGPU_tagOf(__GTexture_Bc6hRgbUfloat), "bc6h-rgb-ufloat"],
      [_WebGPU_tagOf(__GTexture_Bc6hRgbFloat), "bc6h-rgb-float"],
      [_WebGPU_tagOf(__GTexture_Bc7RgbaUnorm), "bc7-rgba-unorm"],
      [_WebGPU_tagOf(__GTexture_Bc7RgbaUnormSrgb), "bc7-rgba-unorm-srgb"],
      [_WebGPU_tagOf(__GTexture_Etc2Rgb8Unorm), "etc2-rgb8unorm"],
      [_WebGPU_tagOf(__GTexture_Etc2Rgb8UnormSrgb), "etc2-rgb8unorm-srgb"],
      [_WebGPU_tagOf(__GTexture_Etc2Rgb8a1Unorm), "etc2-rgb8a1unorm"],
      [_WebGPU_tagOf(__GTexture_Etc2Rgb8a1UnormSrgb), "etc2-rgb8a1unorm-srgb"],
      [_WebGPU_tagOf(__GTexture_Etc2Rgba8Unorm), "etc2-rgba8unorm"],
      [_WebGPU_tagOf(__GTexture_Etc2Rgba8UnormSrgb), "etc2-rgba8unorm-srgb"],
      [_WebGPU_tagOf(__GTexture_EacR11Unorm), "eac-r11unorm"],
      [_WebGPU_tagOf(__GTexture_EacR11Snorm), "eac-r11snorm"],
      [_WebGPU_tagOf(__GTexture_EacRg11Unorm), "eac-rg11unorm"],
      [_WebGPU_tagOf(__GTexture_EacRg11Snorm), "eac-rg11snorm"],
      [_WebGPU_tagOf(__GTexture_Astc4x4Unorm), "astc-4x4-unorm"],
      [_WebGPU_tagOf(__GTexture_Astc4x4UnormSrgb), "astc-4x4-unorm-srgb"],
      [_WebGPU_tagOf(__GTexture_Astc5x4Unorm), "astc-5x4-unorm"],
      [_WebGPU_tagOf(__GTexture_Astc5x4UnormSrgb), "astc-5x4-unorm-srgb"],
      [_WebGPU_tagOf(__GTexture_Astc5x5Unorm), "astc-5x5-unorm"],
      [_WebGPU_tagOf(__GTexture_Astc5x5UnormSrgb), "astc-5x5-unorm-srgb"],
      [_WebGPU_tagOf(__GTexture_Astc6x5Unorm), "astc-6x5-unorm"],
      [_WebGPU_tagOf(__GTexture_Astc6x5UnormSrgb), "astc-6x5-unorm-srgb"],
      [_WebGPU_tagOf(__GTexture_Astc6x6Unorm), "astc-6x6-unorm"],
      [_WebGPU_tagOf(__GTexture_Astc6x6UnormSrgb), "astc-6x6-unorm-srgb"],
      [_WebGPU_tagOf(__GTexture_Astc8x5Unorm), "astc-8x5-unorm"],
      [_WebGPU_tagOf(__GTexture_Astc8x5UnormSrgb), "astc-8x5-unorm-srgb"],
      [_WebGPU_tagOf(__GTexture_Astc8x6Unorm), "astc-8x6-unorm"],
      [_WebGPU_tagOf(__GTexture_Astc8x6UnormSrgb), "astc-8x6-unorm-srgb"],
      [_WebGPU_tagOf(__GTexture_Astc8x8Unorm), "astc-8x8-unorm"],
      [_WebGPU_tagOf(__GTexture_Astc8x8UnormSrgb), "astc-8x8-unorm-srgb"],
      [_WebGPU_tagOf(__GTexture_Astc10x5Unorm), "astc-10x5-unorm"],
      [_WebGPU_tagOf(__GTexture_Astc10x5UnormSrgb), "astc-10x5-unorm-srgb"],
      [_WebGPU_tagOf(__GTexture_Astc10x6Unorm), "astc-10x6-unorm"],
      [_WebGPU_tagOf(__GTexture_Astc10x6UnormSrgb), "astc-10x6-unorm-srgb"],
      [_WebGPU_tagOf(__GTexture_Astc10x8Unorm), "astc-10x8-unorm"],
      [_WebGPU_tagOf(__GTexture_Astc10x8UnormSrgb), "astc-10x8-unorm-srgb"],
      [_WebGPU_tagOf(__GTexture_Astc10x10Unorm), "astc-10x10-unorm"],
      [_WebGPU_tagOf(__GTexture_Astc10x10UnormSrgb), "astc-10x10-unorm-srgb"],
      [_WebGPU_tagOf(__GTexture_Astc12x10Unorm), "astc-12x10-unorm"],
      [_WebGPU_tagOf(__GTexture_Astc12x10UnormSrgb), "astc-12x10-unorm-srgb"],
      [_WebGPU_tagOf(__GTexture_Astc12x12Unorm), "astc-12x12-unorm"],
      [_WebGPU_tagOf(__GTexture_Astc12x12UnormSrgb), "astc-12x12-unorm-srgb"]
    ]),
    addressMode: _WebGPU_table([
      [_WebGPU_tagOf(__GSampler_ClampToEdge), "clamp-to-edge"],
      [_WebGPU_tagOf(__GSampler_Repeat), "repeat"],
      [_WebGPU_tagOf(__GSampler_MirrorRepeat), "mirror-repeat"]
    ]),
    filterMode: _WebGPU_table([
      [_WebGPU_tagOf(__GSampler_Nearest), "nearest"],
      [_WebGPU_tagOf(__GSampler_Linear), "linear"]
    ]),
    shaderStage: _WebGPU_table([
      [_WebGPU_tagOf(__GBindGroupLayout_Vertex), 1],
      [_WebGPU_tagOf(__GBindGroupLayout_Fragment), 2],
      [_WebGPU_tagOf(__GBindGroupLayout_Compute), 4]
    ]),
    binding: _WebGPU_table([
      [__GBindGroupLayout_Buffer(0).$, "Buffer"],
      [__GBindGroupLayout_Sampler(0).$, "Sampler"],
      [__GBindGroupLayout_Texture(0).$, "Texture"],
      [__GBindGroupLayout_StorageTexture(0).$, "StorageTexture"],
      [_WebGPU_tagOf(__GBindGroupLayout_ExternalTexture), "ExternalTexture"]
    ]),
    bufferBindingType: _WebGPU_table([
      [_WebGPU_tagOf(__GBindGroupLayout_Uniform), "uniform"],
      [_WebGPU_tagOf(__GBindGroupLayout_Storage), "storage"],
      [_WebGPU_tagOf(__GBindGroupLayout_ReadOnlyStorage), "read-only-storage"]
    ]),
    samplerBindingType: _WebGPU_table([
      [_WebGPU_tagOf(__GBindGroupLayout_Filtering), "filtering"],
      [_WebGPU_tagOf(__GBindGroupLayout_NonFiltering), "non-filtering"],
      [_WebGPU_tagOf(__GBindGroupLayout_Comparison), "comparison"]
    ]),
    textureSampleType: _WebGPU_table([
      [_WebGPU_tagOf(__GBindGroupLayout_FloatSample), "float"],
      [_WebGPU_tagOf(__GBindGroupLayout_UnfilterableFloatSample), "unfilterable-float"],
      [_WebGPU_tagOf(__GBindGroupLayout_DepthSample), "depth"],
      [_WebGPU_tagOf(__GBindGroupLayout_SintSample), "sint"],
      [_WebGPU_tagOf(__GBindGroupLayout_UintSample), "uint"]
    ]),
    storageTextureAccess: _WebGPU_table([
      [_WebGPU_tagOf(__GBindGroupLayout_WriteOnly), "write-only"],
      [_WebGPU_tagOf(__GBindGroupLayout_ReadOnly), "read-only"],
      [_WebGPU_tagOf(__GBindGroupLayout_ReadWrite), "read-write"]
    ]),
    resource: _WebGPU_table([
      [__GBindGroup_BufferResource(0).$, "BufferResource"],
      [__GBindGroup_SamplerResource(0).$, "SamplerResource"],
      [__GBindGroup_TextureViewResource(0).$, "TextureViewResource"],
      [__GBindGroup_ExternalTextureResource(0).$, "ExternalTextureResource"]
    ]),
    layoutMode: _WebGPU_table([
      [_WebGPU_tagOf(__GPipelineLayout_Auto), "Auto"],
      [__GPipelineLayout_Explicit(0).$, "Explicit"]
    ]),
    stepMode: _WebGPU_table([
      [_WebGPU_tagOf(__GRenderPipeline_PerVertex), "vertex"],
      [_WebGPU_tagOf(__GRenderPipeline_PerInstance), "instance"]
    ]),
    vertexFormat: _WebGPU_table([
      [_WebGPU_tagOf(__GRenderPipeline_Uint8), "uint8"],
      [_WebGPU_tagOf(__GRenderPipeline_Uint8x2), "uint8x2"],
      [_WebGPU_tagOf(__GRenderPipeline_Uint8x4), "uint8x4"],
      [_WebGPU_tagOf(__GRenderPipeline_Sint8), "sint8"],
      [_WebGPU_tagOf(__GRenderPipeline_Sint8x2), "sint8x2"],
      [_WebGPU_tagOf(__GRenderPipeline_Sint8x4), "sint8x4"],
      [_WebGPU_tagOf(__GRenderPipeline_Unorm8), "unorm8"],
      [_WebGPU_tagOf(__GRenderPipeline_Unorm8x2), "unorm8x2"],
      [_WebGPU_tagOf(__GRenderPipeline_Unorm8x4), "unorm8x4"],
      [_WebGPU_tagOf(__GRenderPipeline_Snorm8), "snorm8"],
      [_WebGPU_tagOf(__GRenderPipeline_Snorm8x2), "snorm8x2"],
      [_WebGPU_tagOf(__GRenderPipeline_Snorm8x4), "snorm8x4"],
      [_WebGPU_tagOf(__GRenderPipeline_Uint16), "uint16"],
      [_WebGPU_tagOf(__GRenderPipeline_Uint16x2), "uint16x2"],
      [_WebGPU_tagOf(__GRenderPipeline_Uint16x4), "uint16x4"],
      [_WebGPU_tagOf(__GRenderPipeline_Sint16), "sint16"],
      [_WebGPU_tagOf(__GRenderPipeline_Sint16x2), "sint16x2"],
      [_WebGPU_tagOf(__GRenderPipeline_Sint16x4), "sint16x4"],
      [_WebGPU_tagOf(__GRenderPipeline_Unorm16), "unorm16"],
      [_WebGPU_tagOf(__GRenderPipeline_Unorm16x2), "unorm16x2"],
      [_WebGPU_tagOf(__GRenderPipeline_Unorm16x4), "unorm16x4"],
      [_WebGPU_tagOf(__GRenderPipeline_Snorm16), "snorm16"],
      [_WebGPU_tagOf(__GRenderPipeline_Snorm16x2), "snorm16x2"],
      [_WebGPU_tagOf(__GRenderPipeline_Snorm16x4), "snorm16x4"],
      [_WebGPU_tagOf(__GRenderPipeline_Float16), "float16"],
      [_WebGPU_tagOf(__GRenderPipeline_Float16x2), "float16x2"],
      [_WebGPU_tagOf(__GRenderPipeline_Float16x4), "float16x4"],
      [_WebGPU_tagOf(__GRenderPipeline_Float32), "float32"],
      [_WebGPU_tagOf(__GRenderPipeline_Float32x2), "float32x2"],
      [_WebGPU_tagOf(__GRenderPipeline_Float32x3), "float32x3"],
      [_WebGPU_tagOf(__GRenderPipeline_Float32x4), "float32x4"],
      [_WebGPU_tagOf(__GRenderPipeline_Uint32), "uint32"],
      [_WebGPU_tagOf(__GRenderPipeline_Uint32x2), "uint32x2"],
      [_WebGPU_tagOf(__GRenderPipeline_Uint32x3), "uint32x3"],
      [_WebGPU_tagOf(__GRenderPipeline_Uint32x4), "uint32x4"],
      [_WebGPU_tagOf(__GRenderPipeline_Sint32), "sint32"],
      [_WebGPU_tagOf(__GRenderPipeline_Sint32x2), "sint32x2"],
      [_WebGPU_tagOf(__GRenderPipeline_Sint32x3), "sint32x3"],
      [_WebGPU_tagOf(__GRenderPipeline_Sint32x4), "sint32x4"],
      [_WebGPU_tagOf(__GRenderPipeline_Unorm10_10_10_2), "unorm10-10-10-2"],
      [_WebGPU_tagOf(__GRenderPipeline_Unorm8x4Bgra), "unorm8x4-bgra"]
    ]),
    topology: _WebGPU_table([
      [_WebGPU_tagOf(__GRenderPipeline_PointList), "point-list"],
      [_WebGPU_tagOf(__GRenderPipeline_LineList), "line-list"],
      [_WebGPU_tagOf(__GRenderPipeline_LineStrip), "line-strip"],
      [_WebGPU_tagOf(__GRenderPipeline_TriangleList), "triangle-list"],
      [_WebGPU_tagOf(__GRenderPipeline_TriangleStrip), "triangle-strip"]
    ]),
    indexFormat: _WebGPU_table([
      [_WebGPU_tagOf(__GRenderPipeline_Uint16Index), "uint16"],
      [_WebGPU_tagOf(__GRenderPipeline_Uint32Index), "uint32"]
    ]),
    frontFace: _WebGPU_table([
      [_WebGPU_tagOf(__GRenderPipeline_Ccw), "ccw"],
      [_WebGPU_tagOf(__GRenderPipeline_Cw), "cw"]
    ]),
    cullMode: _WebGPU_table([
      [_WebGPU_tagOf(__GRenderPipeline_CullNone), "none"],
      [_WebGPU_tagOf(__GRenderPipeline_CullFront), "front"],
      [_WebGPU_tagOf(__GRenderPipeline_CullBack), "back"]
    ]),
    stencilOperation: _WebGPU_table([
      [_WebGPU_tagOf(__GRenderPipeline_Keep), "keep"],
      [_WebGPU_tagOf(__GRenderPipeline_Zero), "zero"],
      [_WebGPU_tagOf(__GRenderPipeline_Replace), "replace"],
      [_WebGPU_tagOf(__GRenderPipeline_Invert), "invert"],
      [_WebGPU_tagOf(__GRenderPipeline_IncrementClamp), "increment-clamp"],
      [_WebGPU_tagOf(__GRenderPipeline_DecrementClamp), "decrement-clamp"],
      [_WebGPU_tagOf(__GRenderPipeline_IncrementWrap), "increment-wrap"],
      [_WebGPU_tagOf(__GRenderPipeline_DecrementWrap), "decrement-wrap"]
    ]),
    colorChannel: _WebGPU_table([
      [_WebGPU_tagOf(__GRenderPipeline_Red), 1],
      [_WebGPU_tagOf(__GRenderPipeline_Green), 2],
      [_WebGPU_tagOf(__GRenderPipeline_Blue), 4],
      [_WebGPU_tagOf(__GRenderPipeline_Alpha), 8]
    ]),
    blendOperation: _WebGPU_table([
      [_WebGPU_tagOf(__GRenderPipeline_Add), "add"],
      [_WebGPU_tagOf(__GRenderPipeline_Subtract), "subtract"],
      [_WebGPU_tagOf(__GRenderPipeline_ReverseSubtract), "reverse-subtract"],
      [_WebGPU_tagOf(__GRenderPipeline_Min), "min"],
      [_WebGPU_tagOf(__GRenderPipeline_Max), "max"]
    ]),
    blendFactor: _WebGPU_table([
      [_WebGPU_tagOf(__GRenderPipeline_FactorZero), "zero"],
      [_WebGPU_tagOf(__GRenderPipeline_FactorOne), "one"],
      [_WebGPU_tagOf(__GRenderPipeline_Src), "src"],
      [_WebGPU_tagOf(__GRenderPipeline_OneMinusSrc), "one-minus-src"],
      [_WebGPU_tagOf(__GRenderPipeline_SrcAlpha), "src-alpha"],
      [_WebGPU_tagOf(__GRenderPipeline_OneMinusSrcAlpha), "one-minus-src-alpha"],
      [_WebGPU_tagOf(__GRenderPipeline_Dst), "dst"],
      [_WebGPU_tagOf(__GRenderPipeline_OneMinusDst), "one-minus-dst"],
      [_WebGPU_tagOf(__GRenderPipeline_DstAlpha), "dst-alpha"],
      [_WebGPU_tagOf(__GRenderPipeline_OneMinusDstAlpha), "one-minus-dst-alpha"],
      [_WebGPU_tagOf(__GRenderPipeline_SrcAlphaSaturated), "src-alpha-saturated"],
      [_WebGPU_tagOf(__GRenderPipeline_Constant), "constant"],
      [_WebGPU_tagOf(__GRenderPipeline_OneMinusConstant), "one-minus-constant"],
      [_WebGPU_tagOf(__GRenderPipeline_Src1), "src1"],
      [_WebGPU_tagOf(__GRenderPipeline_OneMinusSrc1), "one-minus-src1"],
      [_WebGPU_tagOf(__GRenderPipeline_Src1Alpha), "src1-alpha"],
      [_WebGPU_tagOf(__GRenderPipeline_OneMinusSrc1Alpha), "one-minus-src1-alpha"]
    ]),
    queryType: _WebGPU_table([
      [_WebGPU_tagOf(__GQuerySet_Occlusion), "occlusion"],
      [_WebGPU_tagOf(__GQuerySet_Timestamp), "timestamp"]
    ]),
    loadOp: _WebGPU_table([
      [__GRenderPass_Clear(0).$, "Clear"],
      [_WebGPU_tagOf(__GRenderPass_Load), "Load"]
    ]),
    storeOp: _WebGPU_table([
      [_WebGPU_tagOf(__GRenderPass_Store), "store"],
      [_WebGPU_tagOf(__GRenderPass_Discard), "discard"]
    ]),
    access: _WebGPU_table([
      [__GRenderPass_ReadWrite(0).$, "ReadWrite"],
      [_WebGPU_tagOf(__GRenderPass_ReadOnly), "ReadOnly"],
      [_WebGPU_tagOf(__GRenderPass_Unused), "Unused"]
    ]),
    renderPassCommand: _WebGPU_table([
      [__GRenderPass_SetPipeline(0).$, "SetPipeline"],
      [A3(__GRenderPass_SetBindGroup, 0, 0, 0).$, "SetBindGroup"],
      [A4(__GRenderPass_SetVertexBuffer, 0, 0, 0, 0).$, "SetVertexBuffer"],
      [A4(__GRenderPass_SetIndexBuffer, 0, 0, 0, 0).$, "SetIndexBuffer"],
      [__GRenderPass_SetViewport(0).$, "SetViewport"],
      [__GRenderPass_SetScissorRect(0).$, "SetScissorRect"],
      [__GRenderPass_SetBlendConstant(0).$, "SetBlendConstant"],
      [__GRenderPass_SetStencilReference(0).$, "SetStencilReference"],
      [__GRenderPass_Draw(0).$, "Draw"],
      [__GRenderPass_DrawIndexed(0).$, "DrawIndexed"],
      [A2(__GRenderPass_DrawIndirect, 0, 0).$, "DrawIndirect"],
      [A2(__GRenderPass_DrawIndexedIndirect, 0, 0).$, "DrawIndexedIndirect"],
      [__GRenderPass_ExecuteBundles(0).$, "ExecuteBundles"],
      [A2(__GRenderPass_OcclusionQuery, 0, 0).$, "OcclusionQuery"],
      [__GRenderPass_Batch(0).$, "Batch"],
      [A2(__GRenderPass_DebugGroup, 0, 0).$, "DebugGroup"],
      [__GRenderPass_DebugMarker(0).$, "DebugMarker"]
    ]),
    computePassCommand: _WebGPU_table([
      [__GComputePass_SetPipeline(0).$, "SetPipeline"],
      [A3(__GComputePass_SetBindGroup, 0, 0, 0).$, "SetBindGroup"],
      [__GComputePass_Dispatch(0).$, "Dispatch"],
      [A2(__GComputePass_DispatchIndirect, 0, 0).$, "DispatchIndirect"],
      [__GComputePass_Batch(0).$, "Batch"],
      [A2(__GComputePass_DebugGroup, 0, 0).$, "DebugGroup"],
      [__GComputePass_DebugMarker(0).$, "DebugMarker"]
    ]),
    renderBundleCommand: _WebGPU_table([
      [__GRenderBundle_SetPipeline(0).$, "SetPipeline"],
      [A3(__GRenderBundle_SetBindGroup, 0, 0, 0).$, "SetBindGroup"],
      [A4(__GRenderBundle_SetVertexBuffer, 0, 0, 0, 0).$, "SetVertexBuffer"],
      [A4(__GRenderBundle_SetIndexBuffer, 0, 0, 0, 0).$, "SetIndexBuffer"],
      [__GRenderBundle_Draw(0).$, "Draw"],
      [__GRenderBundle_DrawIndexed(0).$, "DrawIndexed"],
      [A2(__GRenderBundle_DrawIndirect, 0, 0).$, "DrawIndirect"],
      [A2(__GRenderBundle_DrawIndexedIndirect, 0, 0).$, "DrawIndexedIndirect"],
      [__GRenderBundle_Batch(0).$, "Batch"],
      [A2(__GRenderBundle_DebugGroup, 0, 0).$, "DebugGroup"],
      [__GRenderBundle_DebugMarker(0).$, "DebugMarker"]
    ]),
    command: _WebGPU_table([
      [A2(__GCommand_RenderPass, 0, 0).$, "RenderPass"],
      [A2(__GCommand_ComputePass, 0, 0).$, "ComputePass"],
      [__GCommand_WriteBuffer(0).$, "WriteBuffer"],
      [__GCommand_WriteTexture(0).$, "WriteTexture"],
      [__GCommand_CopyImageToTexture(0).$, "CopyImageToTexture"],
      [__GCommand_CopyBufferToBuffer(0).$, "CopyBufferToBuffer"],
      [__GCommand_CopyBufferToTexture(0).$, "CopyBufferToTexture"],
      [__GCommand_CopyTextureToBuffer(0).$, "CopyTextureToBuffer"],
      [__GCommand_CopyTextureToTexture(0).$, "CopyTextureToTexture"],
      [__GCommand_ClearBuffer(0).$, "ClearBuffer"],
      [__GCommand_ResolveQuerySet(0).$, "ResolveQuerySet"],
      [__GCommand_GenerateMipmaps(0).$, "GenerateMipmaps"],
      [__GCommand_Blit(0).$, "Blit"],
      [__GCommand_Batch(0).$, "Batch"],
      [A2(__GCommand_DebugGroup, 0, 0).$, "DebugGroup"]
    ]),
    flip: _WebGPU_table([
      [_WebGPU_tagOf(__GCommand_NoFlip), "NoFlip"],
      [_WebGPU_tagOf(__GCommand_FlipHorizontal), "FlipHorizontal"],
      [_WebGPU_tagOf(__GCommand_FlipVertical), "FlipVertical"],
      [_WebGPU_tagOf(__GCommand_FlipBoth), "FlipBoth"]
    ]),
    alphaMode: _WebGPU_table([
      [_WebGPU_tagOf(__GCanvas_Opaque), "opaque"],
      [_WebGPU_tagOf(__GCanvas_Premultiplied), "premultiplied"]
    ]),
    colorSpace: _WebGPU_table([
      [_WebGPU_tagOf(__GCanvas_Srgb), "srgb"],
      [_WebGPU_tagOf(__GCanvas_DisplayP3), "display-p3"]
    ]),
    toneMapping: _WebGPU_table([
      [_WebGPU_tagOf(__GCanvas_Standard), "standard"],
      [_WebGPU_tagOf(__GCanvas_Extended), "extended"]
    ])
  };
}
