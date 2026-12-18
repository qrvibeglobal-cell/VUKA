VUKA VER.1.0 FINAL — DEPLOYMENT GUIDE
=====================================

PACKAGE CONTENTS
----------------
index.html                         Main application entry point
VUKA_V1_FINAL.html                 Same full, standalone application source
manifest.webmanifest               PWA install metadata
sw.js                              Versioned app-shell service worker (v1.0 final)
logo.png and icons/                 Brand and app icons
SUPABASE_SETUP.sql                 Initial database schema (run only on a new project)
ENTRY_FLOW_MIGRATION.sql           Passwordless/anonymous entry migration
PASSENGER_EXPERIENCE_MIGRATION.sql Passenger safety contact and trip coordinates
VUKA_V1_FINAL_MIGRATION.sql        Version 1.0 driver demo and seven-day ledger migration

DEPLOY TO VERCEL
----------------
1. Extract this ZIP.
2. Upload ALL extracted files and folders to the ROOT of the VUKA GitHub repository.
   Do not upload only the ZIP file. Keep index.html at the repository root.
3. Let Vercel deploy the updated repository.
4. Open the HTTPS deployment URL on a phone.
5. For an installed PWA, close/reopen it after deployment. The service worker cache
   is versioned as vuka-ver-1-0-final and should replace earlier app-shell versions.

SUPABASE SQL ORDER
------------------
If this is a brand-new Supabase project, run the SQL files in this order:
  1. SUPABASE_SETUP.sql
  2. ENTRY_FLOW_MIGRATION.sql
  3. PASSENGER_EXPERIENCE_MIGRATION.sql
  4. VUKA_V1_FINAL_MIGRATION.sql

If the existing VUKA project already has the initial schema and passenger
migrations, run VUKA_V1_FINAL_MIGRATION.sql only when it has not already been
applied, then run VUKA_SMART_METER_MIGRATION.sql once.

Supabase Authentication must have Anonymous Sign-Ins enabled for the app's
passwordless demo and passenger guest sessions. The browser uses the project's
public/publishable key; table access is controlled by RLS and RPC permissions.
Do not place a Supabase service_role key in the HTML.

VUKA VER.1.0 FEATURES
--------------------
- First launch opens the Passenger full-screen map directly.
- Fixed bottom workspace tabs: Ride / Driver / Chairman.
- Last active workspace is remembered with IndexedDB; there is no localStorage
  or sessionStorage usage. IndexedDB stores only Supabase Auth sessions and the
  last active workspace preference, not business/ride/ledger records.
- Driver tabs: Operations / Ledger / ID & Proof.
- Demo driver uses Westlands Sarit Stage and a green VERIFIED badge.
- Six preceding days plus today are seeded in the demo ledger: daily revenue
  KES 1,800–2,600 and expenses KES 1,100–1,500.
- Reset Demo removes the demo workspace's demo rides/ledger entries and reseeds
  the sample data. It is intended only for profiles flagged is_demo = true.
- Passenger camera QR scanner uses html5-qrcode from jsDelivr CDN.
- Ride keeps Scan Bike QR as its always-available primary action; ride lifecycle actions remain in the secondary action row.
- Safety & Trips uses extra top/bottom spacing so the savings explanation remains fully visible above the map boundary.
- Camera access requires HTTPS (or localhost during development) and permission.
- Manual Driver ID and Demo Scan remain available when the camera library or
  camera permission is unavailable.
- A4 QR sticker printing produces six stickers per A4 portrait sheet. Driver
  prints six copies of their QR; Chairman prints up to six stage member QR labels.
  Choose Print / Save PDF in the browser print dialog to save as PDF.

DEMO AND VERIFICATION NOTE
--------------------------
The demo driver profile is sample data for testing the product flow. Its green
VERIFIED badge is a DEMO state, not a real-world identity, licence, insurance,
police or regulatory verification. Real drivers registering through the normal
path remain PENDING until a stage administrator verifies them.

OFFLINE BEHAVIOUR
-----------------
The Service Worker caches only the static app shell. It does not cache operational
records. If the database cannot be reached, the app offers a temporary in-memory
fallback for basic demo actions. Those offline fallback records disappear when
the page is closed and are NOT synced later. A displayed offline demo must not
be represented as a live, cloud-verified driver.

THIRD-PARTY SERVICES
--------------------
Leaflet and html5-qrcode are loaded from jsDelivr CDN. CartoDB Positron map tiles
are requested with the configured CARTO public key. Photon is used for place
search/reverse-geocoding. These network services are not included in offline
cache. Respect each provider's usage limits and terms.

PAYMENTS
--------
No M-Pesa API or payment gateway is connected. The app records the payment
method the passenger/driver confirms (Cash or M-Pesa direct payment).


Ver.1.0.1 role separation update:
- Passenger bottom navigation contains Ride and Safety & Trips only.
- Driver bottom navigation contains Operations, Ledger, and ID & Proof only.
- Chairman has a dedicated Stage navigation item.
- Open ?mode=driver or ?mode=chairman to launch that workspace directly. The preferred workspace is remembered.
- Tap the VUKA logo five times or long-press it to open the workspace switcher.
- Offline development badge/toasts removed from passenger map; sample ledger notes use realistic descriptions.
- Only the preferred workspace label is stored in localStorage; operational records remain in Supabase / existing auth storage.


VUKA Ver.1.0.3 — Safety & Ride polish
- Driver pairing badge displays VERIFIED.
- Safety & Trips shows the verified rider line and has increased top/bottom sheet spacing to prevent clipping.
- Ride primary action is always labelled Scan Bike QR and opens the camera scanner without requiring a destination.
- No duplicate Safety & Trips text link appears below the Ride primary action; the passenger bottom navigation remains the entry point.
- Updated the offline verification toast wording without suggesting offline verification is complete.


Ver.1.0.5 black-primary brand update (includes Ver.1.0.4 QR / ID features):
- The driver QR is a real, scannable QR containing the canonical Driver ID (for example VK-NBO-0842). Operations My QR, official ID card, and printed QR stickers all encode the identical payload.
- Passenger scanning uses html5-qrcode and accepts the raw Driver ID, VUKA-prefixed IDs, and URLs containing driver / driver_id / id query parameters.
- A valid QR is verified against the active VUKA public driver registry. The camera stops before the verified pairing flow continues. If no destination is selected, the driver is paired and the passenger is asked to choose a destination; the app does not falsely mark a trip as in progress. If a destination is already selected, a real ride record is started and the UI shows Riding.
- Demo Scan buttons are removed from both passenger and scanner screens. Manual verification starts with VK-NBO-0842 prefilled.
- Scanner helper text is reduced to: Align driver QR within frame.
- ID & Proof keeps the horizontal graphite payment-card layout and on-card QR. The black-and-white VUKA logo is now the default primary identity; the discontinued pointillist Art 01 logo has been removed. One alternate Coastal treatment remains optional.
- Updated PWA app icon and Service Worker cache: vuka-ver-1-0-5-black-primary.

Camera scanning requires HTTPS (or localhost), browser camera permission, the html5-qrcode CDN, and a network connection to the active public driver registry. The sample ID VK-NBO-0842 verifies only while that driver remains Active in the connected Supabase registry.


Brand revision: the black rounded-square VUKA wordmark is the default across the app, PWA icon and official ID. The uploaded pointillist logo has been removed from the app and package.


VER.1.0.6 SMART METER UPDATE
- The fixed official black Vuka icon is used in all workspaces and ID/proof cards.
- The Passenger shell renders before Leaflet, which loads asynchronously over a light-grey map canvas.
- iOS viewport zoom is disabled and form controls use 16px minimum text.
- Street rides can start after verified bike QR scan without a destination; GPS distance and elapsed time update the fair meter.
- Quick destination chips: CBD, Westlands, Kilimani, Sarit Centre, Yaya Centre and JKIA.

SUPABASE ACTION REQUIRED
Run VUKA_SMART_METER_MIGRATION.sql once in Supabase SQL Editor after your existing VUKA migrations and before publishing this app version.
Fare formula shown in the app: KES 50 base + KES 35/km + KES 2/min, rounded up to the next KES 10. GPS permission is needed for distance measurement; without GPS the time-based meter still runs and the app indicates GPS status.


VER.1.0.6 — SMART METER / iOS / FAST SHELL
- The black rounded-square Vuka icon is fixed as the only official logo across Passenger, Driver, Chairman, the ID card and the PWA.
- The exact iOS viewport setting disables user zoom; input, select and textarea controls use at least 16px text. Horizontal overflow is locked.
- Passenger first paint renders the map sheet and controls immediately. Leaflet CSS/JS are injected asynchronously after the first render; the map canvas is light grey while loading.
- Scanning a verified driver QR with no destination starts a street meter ride. GPS distance and elapsed time are displayed live. The UI fare is KES 50 base + KES 35/km + KES 2/min, rounded up to the next KES 10.
- GPS start coordinates are nullable until a real GPS fix is acquired, preventing the Nairobi map fallback coordinate from being counted as passenger travel.
- Quick destination chips are CBD, Westlands, Kilimani, Sarit Centre, Yaya Centre and JKIA. Choosing one before scanning retains the fixed destination fare workflow.
- Server elapsed time for meter fares is derived from the ride created_at timestamp. GPS distance is supplied by the passenger device and should be field-tested for accuracy before commercial launch.
- Run VUKA_SMART_METER_MIGRATION.sql once in Supabase SQL Editor after existing VUKA schema, entry-flow and passenger-experience migrations. This adds the three smart-meter RPCs and preserves the existing completed-ride ledger trigger.
- Service Worker cache: vuka-ver-1-0-6-smart-meter.


V1.0.7 MAP BALANCE UPDATE: Passenger bottom sheet reduced to a compact map-first height. Quick destination chips and fare controls remain available; sheet scrolls internally on short screens.


VUKA v1.0.8 update: draggable passenger bottom sheet (swipe down to collapse, swipe up to expand), map-first layout and clearer QR camera viewfinder overlay. Existing Supabase schema and smart-meter SQL are unchanged.

V1.0.9 update: touch-driven bottom-sheet dragging on iOS, direct-manipulation feedback while dragging, compact map-first state, corrected collapsed-state selectors, keyboard/tap handle fallback, QR camera framing recentered on the reader, and camera video fit changed to contain to avoid cropping QR edges. Service-worker cache name bumped to force shell refresh.


VUKA Ver.1.0.10 UI FIX
- Removed the wrapping visible swipe instruction label.
- Replaced the narrow handle with a full-width 42px grab area.
- Simplified delegated Pointer Events drag controller with touch fallback.
- Bumped service-worker cache version to vuka-ver-1-0-10-drag-handle-fix.

VUKA Ver.1.0.11: Swipe the handle down to close all destination and fare controls, leaving only the map, small handle, and bottom nav. Passenger nav is Ride | QR | Safety & Trips; QR opens the scanner.


VUKA Ver.1.0.12 UI update:
- Compact Ride destination sheet to increase visible map area.
- Horizontal quick-destination chips.
- Removed duplicate Scan Bike QR action from Ride sheet.
- Central rounded Scan Bike QR primary navigation button.
- Fare estimate explicitly labelled indicative and not compulsory.


Ver.1.0.13 map-first layout update:
- Removed the six quick destination chips to reserve vertical space for the map.
- Reduced the standard Ride sheet to a compact 136px panel; map remains full-screen behind it.
- Destination text search and map-based destination selection remain available.
- Fare guidance and disclaimer are compact and clearly advisory, not compulsory.
- Central bottom navigation button is the single, prominent Scan Bike QR action.
- Service Worker cache key updated to vuka-ver-1-0-13-map-first-qr-primary.


VUKA VER.1.0.14 — WALLET QR / NO MAP
- Passenger Ride is redesigned as a lightweight white Wallet-style QR and smart-meter UI.
- Leaflet CSS/JS, map container, map initialization and map controls have been removed.
- Passenger navigation contains Ride and Safety & Trips only; the hero Scan Bike QR button opens the existing QR scanner.
- Quick fare check uses two rows of one-tap area buttons (From / To).
- Fare is explicitly labelled as a non-binding estimate.
- Hardware Back closes the active QR / ID modal before navigating away.
- Existing Driver ledger, ID card, Chairman roster/ledger, A4 sticker printing and Smart Meter RPCs are retained.


VUKA VER.1.0.15 — WALLET QR LITE
- Leaflet/map library and map container are absent from the passenger build.
- QR library is loaded on demand when the scanner is opened.
- Blur/backdrop filters and box shadows are disabled throughout the app for low-cost devices.
- All form inputs/selects enforce a 16px minimum font size; viewport and 100dvh shell are locked.
- Offline sample driver VK-NBO-0842 runs a clearly labelled simulated meter with auto-counting distance/time. No demo ride is uploaded or treated as a live verification/payment.
- Live driver QR verification and meter rides continue to use the Supabase registry/RPCs.
- Service worker cache: vuka-ver-1-0-15-wallet-qr-lite.


VER.1.0.16 PREMIUM WALLET POLISH
- Instant Ride title and concise QR subtitle.
- Deep navy gradient pass card with geometric VUKA watermark and fine border.
- Compact horizontal fare segments with ticket-style 8px radius and refined KES amount.
- Removed destination-required branch from QR street-meter flow; no-destination QR pairing starts smart meter.
- Removed lengthy fare instructions from Quick fare check.
