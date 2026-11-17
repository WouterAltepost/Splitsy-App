import "server-only";
import { service } from "@/lib/supabase/service";

export type Bucket = "scans" | "avatars" | "crew-photos" | "bar-photos";

/** Ten-minute signed links, made on the server. */
const TTL_SECONDS = 600;

/** The storage key inside the bucket: scans.photo_path is stored as "scans/<uid>/<id>.jpg". */
export function storageKey(bucket: Bucket, path: string): string {
  return bucket === "scans" ? path.replace(/^scans\//, "") : path;
}

/** Signed URLs for many photos of one bucket in one call, keyed by the path as given. */
export async function signedUrls(bucket: Bucket, paths: (string | null | undefined)[]): Promise<Map<string, string>> {
  const unique = [...new Set(paths.filter((p): p is string => !!p))];
  const result = new Map<string, string>();
  if (unique.length === 0) return result;
  const keys = unique.map((p) => storageKey(bucket, p));
  const { data, error } = await service().storage.from(bucket).createSignedUrls(keys, TTL_SECONDS);
  if (error || !data) return result;
  data.forEach((item, index) => {
    if (item.signedUrl) result.set(unique[index], item.signedUrl);
  });
  return result;
}

export async function signedUrl(bucket: Bucket, path: string | null | undefined): Promise<string | null> {
  if (!path) return null;
  return (await signedUrls(bucket, [path])).get(path) ?? null;
}

/** Deletes storage objects after an RPC deleted their rows. A failure is logged, never shown as a failed action. */
export async function deleteObjects(objects: { bucket: string; path: string }[]): Promise<void> {
  const byBucket = new Map<string, string[]>();
  for (const o of objects) {
    if (!o?.bucket || !o?.path) continue;
    byBucket.set(o.bucket, [...(byBucket.get(o.bucket) ?? []), o.path]);
  }
  for (const [bucket, paths] of byBucket) {
    for (let i = 0; i < paths.length; i += 100) {
      const { error } = await service().storage.from(bucket).remove(paths.slice(i, i + 100));
      if (error) console.error(`deleting ${paths.length} object(s) from ${bucket} failed: ${error.message}`);
    }
  }
}
