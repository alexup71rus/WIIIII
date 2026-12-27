import createCore from './core.js';

const MAX_MOC_BYTES = 128 * 1024 * 1024;
const MAX_MODEL_BYTES = 256 * 1024 * 1024;
const MAX_ATLAS_SIZE = 8192;

const vertexSource = `#version 300 es
layout(location = 0) in vec2 position;
layout(location = 1) in vec2 uv;
uniform vec4 transform;
out vec2 atlasUV;
void main() {
    gl_Position = vec4((position - transform.xy) * transform.zw, 0.0, 1.0);
    atlasUV = vec2(uv.x, 1.0 - uv.y);
}`;

const fragmentSource = `#version 300 es
precision highp float;
in vec2 atlasUV;
uniform sampler2D atlas;
uniform sampler2D clippingMask;
uniform vec4 multiplyColor;
uniform vec4 screenColor;
uniform float opacity;
uniform int maskMode;
uniform bool coveragePass;
out vec4 outputColor;
void main() {
    vec4 color = texture(atlas, atlasUV);
    if (coveragePass) {
        outputColor = vec4(color.a);
        return;
    }
    color.rgb *= multiplyColor.rgb;
    color.rgb += (color.a - color.rgb) * screenColor.rgb;
    if (maskMode != 0) {
        float coverage = texelFetch(clippingMask, ivec2(gl_FragCoord.xy), 0).r;
        color *= maskMode > 0 ? coverage : 1.0 - coverage;
    }
    outputColor = color * opacity;
}`;

function loadRig(core, moc, textureCount, onDispose) {
    const mocBytes = moc.byteLength;
    const mocMemory = core._aligned_alloc(64, Math.ceil(mocBytes / 64) * 64);
    if (!mocMemory) throw new Error('Недостаточно памяти для MOC3.');
    onDispose(() => core._free(mocMemory));
    core.HEAPU8.set(moc, mocMemory);
    if (!core._csmHasMocConsistency(mocMemory, mocBytes) ||
        !core._csmReviveMocInPlace(mocMemory, mocBytes)) {
        throw new Error('Не удалось прочитать MOC3. Проверьте версию и целостность файла.');
    }
    const size = core._csmGetSizeofModel(mocMemory);
    if (size <= 0 || size > MAX_MODEL_BYTES) throw new Error('Недопустимый размер модели.');
    const modelMemory = core._aligned_alloc(16, Math.ceil(size / 16) * 16);
    if (!modelMemory) throw new Error('Недостаточно памяти для модели.');
    onDispose(() => core._free(modelMemory));
    const model = core._csmInitializeModelInPlace(mocMemory, modelMemory, size);
    if (!model) throw new Error('Не удалось создать модель MOC3.');

    function view(Type, address, count) {
        if (count === 0) return new Type(0);
        const bytes = count * Type.BYTES_PER_ELEMENT;
        const memory = core.HEAPU8.buffer;
        if (count < 0 || address <= 0 || address + bytes > memory.byteLength ||
            address % Type.BYTES_PER_ELEMENT !== 0) {
            throw new Error('Неверные данные модели MOC3.');
        }
        return new Type(memory, address, count);
    }

    const parameterCount = core._csmGetParameterCount(model);
    const ids = view(Uint32Array, core._csmGetParameterIds(model), parameterCount);
    const minimum = view(Float32Array, core._csmGetParameterMinimumValues(model), parameterCount);
    const maximum = view(Float32Array, core._csmGetParameterMaximumValues(model), parameterCount);
    const defaults = view(Float32Array, core._csmGetParameterDefaultValues(model), parameterCount);
    const parameterValues = view(Float32Array, core._csmGetParameterValues(model), parameterCount);
    const decoder = new TextDecoder('utf-8', { fatal: true });
    const parameters = Array.from(ids, (address, index) => {
        const bytes = view(Uint8Array, address, 64);
        const end = bytes.indexOf(0);
        if (end < 0) throw new Error('Имя параметра MOC3 слишком длинное.');
        const id = decoder.decode(bytes.subarray(0, end));
        const min = minimum[index], max = maximum[index], value = defaults[index];
        if (!Number.isFinite(min) || !Number.isFinite(max) || !Number.isFinite(value) || min > max) {
            throw new Error(`У параметра ${id} неверные границы.`);
        }
        return Object.freeze({ id, min, max, default: value });
    });
    Object.freeze(parameters);

    function update(values) {
        for (let i = 0; i < parameters.length; i++) {
            const parameter = parameters[i];
            const value = values?.[parameter.id];
            parameterValues[i] = Math.min(parameter.max, Math.max(parameter.min,
                Number.isFinite(value) ? value : parameter.default));
        }
        core._csmResetDrawableDynamicFlags(model);
        core._csmUpdateModel(model);
    }
    update();

    const count = core._csmGetDrawableCount(model);
    if (count <= 0) throw new Error('В модели нет доступных слоёв.');
    const textureIndices = view(Int32Array, core._csmGetDrawableTextureIndices(model), count);
    const vertexCounts = view(Int32Array, core._csmGetDrawableVertexCounts(model), count);
    const positionPointers = view(Uint32Array, core._csmGetDrawableVertexPositions(model), count);
    const uvPointers = view(Uint32Array, core._csmGetDrawableVertexUvs(model), count);
    const indexCounts = view(Int32Array, core._csmGetDrawableIndexCounts(model), count);
    const indexPointers = view(Uint32Array, core._csmGetDrawableIndices(model), count);
    const maskCounts = view(Int32Array, core._csmGetDrawableMaskCounts(model), count);
    const maskPointers = view(Uint32Array, core._csmGetDrawableMasks(model), count);
    const flags = view(Uint8Array, core._csmGetDrawableConstantFlags(model), count);
    const opacity = view(Float32Array, core._csmGetDrawableOpacities(model), count);
    const order = view(Int32Array, core._csmGetRenderOrders(model), count);
    const multiply = view(Float32Array, core._csmGetDrawableMultiplyColors(model), count * 4);
    const screen = view(Float32Array, core._csmGetDrawableScreenColors(model), count * 4);
    const meshes = [];
    let vertexCount = 0, indexCount = 0;
    let left = Infinity, bottom = Infinity, right = -Infinity, top = -Infinity;
    for (let i = 0; i < count; i++) {
        const texture = textureIndices[i], vertices = vertexCounts[i], elements = indexCounts[i];
        if (texture < 0 || texture >= textureCount || vertices <= 0 || elements <= 0) {
            throw new Error(`Не удалось загрузить геометрию слоя ${i + 1}.`);
        }
        const positions = view(Float32Array, positionPointers[i], vertices * 2);
        const uv = view(Float32Array, uvPointers[i], vertices * 2);
        const indices = view(Uint16Array, indexPointers[i], elements);
        if (indices.some(index => index >= vertices)) {
            throw new Error(`Неверный индекс вершины в слое ${i + 1}.`);
        }
        if (opacity[i] > 0) {
            for (let j = 0; j < positions.length; j += 2) {
                left = Math.min(left, positions[j]);
                right = Math.max(right, positions[j]);
                bottom = Math.min(bottom, positions[j + 1]);
                top = Math.max(top, positions[j + 1]);
            }
        }
        const masks = Array.from(view(Int32Array, maskPointers[i], maskCounts[i]))
            .filter(index => index >= 0 && index < count);
        meshes.push({ texture, positions, uv, indices, masks, maskKey: masks.join(','),
            blend: Math.min(2, flags[i] & 3), inverted: (flags[i] & 8) !== 0,
            vertexOffset: vertexCount * 2, indexOffset: indexCount });
        vertexCount += vertices;
        indexCount += elements;
    }
    const width = right - left, height = top - bottom;
    if (!(width > 0 && height > 0 && Number.isFinite(Math.max(width, height)))) {
        throw new Error('В начальной позе нет видимых слоёв.');
    }
    return { parameters, update, opacity, order, multiply, screen, meshes, vertexCount, indexCount,
        width, height, centerX: left + width / 2, centerY: bottom + height / 2 };
}

function program(gl, onDispose) {
    function compile(type, source) {
        const shader = gl.createShader(type);
        if (!shader) throw new Error('Не удалось создать шейдер WebGL.');
        onDispose(() => gl.deleteShader(shader));
        gl.shaderSource(shader, source);
        gl.compileShader(shader);
        if (!gl.getShaderParameter(shader, gl.COMPILE_STATUS)) {
            throw new Error(`Не удалось собрать шейдер WebGL. ${gl.getShaderInfoLog(shader)}`);
        }
        return shader;
    }
    const vertex = compile(gl.VERTEX_SHADER, vertexSource);
    const fragment = compile(gl.FRAGMENT_SHADER, fragmentSource);
    const result = gl.createProgram();
    if (!result) throw new Error('Не удалось создать программу WebGL.');
    onDispose(() => gl.deleteProgram(result));
    gl.attachShader(result, vertex);
    gl.attachShader(result, fragment);
    gl.linkProgram(result);
    if (!gl.getProgramParameter(result, gl.LINK_STATUS)) {
        throw new Error(`Не удалось собрать программу WebGL. ${gl.getProgramInfoLog(result)}`);
    }
    return result;
}

async function loadAtlas(gl, bytes, onDispose) {
    if (!(bytes instanceof Uint8Array) || bytes.byteLength < 24) {
        throw new Error('Ожидается текстура PNG.');
    }
    const header = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength);
    if (header.getUint32(0) !== 0x89504e47 || header.getUint32(4) !== 0x0d0a1a0a ||
        header.getUint32(8) !== 13 || header.getUint32(12) !== 0x49484452) {
        throw new Error('Ожидается текстура PNG.');
    }
    const width = header.getUint32(16), height = header.getUint32(20);
    const limit = Math.min(MAX_ATLAS_SIZE, gl.getParameter(gl.MAX_TEXTURE_SIZE));
    if (width < 1 || height < 1 || width > limit || height > limit) {
        throw new Error(`Размер текстуры ${width} × ${height} превышает возможности WebGL.`);
    }
    const bitmap = await createImageBitmap(new Blob([bytes], { type: 'image/png' }), {
        premultiplyAlpha: 'premultiply',
    });
    try {
        const texture = gl.createTexture();
        if (!texture) throw new Error('Недостаточно памяти для текстуры.');
        onDispose(() => gl.deleteTexture(texture));
        gl.activeTexture(gl.TEXTURE0);
        gl.bindTexture(gl.TEXTURE_2D, texture);
        gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR);
        gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.LINEAR);
        gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE);
        gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE);
        gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA8, gl.RGBA, gl.UNSIGNED_BYTE, bitmap);
        if (gl.getError() !== gl.NO_ERROR) throw new Error('Не удалось загрузить текстуру в WebGL.');
        return texture;
    } finally {
        bitmap.close();
    }
}

function createPainter(gl, rig, textures, onDispose) {
    const shaderProgram = program(gl, onDispose);
    const uniforms = Object.fromEntries([
        'transform', 'atlas', 'clippingMask', 'multiplyColor', 'screenColor',
        'opacity', 'maskMode', 'coveragePass',
    ].map(name => [name, gl.getUniformLocation(shaderProgram, name)]));

    const vao = gl.createVertexArray();
    if (!vao) throw new Error('Недостаточно памяти для геометрии WebGL.');
    onDispose(() => gl.deleteVertexArray(vao));
    gl.bindVertexArray(vao);
    function buffer(target, data, usage) {
        const result = gl.createBuffer();
        if (!result) throw new Error('Недостаточно памяти для геометрии WebGL.');
        onDispose(() => gl.deleteBuffer(result));
        gl.bindBuffer(target, result);
        gl.bufferData(target, data, usage);
        if (gl.getError() !== gl.NO_ERROR) throw new Error('Не удалось загрузить геометрию в WebGL.');
        return result;
    }
    const positions = new Float32Array(rig.vertexCount * 2);
    const uv = new Float32Array(positions.length);
    const indices = new Uint16Array(rig.indexCount);
    for (const mesh of rig.meshes) {
        uv.set(mesh.uv, mesh.vertexOffset);
        indices.set(mesh.indices, mesh.indexOffset);
    }
    const positionBuffer = buffer(gl.ARRAY_BUFFER, positions.byteLength, gl.DYNAMIC_DRAW);
    const uvBuffer = buffer(gl.ARRAY_BUFFER, uv, gl.STATIC_DRAW);
    buffer(gl.ELEMENT_ARRAY_BUFFER, indices, gl.STATIC_DRAW);
    gl.enableVertexAttribArray(0);
    gl.enableVertexAttribArray(1);
    gl.bindVertexArray(null);

    const layers = rig.meshes.map((_, index) => index);
    const hasMasks = rig.meshes.some(mesh => mesh.masks.length > 0);
    let maskTexture, maskFramebuffer;
    let maskWidth = 0, maskHeight = 0;
    if (hasMasks) {
        maskTexture = gl.createTexture();
        if (!maskTexture) throw new Error('Недостаточно памяти для маски WebGL.');
        onDispose(() => gl.deleteTexture(maskTexture));
        maskFramebuffer = gl.createFramebuffer();
        if (!maskFramebuffer) throw new Error('Не удалось создать маску WebGL.');
        onDispose(() => gl.deleteFramebuffer(maskFramebuffer));
        gl.activeTexture(gl.TEXTURE1);
        gl.bindTexture(gl.TEXTURE_2D, maskTexture);
        gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.NEAREST);
        gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.NEAREST);
    }

    function bindMaskSampler(texture) {
        gl.activeTexture(gl.TEXTURE1);
        gl.bindTexture(gl.TEXTURE_2D, texture);
        gl.activeTexture(gl.TEXTURE0);
    }
    function drawMesh(mesh) {
        gl.bindBuffer(gl.ARRAY_BUFFER, positionBuffer);
        gl.vertexAttribPointer(0, 2, gl.FLOAT, false, 0, mesh.vertexOffset * 4);
        gl.bindBuffer(gl.ARRAY_BUFFER, uvBuffer);
        gl.vertexAttribPointer(1, 2, gl.FLOAT, false, 0, mesh.vertexOffset * 4);
        gl.bindTexture(gl.TEXTURE_2D, textures[mesh.texture]);
        gl.drawElements(gl.TRIANGLES, mesh.indices.length, gl.UNSIGNED_SHORT, mesh.indexOffset * 2);
    }
    const normalBlend = [gl.ONE, gl.ONE_MINUS_SRC_ALPHA, gl.ONE, gl.ONE_MINUS_SRC_ALPHA];
    const additiveBlend = [gl.ONE, gl.ONE, gl.ZERO, gl.ONE];
    const multiplyBlend = [gl.DST_COLOR, gl.ONE_MINUS_SRC_ALPHA, gl.ZERO, gl.ONE];
    const blends = [normalBlend, additiveBlend, multiplyBlend];

    return function draw(values, zoom = 1) {
        const width = gl.drawingBufferWidth, height = gl.drawingBufferHeight;
        if (!width || !height || gl.isContextLost()) return;
        if (!Number.isFinite(zoom) || zoom <= 0) zoom = 1;
        rig.update(values);
        for (const mesh of rig.meshes) positions.set(mesh.positions, mesh.vertexOffset);
        gl.bindVertexArray(vao);
        gl.bindBuffer(gl.ARRAY_BUFFER, positionBuffer);
        gl.bufferSubData(gl.ARRAY_BUFFER, 0, positions);
        if (hasMasks && (maskWidth !== width || maskHeight !== height)) {
            gl.activeTexture(gl.TEXTURE1);
            gl.bindTexture(gl.TEXTURE_2D, maskTexture);
            gl.texImage2D(gl.TEXTURE_2D, 0, gl.R8, width, height, 0, gl.RED, gl.UNSIGNED_BYTE, null);
            gl.bindFramebuffer(gl.FRAMEBUFFER, maskFramebuffer);
            gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, maskTexture, 0);
            if (gl.checkFramebufferStatus(gl.FRAMEBUFFER) !== gl.FRAMEBUFFER_COMPLETE) {
                gl.bindFramebuffer(gl.FRAMEBUFFER, null);
                throw new Error('Недостаточно памяти для маски WebGL.');
            }
            maskWidth = width;
            maskHeight = height;
        }
        gl.bindFramebuffer(gl.FRAMEBUFFER, null);
        gl.clearColor(0, 0, 0, 0);
        gl.clear(gl.COLOR_BUFFER_BIT);
        gl.viewport(0, 0, width, height);
        gl.disable(gl.CULL_FACE);
        gl.enable(gl.BLEND);
        gl.useProgram(shaderProgram);
        gl.uniform1i(uniforms.atlas, 0);
        gl.uniform1i(uniforms.clippingMask, 1);
        gl.uniform1i(uniforms.coveragePass, 0);
        const fit = Math.min(width / rig.width, height / rig.height) * 0.93 * zoom;
        const centerY = rig.centerY + rig.height * 0.5 * Math.max(0, 1 - 1 / zoom);
        gl.uniform4f(uniforms.transform, rig.centerX, centerY, 2 * fit / width, 2 * fit / height);
        bindMaskSampler(maskTexture ?? textures[0]);

        let activeMask = '';
        let blendMode = -1;
        layers.sort((a, b) => rig.order[a] - rig.order[b] || a - b);
        for (const index of layers) {
            if (!(rig.opacity[index] > 0)) continue;
            const mesh = rig.meshes[index];
            if (mesh.maskKey && mesh.maskKey !== activeMask) {
                // Keep the attached texture out of both samplers during its render pass.
                bindMaskSampler(textures[0]);
                gl.bindFramebuffer(gl.FRAMEBUFFER, maskFramebuffer);
                gl.clear(gl.COLOR_BUFFER_BIT);
                gl.blendFuncSeparate(...normalBlend);
                gl.uniform1i(uniforms.coveragePass, 1);
                for (const mask of mesh.masks) drawMesh(rig.meshes[mask]);
                gl.bindFramebuffer(gl.FRAMEBUFFER, null);
                bindMaskSampler(maskTexture);
                gl.uniform1i(uniforms.coveragePass, 0);
                activeMask = mesh.maskKey;
                blendMode = 0;
            }
            if (mesh.blend !== blendMode) {
                gl.blendFuncSeparate(...blends[mesh.blend]);
                blendMode = mesh.blend;
            }
            gl.uniform4fv(uniforms.multiplyColor, rig.multiply, index * 4, 4);
            gl.uniform4fv(uniforms.screenColor, rig.screen, index * 4, 4);
            gl.uniform1f(uniforms.opacity, rig.opacity[index]);
            gl.uniform1i(uniforms.maskMode, mesh.masks.length === 0 ? 0 : mesh.inverted ? -1 : 1);
            drawMesh(mesh);
        }
        gl.bindVertexArray(null);
        gl.useProgram(null);
    };
}

export async function createAvatar(canvas, moc, textures) {
    if (!(moc instanceof Uint8Array) || moc.byteLength < 64 || moc.byteLength > MAX_MOC_BYTES) {
        throw new Error('Неверный размер MOC3.');
    }
    if (!Array.isArray(textures) || textures.length === 0) {
        throw new Error('В описании модели нет текстур.');
    }
    const gl = canvas.getContext('webgl2', {
        alpha: true, premultipliedAlpha: true, antialias: false, depth: false, stencil: false,
    });
    if (!gl) throw new Error('Для отрисовки требуется WebGL 2.');
    const cleanup = [];
    const onDispose = callback => cleanup.push(callback);
    let painter;
    function dispose() {
        painter = null;
        while (cleanup.length) cleanup.pop()();
    }
    try {
        const core = await createCore();
        const rig = loadRig(core, moc, textures.length, onDispose);
        const atlases = [];
        for (const bytes of textures) atlases.push(await loadAtlas(gl, bytes, onDispose));
        painter = createPainter(gl, rig, atlases, onDispose);
        return {
            parameters: rig.parameters,
            aspect: rig.width / rig.height,
            draw(values, zoom) { painter?.(values, zoom); },
            dispose,
        };
    } catch (error) {
        dispose();
        throw error;
    }
}
