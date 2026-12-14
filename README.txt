VUKA CLOUD PWA — INSTALLATION AND SUPABASE GUIDE
================================================

THIS VERSION REMOVES LOCALSTORAGE FOR ALL APPLICATION DATA.
---------------------------------------------------------
Rides, passenger trip records, driver profiles, ledger entries, savings,
stage rosters, ratings, payment method selections, language and Eco settings
are read from and written to Supabase. They are not stored in localStorage,
sessionStorage, or IndexedDB.

The browser uses sessionStorage only for the temporary Supabase Auth session
(refresh/access tokens). The Service Worker caches only the static PWA app shell.
No financial, ride, driver, passenger, or stage records are cached offline.

INCLUDED FILES
--------------
index.html                 Complete VUKA app (vanilla HTML/CSS/JavaScript)
manifest.webmanifest       Installable PWA manifest
sw.js                      Service Worker (static app shell only)
logo.png                   Transparent VUKA logo mark
icons/                     180px, 192px, 512px and maskable app icons
SUPABASE_SETUP.sql         Full schema, migration, RLS and RPC functions
README.txt                 This guide

1. RUN THE SUPABASE SQL FIRST
-----------------------------
Project URL:
https://vgdffbkktmzqatfwnxne.supabase.co

1. Open https://supabase.com/dashboard and select the project above.
2. Open SQL Editor, then choose New query.
3. Open SUPABASE_SETUP.sql from this ZIP and copy the ENTIRE file.
4. Paste the SQL into the editor and click Run.
5. Confirm that the demo QR driver exists with:

   select driver_id, full_name, bike_number, stage_name, verification_status
   from public.vuka_driver_profiles
   where driver_id = 'VK-NBO-0842';

The SQL is designed to work on a fresh project and to migrate the earlier
QR-only vuka_driver_profiles table if that table was already created.
It also backfills existing Supabase Auth users into vuka_profiles.

2. CREATE THE FIRST CHAIRMAN ACCOUNT
------------------------------------
Public registration intentionally offers Passenger and Driver only. A user
cannot grant themselves Chairman access from the app.

1. Register an ordinary VUKA account in the app (Passenger or Driver).
2. In Supabase SQL Editor, promote that account. Replace the example email:

   update public.vuka_profiles
   set role = 'chairman'
   where email = lower('chairman@example.com');

3. Sign out of VUKA and sign in again.
4. Open Chairman and create the stage name and private invite code.
5. Five sample roster members and three sample stage rides are created for
   the Chairman's first stage. Sample stage member bike registrations are
   generated uniquely to avoid collisions with other stages.

3. DRIVER REGISTRATION AND QR VERIFICATION
------------------------------------------
1. The Chairman adds a member with the member's name and bike number. This
   creates a Pending placeholder in the stage roster.
2. The member creates a VUKA account and chooses Driver.
3. The driver enters the exact bike number and the stage invite code.
4. VUKA attaches that account to the Chairman's placeholder. If no placeholder
   exists, a new Pending driver profile is created.
5. The Chairman changes the member to Active.
6. Only Active profiles appear in the public QR registry and can be paired.
7. Each real driver gets a unique VK-NBO-#### QR. Passenger QR scans are checked
   against Supabase; a manual ID-entry fallback is also available.

4. DEPLOY THE PWA
-----------------
1. Extract this ZIP.
2. Upload ALL extracted files and folders to the ROOT of your GitHub repository.
   index.html, manifest.webmanifest, sw.js, logo.png, SUPABASE_SETUP.sql,
   README.txt and the icons/ folder must all be at the root level.
3. Deploy the repository with Vercel. The published site must use HTTPS.
4. Open the HTTPS URL in Chrome/Edge and choose Install app.
   On iPhone: open the page in Safari, tap Share, then Add to Home Screen.
5. Open VUKA once while online so the static app shell is cached.

5. WHAT IS STORED IN SUPABASE
-----------------------------
vuka_profiles              Authentication-linked accounts and user settings
vuka_stages                Chairman-owned boda boda stages
vuka_driver_profiles       Driver identity, bike, stage and verification
vuka_public_driver_registry Safe public view of Active driver QR records
vuka_rides                 Passenger/driver ride records and payment selection
vuka_ledger_entries        Income, expenses and savings transfers
vuka_savings               Bike savings balance and goal

All browser writes use authenticated SECURITY DEFINER RPC functions with
explicit auth.uid() checks. Direct client INSERT/UPDATE/DELETE permissions on
the operational tables are revoked. RLS protects account and stage reads.
The public QR lookup exposes only the fields required to verify an Active
VUKA driver; it does not expose their email, phone or Auth user UUID.

New real driver accounts start with an empty financial ledger. VUKA does NOT
insert fake income or expense transactions into a real person's financial
records. The savings goal starts at 150,000 KES. Chairman stage creation seeds
five clearly sample roster members and sample stage ride activity.

6. PAYMENTS — NO M-PESA API
---------------------------
There is NO M-Pesa API, Daraja integration, payment gateway, wallet, or transfer
processing. Passenger pays the driver directly in Cash or M-Pesa. VUKA only
records the payment method selected by the passenger when completing a ride.
VUKA does not verify the actual transfer or claim that money moved.

7. KEYS AND SECURITY
--------------------
The app includes the Supabase Publishable Key supplied for this project. This
key is intended for browser use and is not a service-role/secret key. Never put
a Supabase service_role or secret key in index.html or this ZIP.
RLS and the SQL RPC authorization checks are the security boundary.

8. OFFLINE BEHAVIOUR
--------------------
The PWA shell can open offline after its first successful online load. Cloud
login, reads and writes require an internet connection. VUKA does not queue
financial entries or rides offline, so it cannot silently create conflicting
or unsynced financial records on multiple devices.

9. DEMO QR DRIVER
-----------------
VK-NBO-0842 — David Kamau — KMFA 482X — Westlands Main Stage — 412 rides.
This is a public demonstration profile and is not linked to a real authenticated
driver account. Replace or remove it before a production rollout if it is no
longer desired.
