import { and, ilike, ne, or } from "drizzle-orm";
import { db } from "@/db";
import { users } from "@/db/schema";
import { bad, getCurrentUser } from "@/lib/auth";

export const dynamic = "force-dynamic";

export async function GET(req: Request) {
  const me = await getCurrentUser();
  if (!me) return bad("Unauthorized", 401);
  const q = (new URL(req.url).searchParams.get("q") ?? "").trim().replace(/^@/, "").replace(/[%_]/g, "");
  if (q.length < 1) return Response.json({ users: [] });
  const rows = await db
    .select({
      id: users.id,
      username: users.username,
      displayName: users.displayName,
      avatar: users.avatar,
      mood: users.mood,
      publicKey: users.publicKey,
    })
    .from(users)
    .where(and(ne(users.id, me.id), or(ilike(users.username, `${q}%`), ilike(users.displayName, `${q}%`))))
    .limit(10);
  return Response.json({ users: rows });
}
