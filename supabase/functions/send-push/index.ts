// Chat Pro — OneSignal push fan-out (Supabase Edge Function).
//
// Invoked by Database Webhooks on INSERT into public.messages and
// public.call_signals. Sends a OneSignal push to the recipient's
// external id (their Clerk user id, registered via OneSignal.login).
//
// Required secret: ONESIGNAL_REST_API_KEY (server-side only).
// App id is public config passed via ONESIGNAL_APP_ID env or default.

import { serve } from "https://deno.land/std@0.224.0/http/server.ts";

const ONESIGNAL_APP_ID = Deno.env.get("ONESIGNAL_APP_ID") ?? "";
const ONESIGNAL_REST_API_KEY = Deno.env.get("ONESIGNAL_REST_API_KEY") ?? "";

async function sendPush(
  externalUserIds: string[],
  title: string,
  body: string,
  data: Record<string, unknown>,
) {
  if (!ONESIGNAL_APP_ID || !ONESIGNAL_REST_API_KEY) {
    return new Response("OneSignal is not configured", { status: 503 });
  }
  const res = await fetch("https://api.onesignal.com/notifications", {
    method: "POST",
    headers: {
      "Authorization": `Key ${ONESIGNAL_REST_API_KEY}`,
      "Content-Type": "application/json",
    },
    body: JSON.stringify({
      app_id: ONESIGNAL_APP_ID,
      include_aliases: { external_id: externalUserIds },
      target_channel: "push",
      headings: { en: title },
      contents: { en: body },
      data,
    }),
  });
  const text = await res.text();
  return new Response(text, {
    status: res.status,
    headers: { "Content-Type": "application/json" },
  });
}

serve(async (req: Request) => {
  try {
    const payload = await req.json();
    const record = payload?.record ?? payload;
    const table = payload?.table ?? "";

    // New chat message -> notify the recipient.
    if (table === "messages" || record?.conversation_id && record?.sender_id) {
      const recipient = record.recipient_id ?? record.peer_id;
      if (!recipient || recipient === record.sender_id) {
        return new Response("no recipient", { status: 200 });
      }
      const body =
        record.type && record.type !== "text"
          ? `Sent a ${record.type}`
          : (record.body ?? "New message");
      return await sendPush(
        [String(recipient)],
        record.sender_name ?? "Chat Pro",
        String(body).slice(0, 140),
        { type: "message", conversationId: record.conversation_id },
      );
    }

    // Incoming call signal -> high-priority call push.
    if (table === "call_signals" || record?.kind === "call-offer") {
      const callee = record.to_user_id ?? record.callee_id;
      if (!callee) return new Response("no callee", { status: 200 });
      return await sendPush(
        [String(callee)],
        "Incoming call",
        record.call_type === "video" ? "Incoming video call" : "Incoming voice call",
        { type: "call", from: record.from_user_id },
      );
    }

    return new Response("ignored", { status: 200 });
  } catch (e) {
    return new Response(`error: ${e}`, { status: 400 });
  }
});
