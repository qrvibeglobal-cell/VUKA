VUKA PASSENGER EXPERIENCE — NAIROBI SEARCH & SAFETY
===================================================

PACKAGE CONTENTS
- index.html: deployable complete VUKA app (inline CSS and JavaScript)
- VUKA_PASSENGER_EXPERIENCE.html: same complete source
- VUKA_PASSENGER_MAP.html: compatibility copy of the complete source
- PASSENGER_EXPERIENCE_MIGRATION.sql: adds emergency WhatsApp and route coordinates
- SUPABASE_SETUP.sql: original database setup
- ENTRY_FLOW_MIGRATION.sql: passwordless role-first entry migration
- manifest.webmanifest, sw.js, logo.png, icons/: PWA shell assets

PASSENGER EXPERIENCE
- Preserves the full-screen Leaflet map, white bottom sheet and fixed 4-tab navigation.
- From / To are text search fields, not static selects.
- Photon autocomplete searches around Nairobi (max 5 candidates, 380 ms debounce,
  AbortController cancellation, Nairobi bounding filter).
- Empty fields show six quick places: JKIA Airport, CBD, Westlands, Yaya Centre,
  Sarit Centre, and University of Nairobi Main Campus.
- Selecting a place positions the relevant pin and recalculates the fair-fare estimate.
- Tapping within the Nairobi map area pins To, then Photon reverse lookup supplies a label;
  if reverse lookup is unavailable, the coordinate label remains usable.
- GPS sets From to the device location when it is in Kenya. Outside Kenya, denied,
  unavailable, or timed-out GPS falls back to Westlands and displays
  “Demo Location (Nairobi)”.
- Scan Bike QR remains available before a destination is selected. After pairing,
  the user can select a destination and the active action becomes Start ride.
- Safety & Trips shows the count of completed rides rated Good, an estimated savings
  figure, recent trips and an emergency family WhatsApp contact field.
- Savings shown are a model estimate using 20% of recorded completed fares, not a
  guaranteed or measured overcharge saving.

FARE AND ROUTE LIMITATIONS
- Fare is a VUKA estimate using the configured base fare, per-kilometre rate,
  Haversine distance and 1.35 road factor. “Official Fair Fare” is the in-app VUKA
  reference label; it is not a government-issued tariff.
- The map route is a straight line between selected coordinates. It is not
  road-snapped navigation, traffic-aware routing or an ETA guarantee.
- The six moving bike markers are demonstration markers, not live GPS vehicles.

MAP SERVICES
- Leaflet 1.9.4 is loaded from jsDelivr CDN.
- CARTO Positron tiles use the configured public browser key already embedded in HTML.
- Photon is called at https://photon.komoot.io/api/ and /reverse. It is a public
  geocoding service; requests are debounced and limited to five results. It may
  throttle high-volume traffic and does not provide a guaranteed production SLA.
- OpenStreetMap and CARTO attribution remains visible on the map.
- No Google Maps API or paid mapping service is used.

SUPABASE AND OFFLINE BEHAVIOUR
- Supabase remains the cloud source of truth for account profile, ride history,
  emergency contact, driver business ledger, savings, and stage roster.
- This release adds profile.emergency_whatsapp and route coordinate columns to rides.
- If the Supabase connection fails, app interactions can continue as a temporary
  in-memory demo for the current open page. That offline data is not persistent,
  not synced later, and disappears when the page is closed.
- No business data is written to localStorage or sessionStorage. IndexedDB is used
  only for the Supabase authentication session tokens.
- Service Worker caches only the app shell, not user records, routes, phone numbers,
  business ledger entries or Supabase responses.
- Cash and direct M-Pesa confirmation remain manual records; no payment API is used.

DATABASE MIGRATION ORDER
For an existing VUKA project that already ran both base migrations, run only:
1. PASSENGER_EXPERIENCE_MIGRATION.sql

The expected prior migrations are:
1. SUPABASE_SETUP.sql
2. ENTRY_FLOW_MIGRATION.sql
3. PASSENGER_EXPERIENCE_MIGRATION.sql (this release)

DEPLOY
1. Extract this ZIP.
2. Upload every file and folder inside vuka-passenger-map-pwa to the root of the
   GitHub repository used by Vercel.
3. Confirm index.html, manifest.webmanifest, sw.js, logo.png, icons/ exist at root.
4. Run the SQL migration above in Supabase SQL Editor.
5. Redeploy on Vercel over HTTPS.
6. Reload/reopen the installed PWA so Service Worker cache v9 takes over.

No real production Photon or Supabase request was performed in this build environment.
Static JavaScript syntax and package integrity checks were run; real service connectivity
must be checked after deployment.
