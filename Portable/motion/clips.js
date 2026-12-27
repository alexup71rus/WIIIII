import { clamp, lerp } from "./math.js";

const isID = (id) => typeof id === "string" && id.length > 0;
const isFloat = (value) => Number.isFinite(value) && Number.isFinite(Math.fround(value));

function cubic(start, first, second, end, t) {
  const remaining = 1 - t;
  return remaining ** 3 * start + 3 * remaining ** 2 * t * first
    + 3 * remaining * t ** 2 * second + t ** 3 * end;
}

function timeProgress(segment, time) {
  const { start, end, control } = segment;
  if (time === start.time) return 0;

  // Unrestricted handles change timing. Invert x(t) before evaluating y(t).
  let lower = 0;
  let upper = 1;
  for (let iteration = 0; iteration < 32; iteration++) {
    const middle = (lower + upper) / 2;
    const sampled = cubic(start.time, control[0].time, control[1].time, end.time, middle);
    if (sampled === time) return middle;
    if (sampled < time) lower = middle;
    else upper = middle;
  }
  return (lower + upper) / 2;
}

function sample(curve, time, restricted) {
  const { initial, segments } = curve;
  if (time < initial.time || !segments.length) return initial.value;
  const last = segments[segments.length - 1].end;
  if (time >= last.time) return last.value;

  // At a shared key time, Cubism evaluates the segment beginning there.
  let lower = 0;
  let upper = segments.length - 1;
  while (lower < upper) {
    const middle = Math.floor((lower + upper) / 2);
    if (time < segments[middle].end.time) upper = middle;
    else lower = middle + 1;
  }
  const segment = segments[lower];
  const { start, end, type, control } = segment;
  if (type === 2) return start.value;
  if (type === 3) return end.value;

  const progress = (time - start.time) / (end.time - start.time);
  if (type === 0) return lerp(start.value, end.value, progress);
  return cubic(start.value, control[0].value, control[1].value, end.value,
    restricted ? progress : timeProgress(segment, time));
}

function parseCurve({ Id: id, Segments: values }) {
  const invalid = () => new Error(`Некорректная кривая движения Live2D — ${id}`);
  if (!isID(id) || !Array.isArray(values) || values.length < 2 || values[0] < 0 || !values.every(isFloat)) {
    throw invalid();
  }
  const point = (index) => ({ time: values[index], value: values[index + 1] });
  const initial = point(0);
  const segments = [];
  let start = initial;
  let index = 2;
  while (index < values.length) {
    const type = values[index];
    if (!Number.isInteger(type) || type < 0 || type > 3) throw invalid();
    const endIndex = index + (type === 1 ? 5 : 1);
    if (endIndex + 1 >= values.length) throw invalid();
    const end = point(endIndex);
    if (end.time <= start.time) throw invalid();
    const control = type === 1 ? [point(index + 1), point(index + 3)] : null;
    segments.push({ start, end, type, control });
    start = end;
    index = endIndex + 2;
  }
  return { id, initial, segments };
}

export class MotionClip {
  constructor(document, rig) {
    const duration = document?.Meta?.Duration;
    if (!Number.isFinite(duration) || duration < 0 || !Array.isArray(document?.Curves)) {
      throw new Error("Некорректный файл движения Live2D");
    }
    this.duration = duration;
    this.restricted = document.Meta.AreBeziersRestricted === true;
    this.curves = document.Curves.filter((curve) => curve.Target === "Parameter").map(parseCurve)
      .filter((curve) => rig.has(curve.id));
  }

  apply(seconds, pose) {
    const time = clamp(seconds, 0, this.duration);
    for (const curve of this.curves) {
      pose[curve.id] = sample(curve, time, this.restricted);
    }
  }
}

export class ExpressionClip {
  constructor(document, rig) {
    if (!Array.isArray(document?.Parameters)
      || !document.Parameters.every((change) => isID(change?.Id) && isFloat(change.Value))) {
      throw new Error("Некорректный файл выражения Live2D");
    }
    this.changes = document.Parameters.filter((change) => rig.has(change.Id));
  }

  apply(pose) {
    for (const { Id: id, Value: value, Blend: blend } of this.changes) {
      const current = pose[id];
      let next;
      switch (blend) {
        case "Multiply": next = current * value; break;
        case "Overwrite": next = value; break;
        default: next = current + value;
      }
      if (isFloat(next)) pose[id] = next;
    }
  }
}
