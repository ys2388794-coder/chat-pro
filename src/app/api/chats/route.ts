import { eq, inArray, sql } from "drizzle-orm";
import { db } from "@/db";
import { blocks, chatPins, nicknames, users } from "@/db/schema";
import { bad, getCurrentUser } from "@/lib/auth";

export const dynamic = "force-dynamic";

type LastRow = {
  partner: number;
  id: number;
  sender_id: number;
  ciphertext: string;
  iv: string;
  created_at: string | Date;
};

function dayStr(d: Date) {
  return d.toISOString().slice(0, 10);
}

function computeStreak(days: string[]): number {
  // days sorted desc, "YYYY-MM-DD" (UTC) on which BOTH people wrote
  if (!days.length) return 0;
  const today = new Date();
  const todayS = dayStr(today);
  const yest = dayStr(new Date(today.getTime() - 86400_000));
  if (days[0] !== todayS && days[0] !== yest) return 0;
  let streak = 1;
  for (let i = 1; i < days.length; i++) {
    const prev = new Date(days[i - 1] + "T00:00:00Z").getTime();
    const cur = new Date(days[i] + "T00:00:00Z").getTime();
    if (prev - cur === 86400_000) streak++;
    else break;
  }
  return streak;
}

export async function GET() {
  const me = await getCurrentUser();
  if (!me) return bad("Unauthorized", 401);

  const lastRes = await db.execute<LastRow>(sql`
    select distinct on (partner) partner, id, sender_id, ciphertext, iv, created_at from (
      select m.*, case when m.sender_id = ${me.id} then m.recipient_id else m.sender_id end as partner
      from messages m where m.sender_id = ${me.id} or m.recipient_id = ${me.id}
    ) t order by partner, id desc`);

  const streakRes = await db.execute<{ partner: number; d: string }>(sql`
    select partner, d from (
      select case when sender_id = ${me.id} then recipient_id else sender_id end as partner,
             to_char(created_at at time zone 'UTC', 'YYYY-MM-DD') as d, sender_id
      from messages where sender_id = ${me.id} or recipient_id = ${me.id}
    ) t group by partner, d having count(distinct sender_id) = 2 order by partner, d desc`);

  const pins = await db.select().from(chatPins).where(eq(chatPins.userId, me.id));
  const nicks = await db.select().from(nicknames).where(eq(nicknames.ownerId, me.id));
  const blockRows = await db.select().from(blocks).where(eq(blocks.userId, me.id));

  const lastMap = new Map<number, LastRow>();
  for (const r of lastRes.rows) lastMap.set(Number(r.partner), r);
  const ids = new Set<number>([...lastMap.keys(), ...pins.map((p) => p.contactId)]);

  const streakDays = new Map<number, string[]>();
  for (const r of streakRes.rows) {
    const k = Number(r.partner);
    streakDays.set(k, [...(streakDays.get(k) ?? []), r.d]);
  }

  let people: {
    id: number;
    username: string;
    displayName: string;
    avatar: string;
    mood: string;
    bio: string;
    publicKey: string;
  }[] = [];
  if (ids.size) {
    people = await db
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
      .where(inArray(users.id, [...ids]));
  }

  const pinSet = new Set(pins.map((p) => p.contactId));
  const nickMap = new Map(nicks.map((n) => [n.contactId, n.nickname]));
  const blockSet = new Set(blockRows.map((b) => b.blockedId));

  const chats = people
    .map((u) => {
      const l = lastMap.get(u.id);
      return {
        user: u,
        nickname: nickMap.get(u.id) ?? null,
        pinned: pinSet.has(u.id),
        blocked: blockSet.has(u.id),
        streak: computeStreak(streakDays.get(u.id) ?? []),
        last: l
          ? {
              id: Number(l.id),
              senderId: Number(l.sender_id),
              ciphertext: l.ciphertext,
              iv: l.iv,
              createdAt: new Date(l.created_at).toISOString(),
            }
          : null,
      };
    })
    .sort((a, b) => {
      if (a.pinned !== b.pinned) return a.pinned ? -1 : 1;
      return (b.last?.id ?? 0) - (a.last?.id ?? 0);
    });

  return Response.json({ me, chats });
}
