VUKA VER.1.0.29 — RELEASE PACKAGE
================================

WHAT THIS RELEASE FIXES
-----------------------
1. Driver ID & Proof is redesigned as a compact fintech-wallet style ID card.
   Duplicate Driver heading removed; QR has a rounded white tile; action buttons
   are aligned as one primary and two equal secondary actions.
2. Passenger QR pairing no longer rejects outside-Nairobi GPS coordinates or an
   unavailable GPS device. The real driver registry check remains online and
   mandatory. A metered ride is created in Supabase; if GPS is unavailable, the
   trip begins with KES 50 base fare and 0.00 km until valid GPS samples arrive.
   Outside-Nairobi GPS is marked as Demo / Outside Nairobi mode. No fake distance
   is generated. WhatsApp safety sharing includes the paired driver details.
3. Driver and Lead QR sticker sheets have an in-app preview, Download PDF, and
   Print / Save PDF. The PDF is generated in the browser with vector QR modules.
4. Lead roster uses vertical member cards below 768px; desktop table appears only
   at 768px and wider. Mobile statistics include the separator between rides and
   today's KES amount. Swahili wrapping is tightened.

PASSENGER / DRIVER / LEAD MODEL
-------------------------------
- Passenger does not register or create a Supabase Auth account.
- Passenger QR verification and trip records use the restricted public registry
  and per-ride random capability hash.
- Driver and Lead use VUKA ID + 8-digit PIN through the deployed `vuka-auth`
  Edge Function. Phone Auth, SMS OTP and Email OTP are not used.
- Driver/Lead/business records remain cloud-side in Supabase.

SUPABASE SQL
------------
Run `VUKA_V1_0_29_GUEST_GLOBAL_GPS.sql` once in Supabase SQL Editor.
This migration is incremental after the already-run `SUPABASE_CLOUD_ONLY_V1_0_26.sql`.
It includes the Guest Passenger database objects previously supplied in 1.0.27
and updates the GPS meter RPCs to support world coordinates and no-GPS mode.
It is idempotent for its objects/functions. Do NOT re-run the 1.0.26 base migration.
If you already applied the old 1.0.27 guest migration, running this updated script
refreshes the same function definitions and grants; it does not drop business data.

EDGE FUNCTION
-------------
- `supabase/functions/vuka-auth/index.ts` is the exact source currently uploaded
  and health-tested as version 1.0.28.
- Dashboard function config: Verify JWT with legacy secret = OFF.
- Required `VUKA_AUTH_RATE_SECRET` stays only in Edge Function Secrets.
- Never put `SUPABASE_SERVICE_ROLE_KEY`, `SUPABASE_SECRET_KEY`, or
  `VUKA_AUTH_RATE_SECRET` into HTML, GitHub front-end config, or Vercel variables.

FILES TO UPDATE IN THE EXISTING GITHUB REPOSITORY
------------------------------------------------
Replace root `index.html`, `manifest.webmanifest`, `sw.js`, and the three logo PNGs
with the same-named files in this package. Add/replace `icons/`, and add the
`supabase/config.toml` and `supabase/functions/vuka-auth/index.ts` source files.
Keep `brand-options/` and every older SQL/history file already in the repo.
The versioned `VUKA_V1_0_29_RELEASE.html` is supplied for archive/reference;
root `index.html` is the live app entry point.

DEPLOYMENT STATUS
-----------------
The HTML and Service Worker pass syntax checks. SQL function signatures and the
HTML RPC names were cross-checked. A4 PDF generation code is client-side and uses
the same jsPDF library approach already used by Income Proof.
No changes were performed directly in the user's Supabase, GitHub, or Vercel.
Real QR camera, remote GPS, browser print/save, and PDF download must still be
verified in the deployed browser environment.
