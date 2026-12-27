import { startCamera } from './camera.js';
import { createAvatar } from './engine/renderer.js';
import { gestures, Motion } from './motion/index.js';

const studio = window.studio;
const ui = Object.fromEntries([...document.querySelectorAll('[id]:not(symbol)')].map((node) => [node.id, node]));
const ns = 'http://www.w3.org/2000/svg';
const modelDetails = {
  arch: 'Волосы и аксессуар',
  radium: 'Чёлка, руки, ноги и корпус',
  puer: 'Глаза, голова и корпус',
};
const guideUrl = 'https://docs.live2d.com/en/cubism-editor-manual/export-moc3-motion3-files/';

const face = 'M21 12a9 9 0 1 1-18 0 9 9 0 0 1 18 0ZM9 10h.01m6 0h.01';
const eye = 'M2 12s4-6 10-6 10 6 10 6-4 6-10 6-10-6-10-6Zm13 0a3 3 0 1 1-6 0 3 3 0 0 1 6 0Z';
const gesturePaths = {
  nod: 'M12 3v18m-4-4 4 4 4-4M8 7l4-4 4 4',
  shake: 'M3 12h18m-4-4 4 4-4 4M7 8l-4 4 4 4',
  wink: eye,
  smile: face + 'M8 13c1 4 7 4 8 0',
  surprise: 'M12 2c1 6 3 8 9 9-6 1-8 3-9 9-1-6-3-8-9-9 6-1 8-3 9-9Zm7 14v5m-2.5-2.5h5',
  dance: 'M10 4a2 2 0 1 0 4 0 2 2 0 0 0-4 0ZM5 8l5 2 4-1 5-4m-9 5-1 5 5 1 3 5m-8-6-2 5H3',
  sway: 'M2 8c3 0 3-3 6-3s3 3 6 3 3-3 6-3m-18 9c3 0 3-3 6-3s3 3 6 3 3-3 6-3M2 20c3 0 3-3 6-3s3 3 6 3 3-3 6-3',
  stretch: 'M10 5a2 2 0 1 0 4 0 2 2 0 0 0-4 0ZM2 9l7 2h6l7-2m-10 2v5m0 0-6 5m6-5 6 5',
  cheer: 'M12 2v3M5 5l2 2m12-2-2 2M8 11l4 4m-2-6 5 5m-5 7-6-6a1.5 1.5 0 0 1 2-2l3 2-4-5c-1-2 1-3 2-2l7 7-1-4c0-2 2-2 3 0l1 3 2 2a4 4 0 0 1 0 5 6 6 0 0 1-9 0Z',
  shy: face + 'M7 13h2m6 0h2m-7 3h4',
  bounce: 'M4 20h16l-3-5-4-10h-2L7 15l-3 5Zm8-4 6-12',
  scan: 'M7 5h3l1 7m6-7h-3l-1 7M7 5l-4 9m14-9 4 9m-10 1h2M3 16a4 4 0 1 0 8 0 4 4 0 0 0-8 0Zm10 0a4 4 0 1 0 8 0 4 4 0 0 0-8 0Z',
  peek: eye + 'M3 5v2m0 10v2m18-14v2m0 10v2',
  listen: 'M5 10a7 7 0 0 1 14 0c0 3-2 4-4 5-3 1-1 6-5 6-2 0-3-1-3-3m2-8a3 3 0 1 1 5 2c-2 1-3 2-3 4',
  ponder: face + 'M13 16h3',
  doubleTake: 'M8 6 3 11l5 5m-5-5h11a6 6 0 0 1 6 6v3',
  bow: 'M12 3v12m-4-4 4 4 4-4M5 20h14',
  laugh: face + 'M8 13h8c0 5-8 5-8 0Z',
  yawn: face + 'M15 15a3 2.5 0 1 1-6 0 3 2.5 0 0 1 6 0Z',
  doze: 'M4 13h7l-7 7h7m3-15h6l-6 6h6',
  sigh: 'M3 8h12a2.5 2.5 0 1 0-2.5-2.5M3 12h15a2.5 2.5 0 1 1-2.5 2.5M4 16h6a2.5 2.5 0 1 1-2.5 2.5',
  frown: face + 'M8 16c2-3 6-3 8 0M7 8l3 1m7-1-3 1',
  scoff: face + 'M9 15c2 2 5 1 6-1',
};
const gestureNames = new Map(gestures.map(({ id, name }) => [id, name]));

const clamp = (value, min, max) => Math.min(max, Math.max(min, value));
const percent = (value) => `${Math.round(value * 100)}%`;
const message = (error) => String(error?.message ?? error).replace(/^Error invoking remote method '[^']+': (Error: )?/, '');

function readPreferences() {
  let stored = {};
  try { stored = JSON.parse(localStorage.getItem('studio')) ?? {}; } catch {}
  return {
    zoom: Number.isFinite(stored.zoom) ? clamp(stored.zoom, .7, 3) : 1,
    idle: stored.idle !== false,
    follow: stored.follow !== false,
    height: Number.isFinite(stored.height) ? clamp(stored.height, 180, 840) : 440,
    fps: [24, 30, 60].includes(stored.fps) ? stored.fps : 30,
    clickThrough: stored.clickThrough === true,
    physics: new Map(Object.entries(stored.physics ?? {})),
  };
}

const preferences = readPreferences();

function savePreferences() {
  localStorage.setItem('studio', JSON.stringify({ ...preferences, physics: Object.fromEntries(preferences.physics) }));
}

let scene = null;
let loading = false;
let running = false;
let timer = null;
let previousTime = 0;
let desktop = false;
let desktopTask = Promise.resolve();
let action = null;
let expression = null;
let overrides = Object.create(null);
let values = {};
let pointer = null;
let cameraRequested = false;
let cameraStartup = null;
let stopCamera = null;
let trackedFace = null;
let library = [];
const downloads = new Map();
const downloadErrors = new Map();
let currentGroup = gestures[0]?.group;
let parameterRows = [];

function icon(name, path) {
  const svg = document.createElementNS(ns, 'svg');
  svg.setAttribute('aria-hidden', 'true');
  if (path) {
    svg.setAttribute('viewBox', '0 0 24 24');
    const line = document.createElementNS(ns, 'path');
    line.setAttribute('d', path);
    svg.append(line);
  } else {
    const use = document.createElementNS(ns, 'use');
    use.setAttribute('href', `#i-${name}`);
    svg.append(use);
  }
  return svg;
}

function labeled(tag, label, className) {
  const node = document.createElement(tag);
  node.textContent = label;
  if (className) node.className = className;
  return node;
}

function button(label, className) {
  const node = labeled('button', label, className);
  node.type = 'button';
  return node;
}

function setNotice(node, text) {
  node.textContent = text;
  node.hidden = !text;
}

function showError(error) {
  setNotice(ui['studio-error'], error ? message(error) : '');
}

function runAction(operation) {
  try {
    const result = operation();
    if (result instanceof Promise) result.catch(showError);
  } catch (error) {
    showError(error);
  }
}

function updateRange(input, value) {
  input.value = value;
  const min = Number(input.min);
  const fraction = (Number(input.value) - min) / (Number(input.max) - min);
  input.style.setProperty('--level', percent(fraction));
}

function syncControls() {
  ui.run.disabled = !scene;
  ui.desktop.disabled = !scene;
  ui.camera.disabled = !scene;
  ui['show-parameters'].disabled = !scene;
  ui['menu-reload'].disabled = !scene;
  ui['run-label'].textContent = running ? 'Стоп' : 'Запустить';
  ui['run-icon'].setAttribute('href', running ? '#i-stop' : '#i-play');
  ui['desktop-label'].textContent = desktop ? 'Скрыть' : 'На экран';
  ui.desktop.setAttribute('aria-pressed', desktop);
  ui['overlay-settings'].hidden = !desktop;
  ui['overlay-hint'].textContent = preferences.clickThrough
    ? 'Отключите пропуск кликов, чтобы переместить персонажа.'
    : 'Перетаскивайте персонажа мышью.';
  ui['scene-status'].dataset.state = running ? 'running' : scene ? 'stopped' : loading ? 'loading' : 'error';
  ui['status-label'].textContent = running ? action ?? 'Запущено' : scene ? 'Остановлено' : loading ? 'Загрузка' : 'Ошибка';
}

function syncActive() {
  const active = scene?.motion.active;
  const next = gestureNames.get(active) ?? active ?? null;
  if (action === next) return;
  action = next;
  for (const tile of ui.gestures.children) tile.setAttribute('aria-pressed', tile.dataset.gesture === active);
  syncControls();
}

function physicsKey() {
  return scene.data.key ?? (scene.data.id === 'custom' ? scene.data.name : scene.data.id);
}

function physicsStrength() {
  if (!scene) return 1;
  const value = preferences.physics.get(physicsKey());
  return Number.isFinite(value) ? clamp(value, 0, 2) : 1;
}

function syncParameterRows() {
  if (!ui.parameters.open) return;
  for (const { id, input, row, output, initial } of parameterRows) {
    const fixed = Object.hasOwn(overrides, id);
    const value = values[id] ?? initial;
    row.dataset.fixed = fixed;
    updateRange(input, value);
    output.value = value.toFixed(2);
  }
}

function resizeCanvas(canvas) {
  const ratio = Math.min(2, window.devicePixelRatio || 1);
  const width = Math.max(1, Math.round(ui.preview.clientWidth * ratio));
  const height = Math.max(1, Math.round(ui.preview.clientHeight * ratio));
  if (canvas.width === width && canvas.height === height) return;
  canvas.width = width;
  canvas.height = height;
}

function paint(dt = 0) {
  if (!scene) return;
  values = scene.motion.frame(dt, {
    running,
    idle: preferences.idle,
    pointer: preferences.follow ? pointer : null,
    physics: physicsStrength(),
    overrides,
    face: trackedFace,
  });
  resizeCanvas(scene.canvas);
  scene.model.draw(values, preferences.zoom);
  if (desktop) studio.frame(values);
  syncActive();
  syncParameterRows();
}

function rearmTimer() {
  clearInterval(timer);
  timer = null;
  if (!running) return;
  previousTime = performance.now();
  timer = setInterval(() => {
    const now = performance.now();
    const delta = Math.min(.1, (now - previousTime) / 1000);
    previousTime = now;
    runAction(() => paint(delta));
  }, 1000 / preferences.fps);
}

function start() {
  requireScene();
  if (running) return;
  running = true;
  rearmTimer();
  syncControls();
  paint();
}

function reset() {
  if (!scene) return;
  scene.motion.reset();
  overrides = Object.create(null);
  expression = null;
  ui.expression.value = '';
  ui.clip.value = '';
  paint();
}

async function stop() {
  running = false;
  rearmTimer();
  setCamera(false);
  await setDesktop(false);
  reset();
  syncControls();
}

function playGesture(id) {
  requireScene();
  if (!scene.motion.trigger(id)) throw new Error('Действие не найдено. Проверьте list.');
  start();
  syncActive();
}

function playClip(name) {
  requireScene();
  if (!scene.motion.playClip(name)) throw new Error('Клип не найден. Проверьте list.');
  start();
  syncActive();
}

function setExpression(name) {
  requireScene();
  if (!scene.motion.setExpression(name)) throw new Error('Выражение не найдено. Проверьте list.');
  expression = name;
  ui.expression.value = name ?? '';
  paint();
}

function setParameters(next) {
  requireScene();
  if (!next || typeof next !== 'object' || Array.isArray(next)) throw new Error('Укажите параметры в объекте JSON.');
  for (const [id, value] of Object.entries(next)) {
    const bounds = scene.parameters.get(id);
    if (!bounds || !Number.isFinite(value) || value < bounds.min || value > bounds.max) {
      throw new Error(`Неизвестный параметр или значение вне диапазона — ${id}`);
    }
  }
  for (const [id, value] of Object.entries(next)) overrides[id] = value;
  start();
  paint();
}

function setPhysics(strength) {
  requireScene();
  if (!scene.motion.physicsGroups) throw new Error('У модели нет физики.');
  preferences.physics.set(physicsKey(), strength);
  savePreferences();
  updateRange(ui.physics, strength);
  ui['physics-value'].textContent = percent(strength);
  if (!running) paint();
}

function syncZoom(value) {
  preferences.zoom = clamp(value, .7, 3);
  updateRange(ui.zoom, preferences.zoom);
  ui['zoom-value'].textContent = percent(preferences.zoom);
}

function setZoom(value) {
  syncZoom(value);
  savePreferences();
  if (!running) paint();
}

function overlayOptions(visible) {
  return { visible, height: preferences.height, clickThrough: preferences.clickThrough, aspect: scene?.model.aspect ?? 1 };
}

function updateDesktop(visible) {
  const task = desktopTask.then(() => studio.overlay(overlayOptions(visible)));
  desktopTask = task.catch(() => {});
  return task;
}

async function setDesktop(visible) {
  if (visible) start();
  if (!desktop && !visible) return;
  desktop = visible;
  syncControls();
  try {
    await updateDesktop(visible);
  } catch (error) {
    desktop = false;
    syncControls();
    throw error;
  }
  if (visible && desktop) paint();
}

function cameraStatus(status) {
  setNotice(ui['camera-status'], status);
}

function setCamera(on) {
  cameraRequested = on;
  ui.camera.checked = on;
  if (!on) {
    stopCamera?.();
    stopCamera = null;
    trackedFace = null;
    cameraStatus('');
    return;
  }
  if (cameraStartup || stopCamera) return;
  start();
  cameraStatus('Подключение камеры…');
  cameraStartup = startCamera(
    (faceValues) => { if (cameraRequested) trackedFace = faceValues; },
    (status, ended) => {
      if (!cameraRequested) return;
      if (ended) setCamera(false);
      cameraStatus(status);
    },
  ).then((stopTracking) => {
    if (cameraRequested) stopCamera = stopTracking;
    else stopTracking();
  }).catch((error) => {
    if (cameraRequested) {
      setCamera(false);
      cameraStatus(message(error));
    }
  }).finally(() => { cameraStartup = null; });
}

function renderGestures() {
  for (const tab of ui['gesture-groups'].children) tab.setAttribute('aria-pressed', tab.dataset.group === currentGroup);
  const tiles = gestures.filter(({ group }) => group === currentGroup).map(({ id, name }) => {
    const tile = button('', 'gesture');
    tile.dataset.gesture = id;
    tile.setAttribute('aria-pressed', scene?.motion.active === id);
    tile.disabled = !scene;
    tile.append(icon('wave', gesturePaths[id]), labeled('span', name));
    tile.addEventListener('click', () => runAction(() => playGesture(id)));
    return tile;
  });
  ui.gestures.replaceChildren(...tiles);
}

function renderParameters() {
  parameterRows = [...scene.parameters.values()].filter(({ min, max }) => min < max).map(({ id, min, max, default: initial }) => {
    const row = labeled('label', '', 'parameter-row');
    const caption = labeled('span', id);
    caption.title = id;
    const input = document.createElement('input');
    input.type = 'range';
    input.min = min;
    input.max = max;
    input.step = 'any';
    input.setAttribute('aria-label', id);
    const output = labeled('output', '', 'numeric');
    input.addEventListener('input', () => runAction(() => setParameters({ [id]: Number(input.value) })));
    row.append(caption, input, output);
    return { id, input, row, output, initial };
  });
  ui['parameter-list'].replaceChildren(...parameterRows.map(({ row }) => row));
  syncParameterRows();
}

function renderSelect(select, names, placeholder, suffix = '') {
  select.replaceChildren(new Option(placeholder, ''), ...names.map((name) => new Option(suffix && name.endsWith(suffix) ? name.slice(0, -suffix.length) : name, name)));
}

function renderModel() {
  const { data, parameters, motion } = scene;
  ui['model-name'].textContent = data.name;
  ui['model-meta'].textContent = `Live2D   ·   Параметры  ${parameters.size}`;
  renderSelect(ui.expression, motion.expressionNames, 'По умолчанию', '.exp3.json');
  renderSelect(ui.clip, motion.clipNames, 'Клипы модели');
  ui['expressions-row'].hidden = !motion.expressionNames.length;
  ui.clip.hidden = !motion.clipNames.length;

  const physics = physicsStrength();
  ui['physics-row'].hidden = !motion.physicsGroups;
  updateRange(ui.physics, physics);
  ui['physics-value'].textContent = percent(physics);
  const details = modelDetails[data.id] ?? `Групп физики: ${motion.physicsGroups}`;
  ui['physics-description'].textContent = motion.physicsGroups
    ? `${details}  ·  0% выключает физику`
    : 'В модели нет настроенной физики';
  const warnings = [...(data.warnings ?? []), ...motion.warnings];
  setNotice(ui['model-warnings'], warnings.length ? `Пропущены файлы: ${warnings.join(', ')}` : '');

  action = null;
  renderGestures();
  renderParameters();
  syncControls();
}

function requireScene() {
  if (!scene) throw new Error('Сначала откройте модель.');
}

async function replaceModel(data) {
  const canvas = document.createElement('canvas');
  canvas.setAttribute('aria-label', data.name);
  resizeCanvas(canvas);
  const model = await createAvatar(canvas, data.moc, data.textures);
  let next;
  try {
    const motion = new Motion(model.parameters, data);
    const parameters = new Map(model.parameters.map((limits) => [limits.id, limits]));
    next = { canvas, model, motion, parameters, data: { id: data.id, name: data.name, key: data.key, warnings: data.warnings } };
    model.draw({}, preferences.zoom);
    await studio.selected(data.id);
  } catch (error) {
    model.dispose();
    throw error;
  }
  const old = scene;
  scene = next;
  overrides = Object.create(null);
  expression = null;
  ui.preview.replaceChildren(canvas);
  old?.model.dispose();
  ui['stage-message'].hidden = true;
  renderModel();
  if (desktop) await updateDesktop(true);
  paint();
  document.body.dataset.ready = data.id;
}

async function selectModel(code) {
  if (loading) throw new Error('Подождите, загружается модель.');
  loading = true;
  showError('');
  syncControls();
  try {
    const data = await (code === 'choose' ? studio.choose() : studio.load(code));
    if (data) await replaceModel(data);
    return Boolean(data);
  } finally {
    loading = false;
    syncControls();
  }
}

function modelCard(entry) {
  const card = labeled('article', '', 'gallery-card');
  card.dataset.model = entry.id;
  card.title = entry.url ? `${entry.source}\nЗагрузка с GitHub Releases\n${entry.url}` : entry.source;
  const selection = button('', 'card-select');
  const selected = scene?.data.id === entry.id;
  card.dataset.selected = selected;
  selection.disabled = !entry.installed;
  selection.setAttribute('aria-pressed', selected);
  const preview = labeled('div', '', 'card-preview');
  if (entry.preview) {
    const img = document.createElement('img');
    img.src = entry.preview;
    img.alt = '';
    preview.append(img);
  } else {
    preview.append(icon('download'));
  }
  const info = labeled('div', '', 'card-info');
  info.append(labeled('strong', entry.name), labeled('span', modelDetails[entry.id] ?? ''));
  selection.append(preview, info);
  card.append(selection);
  if (selected) {
    const check = labeled('span', '', 'card-check');
    check.append(icon('check'));
    selection.append(check);
  }
  selection.addEventListener('click', () => {
    ui.gallery.close();
    if (!selected) runAction(() => selectModel(entry.id));
  });
  if (!entry.installed && entry.url) {
    const shortcut = button('', 'card-download');
    const label = labeled('span', '', 'card-download-label');
    const size = Math.round(entry.bytes / 1e6);
    shortcut.dataset.download = entry.id;
    shortcut.dataset.caption = `Скачать · ${size} МБ`;
    shortcut.title = card.title;
    shortcut.setAttribute('aria-label', `Скачать ${entry.name} · ${size} МБ`);
    label.setAttribute('aria-live', 'polite');
    shortcut.append(icon('download'), label);
    shortcut.addEventListener('click', () => void download(entry.id));
    card.append(shortcut);
  }
  return card;
}

function renderLibrary() {
  ui['gallery-cards'].replaceChildren(...library.map(modelCard));
  renderDownload();
}

function renderDownload() {
  for (const shortcut of ui['gallery-cards'].querySelectorAll('[data-download]')) {
    const progress = downloads.get(shortcut.dataset.download);
    shortcut.disabled = progress != null;
    shortcut.dataset.downloading = shortcut.disabled;
    shortcut.querySelector('.card-download-label').textContent =
      shortcut.disabled ? `Скачивание… ${progress}%` : shortcut.dataset.caption;
  }
  setNotice(ui['download-description'], [...downloadErrors.values()].join(' '));
  ui['download-description'].dataset.error = downloadErrors.size > 0;
}

async function openGallery() {
  renderLibrary();
  if (!ui.gallery.open) ui.gallery.showModal();
  try {
    library = await studio.library();
    renderLibrary();
  } catch (error) {
    setNotice(ui['download-description'], message(error));
  }
}

async function download(id) {
  if (downloads.has(id)) return;
  downloads.set(id, 0);
  downloadErrors.delete(id);
  renderDownload();
  try {
    await studio.download(id);
    library = await studio.library();
  } catch (error) {
    const model = library.find(item => item.id === id);
    downloadErrors.set(id, model.name + ' — ' + message(error));
  } finally {
    downloads.delete(id);
    renderLibrary();
  }
}

async function command(args) {
  const [name, argument] = args;
  const size = args.length;
  switch (name) {
    case 'status':
      if (size === 1) {
        requireScene();
        return {
          ok: true, model: scene.data.name, running, overlay: desktop, camera: cameraRequested,
          action: action ?? '', expression: expression ?? '', fps: preferences.fps, zoom: preferences.zoom,
          physics: Math.round(physicsStrength() * 100), physicsGroups: scene.motion.physicsGroups,
          ...(cameraRequested ? {} : { values }),
        };
      }
      break;
    case 'list':
      if (size === 1) {
        requireScene();
        return {
          ok: true,
          models: (await studio.library()).map(({ id, name, installed }) => ({ id, name, installed })),
          gestures: [...gestureNames.keys()],
          expressions: scene.motion.expressionNames,
          motions: scene.motion.clipNames,
          parameters: Object.fromEntries([...scene.parameters].map(([id, { min, max }]) => [id, [min, max]])),
        };
      }
      break;
    case 'model':
      if (size === 2 && Object.hasOwn(modelDetails, argument)) {
        if (scene?.data.id !== argument) await selectModel(argument);
        return { ok: true, model: scene.data.name };
      }
      break;
    case 'physics':
      if (size === 2) {
        const strength = Number(argument);
        if (!argument.trim() || !Number.isInteger(strength) || strength < 0 || strength > 200) throw new Error('Укажите силу физики от 0 до 200 процентов.');
        setPhysics(strength / 100);
        return { ok: true, physics: strength };
      }
      break;
    case 'overlay':
      if (size === 2 && ['on', 'off'].includes(argument)) { await setDesktop(argument === 'on'); return { ok: true }; }
      break;
    case 'expression':
      if (size === 2) { setExpression(argument === 'off' ? null : argument); return { ok: true }; }
      break;
    case 'motion':
      if (size === 2) { playClip(argument); return { ok: true }; }
      break;
    case 'params':
      if (size === 2) { setParameters(JSON.parse(argument)); return { ok: true }; }
      break;
    default:
      if (size === 1) {
        if (name === 'start') start();
        else if (name === 'stop') await stop();
        else if (name === 'reset') reset();
        else if (gestureNames.has(name)) playGesture(name);
        else break;
        return { ok: true };
      }
  }
  throw new Error('Неизвестная команда. Доступны status, list, start, stop, reset, model, physics, overlay, expression, motion, params и действия из list.');
}

function click(id, operation) {
  ui[id].addEventListener('click', () => runAction(operation));
}

function bindRange(id, onChange) {
  ui[id].addEventListener('input', (event) => runAction(() => onChange(Number(event.currentTarget.value))));
}

function bindSwitch(id, onChange) {
  ui[id].addEventListener('change', (event) => runAction(() => onChange(event.currentTarget.checked)));
}

ui['gesture-count'].textContent = gestures.length;
for (const group of new Set(gestures.map((entry) => entry.group))) {
  const tab = button(group);
  tab.dataset.group = group;
  tab.addEventListener('click', () => {
    currentGroup = group;
    renderGestures();
  });
  ui['gesture-groups'].append(tab);
}
renderGestures();
syncZoom(preferences.zoom);
ui.idle.checked = preferences.idle;
ui.follow.checked = preferences.follow;
ui['click-through'].checked = preferences.clickThrough;
updateRange(ui.height, preferences.height);
ui['height-value'].value = preferences.height;
for (const fps of ui.fps.children) {
  const value = Number(fps.dataset.fps);
  fps.setAttribute('aria-pressed', value === preferences.fps);
  fps.addEventListener('click', () => {
    preferences.fps = value;
    savePreferences();
    for (const option of ui.fps.children) option.setAttribute('aria-pressed', option === fps);
    rearmTimer();
  });
}

click('open-gallery', openGallery);
click('help', () => ui.guide.showModal());
click('show-parameters', () => { ui.parameters.showModal(); syncParameterRows(); });
click('reset', reset);
click('reset-parameters', reset);
click('run', () => running ? stop() : start());
click('desktop', () => setDesktop(!desktop));
click('zoom-out', () => setZoom(preferences.zoom - .1));
click('zoom-in', () => setZoom(preferences.zoom + .1));
click('zoom-value', () => setZoom(1));
click('physics-value', () => setPhysics(1));
click('open-file', () => selectModel('choose'));
click('gallery-file', () => { ui.gallery.close(); return selectModel('choose'); });
click('menu-file', () => { ui['model-menu'].open = false; return selectModel('choose'); });
click('menu-arch', () => { ui['model-menu'].open = false; return selectModel('arch'); });
click('menu-reload', () => { ui['model-menu'].open = false; return selectModel(scene.data.id); });

bindRange('zoom', setZoom);
bindRange('physics', setPhysics);
bindRange('height', (value) => {
  preferences.height = value;
  savePreferences();
  updateRange(ui.height, value);
  ui['height-value'].value = value;
  return updateDesktop(desktop);
});

bindSwitch('idle', (value) => { preferences.idle = value; savePreferences(); });
bindSwitch('follow', (value) => { preferences.follow = value; savePreferences(); });
bindSwitch('camera', setCamera);
bindSwitch('click-through', (value) => {
  preferences.clickThrough = value;
  savePreferences();
  syncControls();
  return updateDesktop(desktop);
});

ui.expression.addEventListener('change', () => runAction(() => setExpression(ui.expression.value || null)));
ui.clip.addEventListener('change', () => {
  const name = ui.clip.value;
  ui.clip.value = '';
  if (name) runAction(() => playClip(name));
});

if (studio.external) {
  ui['guide-link'].hidden = false;
  click('guide-link', () => studio.external(guideUrl));
}

document.addEventListener('click', (event) => {
  if (!ui['model-menu'].contains(event.target)) ui['model-menu'].open = false;
});

document.addEventListener('keydown', (event) => {
  if (event.key === 'Escape') ui['model-menu'].open = false;
  if (event.key.toLowerCase() !== 'o' || !(event.metaKey || event.ctrlKey) || event.repeat) return;
  event.preventDefault();
  for (const dialog of document.querySelectorAll('dialog[open]')) dialog.close();
  runAction(() => selectModel('choose'));
});

new ResizeObserver(() => runAction(() => paint())).observe(ui.preview);
studio.onProgress(({ id, percent }) => {
  if (!downloads.has(id)) return;
  downloads.set(id, percent);
  renderDownload();
});
studio.onPointer((next) => {
  pointer = Number.isFinite(next?.x) && Number.isFinite(next?.y)
    ? { x: clamp(next.x, -1, 1), y: clamp(next.y, -1, 1) }
    : null;
});
studio.onCommand(command);

async function initialize() {
  try {
    await selectModel('last');
  } catch (error) {
    try {
      await selectModel('arch');
      showError(`Открыта Arch-chan. ${message(error)}`);
    } catch (fallbackError) {
      showError(fallbackError);
      setNotice(ui['stage-message'], 'Не удалось открыть модель. Выберите персонажа или откройте файл.');
      return;
    }
  }
  start();
  if (location.search === '?test=1') {
    const { makeDetector } = await import('./camera.js');
    const detector = await makeDetector();
    detector.close();
    console.log('MediaPipe ready');
  }
  studio.ready();
}

void initialize();
