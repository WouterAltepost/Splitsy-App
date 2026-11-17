import Image from "next/image";

/** The Splitsy app icon (Wouter's pint artwork, from ios/GSPOT/GSPOT/Assets.xcassets/AppIcon), rounded like on a home screen. */
export function AppMark({ size = 28, priority = false }: { size?: number; priority?: boolean }) {
  return (
    <Image
      src="/app-icon.png"
      alt=""
      width={size}
      height={size}
      priority={priority}
      className="shrink-0 border border-hairline"
      style={{ width: size, height: size, borderRadius: size * 0.225 }}
    />
  );
}
