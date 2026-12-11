import { clsx } from "clsx/lite";
import type { Pace } from "@/lib/simulation";

const tone: Record<Pace, string> = {
  ok: "bg-ok-fill",
  early: "bg-early-fill",
  stop: "bg-stop-fill",
};

/**
 * The app's PaceBar: used share in the pace colour, the elapsed share behind it
 * at 30%, and a tick at how far through the window you are.
 */
export function PaceBar({
  pct,
  p,
  frac,
  onPhoto,
  plain,
}: {
  pct: number;
  p: Pace;
  /** Elapsed fraction, 0–1. Omit for a plain fill. */
  frac?: number;
  /** Drawn over a wallpaper or dark glass, so the track and tick go white. */
  onPhoto?: boolean;
  /** A system linear gauge: fill only, no elapsed region or tick. */
  plain?: boolean;
}) {
  const showElapsed = frac !== undefined && !plain;
  // Rounded so server and client write the same style.
  const elapsed = `${Math.round((frac ?? 0) * 1000) / 10}%`;
  return (
    <div
      className={clsx(
        "relative h-2 overflow-hidden rounded",
        onPhoto ? "bg-white/25" : "bg-track",
      )}
    >
      {showElapsed && (
        <span
          className={clsx("absolute inset-y-0 left-0 opacity-30", tone[p])}
          style={{ width: elapsed }}
        />
      )}
      <span
        className={clsx(
          "absolute inset-y-0 left-0 ease-linear motion-safe:transition-[width] motion-safe:duration-250",
          tone[p],
        )}
        style={{ width: `${pct}%` }}
      />
      {showElapsed && (
        <span
          className={clsx(
            "absolute inset-y-0 -ml-px w-0.5",
            onPhoto ? "bg-white" : "bg-ink",
          )}
          style={{ left: elapsed }}
        />
      )}
    </div>
  );
}
