/*

import Elm.Kernel.List exposing (toArray)

*/

// WebGPU.Layout: writes Elm records into an ArrayBuffer, laid out the way
// WebGPU.Layout worked out (it hands over the field kinds, accessors, byte
// offsets and the stride). Elm's Bytes is a DataView. Every offset is a
// multiple of 4 bytes, so the values are written through 32 bit typed arrays
// (little endian on every platform WebGPU runs on).

var _WebGPULayout_coerce = function (x) {
  return x;
};

// The layout as arrays, made the first time it's written and kept on the
// layout record (non-enumerable, so Elm's == and Debug.toString don't see it).
function _WebGPULayout_plan(layout) {
  var plan = layout.elmWebGPULayoutPlan;
  if (plan) {
    return plan;
  }
  var offsets = __List_toArray(layout.__$offsets);
  for (var i = 0; i < offsets.length; i++) {
    offsets[i] = offsets[i] >> 2;
  }
  plan = {
    codes: __List_toArray(layout.__$codes),
    getters: __List_toArray(layout.__$getters),
    offsets: offsets,
    stride: layout.__$stride
  };
  Object.defineProperty(layout, "elmWebGPULayoutPlan", { value: plan, enumerable: false });
  return plan;
}

var _WebGPULayout_write = F2(function (layout, list) {
  var plan = _WebGPULayout_plan(layout);
  var count = 0;
  for (var l = list; l.b; l = l.b) {
    count++;
  }
  var buffer = new ArrayBuffer(count * plan.stride);
  var f = new Float32Array(buffer);
  var s = new Int32Array(buffer);
  var u = new Uint32Array(buffer);
  var codes = plan.codes;
  var getters = plan.getters;
  var offsets = plan.offsets;
  var n = codes.length;
  var step = plan.stride >> 2;
  for (var base = 0; list.b; list = list.b, base += step) {
    var item = list.a;
    for (var k = 0; k < n; k++) {
      var v = getters[k](item);
      var o = base + offsets[k];
      switch (codes[k]) {
        case 0: // f32
          f[o] = v;
          break;
        case 1: // i32
          s[o] = v;
          break;
        case 2: // u32
          u[o] = v;
          break;
        case 3: // vec2f
          f[o] = v.__$x;
          f[o + 1] = v.__$y;
          break;
        case 4: // vec3f
          f[o] = v.__$x;
          f[o + 1] = v.__$y;
          f[o + 2] = v.__$z;
          break;
        case 5: // vec4f
          f[o] = v.__$x;
          f[o + 1] = v.__$y;
          f[o + 2] = v.__$z;
          f[o + 3] = v.__$w;
          break;
        case 6: // mat4x4f, column major
          f[o] = v.__$m11;
          f[o + 1] = v.__$m21;
          f[o + 2] = v.__$m31;
          f[o + 3] = v.__$m41;
          f[o + 4] = v.__$m12;
          f[o + 5] = v.__$m22;
          f[o + 6] = v.__$m32;
          f[o + 7] = v.__$m42;
          f[o + 8] = v.__$m13;
          f[o + 9] = v.__$m23;
          f[o + 10] = v.__$m33;
          f[o + 11] = v.__$m43;
          f[o + 12] = v.__$m14;
          f[o + 13] = v.__$m24;
          f[o + 14] = v.__$m34;
          f[o + 15] = v.__$m44;
          break;
      }
    }
  }
  return new DataView(buffer);
});
