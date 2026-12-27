#!/usr/bin/env bash
set -euo pipefail

engine=$(cd -- "$(dirname -- "$0")" && pwd)
root=$(cd -- "$engine/../.." && pwd)

exports=(
  _aligned_alloc _free
  _csmHasMocConsistency _csmReviveMocInPlace _csmGetSizeofModel
  _csmInitializeModelInPlace _csmResetDrawableDynamicFlags _csmUpdateModel
  _csmGetParameterCount _csmGetParameterIds _csmGetParameterMinimumValues
  _csmGetParameterMaximumValues _csmGetParameterDefaultValues _csmGetParameterValues
  _csmGetDrawableCount _csmGetDrawableTextureIndices _csmGetDrawableVertexCounts
  _csmGetDrawableVertexPositions _csmGetDrawableVertexUvs _csmGetDrawableIndexCounts
  _csmGetDrawableIndices _csmGetDrawableOpacities _csmGetDrawableMaskCounts
  _csmGetDrawableMasks _csmGetDrawableConstantFlags _csmGetRenderOrders
  _csmGetDrawableMultiplyColors _csmGetDrawableScreenColors
)
export_list=$(IFS=,; echo "${exports[*]}")

# Embedding the WASM keeps the same module loadable from file:// and HTTP(S).
"${EMCC:-emcc}" "$root/Sources/PurismCore/Core.c" \
  -I"$root/Sources/PurismCore/include" -O3 --no-entry \
  -s "EXPORTED_FUNCTIONS=$export_list" -s MODULARIZE=1 -s EXPORT_ES6=1 \
  -s EXPORTED_RUNTIME_METHODS=HEAPU8 \
  -s SINGLE_FILE=1 -s ENVIRONMENT=web -s DYNAMIC_EXECUTION=0 -s FILESYSTEM=0 \
  -s ALLOW_MEMORY_GROWTH=1 -s MAXIMUM_MEMORY=536870912 -s ABORTING_MALLOC=0 \
  -o "$engine/core.js"
