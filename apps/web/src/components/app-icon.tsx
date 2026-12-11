import { clsx } from "clsx/lite";
import Image from "next/image";

/** The app icon, light or dark to match the visitor's appearance. */
export function AppIcon({
  size,
  alt = "",
  className,
}: {
  size: number;
  alt?: string;
  className?: string;
}) {
  const common = { width: size, height: size, alt };
  return (
    <>
      <Image
        {...common}
        src="/app-icon.png"
        className={clsx("dark:hidden", className)}
      />
      <Image
        {...common}
        src="/app-icon-dark.png"
        className={clsx("hidden dark:block", className)}
      />
    </>
  );
}
