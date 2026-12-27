import { clamp, lerp } from "./math.js";

const zero = [0, 0];
const up = [0, 1];
const limit = 1_000_000;
const bounded = (value) => clamp(value, -limit, limit);
const weight = (value) => clamp(value, 0, 100) / 100;
const magnitude = ([x, y]) => Math.hypot(x, y);
const add = ([x, y], [dx, dy]) => [x + dx, y + dy];
const subtract = ([x, y], [otherX, otherY]) => [x - otherX, y - otherY];
const scale = ([x, y], factor) => [x * factor, y * factor];
const vector = ({ X, Y }) => [bounded(X), bounded(Y)];

function direction(value, fallback) {
  const size = magnitude(value);
  return size > 0.000001 ? scale(value, 1 / size) : fallback;
}

function rotate([x, y], angle) {
  const sine = Math.sin(angle);
  const cosine = Math.cos(angle);
  return [x * cosine - y * sine, x * sine + y * cosine];
}

function normalizedInput(value, neutral, limits, interval) {
  const min = bounded(interval.Minimum);
  const max = Math.max(min, bounded(interval.Maximum));
  const center = clamp(bounded(interval.Default), min, max);
  const below = value < neutral;
  const span = below ? neutral - limits.min : limits.max - neutral;
  return span > 0 ? lerp(center, below ? min : max, Math.abs(value - neutral) / span) : center;
}

function readInputs(setting, pose, rig) {
  let x = 0;
  let y = 0;
  let tilt = 0;
  for (const { Source, Weight, Type, Reflect } of setting.Input) {
    const limits = rig.get(Source.Id);
    if (Source.Target !== "Parameter" || !limits) continue;
    const neutral = clamp(limits.default, limits.min, limits.max);
    const value = Number.isFinite(pose[Source.Id]) ? clamp(pose[Source.Id], limits.min, limits.max) : neutral;
    const interval = Type === "Angle" ? setting.Normalization.Angle : setting.Normalization.Position;
    const weighted = normalizedInput(value, neutral, limits, interval) * weight(Weight) * (Reflect ? 1 : -1);
    // Physics3 input coordinates are inverted unless Reflect is set.
    if (Type === "X") x += weighted;
    if (Type === "Y") y += weighted;
    if (Type === "Angle") tilt += weighted;
  }
  return { offset: [bounded(x), bounded(y)], tilt: (tilt % 360) * Math.PI / 180 };
}

function link(start, end) {
  const difference = subtract(vector(end.Position), vector(start.Position));
  const length = end.Radius > 0 ? Math.min(limit, end.Radius) : magnitude(difference);
  return {
    length,
    direction: direction(difference, up),
    acceleration: 70 * clamp(end.Acceleration, 0, 4) * length,
    drag: 2 + 8 * (1 - clamp(end.Mobility, 0, 1)) / (0.25 + clamp(end.Delay, 0, 4)),
  };
}

class Chain {
  constructor(setting) {
    this.setting = setting;
    this.links = setting.Vertices.slice(1).map((vertex, index) => link(setting.Vertices[index], vertex));
    this.rest = [zero];
    for (const link of this.links) {
      this.rest.push(add(this.rest[this.rest.length - 1], scale(link.direction, link.length)));
    }
    this.reset();
  }

  reset() {
    this.positions = this.rest.slice();
    this.velocities = this.rest.map(() => zero);
  }

  step(anchor, tilt, gravity, wind, delta) {
    this.positions[0] = anchor;
    const rotation = Math.atan2(gravity[0], -gravity[1]) + tilt;
    const strength = Math.min(4, magnitude(gravity));
    for (let index = 0; index < this.links.length; index++) {
      const link = this.links[index];
      const previous = this.positions[index + 1];
      const restDirection = rotate(link.direction, rotation);
      const acceleration = add(scale(restDirection, link.acceleration * strength), wind);
      const prediction = add(add(previous, scale(this.velocities[index + 1], delta)),
        scale(acceleration, delta * delta));
      const parent = this.positions[index];
      const position = add(parent, scale(direction(subtract(prediction, parent), restDirection), link.length));
      this.positions[index + 1] = position;
      this.velocities[index + 1] = scale(subtract(position, previous), Math.exp(-link.drag * delta) / delta);
    }
  }

  apply(delta, steps, gravity, wind, pose, rig) {
    const { offset, tilt } = readInputs(this.setting, pose, rig);
    const anchor = this.positions[0];
    const travel = subtract(rotate(offset, tilt), anchor);
    for (let step = 1; step <= steps; step++) {
      this.step(add(anchor, scale(travel, step / steps)), tilt, gravity, wind, delta / steps);
    }

    for (const output of this.setting.Output) {
      const { Destination, VertexIndex: index, Type, Scale, Weight, Reflect } = output;
      const limits = rig.get(Destination.Id);
      const blend = weight(Weight);
      if (Destination.Target !== "Parameter" || !limits || index <= 0 || index >= this.positions.length || blend <= 0) continue;
      const [x, y] = subtract(this.positions[index], this.positions[index - 1]);
      let value;
      switch (Type) {
        case "X": value = x; break;
        case "Y": value = y; break;
        case "Angle": {
          const [refX, refY] = index === 1
            ? direction(scale(gravity, -1), up)
            : subtract(this.positions[index - 1], this.positions[index - 2]);
          value = Math.atan2(refX * y - refY * x, refX * x + refY * y);
          break;
        }
        default: continue;
      }

      const target = clamp(value * bounded(Scale) * (Reflect ? -1 : 1), limits.min, limits.max);
      const base = clamp(pose[Destination.Id], limits.min, limits.max);
      pose[Destination.Id] = clamp(lerp(base, target, blend), limits.min, limits.max);
    }
  }
}

function validPoint(point) {
  return Number.isFinite(point?.X) && Number.isFinite(point?.Y);
}

function validInterval(interval) {
  return Number.isFinite(interval?.Minimum) && Number.isFinite(interval?.Default)
    && Number.isFinite(interval?.Maximum);
}

function validParameter(source) {
  return typeof source?.Target === "string" && typeof source.Id === "string";
}

function validSetting(setting) {
  return Array.isArray(setting?.Vertices) && setting.Vertices.every((vertex) => validPoint(vertex?.Position)
    && [vertex.Radius, vertex.Acceleration, vertex.Mobility, vertex.Delay].every(Number.isFinite))
    && Array.isArray(setting.Input) && setting.Input.every((input) => validParameter(input?.Source)
      && Number.isFinite(input.Weight) && typeof input.Type === "string" && typeof input.Reflect === "boolean")
    && Array.isArray(setting.Output) && setting.Output.every((output) => validParameter(output?.Destination)
      && Number.isInteger(output.VertexIndex) && Number.isFinite(output.Scale) && Number.isFinite(output.Weight)
      && typeof output.Type === "string" && typeof output.Reflect === "boolean")
    && validInterval(setting.Normalization?.Angle) && validInterval(setting.Normalization.Position);
}

export class PuppetPhysics {
  constructor(document, rig) {
    const forces = document?.Meta?.EffectiveForces;
    if (document?.Version !== 3 || !Array.isArray(document.PhysicsSettings)
      || !document.PhysicsSettings.every(validSetting)
      || (forces && (!validPoint(forces.Gravity) || !validPoint(forces.Wind)))) {
      throw new Error("Некорректный файл физики Live2D");
    }
    this.gravity = forces ? vector(forces.Gravity) : [0, -1];
    this.wind = forces ? vector(forces.Wind) : zero;
    this.rig = rig;
    this.chains = document.PhysicsSettings.filter((setting) => setting.Vertices.length > 1 && setting.Output.length > 0)
      .map((setting) => new Chain(setting));
    this.outputIDs = new Set(this.chains.flatMap((chain) =>
      chain.setting.Output.map((output) => output.Destination.Id).filter((id) => rig.has(id))));
  }

  reset() {
    for (const chain of this.chains) chain.reset();
  }

  apply(delta, pose, strength) {
    if (delta < 0.000001 || strength <= 0) return;
    const base = strength === 1 ? null : { ...pose };
    const seconds = Math.min(delta, 0.05);
    const steps = Math.ceil(seconds * 120);
    for (const chain of this.chains) {
      chain.apply(seconds, steps, this.gravity, this.wind, pose, this.rig);
    }
    if (!base) return;

    // Scale once after the whole simulation. Several chains can share an output.
    for (const id of this.outputIDs) {
      const limits = this.rig.get(id);
      pose[id] = clamp(lerp(base[id], pose[id], strength), limits.min, limits.max);
    }
  }
}
