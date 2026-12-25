VUKA VER.1.0.27 — PUBLIC PASSENGER / CLOUD-ONLY DRIVER + LEAD
================================================================

IMPORTANT
---------
Passenger use does NOT require an account, sign-up, email, phone verification,
SMS, or Supabase Anonymous Sign-Ins. The Passenger app opens directly at /.
Only Drivers and Leads create VUKA ID + PIN accounts.

WORKSPACE ROUTES
----------------
/                  Passenger — public guest access; no Supabase Auth user
/?mode=driver      Driver — VUKA Driver ID + 8-digit PIN
/?mode=chairman    Lead — private Lead ID + 8-digit PIN

PASSENGER GUEST ACCESS
----------------------
- Passenger opens the app directly. No Auth user is created at boot or QR scan.
- The public QR registry view exposes only active driver verification fields.
- After a driver QR is verified, VUKA generates a cryptographically random 256-bit
  ride capability. The raw capability stays in sessionStorage for the current tab;
  only its SHA-256 hash is stored in the private Supabase guest-access table.
- Ride start, GPS meter checkpoints, completion and income-ledger trigger all run
  against Supabase. No Passenger account or anonymous Auth session is required.
- An active trip can be restored after a same-tab reload while its session token
  remains available. Closing the browser/session removes that local capability.
- Because Passengers have no account, completed personal trip history is not
  synchronized between devices. Current-session history is shown in the app.
- The emergency WhatsApp number is kept in memory for the current app session;
  it is not stored as a Passenger account profile.
- Internet is required for driver verification and cloud ride recording. The app
  never pretends a ride was saved when the cloud request fails.

DRIVER / LEAD AUTHENTICATION
----------------------------
Driver
  - Register with full name, Bike Number, optional contact phone, optional Stage
    invite code, and an 8-digit PIN.
  - VUKA Driver ID (VK-NBO-####) is generated. Login on another device with
    Driver ID + PIN.
Lead
  - Register with full name, Stage name, optional contact phone, and an 8-digit PIN.
  - A private Lead ID (VL-NBO-XXXXXX) and a separate Stage invite code are issued.
  - Login on another device with Lead ID + PIN.
Recovery
  - A one-time recovery code is shown at registration. Save it outside the app.
  - It can reset a forgotten PIN without SMS/email. The server stores only an HMAC.

SUPABASE REQUIREMENTS
---------------------
- Email/Password sign-in must be enabled because Driver/Lead PINs use Supabase Auth
  Password internally with a server-generated non-deliverable @auth.vuka.invalid ID.
- Phone Auth / SMS Provider can remain OFF.
- Anonymous Sign-Ins can remain OFF. Passenger does not use it.
- Never expose SUPABASE_SERVICE_ROLE_KEY or VUKA_AUTH_RATE_SECRET in HTML.

SQL ORDER FOR THE CURRENT PROJECT
---------------------------------
You have already successfully executed SUPABASE_CLOUD_ONLY_V1_0_26.sql.
Do NOT execute that base migration again.
Run ONLY this incremental migration once:
  VUKA_V1_0_27_GUEST_PASSENGER.sql
It grants anon access only to the restricted driver registry view and the narrow
Guest Ride RPCs. It does not grant anon direct table access. Guest ride capabilities
are stored as hashes in a table inaccessible to browser roles.

EDGE FUNCTION
-------------
Deploy the included function:
  supabase/functions/vuka-auth/index.ts
Function name: vuka-auth
Required Edge Function secrets:
  SUPABASE_URL
  SUPABASE_ANON_KEY or SUPABASE_PUBLISHABLE_KEY
  SUPABASE_SERVICE_ROLE_KEY or SUPABASE_SECRET_KEY
  VUKA_AUTH_RATE_SECRET (at least 32 random characters; keep unchanged after setup)
The function is only for Driver/Lead register, login and PIN recovery. Passenger
requests do not call this function and do not create Auth users.

FILES TO DEPLOY
---------------
Keep the existing GitHub project structure and upload/replace only the contents
from this package into the repository root, preserving these files/folders:
  index.html
  VUKA_V1_0_27_GUEST_PASSENGER.html
  manifest.webmanifest
  sw.js
  logo.png, driver-logo.png, lead-logo.png
  icons/
  supabase/config.toml
  supabase/functions/vuka-auth/index.ts
Do not delete brand-options/ or any existing SQL history from your repository.
Do not re-run old migrations just because they remain in the repository.

VALIDATION STATUS
-----------------
Static HTML JavaScript syntax, Service Worker syntax, RPC name mapping, ZIP
integrity and Passenger auth-call removal are checked in this build environment.
No live Supabase SQL execution, Edge Function deployment, or Vercel deployment
was performed here. Real SMS/email providers are not used by the Passenger flow.

PAYMENTS
--------
Cash / M-Pesa are recorded as passenger payment confirmation only. No M-Pesa API
or payment gateway is connected.
