import { eq } from "drizzle-orm";
import { db } from "@/db";
import { users } from "@/db/schema";
import { bad, createSession, verifyPassword } from "@/lib/auth";

export const dynamic = "force-dynamic";

export async function POST(req: Request) {
  const body = await req.json().catch(() => null);
  const username = String(body?.username ?? "").trim().toLowerCase().replace(/^@/, "");
  const password = String(body?.password ?? "");
  const publicKey = body?.publicKey ? String(body.publicKey) : "";

  const [u] = await db.select().from(users).where(eq(users.username, username)).limit(1);
  if (!u || !verifyPassword(password, u.passwordHash)) return bad("Invalid username or password", 401);

  // New device (no local private key) → client generated a fresh key pair.
  if (publicKey && publicKey !== u.publicKey && publicKey.length < 1000) {
    await db.update(users).set({ publicKey }).where(eq(users.id, u.id));
  }
  await createSession(u.id);
  return Response.json({ ok: true });
}
