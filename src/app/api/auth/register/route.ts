import { eq } from "drizzle-orm";
import { db } from "@/db";
import { users } from "@/db/schema";
import { bad, createSession, hashPassword, USERNAME_RE } from "@/lib/auth";

export const dynamic = "force-dynamic";

export async function POST(req: Request) {
  const body = await req.json().catch(() => null);
  const username = String(body?.username ?? "").trim().toLowerCase().replace(/^@/, "");
  const displayName = String(body?.displayName ?? "").trim().slice(0, 40) || username;
  const password = String(body?.password ?? "");
  const publicKey = String(body?.publicKey ?? "");

  if (!USERNAME_RE.test(username)) return bad("Username: 3-24 chars, a-z 0-9 _ .");
  if (password.length < 8) return bad("Password must be at least 8 characters");
  if (!publicKey || publicKey.length > 1000) return bad("Missing public key");

  const exists = await db.select({ id: users.id }).from(users).where(eq(users.username, username)).limit(1);
  if (exists.length) return bad("Username already taken", 409);

  const [u] = await db
    .insert(users)
    .values({ username, displayName, passwordHash: hashPassword(password), publicKey })
    .returning({ id: users.id });
  await createSession(u.id);
  return Response.json({ ok: true });
}
