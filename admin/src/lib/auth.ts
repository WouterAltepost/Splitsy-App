import "server-only";
import { cache } from "react";
import { redirect } from "next/navigation";
import { sessionClient } from "@/lib/supabase/session";
import { service } from "@/lib/supabase/service";
import { can, isRole, type Action, type Role } from "@/lib/permissions";

export interface Staff {
  id: string;
  email: string | null;
  username: string;
  displayName: string;
  avatarColor: string;
  role: Role;
}

/**
 * Who is signed in, and their portal role, checked against Supabase Auth (getUser validates the token with the
 * server) and staff_roles on every request. Null without a session or a role (or while suspended).
 */
export const getStaff = cache(async (): Promise<Staff | null> => {
  const supabase = await sessionClient();
  const { data, error } = await supabase.auth.getUser();
  if (error || !data.user) return null;
  const db = service();
  const [{ data: role }, { data: profile }] = await Promise.all([
    db.rpc("staff_role", { uid: data.user.id }),
    db.from("profiles").select("username, display_name, avatar_color").eq("id", data.user.id).maybeSingle(),
  ]);
  if (!isRole(role) || !profile) return null;
  return {
    id: data.user.id,
    email: data.user.email ?? null,
    username: profile.username,
    displayName: profile.display_name,
    avatarColor: profile.avatar_color,
    role,
  };
});

/** For pages: signed-in staff with this permission, else off to the login page (or the overview). */
export async function requireStaff(action: Action = "view"): Promise<Staff> {
  const staff = await getStaff();
  if (!staff) redirect("/login");
  if (!can(staff.role, action)) redirect("/?denied=1");
  return staff;
}

export class NotAllowedError extends Error {
  constructor() {
    super("not_allowed");
  }
}

/** For server actions: throws NotAllowedError unless the signed-in person may do this. */
export async function authorize(action: Action): Promise<Staff> {
  const staff = await getStaff();
  if (!staff || !can(staff.role, action)) throw new NotAllowedError();
  return staff;
}
