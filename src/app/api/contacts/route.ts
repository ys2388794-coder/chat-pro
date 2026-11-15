import { and, eq } from "drizzle-orm";
import { db } from "@/db";
import { blocks, chatPins, nicknames, reports } from "@/db/schema";
import { bad, getCurrentUser } from "@/lib/auth";

export const dynamic = "force-dynamic";

// POST { action: 'pin'|'unpin'|'nickname'|'block'|'unblock'|'report', contactId, nickname?, reason? }
export async function POST(req: Request) {
  const me = await getCurrentUser();
  if (!me) return bad("Unauthorized", 401);
  const b = await req.json().catch(() => null);
  const contactId = Number(b?.contactId);
  if (!Number.isInteger(contactId) || contactId === me.id) return bad("Invalid contact");

  switch (b.action) {
    case "pin":
      await db.insert(chatPins).values({ userId: me.id, contactId }).onConflictDoNothing();
      break;
    case "unpin":
      await db.delete(chatPins).where(and(eq(chatPins.userId, me.id), eq(chatPins.contactId, contactId)));
      break;
    case "nickname": {
      const nickname = String(b.nickname ?? "").trim().slice(0, 40);
      if (!nickname) {
        await db.delete(nicknames).where(and(eq(nicknames.ownerId, me.id), eq(nicknames.contactId, contactId)));
      } else {
        await db
          .insert(nicknames)
          .values({ ownerId: me.id, contactId, nickname })
          .onConflictDoUpdate({ target: [nicknames.ownerId, nicknames.contactId], set: { nickname } });
      }
      break;
    }
    case "block":
      await db.insert(blocks).values({ userId: me.id, blockedId: contactId }).onConflictDoNothing();
      break;
    case "unblock":
      await db.delete(blocks).where(and(eq(blocks.userId, me.id), eq(blocks.blockedId, contactId)));
      break;
    case "report": {
      const reason = String(b.reason ?? "").trim().slice(0, 500);
      if (!reason) return bad("Reason required");
      await db.insert(reports).values({ reporterId: me.id, targetId: contactId, reason });
      break;
    }
    default:
      return bad("Unknown action");
  }
  return Response.json({ ok: true });
}
