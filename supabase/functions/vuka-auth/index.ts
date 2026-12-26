import { createClient } from "npm:@supabase/supabase-js@2.49.8";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const SUPABASE_ANON_KEY = Deno.env.get("SUPABASE_ANON_KEY") || Deno.env.get("SUPABASE_PUBLISHABLE_KEY")!;
const SUPABASE_SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") || Deno.env.get("SUPABASE_SECRET_KEY")!;
const RATE_SECRET = Deno.env.get("VUKA_AUTH_RATE_SECRET")!;

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Content-Type": "application/json",
};

const admin = createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY, {
  auth: { persistSession: false, autoRefreshToken: false, detectSessionInUrl: false },
});

function reply(status: number, body: Record<string, unknown>) {
  return new Response(JSON.stringify(body), { status, headers: corsHeaders });
}

function cleanText(value: unknown, max = 100): string {
  return String(value ?? "").trim().slice(0, max);
}

function validatePin(value: unknown): string {
  const pin = String(value ?? "").trim();
  if (!/^\d{8}$/.test(pin)) throw new Error("PIN must be exactly 8 digits.");
  if (/^(\d)\1{7}$/.test(pin) || [
    "01234567", "12345678", "23456789", "98765432", "87654321", "76543210",
  ].includes(pin)) throw new Error("Choose a less predictable 8-digit PIN.");
  return pin;
}

function publicClient() {
  return createClient(SUPABASE_URL, SUPABASE_ANON_KEY, {
    auth: { persistSession: false, autoRefreshToken: false, detectSessionInUrl: false },
  });
}

function normalizeIdentifier(value: unknown): string {
  const id = cleanText(value, 40).toUpperCase();
  if (!/^[A-Z0-9-]{5,40}$/.test(id)) throw new Error("Enter a valid VUKA ID.");
  return id;
}

async function hmacKey(value: string): Promise<string> {
  const key = await crypto.subtle.importKey(
    "raw", new TextEncoder().encode(RATE_SECRET), { name: "HMAC", hash: "SHA-256" }, false, ["sign"],
  );
  const signature = await crypto.subtle.sign("HMAC", key, new TextEncoder().encode(value));
  return [...new Uint8Array(signature)].map((v) => v.toString(16).padStart(2, "0")).join("");
}

async function rateKeys(identifier: string, req: Request, scope = "login"): Promise<string[]> {
  const forwarded = req.headers.get("x-forwarded-for")?.split(",")[0]?.trim() || "unknown";
  const ip = req.headers.get("cf-connecting-ip") || forwarded;
  const idKey = await hmacKey(`${scope}:id:${identifier}`);
  const ipKey = await hmacKey(`${scope}:ip:${ip}`);
  return [...new Set([idKey, ipKey])];
}

async function assertNotLocked(keys: string[]) {
  const { data, error } = await admin.from("vuka_auth_login_limits")
    .select("key_hash,locked_until").in("key_hash", keys);
  if (error) throw new Error("VUKA account security is not installed. Run the supplied v1.0.26 SQL first.");
  const now = Date.now();
  const locked = (data ?? []).some((row) => row.locked_until && new Date(row.locked_until).getTime() > now);
  if (locked) throw new Error("Too many failed attempts. Try again in 15 minutes.");
}

async function recordFailures(keys: string[]) {
  await Promise.all(keys.map((key_hash) => admin.rpc("vuka_auth_fail_attempt", { p_key_hash: key_hash })));
}

async function clearFailures(keys: string[]) {
  await admin.from("vuka_auth_login_limits").delete().in("key_hash", keys);
}

function makeRecoveryCode(): string {
  const bytes = crypto.getRandomValues(new Uint8Array(16));
  return [...bytes].map((value) => value.toString(16).padStart(2, "0")).join("").toUpperCase();
}

async function saveRecoveryCode(userId: string): Promise<string> {
  const code = makeRecoveryCode();
  const recoveryHash = await hmacKey(`recovery:${userId}:${code}`);
  const { error } = await admin.from("vuka_auth_recovery").upsert({
    user_id: userId,
    recovery_hash: recoveryHash,
    updated_at: new Date().toISOString(),
  }, { onConflict: "user_id" });
  if (error) throw new Error("Could not save your VUKA recovery code. Please retry registration.");
  return code;
}

function secureEqual(left: string, right: string): boolean {
  if (left.length !== right.length) return false;
  let difference = 0;
  for (let i = 0; i < left.length; i++) difference |= left.charCodeAt(i) ^ right.charCodeAt(i);
  return difference === 0;
}

function extractSession(data: any) {
  if (!data?.session?.access_token || !data?.session?.refresh_token || !data?.session?.user?.id) {
    throw new Error("VUKA could not create a signed-in session. Check that Supabase Email/Password Auth is enabled.");
  }
  return data.session;
}

async function createAccount(role: "driver" | "chairman", body: any) {
  const fullName = cleanText(body.full_name, 100);
  const phone = cleanText(body.phone_number, 24) || null; // Contact details only; never used for authentication.
  const pin = validatePin(body.pin);
  if (fullName.length < 2) throw new Error("Enter your full name.");

  const email = `vuka-${crypto.randomUUID()}@auth.vuka.invalid`;
  const metadata = { role, full_name: fullName, phone };
  const { data: created, error: createError } = await admin.auth.admin.createUser({
    email,
    password: pin,
    email_confirm: true,
    user_metadata: metadata,
  });
  if (createError || !created.user) throw new Error(createError?.message || "Could not create your VUKA account.");

  const auth = publicClient();
  try {
    const { data: signed, error: signError } = await auth.auth.signInWithPassword({ email, password: pin });
    if (signError) throw signError;
    const session = extractSession({ session: signed.session });
    const profile = await auth.rpc("vuka_cloud_update_own_profile", {
      p_full_name: fullName,
      p_phone_number: phone,
    });
    if (profile.error) throw profile.error;
    // Save recovery before creating the operational row. If the recovery store is
    // unavailable, the catch block can delete this new Auth user without leaving
    // a Driver row that would reserve a bike number.
    const recovery_code = await saveRecoveryCode(created.user.id);

    if (role === "driver") {
      const bike = cleanText(body.bike_number, 30).toUpperCase();
      const invite = cleanText(body.stage_invite_code, 40).toUpperCase() || null;
      const existingDriverId = cleanText(body.existing_driver_id, 24).toUpperCase() || null;
      if (bike.length < 3) throw new Error("Enter a valid bike registration number.");
      if (invite && !/^STAGE-[A-Z0-9]{6,12}$/.test(invite)) throw new Error("Enter a valid Stage invite code.");
      if (existingDriverId && !/^VK-NBO-\d{4}$/.test(existingDriverId)) throw new Error("Enter a valid existing Driver ID.");
      if (invite) {
        const { data: stage, error: stageError } = await admin.from("stages")
          .select("id").ilike("invite_code", invite).maybeSingle();
        if (stageError || !stage) throw new Error("Stage invite code was not found in VUKA Cloud.");
      }
      if (existingDriverId) {
        const { data: existing, error: existingError } = await admin.from("drivers")
          .select("id,user_id,status,bike_number").eq("driver_code", existingDriverId).maybeSingle();
        if (existingError || !existing || String(existing.bike_number).trim().toUpperCase() !== bike) {
          throw new Error("The existing Driver ID and Bike Number do not match.");
        }
        if (String(existing.status).toUpperCase() === "SUSPENDED") throw new Error("This Driver account is suspended. Contact your Stage Lead.");
        if (existing.user_id) {
          const old = await admin.auth.admin.getUserById(existing.user_id);
          if (old.error || !old.data.user?.is_anonymous) throw new Error("This Driver ID is already linked to another account.");
        }
      }
      const registered = await auth.rpc("vuka_cloud_register_driver", {
        p_full_name: fullName,
        p_bike_number: bike,
        p_phone: phone,
        p_invite_code: invite,
        p_driver_id: existingDriverId,
      });
      if (registered.error) throw registered.error;
      return { session, role, driver: registered.data, identifier: registered.data?.driver_code, recovery_code };
    }

    const stageName = cleanText(body.stage_name, 100);
    if (stageName.length < 3) throw new Error("Enter a valid Stage name.");
    const createdStage = await auth.rpc("vuka_cloud_create_stage", {
      p_stage_name: stageName,
      p_chairman_name: fullName,
      p_phone: phone,
      p_invite_code: null,
    });
    if (createdStage.error) throw createdStage.error;
    return { session, role, stage: createdStage.data, identifier: createdStage.data?.lead_code, recovery_code };
  } catch (error) {
    await admin.auth.admin.deleteUser(created.user.id);
    throw error;
  }
}

async function loginWithId(role: "driver" | "chairman", body: any, req: Request) {
  const identifier = normalizeIdentifier(body.identifier);
  const pin = validatePin(body.pin);
  const keys = await rateKeys(identifier, req, `login-${role}`);
  await assertNotLocked(keys);

  let userId: string | null = null;
  let disabled = false;
  if (role === "driver") {
    const { data, error } = await admin.from("drivers")
      .select("user_id,status").eq("driver_code", identifier).maybeSingle();
    if (error) throw new Error("Could not look up this Driver ID in VUKA Cloud.");
    userId = data?.user_id ?? null;
    disabled = String(data?.status ?? "").toUpperCase() === "SUSPENDED";
  } else {
    const { data, error } = await admin.from("stages")
      .select("chairman_user_id").eq("lead_code", identifier).maybeSingle();
    if (error) throw new Error("Could not look up this Lead ID in VUKA Cloud.");
    userId = data?.chairman_user_id ?? null;
  }

  if (!userId || disabled) {
    await recordFailures(keys);
    throw new Error(disabled ? "This Driver account is suspended. Contact your Stage Lead." : "Invalid VUKA ID or PIN.");
  }

  const { data: userResult, error: userError } = await admin.auth.admin.getUserById(userId);
  const email = userResult?.user?.email;
  if (userError || !email) {
    await recordFailures(keys);
    throw new Error("This older account has not been linked to a PIN yet. Open it on the original device and set up ID + PIN access, or contact VUKA support.");
  }

  const auth = publicClient();
  const { data: signed, error: signError } = await auth.auth.signInWithPassword({ email, password: pin });
  if (signError || !signed.session) {
    await recordFailures(keys);
    throw new Error("Invalid VUKA ID or PIN.");
  }
  if (signed.user?.user_metadata?.role !== role) {
    await recordFailures(keys);
    throw new Error("This VUKA ID belongs to a different workspace.");
  }
  await clearFailures(keys);
  return { session: signed.session, role, identifier };
}

async function upgradeLegacy(body: any, req: Request) {
  const pin = validatePin(body.pin);
  const authHeader = req.headers.get("authorization") || "";
  const token = authHeader.replace(/^Bearer\s+/i, "").trim();
  if (!token) throw new Error("Your existing VUKA session is missing. Sign in on the original device first.");
  const auth = publicClient();
  const { data: current, error: currentError } = await auth.auth.getUser(token);
  if (currentError || !current.user) throw new Error("Your existing VUKA session has expired. Contact VUKA support to recover this account.");
  const uid = current.user.id;
  const { data: profile, error: profileError } = await admin.from("vuka_profiles")
    .select("role,full_name,phone").eq("user_id", uid).maybeSingle();
  if (profileError || !profile || !["driver", "chairman"].includes(profile.role)) {
    throw new Error("Only an existing Driver or Lead account can be upgraded here.");
  }

  let identifier = "";
  if (profile.role === "driver") {
    const { data: driver, error } = await admin.from("drivers")
      .select("driver_code").eq("user_id", uid).maybeSingle();
    if (error || !driver) throw new Error("No Driver ID is attached to this old account. Contact VUKA support.");
    identifier = driver.driver_code;
  } else {
    const { data: stage, error } = await admin.from("stages")
      .select("lead_code").eq("chairman_user_id", uid).maybeSingle();
    if (error || !stage?.lead_code) throw new Error("No private Lead ID is attached to this old account. Contact VUKA support.");
    identifier = stage.lead_code;
  }

  const email = `vuka-${profile.role}-${uid}@auth.vuka.invalid`;
  const { error: updateError } = await admin.auth.admin.updateUserById(uid, {
    email,
    email_confirm: true,
    password: pin,
    user_metadata: { role: profile.role, full_name: profile.full_name, phone: profile.phone },
  });
  if (updateError) throw new Error(updateError.message || "Could not add PIN login to this account.");

  const recovery_code = await saveRecoveryCode(uid);
  const passwordAuth = publicClient();
  const { data: signed, error: signError } = await passwordAuth.auth.signInWithPassword({ email, password: pin });
  if (signError || !signed.session) throw new Error("PIN was saved, but the new sign-in could not be confirmed. Retry from this device.");
  return { session: signed.session, identifier, role: profile.role, recovery_code };
}

async function recoverPin(role: "driver" | "chairman", body: any, req: Request) {
  const identifier = normalizeIdentifier(body.identifier);
  const recoveryCode = cleanText(body.recovery_code, 64).replace(/[^A-Fa-f0-9]/g, "").toUpperCase();
  const newPin = validatePin(body.new_pin);
  if (!/^[A-F0-9]{32}$/.test(recoveryCode)) throw new Error("Invalid VUKA ID or recovery code.");
  const keys = await rateKeys(identifier, req, `recovery-${role}`);
  await assertNotLocked(keys);

  let userId: string | null = null;
  let suspended = false;
  if (role === "driver") {
    const { data, error } = await admin.from("drivers").select("user_id,status")
      .eq("driver_code", identifier).maybeSingle();
    if (error) throw new Error("Could not look up this Driver ID in VUKA Cloud.");
    userId = data?.user_id ?? null;
    suspended = String(data?.status ?? "").toUpperCase() === "SUSPENDED";
  } else {
    const { data, error } = await admin.from("stages").select("chairman_user_id")
      .eq("lead_code", identifier).maybeSingle();
    if (error) throw new Error("Could not look up this Lead ID in VUKA Cloud.");
    userId = data?.chairman_user_id ?? null;
  }
  if (!userId || suspended) {
    await recordFailures(keys);
    throw new Error("Invalid VUKA ID or recovery code.");
  }

  const { data: recovery, error: recoveryError } = await admin.from("vuka_auth_recovery")
    .select("recovery_hash").eq("user_id", userId).maybeSingle();
  const expected = await hmacKey(`recovery:${userId}:${recoveryCode}`);
  if (recoveryError || !recovery?.recovery_hash || !secureEqual(String(recovery.recovery_hash), expected)) {
    await recordFailures(keys);
    throw new Error("Invalid VUKA ID or recovery code.");
  }

  const { data: userResult, error: userError } = await admin.auth.admin.getUserById(userId);
  const email = userResult?.user?.email;
  if (userError || !email || userResult?.user?.user_metadata?.role !== role) {
    await recordFailures(keys);
    throw new Error("This VUKA account cannot be recovered. Contact VUKA administration.");
  }
  const { error: updateError } = await admin.auth.admin.updateUserById(userId, { password: newPin });
  if (updateError) throw new Error("VUKA could not reset this PIN. Retry later.");

  const auth = publicClient();
  const { data: signed, error: signError } = await auth.auth.signInWithPassword({ email, password: newPin });
  if (signError || !signed.session) throw new Error("PIN reset was saved, but sign-in could not be confirmed. Your previous recovery code remains valid.");
  const rotatedRecoveryCode = await saveRecoveryCode(userId);
  await clearFailures(keys);
  return { session: signed.session, role, identifier, recovery_code: rotatedRecoveryCode };
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return reply(405, { error: "Method not allowed." });

  try {
    if (!SUPABASE_URL || !SUPABASE_ANON_KEY || !SUPABASE_SERVICE_ROLE_KEY || !RATE_SECRET || RATE_SECRET.length < 32) {
      return reply(500, { error: "VUKA Auth service is not configured. Set the required Supabase secrets." });
    }
    const body = await req.json();
    const action = cleanText(body.action, 32);
    if (action === "health") {
      const [limitsCheck, recoveryCheck, stagesCheck, driversCheck] = await Promise.all([
        admin.from("vuka_auth_login_limits").select("key_hash").limit(1),
        admin.from("vuka_auth_recovery").select("user_id").limit(1),
        admin.from("stages").select("id").limit(1),
        admin.from("drivers").select("id").limit(1),
      ]);
      const failed = [limitsCheck, recoveryCheck, stagesCheck, driversCheck].filter((item) => item.error);
      if (failed.length) {
        return reply(500, {
          ok: false,
          service: "vuka-auth",
          version: "1.0.28",
          error: "The function is deployed, but one or more VUKA v1.0.26 database objects are unavailable. Check that the v1.0.26 SQL completed successfully.",
        });
      }
      return reply(200, {
        ok: true,
        service: "vuka-auth",
        version: "1.0.28",
        actions: ["register_driver", "register_lead", "login_driver", "login_lead", "upgrade_legacy", "recover_driver", "recover_lead"],
        database: "connected",
        sms: false,
        email_otp: false,
      });
    }
    if (action === "register_driver" || action === "register_lead") {
      const ipKeys = await rateKeys("registration", req, "registration");
      await assertNotLocked(ipKeys);
      try {
        const result = await createAccount(action === "register_driver" ? "driver" : "chairman", body);
        await clearFailures(ipKeys);
        return reply(200, result);
      } catch (error) {
        await recordFailures(ipKeys);
        throw error;
      }
    }
    if (action === "login_driver" || action === "login_lead") {
      const result = await loginWithId(action === "login_driver" ? "driver" : "chairman", body, req);
      return reply(200, result);
    }
    if (action === "upgrade_legacy") {
      return reply(200, await upgradeLegacy(body, req));
    }
    if (action === "recover_driver" || action === "recover_lead") {
      return reply(200, await recoverPin(action === "recover_driver" ? "driver" : "chairman", body, req));
    }
    return reply(400, { error: "Unknown VUKA account action." });
  } catch (error) {
    const message = error instanceof Error ? error.message : "VUKA account request failed.";
    const status = /15 minutes|Too many failed/i.test(message) ? 429 : /Invalid VUKA ID or PIN/.test(message) ? 401 : 400;
    return reply(status, { error: message });
  }
});
