import { createClient } from "@supabase/supabase-js";
import bcrypt from 'bcryptjs';
import { pinProblem } from './pin-rules.mjs';

const supabase = createClient(
  process.env.SUPABASE_URL,
  process.env.SUPABASE_SERVICE_ROLE_KEY
);

const innerHandler = async (event) => {
  try {
    const body = typeof event.body === "string" ? JSON.parse(event.body) : event.body;
    const { userPin } = body;
    // Identity from the VERIFIED JWT (API Gateway authorizer), never the client body. The one
    // exception is a direct invoke (no requestContext at all): only IAM principals can make one,
    // and only create_supabase_users does, for a sign-up whose user it has just created. Before
    // this, that invoke had no authorizer, so every email/phone sign-up since 28 Jul 2026 was
    // left with no PIN.
    const direct = !event.requestContext;
    const userId = direct ? body?.userId : event.requestContext?.authorizer?.user_id;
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

    if (!userPin || !userId) {
      return { statusCode: 400, body: JSON.stringify({ success: false, message: "Missing fields" }) };
    }

    // The PIN rule the apps apply, enforced here too (a client rule alone can be bypassed).
    const problem = pinProblem(String(userPin));
    if (problem) {
      return { statusCode: 400, body: JSON.stringify({ success: false, code: problem, message: problem === "PIN_WEAK" ? "PIN too easy to guess" : "PIN must be 6 digits" }) };
    }

    const hashed = await bcrypt.hash(userPin, 10);

    // Create only, never overwrite. This endpoint sets a FIRST PIN; changing one goes through
    // change_academix_pin, which checks the old PIN. As an upsert, any signed-in session (even a
    // locked one: this Lambda checks revocation, not the idle lock) could replace the PIN and then
    // unlock the app and confirm payments with it.
    const { error } = await supabase
      .schema("personal")
      .from("users_login_pin_table")
      .insert({
        users_id: userId,
        pin_hash: hashed,
        failed_attempts: 0,
        users_login_pin_updated_at: new Date().toISOString()
      });

    if (error?.code === "23505") {
      return { statusCode: 409, body: JSON.stringify({ success: false, code: "PIN_EXISTS", message: "A PIN is already set; change it with the current PIN" }) };
    }
    if (error) {
      return {
        statusCode: 500,
        body: JSON.stringify({success: false, error: error.message })
      };
    }

    return {
      statusCode: 200,
      body: JSON.stringify({ success: true, message: "PIN updated" })
    };

  } catch (e) {
    return { statusCode: 500, body: JSON.stringify({ success: false, error: e.message }) };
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
