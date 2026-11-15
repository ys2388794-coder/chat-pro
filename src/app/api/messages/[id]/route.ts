import { and, eq, or } from "drizzle-orm";
import { db } from "@/db";
import { messages, starredMessages } from "@/db/schema";
import { bad, getCurrentUser } from "@/lib/auth";

export const dynamic = "force-dynamic";

async function ownMessage(id: number, userId: number) {
  const [m] = await db
    .select()
    .from(messages)
    .where(and(eq(messages.id, id), or(eq(messages.senderId, userId), eq(messages.recipientId, userId))))
    .limit(1);
  return m;
}

// PATCH {starred?: boolean, pinned?: boolean}
export async function PATCH(req: Request, ctx: { params: Promise<{ id: string }> }) {
  const me = await getCurrentUser();
  if (!me) return bad("Unauthorized", 401);
  const id = Number((await ctx.params).id);
  const m = Number.isInteger(id) ? await ownMessage(id, me.id) : null;
  if (!m) return bad("Not found", 404);
  const b = await req.json().catch(() => ({}));

  if (typeof b.starred === "boolean") {
    if (b.starred) {
      await db.insert(starredMessages).values({ userId: me.id, messageId: id }).onConflictDoNothing();
    } else {
      await db
        .delete(starredMessages)
        .where(and(eq(starredMessages.userId, me.id), eq(starredMessages.messageId, id)));
    }
  }
  if (typeof b.pinned === "boolean") {
    await db.update(messages).set({ pinned: b.pinned }).where(eq(messages.id, id));
  }
  return Response.json({ ok: true });
}

// DELETE — only the sender can delete their message
export async function DELETE(_req: Request, ctx: { params: Promise<{ id: string }> }) {
  const me = await getCurrentUser();
  if (!me) return bad("Unauthorized", 401);
  const id = Number((await ctx.params).id);
  if (!Number.isInteger(id)) return bad("Invalid id");
  await db.delete(messages).where(and(eq(messages.id, id), eq(messages.senderId, me.id)));
  return Response.json({ ok: true });
}
