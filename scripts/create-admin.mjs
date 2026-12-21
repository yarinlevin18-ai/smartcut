// Creates (or updates the password of) an admin user and adds it to
// public.admins (migration 010).
//
// Usage:
//   ADMIN_EMAIL=you@example.com ADMIN_PASSWORD='a long password' node scripts/create-admin.mjs
//
// Reads NEXT_PUBLIC_SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY from .env.local.
// The password is never printed.
import { createClient } from "@supabase/supabase-js";
import fs from "node:fs";
import path from "node:path";

const MIN_PASSWORD_LENGTH = 12;

const envPath = path.resolve(process.cwd(), ".env.local");
const envText = fs.readFileSync(envPath, "utf8");
const env = Object.fromEntries(
  envText
    .split(/\r?\n/)
    .filter((l) => l && !l.startsWith("#") && l.includes("="))
    .map((l) => {
      const i = l.indexOf("=");
      return [l.slice(0, i).trim(), l.slice(i + 1).trim().replace(/^["']|["']$/g, "")];
    }),
);

const url = env.NEXT_PUBLIC_SUPABASE_URL;
const serviceKey = env.SUPABASE_SERVICE_ROLE_KEY;
if (!url || !serviceKey) {
  console.error("Missing NEXT_PUBLIC_SUPABASE_URL or SUPABASE_SERVICE_ROLE_KEY in .env.local");
  process.exit(1);
}

const email = (process.env.ADMIN_EMAIL ?? "").trim();
const password = process.env.ADMIN_PASSWORD ?? "";
if (!email || !email.includes("@")) {
  console.error("Set ADMIN_EMAIL to the admin's email address.");
  process.exit(1);
}
if (password.length < MIN_PASSWORD_LENGTH) {
  console.error(`Set ADMIN_PASSWORD (at least ${MIN_PASSWORD_LENGTH} characters).`);
  process.exit(1);
}

const admin = createClient(url, serviceKey, {
  auth: { persistSession: false, autoRefreshToken: false },
});

async function findUserByEmail(target) {
  const wanted = target.toLowerCase();
  for (let page = 1; page <= 50; page++) {
    const { data, error } = await admin.auth.admin.listUsers({ page, perPage: 200 });
    if (error) throw error;
    const hit = data.users.find((u) => (u.email ?? "").toLowerCase() === wanted);
    if (hit) return hit;
    if (data.users.length < 200) return null;
  }
  return null;
}

let userId;
let action;
const { data: created, error: createErr } = await admin.auth.admin.createUser({
  email,
  password,
  email_confirm: true,
});

if (!createErr) {
  userId = created.user.id;
  action = "created";
} else if (/already (been )?registered|already exists/i.test(createErr.message)) {
  const existing = await findUserByEmail(email);
  if (!existing) {
    console.error("User reportedly exists but could not be found:", createErr.message);
    process.exit(1);
  }
  const { error: updErr } = await admin.auth.admin.updateUserById(existing.id, { password });
  if (updErr) {
    console.error("Password update failed:", updErr.message);
    process.exit(1);
  }
  userId = existing.id;
  action = "updated";
} else {
  console.error("Create failed:", createErr.message);
  process.exit(1);
}

const { error: adminErr } = await admin
  .from("admins")
  .upsert({ user_id: userId }, { onConflict: "user_id" });
if (adminErr) {
  console.error("Could not add user to public.admins (did you run migration 010?):", adminErr.message);
  process.exit(1);
}

console.log(JSON.stringify({ [action]: true, email, userId, admin: true }, null, 2));
