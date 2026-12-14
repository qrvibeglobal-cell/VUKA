VUKA CLOUD PWA — MODERN MOBILE UI EDITION
========================================

THIS VERSION USES SUPABASE FOR ALL APPLICATION RECORDS.
------------------------------------------------------
Ride records, driver profiles, business ledger entries, savings, stages,
rosters, payment-method selections, language and Eco Mode preferences are
stored in Supabase. There is no localStorage use and no browser-side financial
or business data store.

sessionStorage holds only the temporary Supabase Auth access/refresh tokens.
The Service Worker caches only the static PWA app shell, never financial,
passenger, driver, ride, or stage records.

INCLUDED FILES
--------------
index.html                 Complete vanilla HTML/CSS/JavaScript VUKA app
manifest.webmanifest       Installable PWA manifest
sw.js                      Service Worker (static app shell only)
logo.png                   VUKA logo
icons/                     180px, 192px, 512px and maskable app icons
SUPABASE_SETUP.sql         Full setup for a new project (base + entry-flow migration)
ENTRY_FLOW_MIGRATION.sql   Entry-flow migration for an existing VUKA database
README.txt                 This guide

1. SUPABASE SETUP
-----------------
Project URL:
https://vgdffbkktmzqatfwnxne.supabase.co

For a NEW Supabase project:
1. Open Supabase Dashboard > SQL Editor > New Query.
2. Copy and run the entire SUPABASE_SETUP.sql file.

For a project where the previous VUKA CLOUD SQL has ALREADY been run:
1. Open Supabase Dashboard > SQL Editor > New Query.
2. Run only ENTRY_FLOW_MIGRATION.sql.

2. ENABLE PASSWORDLESS ANONYMOUS SESSIONS (REQUIRED)
----------------------------------------------------
The new start screen does not ask for email or password. Supabase creates a
passwordless anonymous Auth session in the background when required.

In Supabase Dashboard:
1. Open Authentication.
2. Open Sign In / Providers (or Providers, depending on dashboard layout).
3. Find Anonymous Sign-Ins.
4. Turn Anonymous Sign-Ins ON.

If this is disabled, the Passenger screen and fare calculator still open, but
cloud ride pairing/completion and quick Driver/Chairman entry cannot create a
Supabase session. VUKA will show an actionable error instead of an email or
password form.

3. NEW START SCREEN AND ROLE FLOWS
----------------------------------
The first screen immediately displays three cards:
- I am a Passenger: no account form. Fare calculator and QR scanner open
  immediately. A temporary anonymous Supabase session is created silently
  only when the passenger pairs with a verified driver and starts a cloud ride.
- I am a Driver: enter name, phone number (or a VUKA Driver ID), and bike
  number. No email or password. If a Driver ID is used, it must match the bike
  number of an unclaimed VUKA roster placeholder.
- Chairman: enter name, phone number, and stage name. No email or password.
  The new stage is owned by that anonymous profile. The app generates the
  private invite code automatically.

Demo access buttons are available on Driver and Chairman entry screens.
The Driver demo uses David Kamau / KMFA 482X when the shared demo placeholder
is not already claimed; otherwise it gets a separate DEMO bike record.
The Chairman demo creates "Westlands Main Stage · DEMO" with five sample
roster rows and sample rides. Real Chairman stages created through the normal
form are not populated with fake members or rides.

4. DRIVER APPROVAL AND WORKSPACE
--------------------------------
A new Driver profile opens the Driver workspace immediately with Pending
status. The driver can enter business expenses, additional income, ride sales,
and savings while waiting for stage approval. The public Passenger QR registry
continues to show only Active drivers. The driver QR becomes passenger-verifiable
when a Chairman activates the driver's roster row.

A Chairman may add a bike number before or after a driver quick-registers.
The migration RPC links an existing unassigned placeholder to the driver's
profile instead of creating a duplicate bike record.

5. IMPORTANT IDENTITY LIMITATION OF PASSWORDLESS QUICK ACCESS
-------------------------------------------------------------
The current quick-entry prototype uses Supabase anonymous users. The phone
field is saved as profile contact information; it is NOT verified by SMS OTP.
Typing a phone number or Driver ID is not proof of ownership. Anonymous accounts
cannot be recovered on another device, and they are lost if the user signs out
or clears the browser's site data. The current session is held in sessionStorage
so a page reload in the same browser tab/session can continue.

For a production financial service, add phone OTP verification and link the
anonymous session to that verified phone identity before treating the profile
as a permanent driver or Chairman account. The present flow is intended to
remove first-use friction in the working prototype, not to prove legal identity.

A Chairman quick entry creates a new stage owned by that profile; it does not
authenticate the person as an officer of an existing real-world association.
Stage ownership is limited by auth.uid() and the existing RLS/RPC rules.

6. DEPLOY THE PWA
-----------------
1. Extract the ZIP.
2. Upload every file and folder to the ROOT of the GitHub repository.
   index.html, manifest.webmanifest, sw.js, logo.png, SQL/README files and
   the icons/ folder must be in the root.
3. Deploy with Vercel and use the HTTPS URL.
4. Open the HTTPS URL in Chrome/Edge and install VUKA. On iPhone, open in
   Safari > Share > Add to Home Screen.
5. Open VUKA once while online to cache the app shell.

7. PAYMENTS
-----------
There is no M-Pesa API, Daraja integration, payment gateway, wallet or transfer
processing. Passenger pays the driver directly in Cash or M-Pesa. VUKA records
the selected payment method and the ride completion confirmation only; it does
not confirm that an external money transfer actually occurred.

8. OFFLINE BEHAVIOUR
--------------------
The PWA app shell can open offline after a successful online visit. Supabase
reads and writes require internet access. Financial entries and rides are not
queued offline, preventing unsynced or conflicting financial records.

9. PUBLIC SUPABASE KEY
----------------------
The HTML includes the Supabase Publishable Key supplied for this project.
This key is designed for browser use. Never put a service_role or secret key
in index.html, the ZIP, or a public repository. RLS and SECURITY DEFINER RPCs
are the database security boundary.


MODERN UI UPDATE
----------------
This release updates only the presentation layer and passenger route markup.
Existing Supabase tables, RPC names, data fields, account flow and records are
retained. The passenger route is presented as one integrated route block with
a large fare line and a single primary QR scan action. Driver and Chairman
views use flat sections, whitespace and typography rather than nested cards.
Eco Mode is now a subtle footer control. The header is limited to back, VUKA
branding and EN/SW language switch.
