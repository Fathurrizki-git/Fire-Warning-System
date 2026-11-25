import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2.49.4";

interface ServiceAccount {
  project_id: string;
  client_email: string;
  private_key: string;
}

interface VerifiedDispatch {
  event_id: string;
  device_id: string;
  device_name: string;
  device_code: string;
  previous_status: string | null;
  new_status: string;
  trigger_reason: string;
  temperature_c: number;
  flame_voltage: number;
  smoke_voltage: number;
  humidity_rh: number;
  created_at: string;
  tokens: string[];
}

function toBase64Url(input: Uint8Array | string): string {
  const bytes =
    typeof input === "string" ? new TextEncoder().encode(input) : input;
  let binary = "";
  for (let i = 0; i < bytes.byteLength; i++) {
    binary += String.fromCharCode(bytes[i]);
  }
  return btoa(binary).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

async function getFcmAccessToken(sa: ServiceAccount): Promise<string> {
  const pemContents = sa.private_key
    .replace(/-----BEGIN PRIVATE KEY-----/g, "")
    .replace(/-----END PRIVATE KEY-----/g, "")
    .replace(/\s+/g, "");

  const binaryDerString = atob(pemContents);
  const binaryDer = new Uint8Array(binaryDerString.length);
  for (let i = 0; i < binaryDerString.length; i++) {
    binaryDer[i] = binaryDerString.charCodeAt(i);
  }

  const cryptoKey = await crypto.subtle.importKey(
    "pkcs8",
    binaryDer.buffer,
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
    false,
    ["sign"],
  );

  const nowSec = Math.floor(Date.now() / 1000);
  const header = toBase64Url(JSON.stringify({ alg: "RS256", typ: "JWT" }));
  const payload = toBase64Url(
    JSON.stringify({
      iss: sa.client_email,
      scope: "https://www.googleapis.com/auth/firebase.messaging",
      aud: "https://oauth2.googleapis.com/token",
      iat: nowSec,
      exp: nowSec + 3600,
    }),
  );

  const signingInput = `${header}.${payload}`;
  const signature = await crypto.subtle.sign(
    "RSASSA-PKCS1-v1_5",
    cryptoKey,
    new TextEncoder().encode(signingInput),
  );

  const assertion = `${signingInput}.${toBase64Url(new Uint8Array(signature))}`;
  const tokenRes = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion,
    }),
  });

  if (!tokenRes.ok) {
    const errText = await tokenRes.text();
    throw new Error(`Gagal meminta Google OAuth2 token: ${errText}`);
  }

  const tokenJson = await tokenRes.json();
  return tokenJson.access_token as string;
}

function buildTitleForStatus(status: string, deviceName: string): string {
  switch (status) {
    case "KEBAKARAN":
      return `DARURAT KEBAKARAN - ${deviceName}`;
    case "WASPADA":
      return `PERINGATAN WASPADA - ${deviceName}`;
    case "FAULT":
      return `GANGGUAN SENSOR - ${deviceName}`;
    case "OFFLINE":
      return `PERANGKAT OFFLINE - ${deviceName}`;
    default:
      return `Status ${status} - ${deviceName}`;
  }
}

Deno.serve(async (req: Request) => {
  if (req.method !== "POST") {
    return new Response(JSON.stringify({ error: "Method not allowed" }), {
      status: 405,
      headers: { "Content-Type": "application/json" },
    });
  }

  try {
    const webhookSecret = req.headers.get("x-efw-webhook-secret") ?? "";
    const body = await req.json().catch(() => ({}));
    const eventId = typeof body?.event_id === "string" ? body.event_id : "";

    if (!eventId || !webhookSecret) {
      return new Response(
        JSON.stringify({ error: "Missing event_id or webhook secret" }),
        { status: 401, headers: { "Content-Type": "application/json" } },
      );
    }

    const supabaseUrl = Deno.env.get("SUPABASE_URL")!;
    const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
    const supabase = createClient(supabaseUrl, serviceRoleKey, {
      auth: { persistSession: false },
    });

    const { data, error } = await supabase.rpc("verify_push_dispatch", {
      p_event_id: eventId,
      p_secret: webhookSecret,
    });

    if (error || !data) {
      return new Response(
        JSON.stringify({ error: error?.message ?? "Unauthorized dispatch" }),
        { status: 401, headers: { "Content-Type": "application/json" } },
      );
    }

    const dispatch = data as VerifiedDispatch;
    const tokens = Array.isArray(dispatch.tokens) ? dispatch.tokens : [];

    if (tokens.length === 0) {
      return new Response(
        JSON.stringify({
          ok: true,
          dispatched: 0,
          note: "Belum ada perangkat Android yang terdaftar di push_tokens.",
        }),
        { status: 200, headers: { "Content-Type": "application/json" } },
      );
    }

    const rawSa = Deno.env.get("FCM_SERVICE_ACCOUNT_JSON");
    if (!rawSa) {
      return new Response(
        JSON.stringify({
          ok: true,
          dispatched: 0,
          note: "Secret FCM_SERVICE_ACCOUNT_JSON belum disetel pada Edge Function.",
        }),
        { status: 200, headers: { "Content-Type": "application/json" } },
      );
    }

    const serviceAccount = JSON.parse(rawSa) as ServiceAccount;
    const accessToken = await getFcmAccessToken(serviceAccount);
    const fcmEndpoint = `https://fcm.googleapis.com/v1/projects/${serviceAccount.project_id}/messages:send`;

    const title = buildTitleForStatus(dispatch.new_status, dispatch.device_name);
    let sentCount = 0;
    const fcmErrors: string[] = [];

    await Promise.all(
      tokens.map(async (fcmToken) => {
        const res = await fetch(fcmEndpoint, {
          method: "POST",
          headers: {
            Authorization: `Bearer ${accessToken}`,
            "Content-Type": "application/json",
          },
          body: JSON.stringify({
            message: {
              token: fcmToken,
              notification: {
                title,
                body: dispatch.trigger_reason,
              },
              data: {
                event_id: String(dispatch.event_id),
                device_id: String(dispatch.device_id),
                device_name: String(dispatch.device_name),
                new_status: String(dispatch.new_status),
                trigger_reason: String(dispatch.trigger_reason),
              },
              android: {
                priority: "HIGH",
                notification: {
                  channel_id: "early_fire_alarm_v2",
                  notification_priority: "PRIORITY_MAX",
                  visibility: "PUBLIC",
                  default_sound: true,
                  vibrate_timings: ["0s", "0.6s", "0.25s", "0.6s", "0.25s", "0.8s"],
                },
              },
            },
          }),
        });

        if (res.ok) {
          sentCount++;
        } else {
          const errBody = await res.text();
          fcmErrors.push(`HTTP ${res.status}: ${errBody.slice(0, 240)}`);
          if (errBody.includes("UNREGISTERED") || res.status === 404) {
            await supabase
              .from("push_tokens")
              .update({ is_active: false, updated_at: new Date().toISOString() })
              .eq("fcm_token", fcmToken);
          }
        }
      }),
    );

    return new Response(
      JSON.stringify({
        ok: true,
        event_id: dispatch.event_id,
        status: dispatch.new_status,
        dispatched: sentCount,
        total_tokens: tokens.length,
        errors: fcmErrors.length > 0 ? fcmErrors : undefined,
      }),
      { status: 200, headers: { "Content-Type": "application/json" } },
    );
  } catch (err) {
    const message = err instanceof Error ? err.message : String(err);
    return new Response(JSON.stringify({ error: message }), {
      status: 500,
      headers: { "Content-Type": "application/json" },
    });
  }
});
