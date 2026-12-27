import { MotionClip, ExpressionClip } from "./clips.js";
import { applyGesture, durations } from "./gestures.js";
import { clamp, eased } from "./math.js";
import { PuppetPhysics } from "./physics.js";

export { gestures } from "./gestures.js";

const blinkTimes = [2.4, 6.5, 6.77, 11.8, 15.1, 20.2, 24.3];
const idleLooks = [
  { start: 4.1, end: 5.3, x: -0.45, y: 0.18 },
  { start: 9.5, end: 11.4, x: 0.54, y: 0.12 },
  { start: 17.1, end: 18.5, x: -0.14, y: -0.46 },
  { start: 22, end: 23.45, x: 0.38, y: 0.31 },
];
const { sin, cos } = Math;

function applyIdle(time, freeLook, pose, rig) {
  const phase = time % 26.4;
  const blink = blinkTimes.find((at) => phase >= at - 0.066 && phase <= at + 0.13);
  if (blink !== undefined) {
    const lids = 1 - eased(phase, blink - 0.066, blink) * (1 - eased(phase, blink + 0.025, blink + 0.13));
    for (const id of ["ParamEyeLOpen", "ParamEyeROpen"]) {
      const limits = rig.get(id);
      if (limits) pose[id] = limits.min + (pose[id] - limits.min) * lids;
    }
  }

  const breathLimits = rig.get("ParamBreath");
  if (breathLimits) {
    const breath = (1 - cos(time * 1.56 + 0.31 * sin(time * 0.37))) / 2;
    pose.ParamBreath = breathLimits.min + (breathLimits.max - breathLimits.min) * breath;
  }

  const look = freeLook && idleLooks.find(({ start, end }) => phase >= start && phase <= end);
  let x = 0;
  let y = 0;
  if (look) {
    const weight = eased(phase, look.start, look.start + 0.16) * (1 - eased(phase, look.end - 0.27, look.end));
    x = look.x * weight;
    y = look.y * weight;
  }

  function offset(id, amount) {
    const limits = rig.get(id);
    if (limits) pose[id] = clamp(pose[id] + amount, limits.min, limits.max);
  }
  offset("ParamEyeBallX", x);
  offset("ParamEyeBallY", y);
  offset("ParamAngleX", 2.2 * sin(time * 0.73) + 1.1 * sin(time * 0.31) + 11 * x);
  offset("ParamAngleY", 1.7 * sin(time * 0.97) + 1.1 * sin(time * 0.53) + 9 * y);
  offset("ParamAngleZ", 2.7 * sin(time * 0.49) + 1.3 * sin(time * 1.09) - 8 * x);
  offset("ParamBodyAngleX", 1.4 * sin(time * 0.54) + 2.8 * x);
  offset("ParamBodyAngleZ", 1.1 * sin(time * 0.43) - 1.4 * x);
}

function entriesFor(pose, values) {
  return Object.entries(values ?? {}).filter(([id, value]) => Object.hasOwn(pose, id) && Number.isFinite(value));
}

function loadClips(files, Clip, rig, warnings) {
  const loaded = new Map();
  for (const [name, document] of Object.entries(files ?? {})) {
    try {
      loaded.set(name, new Clip(document, rig));
    } catch (error) {
      warnings.push(`${name} — ${error.message}`);
    }
  }
  return loaded;
}

export class Motion {
  #rig;
  #defaults;
  #physics;
  #clips;
  #expressions;
  #idleClip;
  #gesture;
  #clip;
  #expression;
  #time;
  #elapsed;
  #gazeX;
  #gazeY;
  #physicsStrength;

  constructor(parameters, { physics, clips, expressions } = {}) {
    this.#rig = new Map(parameters.map((limits) => [limits.id, { ...limits }]));
    this.#defaults = Object.fromEntries([...this.#rig].map(([id, limits]) => [id, limits.default]));
    this.warnings = [];
    if (physics) {
      try {
        this.#physics = new PuppetPhysics(physics, this.#rig);
      } catch (error) {
        this.warnings.push(error.message);
      }
    }
    this.#clips = loadClips(clips, MotionClip, this.#rig, this.warnings);
    this.#expressions = loadClips(expressions, ExpressionClip, this.#rig, this.warnings);
    this.clipNames = [...this.#clips.keys()].sort();
    this.expressionNames = [...this.#expressions.keys()].sort();
    const idleName = this.clipNames.find((name) => name.toLowerCase().startsWith("idle "));
    this.#idleClip = this.#clips.get(idleName);
    this.reset();
  }

  get active() {
    return this.#gesture ?? this.#clip ?? null;
  }

  get physicsGroups() {
    return this.#physics?.chains.length ?? 0;
  }

  reset() {
    this.#gesture = null;
    this.#clip = null;
    this.#expression = null;
    this.#time = 0;
    this.#elapsed = 0;
    this.#gazeX = 0;
    this.#gazeY = 0;
    this.#physicsStrength = 1;
    this.#physics?.reset();
  }

  trigger(id) {
    if (!durations.has(id)) return false;
    this.#clip = null;
    this.#gesture = id;
    this.#elapsed = 0;
    return true;
  }

  playClip(name) {
    if (!this.#clips.has(name)) return false;
    this.#gesture = null;
    this.#clip = name;
    this.#elapsed = 0;
    return true;
  }

  setExpression(name) {
    if (name != null && !this.#expressions.has(name)) return false;
    this.#expression = name;
    return true;
  }

  // Face values are keyed by rig parameter ID. Head angles use degrees.
  frame(dt, { running = true, idle = false, pointer = null, physics = 1, overrides, face } = {}) {
    const delta = running && Number.isFinite(dt) ? Math.max(0, dt) : 0;
    this.#time += delta;
    this.#elapsed += delta;
    const pose = { ...this.#defaults };
    const tracked = entriesFor(pose, face);
    const fixed = entriesFor(pose, overrides);
    const cursor = running && Number.isFinite(pointer?.x) && Number.isFinite(pointer?.y) ? pointer : null;

    if (running && idle) {
      applyIdle(this.#time, !cursor && !tracked.length, pose, this.#rig);
      if (this.#idleClip?.duration > 0) this.#idleClip.apply(this.#time % this.#idleClip.duration, pose);
    }
    if (cursor && !tracked.length) this.#follow(cursor, delta, pose);

    for (const [id, value] of tracked) {
      if (id === "ParamAngleX" || id === "ParamAngleY" || id === "ParamAngleZ") {
        const body = `ParamBodyAngle${id.at(-1)}`;
        const limits = this.#rig.get(body);
        if (limits) pose[body] = clamp(pose[body] + value * 0.19, limits.min, limits.max);
      }
      pose[id] = value;
    }

    if (this.#clip !== null) {
      const clip = this.#clips.get(this.#clip);
      clip.apply(this.#elapsed, pose);
      if (this.#elapsed >= clip.duration) this.#clip = null;
    }
    this.#expressions.get(this.#expression)?.apply(pose);

    if (this.#gesture !== null) {
      const duration = durations.get(this.#gesture);
      if (this.#elapsed < duration) applyGesture(this.#gesture, this.#elapsed / duration, pose, this.#rig);
      else this.#gesture = null;
    }

    const strength = Number.isFinite(physics) ? clamp(physics, 0, 2) : 1;
    for (const [id, value] of fixed) pose[id] = value;
    if (strength === 0 && this.#physicsStrength > 0) this.#physics?.reset();
    this.#physics?.apply(delta, pose, strength);
    this.#physicsStrength = strength;
    for (const [id, value] of fixed) pose[id] = value;

    // Apply the same range limits as the native rig before handing the pose to the renderer.
    for (const [id, limits] of this.#rig) {
      const value = Number.isFinite(pose[id]) ? pose[id] : limits.default;
      pose[id] = clamp(value, limits.min, limits.max);
    }
    return pose;
  }

  #follow(cursor, delta, pose) {
    const weight = 1 - Math.exp(-delta * 9);
    this.#gazeX += (clamp(cursor.x, -1, 1) - this.#gazeX) * weight;
    this.#gazeY += (clamp(cursor.y, -1, 1) - this.#gazeY) * weight;
    const set = (id, value) => {
      if (this.#rig.has(id)) pose[id] = value;
    };
    const idleX = pose.ParamAngleX - this.#defaults.ParamAngleX;
    const idleY = pose.ParamAngleY - this.#defaults.ParamAngleY;
    set("ParamAngleX", this.#gazeX * 23 + idleX * 0.25);
    set("ParamAngleY", this.#gazeY * 19 + idleY * 0.30);
    set("ParamEyeBallX", this.#gazeX);
    set("ParamEyeBallY", this.#gazeY);
    set("ParamBodyAngleX", this.#gazeX * 6);
  }
}
