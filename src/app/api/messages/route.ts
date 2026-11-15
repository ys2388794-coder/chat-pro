import { and, desc, eq, inArray, or } from "drizzle-orm";
import { db } from "@/db";
import { blocks, messages, nicknames, starredMessages, users } from "@/db/schema";
import { bad, getCurrentUser } from "@/lib/auth";

export const dynamic = "force-dynamic";

export async function GET(req: Request) {
  const me = await getCurrentUser();
  if (!me) return bad("Unauthorized", 401);
  const withId = Number(new URL(req.url).searchParams.get("with"));
  if (!Number.isInteger(withId)) return bad("Missing 'with'");

  const [partner] = await db
    .select({
      id: users.id,
      username: users.username,
      displayName: users.displayName,
      avatar: users.avatar,
      mood: users.mood,
      bio: users.bio,
      publicKey: users.publicKey,
    })
    .from(users)
    .where(eq(users.id, withId))
    .limit(1);
  if (!partner) return bad("User not found", 404);

  const rows = await db
    .select()
    .from(messages)
    .where(
      or(
        and(eq(messages.senderId, me.id), eq(messages.recipientId, withId)),
        and(eq(messages.senderId, withId), eq(messages.recipientId, me.id)),
      ),
    )
    .orderBy(desc(messages.id))
    .limit(500);
  rows.reverse();

  const ids = rows.map((r) => r.id);
  const stars = ids.length
    ? await db
        .select()
        .from(starredMessages)
        .where(and(eq(starredMessages.userId, me.id), inArray(starredMessages.messageId, ids)))
    : [];
  const starSet = new Set(stars.map((s) => s.messageId));

  const [nick] = await db
    .select()
    .from(nicknames)
    .where(and(eq(nicknames.ownerId, me.id), eq(nicknames.contactId, withId)))
    .limit(1);
  const [blocked] = await db
    .select()
    .from(blocks)
    .where(and(eq(blocks.userId, me.id), eq(blocks.blockedId, withId)))
    .limit(1);

  return Response.json({
    partner,
    nickname: nick?.nickname ?? null,
    blocked: !!blocked,
    messages: rows.map((m) => ({
      id: m.id,
      senderId: m.senderId,
      ciphertext: m.ciphertext,
      iv: m.iv,
      pinned: m.pinned,
      starred: starSet.has(m.id),
      createdAt: m.createdAt.toISOString(),
    })),
  });
}

export async function POST(req: Request) {
  const me = await getCurrentUser();
  if (!me) return bad("Unauthorized", 401);
  const b = await req.json().catch(() => null);
  const to = Number(b?.to);
  const ciphertext = String(b?.ciphertext ?? "");
  const iv = String(b?.iv ?? "");
  if (!Number.isInteger(to) || to === me.id) return bad("Invalid recipient");
  if (!ciphertext || ciphertext.length > 12000 || !iv || iv.length > 64) return bad("Invalid payload");

  const [target] = await db.select({ id: users.id }).from(users).where(eq(users.id, to)).limit(1);
  if (!target) return bad("User not found", 404);

  const blockedEither = await db
    .select()
    .from(blocks)
    .where(
      or(
        and(eq(blocks.userId, to), eq(blocks.blockedId, me.id)),
        and(eq(blocks.userId, me.id), eq(blocks.blockedId, to)),
      ),
    )
    .limit(1);
  if (blockedEither.length) return bad("You can't message this user", 403);

  const [row] = await db
    .insert(messages)
    .values({ senderId: me.id, recipientId: to, ciphertext, iv })
    .returning({ id: messages.id });
  return Response.json({ id: row.id });
}
