import Image from "next/image";
import { cx } from "@/lib/cx";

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
        className={cx("dark:hidden", className)}
      />
      <Image
        {...common}
        src="/app-icon-dark.png"
        className={cx("hidden dark:block", className)}
      />
    </>
  );
}
