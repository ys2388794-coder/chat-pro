// Chat Pro — Cloudflare R2 presigned URL Edge Function.
// R2 credentials are server-side secrets only:
//   supabase secrets set R2_ACCOUNT_ID=... R2_ACCESS_KEY_ID=... R2_SECRET_ACCESS_KEY=... R2_BUCKET=chat-pro-media
// Deploy: supabase functions deploy r2-presign
//
// POST { action: "put", folder, fileName, contentType } -> { uploadUrl, key }
// POST { action: "get", key }                          -> { downloadUrl }

const encoder = new TextEncoder();

Deno.serve(async (req) => {
  if (req.method !== "POST") return json({ error: "method_not_allowed" }, 405);
  const account = Deno.env.get("R2_ACCOUNT_ID");
  const accessKey = Deno.env.get("R2_ACCESS_KEY_ID");
  const secretKey = Deno.env.get("R2_SECRET_ACCESS_KEY");
  const bucket = Deno.env.get("R2_BUCKET") ?? "chat-pro-media";
  if (!account || !accessKey || !secretKey) {
    return json({ error: "storage_not_configured" }, 503);
  }

  let body: Record<string, string>;
  try {
    body = await req.json();
  } catch {
    return json({ error: "bad_request" }, 400);
  }

  const host = `${account}.r2.cloudflarestorage.com`;
  const region = "auto";
  const service = "s3";
  const now = new Date();
  const amzDate = now.toISOString().replace(/[:-]|\.\d{3}/g, "");
  const dateStamp = amzDate.slice(0, 8);
  const expires = 900; // 15 minutes

  if (body.action === "put") {
    const key = `${sanitize(body.folder ?? "uploads")}/${Date.now()}_${sanitize(body.fileName ?? "file.bin")}`;
    const url = await presign({
      method: "PUT", host, bucket, key, region, service, accessKey, secretKey,
      amzDate, dateStamp, expires,
      signedHeaders: { host, "content-type": body.contentType ?? "application/octet-stream" },
      contentType: body.contentType,
    });
    return json({ uploadUrl: url, key });
  }
  if (body.action === "get" && body.key) {
    const url = await presign({
      method: "GET", host, bucket, key: body.key, region, service, accessKey, secretKey,
      amzDate, dateStamp, expires, signedHeaders: { host },
    });
    return json({ downloadUrl: url });
  }
  return json({ error: "bad_request" }, 400);
});

function sanitize(v: string) {
  return v.replace(/[^a-zA-Z0-9._-]/g, "_").slice(0, 120);
}

async function presign(opts: {
  method: string; host: string; bucket: string; key: string; region: string;
  service: string; accessKey: string; secretKey: string; amzDate: string;
  dateStamp: string; expires: number; signedHeaders: Record<string, string>;
  contentType?: string;
}) {
  const canonicalUri = `/${opts.bucket}/${opts.key.split("/").map(encodeURIComponent).join("/")}`;
  const credentialScope = `${opts.dateStamp}/${opts.region}/${opts.service}/aws4_request`;
  const headerNames = Object.keys(opts.signedHeaders).sort();
  const canonicalHeaders = headerNames.map((h) => `${h}:${opts.signedHeaders[h]}\n`).join("");
  const signedHeaderList = headerNames.join(";");

  const query = new URLSearchParams({
    "X-Amz-Algorithm": "AWS4-HMAC-SHA256",
    "X-Amz-Credential": `${opts.accessKey}/${credentialScope}`,
    "X-Amz-Date": opts.amzDate,
    "X-Amz-Expires": String(opts.expires),
    "X-Amz-SignedHeaders": signedHeaderList,
  });
  const canonicalRequest = [
    opts.method, canonicalUri, query.toString(), canonicalHeaders, signedHeaderList, "UNSIGNED-PAYLOAD",
  ].join("\n");

  const stringToSign = [
    "AWS4-HMAC-SHA256", opts.amzDate, credentialScope, await sha256Hex(canonicalRequest),
  ].join("\n");

  const kDate = await hmac(encoder.encode(`AWS4${opts.secretKey}`), opts.dateStamp);
  const kRegion = await hmac(kDate, opts.region);
  const kService = await hmac(kRegion, opts.service);
  const kSigning = await hmac(kService, "aws4_request");
  const signature = toHex(await hmac(kSigning, stringToSign));

  return `https://${opts.host}${canonicalUri}?${query.toString()}&X-Amz-Signature=${signature}`;
}

async function sha256Hex(text: string) {
  const digest = await crypto.subtle.digest("SHA-256", encoder.encode(text));
  return toHex(new Uint8Array(digest));
}
async function hmac(key: Uint8Array, text: string) {
  const cryptoKey = await crypto.subtle.importKey("raw", key, { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  return new Uint8Array(await crypto.subtle.sign("HMAC", cryptoKey, encoder.encode(text)));
}
function toHex(bytes: Uint8Array) {
  return [...bytes].map((b) => b.toString(16).padStart(2, "0")).join("");
}
function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}
