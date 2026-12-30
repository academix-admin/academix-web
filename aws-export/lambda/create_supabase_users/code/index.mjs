import { createClient } from "@supabase/supabase-js";
import { LambdaClient, InvokeCommand } from "@aws-sdk/client-lambda";
import { existingOwners, forPerson, isAlreadyRegisteredError, isExistingAuthUser, isTooMany, mayTell, padResponse, personAddress, signupAnswer, takeTicket, waitAnswer } from "./signup-core.mjs";

const supabase = createClient(
  process.env.SUPABASE_URL,
  process.env.SUPABASE_SERVICE_ROLE_KEY
);

const lambda = new LambdaClient();

// D14 lookups: exact, indexed matches (users_table_users_email_idx / _phone_idx), any login type.
const ownerLookups = {
  async accountEmailsByEmail(emails) {
    const { data, error } = await supabase.from("users_table").select("users_email").in("users_email", emails).limit(5);
    if (error) throw error;
    return (data ?? []).map((r) => r.users_email);
  },
  async accountEmailsByPhone(phone) {
    const { data, error } = await supabase.from("users_table").select("users_email").eq("users_phone", phone).limit(5);
    if (error) throw error;
    return (data ?? []).map((r) => r.users_email);
  },
};

// The owner hears about the attempt from send_login_alert, which owns the mail sender. Asynchronous
// ('Event'), so the answer's time does not depend on the email.
async function tellOwners(emails) {
  for (const email of emails) {
    if (!(await mayTell(supabase, email))) continue; // three a day at most (_signup_01)
    try {
      await lambda.send(new InvokeCommand({
        FunctionName: "send_login_alert",
        InvocationType: "Event",
        Payload: Buffer.from(JSON.stringify({ event: "signup_attempt", email, at: new Date().toISOString() })),
      }));
    } catch (err) {
      console.error("signup_attempt alert failed:", err?.message || err);
    }
  }
}

export const handler = async (event) => {
  const startedAt = Date.now();

  try {
    const body = typeof event.body === "string" ? JSON.parse(event.body) : event.body;

    // Extract all required fields from the request body
    const {
      users_login_type,
      users_email,
      users_phone,
      users_password,
      users_dob,
      users_sex,
      users_username,
      users_names,
      country_id,
      language_id,
      users_referred_id,
      roles_id,
      users_pin,
      sign_up_ticket
    } = body;


    // Validate required fields
    if (!users_login_type || !users_password || !users_pin || !users_username || !users_email || !users_phone || !users_names || !roles_id) {
      return {
        statusCode: 400,
        body: JSON.stringify({
          success: false,
          message: "Missing required fields"
        })
      };
    }

    if (users_login_type === 'UserLoginType.email' && !users_email) {
      return {
        statusCode: 400,
        body: JSON.stringify({
          success: false,
          message: "Email is required for email-based registration"
        })
      };
    }

    if (users_login_type === 'UserLoginType.phone' && !users_phone) {
      return {
        statusCode: 400,
        body: JSON.stringify({
          success: false,
          message: "Phone number is required for phone-based registration"
        })
      };
    }


    // _signup_01: a ticket the page took from the database, which counts them for each address.
    if (!(await takeTicket(supabase, sign_up_ticket))) return waitAnswer();

    const { data: roleData, error: roleError } = await supabase.rpc(
      'check_role_verification',
      { p_roles_id: roles_id }  
    );
    
    if (roleError) {
      return {
        statusCode: 400,
        body: JSON.stringify({
          success: false,
          message: `RPC failed: ${roleError.message}`
        })
      };
    }
    
    if (roleData.status !== "RolesVerification.success") {
      return {
        statusCode: 400,
        body: JSON.stringify({
          success: false,
          message: `Role verification failed: ${roleData.error}`
        })
      };
    }
    
    const {
      verification,
      roles_id: verified_role_id,
      roles_checker,
      roles_level,
      roles_access
    } = roleData.data;
    

    // D14: an email or phone that already has an account gets the same answer as a new sign-up, after
    // the same minimum time; its owner is told instead. Nothing is created.
    const owners = await existingOwners({ email: users_email, phone: users_phone }, ownerLookups);
    if (owners.length > 0) {
      await tellOwners(owners);
      await padResponse(startedAt);
      return signupAnswer();
    }

    // Create the user in Supabase Auth
    let authResponse;
    const own = forPerson(process.env.SUPABASE_SECRET_KEY, personAddress(event));
    const door = own ? createClient(process.env.SUPABASE_URL, ...own) : supabase;

    if (users_login_type === 'UserLoginType.email') {
      authResponse = await door.auth.signUp({
        email: users_email,
        password: users_password
      });
    } else if (users_login_type === 'UserLoginType.phone') {
      authResponse = await door.auth.signUp({
        phone: users_phone,
        password: users_password
      });
    } else {
      return {
        statusCode: 400,
        body: JSON.stringify({
          success: false,
          message: "Invalid login type"
        })
      };
    }

    const { data: authData, error } = authResponse;

    if (isAlreadyRegisteredError(error)) {
      if (users_login_type === 'UserLoginType.email') await tellOwners([String(users_email).trim().toLowerCase()]);
      await padResponse(startedAt);
      return signupAnswer();
    }

    if (isTooMany(error)) {
      console.error('Auth creation refused: too many at once', error.code);
      return waitAnswer();
    }

    if (error) {
      console.error('Auth creation error:', error);
      return {
        statusCode: 400,
        body: JSON.stringify({
          success: false,
          message: `Failed to create auth user: ${error.message}`
        })
      };
    }

    // GoTrue hides an existing auth user (no profile row yet) behind a user with no identities.
    if (isExistingAuthUser(authData.user)) {
      if (users_login_type === 'UserLoginType.email') await tellOwners([String(users_email).trim().toLowerCase()]);
      await padResponse(startedAt);
      return signupAnswer();
    }

    const userId = authData.user.id;


    // Insert user data into users_table
    const userData = {
      users_id: userId,
      users_username,
      users_names,
      users_email: users_email,
      users_phone: users_phone,
      users_dob,
      users_sex,
      users_login_type: users_login_type,
      users_image: null,
      users_referred_id: users_referred_id || null,
      users_verified: verification,
      country_id,
      language_id,
      users_created_at: new Date().toISOString()
    };

    const { error: usersError } = await supabase
      .from("users_table")
      .insert([{ 
        ...userData, 
        roles_id: verified_role_id, 
        users_roles_access: roles_access,
        users_referred_status: users_referred_id ? 'Referral.active' : 'Referral.none' 
      }]);


    const { error: balanceError } = await supabase
      .schema("personal")
      .from("users_balance_table")
      .insert({ users_id: userId });

    if (usersError || balanceError) {
      console.error('Database insertion error:', usersError || balanceError);

      // Rollback: delete the auth user if database insertion fails
      await supabase.auth.admin.deleteUser(userId);

      return {
        statusCode: 500,
        body: JSON.stringify({
          success: false,
          message: `Failed to insert user data: ${usersError?.message || balanceError?.message}`
        })
      };
    }

    // Call AWS Lambda function to create academix pin
    try {

      const pinPayload = {
        body: JSON.stringify({
          userId: userId,
          userPin: users_pin
        })
      };

      const pinCommand = new InvokeCommand({
        FunctionName: "create_academix_pin",
        InvocationType: "RequestResponse",
        Payload: Buffer.from(JSON.stringify(pinPayload)),
      });

      const response = await lambda.send(pinCommand);

      // Convert Buffer to string → parse JSON
      const payloadString = new TextDecoder().decode(response.Payload);
      const pinResponse = JSON.parse(payloadString);

      const { success: pinResult, message } = JSON.parse(pinResponse.body);  

      if (!pinResult) {
        console.error('PIN creation failed:', message);
      }
    } catch (pinError) {
      console.error('Error calling PIN Lambda:', pinError);
    }

    // The same answer as for an existing address (D14): no user record. The apps load the user after
    // the code is entered.
    await padResponse(startedAt);
    return signupAnswer();

  } catch (error) {
    console.error('Unexpected error:', error);
    return {
      statusCode: 500,
      body: JSON.stringify({
        success: false,
        message: "Internal server error",
        error: error.message
      })
    };
  }
};