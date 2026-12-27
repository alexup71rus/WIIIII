export const lerp = (start, end, progress) => start + (end - start) * progress;
export const clamp = (value, min, max) => Math.min(max, Math.max(min, value));

export function eased(value, start, end) {
  const x = clamp((value - start) / (end - start), 0, 1);
  return x * x * (3 - 2 * x);
}
