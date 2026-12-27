import { createClient } from "@supabase/supabase-js";
import bcrypt from "bcryptjs";
import { pinProblem } from "./pin-rules.mjs";

// The same lockout as verify_academix_pin: 5 wrong PINs lock for 15 minutes.
const MAX_ATTEMPTS = 5;
const LOCK_MS = 15 * 60 * 1000;

const supabase = createClient(
  process.env.SUPABASE_URL,
  process.env.SUPABASE_SERVICE_ROLE_KEY
);

const answer = (statusCode, body) => ({ statusCode, body: JSON.stringify(body) });

async function resetPin(userId, sessionId, newPin) {
  if (!userId || !sessionId) return answer(401, { success: false, code: "AX_SESSION_REVOKED", message: "Sign in again" });
  const problem = pinProblem(String(newPin ?? ""));
  if (problem) return answer(400, { success: false, code: problem, message: problem === "PIN_WEAK" ? "PIN too easy to guess" : "PIN must be 6 digits" });
  const { data, error } = await supabase.rpc("reset_login_pin", { p_user_id: userId, p_session_id: sessionId, p_pin_hash: await bcrypt.hash(String(newPin), 10) });
  if (error) {
    console.error("reset_login_pin failed:", error.message || error);
    return answer(500, { success: false, message: "Could not reset the PIN" });
  }
  if (!data?.ok) return answer(403, { success: false, code: data?.code || "PIN_RESET_REFUSED", message: "A new code is needed" });
  return answer(200, { success: true, withdraw_hold_until: data.withdraw_hold_until ?? null });
}

const innerHandler = async (event) => {
  try {
    const { oldPin, newPin, reset } = JSON.parse(event.body);
    // Identity from the VERIFIED JWT (API Gateway authorizer), never the client body.
    const userId = event.requestContext?.authorizer?.user_id;
    // Revocation check (ACADEMIX_PLAN Part VI, Q3). The API Gateway authorizer verifies only the
    // JWT's signature and expiry, and its response is CACHED per token — its own comment defers
    // revocation to the handler. So a device logged out from elsewhere still arrives here with a
    // valid-looking token, even though PostgREST refuses it. Fails OPEN on a DB error (matching
    // public.enforce_session's posture: a check that cannot run must not take the API down) and
    // CLOSED only on a definite "session gone".
    const sessionId = event.requestContext?.authorizer?.session_id || null;
    if (sessionId) {
      try {
        const { data: sessionLive, error: sessionCheckError } = await supabase.rpc(
          "session_is_live",
          { p_session_id: sessionId }
        );
        if (!sessionCheckError && sessionLive === false) {
          return {
            statusCode: 401,
            body: JSON.stringify({
              code: "AX_SESSION_REVOKED",
              error: "Session revoked",
            }),
          };
        }
        if (sessionCheckError) {
          console.error(
            "session_is_live check failed (allowing):",
            sessionCheckError.message || sessionCheckError
          );
        }
      } catch (e) {
        console.error("session_is_live threw (allowing):", e?.message || e);
      }
    }

    // A forgotten PIN (_pin_01): no old PIN is asked, because the database checks that this sign-in was proved by a code in the
    // last 10 minutes. It also clears a lockout, stops withdrawals for 24 hours and tells the person.
    if (reset === true) return await resetPin(userId, sessionId, newPin);

    if (!userId || !oldPin || !newPin) {
      return { statusCode: 400, body: "userId, oldPin & newPin required" };
    }

    if (oldPin === newPin) {
      return { statusCode: 400, body: "New PIN must be different" };
    }

    // The PIN rule the apps apply (6 digits, not guessable), enforced here too.
    const problem = pinProblem(String(newPin));
    if (problem) {
      return { statusCode: 400, body: JSON.stringify({ success: false, code: problem, message: problem === "PIN_WEAK" ? "PIN too easy to guess" : "PIN must be 6 digits" }) };
    }

    // Fetch current record
    const { data, error } = await supabase
      .schema("personal")
      .from("users_login_pin_table")
      .select("*")
      .eq("users_id", userId)
      .single();

    if (error || !data) {
      return { statusCode: 404, body: "PIN record not found" };
    }

    // The lockout, as verify_academix_pin. Before 20 Dec this endpoint had none: the old PIN could be
    // guessed here without limit, and a right guess even cleared a lockout set by verify.
    if (data.locked_until && new Date(data.locked_until) > new Date()) {
      return {
        statusCode: 403,
        body: JSON.stringify({ success: false, message: "Account locked due to too many attempts", locked_until: data.locked_until })
      };
    }

    // Compare old PIN
    const match = await bcrypt.compare(String(oldPin), data.pin_hash || "");

    if (!match) {
      const updatedAttempts = (data.failed_attempts || 0) + 1;
      const lockTime = updatedAttempts >= MAX_ATTEMPTS ? new Date(Date.now() + LOCK_MS).toISOString() : null;
      await supabase
        .schema("personal")
        .from("users_login_pin_table")
        .update({ failed_attempts: updatedAttempts, locked_until: lockTime })
        .eq("users_id", userId);
      return {
        statusCode: 401,
        body: JSON.stringify({
          success: false,
          message: "Invalid old PIN",
          attempts_left: Math.max(0, MAX_ATTEMPTS - updatedAttempts),
          locked_until: lockTime
        })
      };
    }

    // Hash new PIN
    const hashed = await bcrypt.hash(newPin, 10);

    // Update database
    await supabase
      .schema("personal")
      .from("users_login_pin_table")
      .update({
        pin_hash: hashed,
        failed_attempts: 0,
        locked_until: null,
        users_login_pin_updated_at: new Date().toISOString()
      })
      .eq("users_id", userId);

    return {
      statusCode: 200,
      body: JSON.stringify({ success: true })
    };

  } catch (e) {
    return { statusCode: 500, body: e.message };
  }
};


// CORS wrapper — this endpoint is now called by the browser directly (no Next proxy), so responses
// and the OPTIONS preflight must carry CORS headers. All logic stays in innerHandler.
const _CORS = { "Access-Control-Allow-Origin": "*", "Access-Control-Allow-Methods": "POST, OPTIONS", "Access-Control-Allow-Headers": "Content-Type, Authorization" };
export const handler = async (event) => {
  const method = event.httpMethod || event.requestContext?.http?.method;
  if (method === "OPTIONS") return { statusCode: 200, headers: _CORS, body: "" };
  const r = await innerHandler(event);
  return { ...r, headers: { ...((r && r.headers) || {}), ..._CORS } };
};
