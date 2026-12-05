// Username sign-in, server side.
//
// The app used to call a database function that returned the email address for
// a username. That made every account's address readable by any client with
// the anon key, so the function is now service-role only and this function is
// the only way in: it resolves the username, signs the password in against
// GoTrue and returns the session. The client never sees an email.
//
// Deploy (a live change, not part of the migration):
//   supabase functions deploy username-signin
// Uses the built-in secrets SUPABASE_URL, SUPABASE_ANON_KEY,
// SUPABASE_SERVICE_ROLE_KEY. No extra secrets.

import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, 'Content-Type': 'application/json' },
  });
}

Deno.serve(async (req: Request) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders });
  if (req.method !== 'POST') return json({ error: 'method_not_allowed' }, 405);

  let body: { username?: unknown; password?: unknown };
  try {
    body = await req.json();
  } catch {
    return json({ error: 'bad_request' }, 400);
  }

  const username = String(body?.username ?? '')
    .trim()
    .toLowerCase()
    .replace(/^@/, '');
  const password = String(body?.password ?? '');
  if (!/^[a-z0-9_.]{3,24}$/.test(username) || password.length === 0) {
    // Same answer for a malformed username and a wrong password.
    return json({ error: 'invalid_credentials' }, 401);
  }

  const url = Deno.env.get('SUPABASE_URL');
  const anonKey = Deno.env.get('SUPABASE_ANON_KEY');
  const serviceKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
  if (!url || !anonKey || !serviceKey) return json({ error: 'server_error' }, 500);

  const admin = createClient(url, serviceKey, { auth: { persistSession: false } });

  // Rate limit before doing any work: 10 attempts per 15 minutes per
  // address+username pair. Counters live in auth_attempts, service role only.
  const ip = req.headers.get('x-forwarded-for')?.split(',')[0]?.trim() ?? 'unknown';
  const { data: limited, error: limitError } = await admin.rpc('auth_rate_limited', {
    p_key: `signin:${ip}:${username}`,
    p_limit: 10,
    p_window: '15 minutes',
  });
  if (limitError) return json({ error: 'server_error' }, 500);
  if (limited === true) return json({ error: 'rate_limited' }, 429);

  const { data: email, error: lookupError } = await admin.rpc('email_for_username', {
    p_username: username,
  });
  if (lookupError) return json({ error: 'server_error' }, 500);
  if (!email) return json({ error: 'invalid_credentials' }, 401);

  const res = await fetch(`${url}/auth/v1/token?grant_type=password`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', apikey: anonKey },
    body: JSON.stringify({ email, password }),
  });
  if (!res.ok) return json({ error: 'invalid_credentials' }, 401);

  const session = await res.json();
  if (!session?.refresh_token) return json({ error: 'invalid_credentials' }, 401);

  // No email in the response.
  return json({
    access_token: session.access_token,
    refresh_token: session.refresh_token,
    expires_in: session.expires_in,
    token_type: session.token_type ?? 'bearer',
  });
});
