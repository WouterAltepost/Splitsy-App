// Monthly spend caps (phase 10): founders change them in the portal (table spend_caps). The value in each function's
// config.ts stays the default, used when the table has no row or can't be read, so a hiccup never lifts a cap.

/** The part of the Supabase client this needs. */
interface CapReader {
  from(table: string): {
    select(columns: string): {
      eq(column: string, value: string): {
        maybeSingle(): PromiseLike<{ data: { cap: number | string | null } | null; error: { message: string } | null }>;
      };
    };
  };
}

export type CapKind = "scan" | "cell_research" | "bar_report_check" | "google_photo" | "google_details" | "google_search";

/** `admin` is the function's service-role Supabase client (typed loosely: its generics are too deep to match). */
export async function spendCap(admin: unknown, kind: CapKind, fallback: number): Promise<number> {
  try {
    const { data, error } = await (admin as CapReader).from("spend_caps").select("cap").eq("kind", kind).maybeSingle();
    if (error) {
      console.error(`reading the ${kind} cap failed, using the default: ${error.message}`);
      return fallback;
    }
    const cap = Number(data?.cap);
    return data && Number.isFinite(cap) && cap >= 0 ? cap : fallback;
  } catch (e) {
    console.error(`reading the ${kind} cap failed, using the default: ${e instanceof Error ? e.message : e}`);
    return fallback;
  }
}
