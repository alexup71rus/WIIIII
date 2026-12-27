import { clamp, eased } from "./math.js";

const { PI, sin, cos, pow, abs } = Math;

const groups = [
  ["База", [
    ["nod", "Кивок", 1.3],
    ["shake", "Отрицание", 1.3],
    ["wink", "Подмигнуть", 0.85],
    ["smile", "Улыбка", 2.4],
    ["surprise", "Удивление", 1.55],
    ["talk", "Речь", 3],
  ]],
  ["Тело", [
    ["dance", "Танец", 5.2],
    ["sway", "Покачаться", 4.1],
    ["stretch", "Потянуться", 3.5],
    ["cheer", "Восторг", 2.2],
    ["shy", "Смутиться", 2.85],
    ["bounce", "В такт", 3.2],
  ]],
  ["Взгляд", [
    ["scan", "Осмотреться", 2.8],
    ["peek", "Подглядеть", 1.85],
    ["listen", "Вслушаться", 2.2],
    ["ponder", "Задуматься", 2.65],
    ["doubleTake", "Оглянуться", 1.45],
    ["bow", "Поклон", 1.65],
  ]],
  ["Эмоции", [
    ["laugh", "Смех", 1.9],
    ["yawn", "Зевок", 2.7],
    ["doze", "Задремать", 3.2],
    ["sigh", "Вздох", 2.3],
    ["frown", "Нахмуриться", 1.7],
    ["scoff", "Усмехнуться", 1.65],
  ]],
];

export const gestures = groups.flatMap(([group, actions]) =>
  actions.map(([id, name]) => ({ id, name, group }))
);

export const durations = new Map(
  groups.flatMap(([, actions]) => actions.map(([id, , duration]) => [id, duration]))
);

export function applyGesture(id, x, pose, rig) {
  const weight = clamp(Math.min(x, 1 - x) * 5, 0, 1);
  function set(key, target) {
    const limits = rig.get(key);
    if (!limits) return;
    const base = pose[key];
    pose[key] = clamp(base + (target - base) * weight, limits.min, limits.max);
  }
  function eyes(left, right) {
    set("ParamEyeLOpen", left);
    set("ParamEyeROpen", right);
  }
  function brows(left, right) {
    set("ParamBrowLForm", left);
    set("ParamBrowRForm", right);
  }
  function body(yaw, pitch, roll) {
    set("ParamBodyAngleX", yaw);
    set("ParamBodyAngleY", pitch);
    set("ParamBodyAngleZ", roll);
  }

  const phase = x * 2 * PI;
  switch (id) {
    case "dance": {
      const swing = sin(phase * 4);
      const beat = -cos(phase * 8);
      body(8 * swing, 5 * beat, -7 * cos(phase * 4));
      set("ParamAngleX", 16 * sin(phase * 4 - 0.5));
      set("ParamAngleZ", 17 * sin(phase * 4 + 0.7));
      set("ParamAngleY", 7 * beat);
      set("ParamMouthForm", 1);
      set("ParamMouthOpenY", 0.3 + 0.23 * swing);
      break;
    }
    case "sway": {
      body(5 * sin(phase * 2), 0, 9 * sin(phase * 2));
      set("ParamAngleZ", 23 * sin(phase * 2 - 0.6));
      set("ParamEyeBallX", 0.4 * cos(phase * 2));
      break;
    }
    case "stretch": {
      const lift = pow(sin(PI * x), 2);
      body(2, 9 * lift, 6 * sin(phase));
      set("ParamAngleY", 25 * lift);
      set("ParamAngleZ", 12 * sin(phase));
      set("ParamBreath", lift);
      eyes(1 - lift, 1 - lift);
      break;
    }
    case "cheer": {
      const jump = pow(sin(phase * 1.5), 2);
      body(6 * sin(phase), 10 * jump - 4, 6 * sin(phase * 1.5));
      set("ParamAngleY", 19 * jump);
      set("ParamMouthForm", 1);
      set("ParamMouthOpenY", 0.6 + 0.35 * jump);
      brows(0.7, 0.7);
      eyes(0.15, 0.15);
      break;
    }
    case "shy": {
      body(-7, -6, 6);
      set("ParamAngleX", -19);
      set("ParamAngleY", -12);
      set("ParamAngleZ", 13);
      set("ParamCheek", 1);
      set("ParamEyeBallX", 0.73 * sin(phase));
      set("ParamEyeBallY", -0.5);
      eyes(0.7, 0.7);
      break;
    }
    case "bounce": {
      const beat = sin(phase * 5);
      body(2 * cos(phase * 2.5), beat * 8, 3 * sin(phase * 2.5));
      set("ParamAngleY", 15 * sin(phase * 5 - 0.45));
      set("ParamAngleX", 9 * cos(phase * 2.5));
      set("ParamBreath", 0.5 + 0.5 * beat);
      break;
    }
    case "nod": {
      set("ParamAngleY", 3 - 25 * pow(sin(x * 2 * PI), 2));
      break;
    }
    case "shake": {
      set("ParamAngleX", 25 * sin(x * 4 * PI));
      break;
    }
    case "wink": {
      set("ParamEyeLOpen", 0);
      set("ParamEyeLSmile", 1);
      set("ParamAngleZ", 11);
      set("ParamMouthForm", 1);
      break;
    }
    case "smile": {
      for (const side of ["L", "R"]) {
        set(`ParamEye${side}Smile`, 1);
        set(`ParamEye${side}Open`, 0.1);
      }
      set("ParamMouthForm", 1);
      set("ParamMouthOpenY", 0.42);
      set("ParamCheek", 1);
      set("ParamAngleZ", -8);
      break;
    }
    case "surprise": {
      set("ParamMouthForm", -0.75);
      set("ParamMouthOpenY", 0.9);
      set("ParamBrowLY", 1);
      set("ParamBrowRY", 1);
      set("ParamEyeLOpen", 1);
      set("ParamEyeROpen", 1);
      set("ParamAngleY", 12);
      break;
    }
    case "talk": {
      set("ParamMouthOpenY", abs(sin(x * 35)) * (0.65 + 0.26 * cos(x * 22)));
      set("ParamMouthForm", 0.35 + 0.6 * sin(x * 21));
      break;
    }
    case "bow": {
      const dip = eased(x, 0.05, 0.43) * (1 - eased(x, 0.56, 0.96));
      set("ParamAngleY", -29 * dip);
      set("ParamAngleZ", -5 * dip);
      eyes(1 - dip, 1 - dip);
      break;
    }
    case "scan": {
      const turn = eased(x, 0.33, 0.66);
      set("ParamAngleX", -22 + 45 * turn);
      set("ParamEyeBallX", -0.85 + 1.7 * eased(x, 0.29, 0.49));
      set("ParamAngleZ", 5 - 10 * turn);
      break;
    }
    case "peek": {
      const lean = eased(x, 0.15, 0.42);
      set("ParamEyeBallX", 0.86);
      set("ParamEyeBallY", -0.36);
      set("ParamAngleX", 15 * lean);
      set("ParamAngleZ", -16 * lean);
      eyes(0.82, 0.55);
      break;
    }
    case "listen": {
      set("ParamAngleX", -12);
      set("ParamAngleY", 7);
      set("ParamAngleZ", 19 + 3 * sin(x * 2 * PI));
      set("ParamEyeBallX", -0.32);
      brows(0.46, 0.86);
      break;
    }
    case "ponder": {
      set("ParamAngleY", 4 + 8 * eased(x, 0.31, 0.62));
      set("ParamAngleZ", -12);
      set("ParamEyeBallY", 0.83);
      set("ParamEyeBallX", -0.52 + 0.82 * eased(x, 0.49, 0.61));
      eyes(0.62, 0.78);
      brows(0.28, 0.73);
      break;
    }
    case "laugh": {
      const bounce = pow(sin(x * 4 * PI), 2);
      set("ParamMouthForm", 1);
      set("ParamMouthOpenY", 0.4 + 0.52 * bounce);
      set("ParamAngleY", 7 + 12 * bounce);
      set("ParamAngleZ", -7 + 4 * sin(x * 2 * PI));
      eyes(0.12 + 0.15 * bounce, 0.12 + 0.15 * bounce);
      break;
    }
    case "yawn": {
      const peak = eased(x, 0.15, 0.47) * (1 - eased(x, 0.59, 0.86));
      set("ParamMouthOpenY", peak);
      set("ParamMouthForm", -0.5);
      set("ParamAngleY", 17 * peak);
      eyes(1 - peak, 1 - peak);
      break;
    }
    case "doze": {
      const drift = eased(x, 0.08, 0.60);
      const jolt = eased(x, 0.61, 0.73) * (1 - eased(x, 0.76, 0.92));
      set("ParamAngleY", -21 * drift + 34 * jolt);
      set("ParamAngleZ", 12 * drift * (1 - jolt));
      const lids = 1 - 0.98 * drift * (1 - jolt);
      eyes(lids, lids);
      break;
    }
    case "sigh": {
      const inhale = eased(x, 0.08, 0.39);
      const exhale = eased(x, 0.40, 0.80);
      set("ParamBreath", inhale * (1 - exhale));
      set("ParamAngleY", 10 * inhale - 24 * exhale);
      set("ParamMouthOpenY", 0.5 * sin(exhale * PI));
      eyes(1 - 0.68 * exhale, 1 - 0.68 * exhale);
      break;
    }
    case "frown": {
      set("ParamAngleY", -7);
      set("ParamMouthForm", -1);
      set("ParamMouthOpenY", 0);
      brows(-0.88, -0.88);
      eyes(0.41, 0.41);
      break;
    }
    case "scoff": {
      const twitch = sin(eased(x, 0.21, 0.65) * PI);
      set("ParamAngleZ", 12);
      set("ParamAngleX", 15 * twitch);
      set("ParamEyeBallX", -0.7);
      set("ParamMouthForm", 1);
      set("ParamMouthOpenY", 0.27 * twitch);
      brows(0.84, -0.2);
      eyes(0.84, 0.40);
      break;
    }
    case "doubleTake": {
      const turn = eased(x, 0.25, 0.47);
      const startle = sin(eased(x, 0.32, 0.74) * PI);
      set("ParamAngleX", -10 + 35 * turn);
      set("ParamEyeBallX", -0.65 + 1.58 * eased(x, 0.24, 0.37));
      set("ParamAngleY", 9 * startle);
      set("ParamMouthOpenY", 0.48 * startle);
      brows(0.8 * startle, 0.8 * startle);
      break;
    }
  }
}
