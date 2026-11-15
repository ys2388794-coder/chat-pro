import { eq } from "drizzle-orm";
import { db } from "@/db";
import { users } from "@/db/schema";
import { bad, getCurrentUser } from "@/lib/auth";

export const dynamic = "force-dynamic";

export async function GET() {
  const me = await getCurrentUser();
  if (!me) return bad("Unauthorized", 401);
  return Response.json({ me });
}

export async function PATCH(req: Request) {
  const me = await getCurrentUser();
  if (!me) return bad("Unauthorized", 401);
  const b = await req.json().catch(() => ({}));
  const patch: Partial<{ displayName: string; bio: string; mood: string; avatar: string }> = {};
  if (typeof b.displayName === "string" && b.displayName.trim()) patch.displayName = b.displayName.trim().slice(0, 40);
  if (typeof b.bio === "string") patch.bio = b.bio.slice(0, 160);
  if (typeof b.mood === "string") patch.mood = b.mood.slice(0, 40);
  if (typeof b.avatar === "string") patch.avatar = b.avatar.slice(0, 8);
  if (Object.keys(patch).length) await db.update(users).set(patch).where(eq(users.id, me.id));
  return Response.json({ ok: true });
}
