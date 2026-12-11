import { clsx } from "clsx/lite";
import type { Pace } from "@/lib/simulation";

export type ProviderId =
  | "claude"
  | "codex"
  | "cursor"
  | "grok"
  | "gemini"
  | "antigravity";

/** A provider's mark from the sprite, drawn in the current text colour. */
export function Mark({
  id,
  className,
}: {
  id: ProviderId;
  className?: string;
}) {
  return (
    <svg
      aria-hidden="true"
      className={clsx("size-[1em] flex-none fill-current", className)}
    >
      <use href={`/sprite.svg#m-${id}`} />
    </svg>
  );
}

const paceColour: Record<Pace, string> = {
  ok: "text-ok",
  early: "text-early",
  stop: "text-stop",
};

/** The app's pace symbol: check, triangle or octagon. */
export function PaceSymbol({
  p,
  className,
  plain,
}: {
  p: Pace;
  className?: string;
  /** Draw in the current text colour instead of the pace colour. */
  plain?: boolean;
}) {
  return (
    <svg
      aria-hidden="true"
      className={clsx(
        "flex-none fill-current",
        !plain && paceColour[p],
        className,
      )}
    >
      <use href={`/sprite.svg#i-${p}`} />
    </svg>
  );
}

export function SpriteIcon({
  id,
  className,
}: {
  id: "lock" | "chev";
  className?: string;
}) {
  return (
    <svg aria-hidden="true" className={className}>
      <use href={`/sprite.svg#i-${id}`} />
    </svg>
  );
}

/** Pace symbol and words, as a row shows them. */
export function PaceLabel({
  p,
  words,
  plain,
  className,
}: {
  p: Pace;
  words: string;
  plain?: boolean;
  className?: string;
}) {
  return (
    <span className={clsx("inline-flex items-center gap-1", className)}>
      <PaceSymbol p={p} plain={plain} className="size-[1.05em]" />
      <span>{words}</span>
    </span>
  );
}
