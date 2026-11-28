// Swift karşılığı: AnimationSpec.frameIndex(at:defaultFps:) — core/Sources/AssistantCore/AnimationConfig.swift

/**
 * Geçen süreye göre gösterilecek kare.
 * @param {{frames: number, fps?: number, loop?: boolean, durationsMs?: number[]}} spec
 * @param {number} elapsed saniye
 * @param {number} defaultFps
 */
export function frameIndex(spec, elapsed, defaultFps) {
  const frames = spec.frames;
  if (frames <= 1) return 0;

  let durations;
  if (Array.isArray(spec.durationsMs) && spec.durationsMs.length === frames) {
    durations = spec.durationsMs.map((ms) => Math.max(ms, 1) / 1000);
  } else {
    const fps = spec.fps > 0 ? spec.fps : defaultFps > 0 ? defaultFps : 1;
    durations = new Array(frames).fill(1 / fps);
  }
  const total = durations.reduce((a, b) => a + b, 0);

  let t = Math.max(0, elapsed);
  t = spec.loop === false ? Math.min(t, total) : t % total;

  for (let i = 0; i < frames; i++) {
    if (t < durations[i]) return i;
    t -= durations[i];
  }
  return frames - 1;
}
