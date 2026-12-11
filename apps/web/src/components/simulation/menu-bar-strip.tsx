"use client";

import { flushSync } from "react-dom";
import { clock, setPopoverOpen } from "@/lib/simulation";
import { useSimulation } from "@/lib/use-simulation";
import { Mark } from "../icons";

/** The menu bar item: the default pins (Claude and Codex two each, then Cursor) and the clock. */
export function MenuBarStrip() {
  const s = useSimulation();
  const pct = Math.min(100, Math.floor(s.used));
  const weekly = Math.floor(s.weekly);

  function toggle() {
    const open = !s.popoverOpen;
    // Commit the shown popover before scrolling to it.
    flushSync(() => setPopoverOpen(open));
    if (open) {
      document.getElementById("popover")?.scrollIntoView({ block: "nearest" });
    }
  }

  return (
    <>
      <button
        type="button"
        onClick={toggle}
        aria-expanded={s.popoverOpen}
        aria-controls="popover"
        className="ml-auto flex h-6.5 cursor-pointer items-center gap-2.75 rounded-md px-2 font-mono text-[11.5px] font-semibold hover:bg-track aria-expanded:bg-track"
      >
        <span className="sr-only">
          Agent Usage menu bar item. Show or hide the usage popover.
        </span>
        <Stack id="claude" top={`${pct}%`} bottom={`${weekly}%`} />
        <Stack id="codex" top="12%" bottom="31%" />
        <span aria-hidden="true" className="flex items-center gap-1">
          <Mark id="cursor" className="text-[13px]" />
          <span className="inline-block min-w-[4ch] text-right tabular-nums">
            45%
          </span>
        </span>
      </button>
      <span
        aria-hidden="true"
        className="whitespace-nowrap tabular-nums max-xs:hidden"
      >
        {clock(s.now)}
      </span>
    </>
  );
}

function Stack({
  id,
  top,
  bottom,
}: {
  id: "claude" | "codex";
  top: string;
  bottom: string;
}) {
  return (
    <span aria-hidden="true" className="flex items-center gap-1">
      <Mark id={id} className="text-[13px]" />
      <span className="flex flex-col items-end text-[9px] leading-none tabular-nums">
        <span>{top}</span>
        <span>{bottom}</span>
      </span>
    </span>
  );
}
