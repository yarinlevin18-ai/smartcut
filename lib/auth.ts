import { createClient } from "./supabase";

/**
 * Throws unless the caller is signed in AND listed in public.admins.
 * Being signed in is not enough: anyone can create a Supabase Auth user.
 * is_admin() is a SECURITY DEFINER function (migration 010) so the
 * cookie-bound client can call it without read access to the admins table.
 */
export async function requireAdmin(): Promise<string> {
  const supabase = await createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();

  if (!user) {
    throw new Error("Unauthorized");
  }

  const { data: isAdmin, error } = await supabase.rpc("is_admin");
  if (error || isAdmin !== true) {
    throw new Error("Unauthorized");
  }

  return user.id;
}
