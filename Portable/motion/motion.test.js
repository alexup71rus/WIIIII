import { readFileSync } from "node:fs";
import assert from "node:assert/strict";
import { test } from "node:test";

import { gestures, Motion } from "./index.js";

const angles = ["ParamAngleX", "ParamAngleY", "ParamAngleZ", "ParamBodyAngleX", "ParamBodyAngleY", "ParamBodyAngleZ"];
const lids = ["ParamEyeLOpen", "ParamEyeROpen"];
const rig = [
  ...angles.map((id) => ({ id, min: -30, max: 30, default: 0 })),
  ...lids.map((id) => ({ id, min: 0, max: 1, default: 1 })),
  ...["ParamBreath", "ParamMouthOpenY", "ParamEyeLSmile", "ParamEyeRSmile", "ParamCheek"]
    .map((id) => ({ id, min: 0, max: 1, default: 0 })),
  ...["ParamEyeBallX", "ParamEyeBallY", "ParamMouthForm", "ParamBrowLForm", "ParamBrowRForm", "ParamBrowLY", "ParamBrowRY"]
    .map((id) => ({ id, min: -1, max: 1, default: 0 })),
];
const arch = (path) => JSON.parse(readFileSync(new URL(`../../Sources/WIIIII/Resources/Arch/${path}`, import.meta.url), "utf8"));

test("all 24 actions produce distinct motions and release the pose", () => {
  const motion = new Motion(rig);
  const neutral = motion.frame(0);
  const signatures = new Set();
  assert.deepEqual([...new Set(gestures.map(({ group }) => group))], ["База", "Тело", "Взгляд", "Эмоции"]);
  assert.equal(gestures.length, 24);

  for (const { id } of gestures) {
    assert.equal(motion.trigger(id), true);
    assert.deepEqual(motion.frame(0), neutral, id);
    const profile = Array.from({ length: 60 }, () => motion.frame(0.1));
    assert(profile.some((pose) => JSON.stringify(pose) !== JSON.stringify(neutral)), id);
    signatures.add(JSON.stringify(profile));
    assert.equal(motion.active, null, id);
    assert.deepEqual(profile.at(-1), neutral, id);
  }
  assert.equal(signatures.size, 24);
  assert.equal(motion.trigger("missing"), false);
});

test("idle blinks and glances yield to tracking, and stopping advances no time", () => {
  const motion = new Motion(rig);
  assert.equal(motion.frame(2.4, { idle: true }).ParamEyeLOpen, 0);
  assert(motion.frame(2.1, { idle: true }).ParamEyeBallX < -0.3);
  const pointer = { x: 0.95, y: -0.6 };
  const tracked = motion.frame(0.2, { idle: true, pointer });
  assert(tracked.ParamEyeBallX > 0.7);
  assert(tracked.ParamEyeBallY < -0.45);
  const face = { ParamAngleX: -19, ParamEyeBallX: 0.18, ParamEyeLOpen: 0.43 };
  const camera = motion.frame(0.2, { pointer, face });
  for (const [id, value] of Object.entries(face)) assert.equal(camera[id], value);
  assert.equal(camera.ParamBodyAngleX, -19 * 0.19);

  motion.trigger("wink");
  const staged = motion.frame(0, { running: false });
  assert.deepEqual(motion.frame(1, { running: false, idle: true, pointer }), staged);
  assert.equal(motion.frame(0.2).ParamEyeLOpen, 0);
});

function motionFile(segments, duration, restricted = false) {
  return {
    Meta: { Duration: duration, AreBeziersRestricted: restricted },
    Curves: [{ Target: "Parameter", Id: "ParamAngleX", Segments: segments }],
  };
}

test("clips support linear, stepped and inverse stepped segments", () => {
  const clip = motionFile([0, 0, 0, 1, 5, 2, 2, 10, 3, 3, 15, 0, 4, 20], 4);
  const motion = new Motion(rig, { clips: { "Hello 1": clip } });
  assert(motion.playClip("Hello 1"));

  const expected = [[0, 0], [0.5, 2.5], [0.5, 5], [0.5, 5], [0.5, 15], [2, 20]];
  for (const [dt, value] of expected) assert.equal(motion.frame(dt).ParamAngleX, value);
  assert.equal(motion.active, null);
  assert.equal(motion.frame(0).ParamAngleX, 0);
  assert.equal(motion.playClip("missing"), false);
});

test("unrestricted curves use Bézier time handles and idle clips loop", () => {
  const segments = [0, 0, 1, 0, 1 / 3, 0, 2 / 3, 1, 1];
  const clips = {
    "Idle 1": motionFile(segments, 1),
    "Other 1": motionFile(segments, 1, true),
    invalid: motionFile([0, 0, 1, 0.25, 0], 1),
  };
  const motion = new Motion(rig, { clips });
  assert.deepEqual(motion.clipNames, ["Idle 1", "Other 1"]);
  assert.equal(motion.warnings.length, 1);
  assert.equal(motion.frame(1.125, { idle: true }).ParamAngleX, 0.5);
  motion.playClip("Other 1");
  assert.equal(motion.frame(0.125).ParamAngleX, 0.125);
});

test("expressions apply after motion, and manual values win over both", () => {
  const clips = { "Hello 1": motionFile([0, 3], 1) };
  const expressions = {
    Smile: {
      Parameters: [
        { Id: "ParamAngleX", Value: 2, Blend: "Add" },
        { Id: "ParamAngleX", Value: 2, Blend: "Multiply" },
        { Id: "ParamMouthOpenY", Value: 0.6, Blend: "Overwrite" },
      ],
    },
  };
  const motion = new Motion(rig, { clips, expressions });
  motion.playClip("Hello 1");
  assert(motion.setExpression("Smile"));
  assert.equal(motion.frame(0.1).ParamAngleX, 10);
  const manual = motion.frame(0.1, { overrides: { ParamMouthOpenY: 3, Missing: 3 } });
  assert.equal(manual.ParamMouthOpenY, 1);
  assert.equal(manual.Missing, undefined);
  motion.reset();
  assert.equal(motion.frame(0).ParamMouthOpenY, 0);
  assert.equal(motion.active, null);
});

test("bundled Arch physics, motion and expression load and respond to pose changes", () => {
  const parameters = [
    ...rig,
    { id: "Hair1", min: -1, max: 1, default: 0 },
    { id: "Hair2", min: -1, max: 1, default: 0 },
  ];
  const motion = new Motion(parameters, {
    physics: arch("Arch Chan Model0.physics3.json"),
    clips: { "Hello 1": arch("Hello.motion3.json") },
    expressions: { "Mouse.exp3.json": arch("Mouse.exp3.json") },
  });
  assert.deepEqual(motion.warnings, []);
  assert(motion.physicsGroups > 0);
  assert.equal(new Motion(parameters).physicsGroups, 0);
  assert(motion.playClip("Hello 1"));
  assert(motion.setExpression("Mouse.exp3.json"));
  motion.reset();
  assert.equal(motion.frame(1 / 60).Hair2, 0);

  const overrides = { ParamAngleZ: 25, Hair1: 1 };
  let driven;
  for (let frame = 0; frame < 18; frame++) driven = motion.frame(1 / 60, { overrides });
  assert.equal(driven.Hair1, 1);
  assert(Math.abs(driven.Hair2) > 0.01);

  assert.equal(motion.frame(1 / 60, { physics: 0 }).Hair2, 0);
  assert.equal(motion.frame(1 / 60).Hair2, 0);
});
