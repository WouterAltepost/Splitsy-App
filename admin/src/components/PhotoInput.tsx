"use client";

import { useState } from "react";

/** A photo picker that also sends the photo's size (the app uses it to lay the gallery out). */
export function PhotoInput() {
  const [size, setSize] = useState<{ width: number; height: number } | null>(null);
  const [error, setError] = useState<string | null>(null);
  return (
    <div className="space-y-2">
      <input
        type="file"
        name="photo"
        accept="image/jpeg,image/png,image/webp"
        required
        className="block w-full text-sm text-foam-muted file:mr-3 file:rounded-[12px] file:border-0 file:bg-raised file:px-3 file:py-2 file:text-foam"
        onChange={async (e) => {
          setSize(null);
          setError(null);
          const file = e.target.files?.[0];
          if (!file) return;
          if (file.size > 5 * 1024 * 1024) {
            setError("That photo is over 5 MB.");
            return;
          }
          try {
            const bitmap = await createImageBitmap(file);
            setSize({ width: bitmap.width, height: bitmap.height });
            bitmap.close();
          } catch {
            setError("That file doesn't look like a photo.");
          }
        }}
      />
      {size ? (
        <>
          <input type="hidden" name="width" value={size.width} />
          <input type="hidden" name="height" value={size.height} />
          <p className="text-xs text-foam-muted">
            {size.width} × {size.height}
          </p>
        </>
      ) : null}
      {error ? <p className="text-xs text-[#efa08e]">{error}</p> : null}
    </div>
  );
}
