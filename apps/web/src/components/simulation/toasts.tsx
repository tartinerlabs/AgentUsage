"use client";

import { clsx } from "clsx/lite";
import { useSimulation } from "@/lib/use-simulation";
import { AppIcon } from "../app-icon";

/** Notifications, worded as NotificationService words them. Screen readers get the terminal's status line instead. */
export function Toasts() {
  const { toasts } = useSimulation();
  return (
    <div
      aria-hidden="true"
      className="pointer-events-none fixed top-13 right-4 z-30 flex w-[min(340px,calc(100vw-32px))] flex-col-reverse gap-2.5 max-split:left-4 max-split:w-auto"
    >
      {toasts.map((t) => (
        <div
          key={t.id}
          className={clsx(
            "grid grid-cols-[36px_1fr] items-center gap-2.5 rounded-2xl border border-line bg-surface/92 px-3.25 py-2.75 text-[13px] leading-[1.35] shadow-float backdrop-blur-lg motion-safe:animate-toast-in motion-safe:transition-[opacity,transform] motion-safe:duration-300",
            t.leaving && "translate-x-6 opacity-0",
          )}
        >
          <AppIcon size={36} />
          <div>
            <span className="block font-bold">{t.title}</span>
            <span className="text-ink-2">{t.body}</span>
          </div>
        </div>
      ))}
    </div>
  );
}
