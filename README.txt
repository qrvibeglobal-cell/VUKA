VUKA PASSENGER MAP PWA — INSTALL / DEPLOY
========================================

WHAT'S INCLUDED
- index.html: deployable VUKA app (complete HTML + inline CSS/JS)
- VUKA_PASSENGER_MAP.html: same complete source file
- manifest.webmanifest: PWA manifest
- sw.js: app-shell-only offline cache (v8)
- logo.png and icons/: VUKA assets
- SUPABASE_SETUP.sql and ENTRY_FLOW_MIGRATION.sql: database setup/migration

PASSENGER UI
- Full-screen Leaflet map centered at [-1.275, 36.810], zoom 14
- CartoDB Positron tiles
- Pickup pin, destination pin, route line, six animated sample VUKA bike markers
- Bottom route sheet and fixed Ride / Scan QR / Safety / Driver-Lead tabs
- Pickup and destination selectors, quick destinations, fare estimate, QR scanner,
  Demo Scan, trip sharing, passenger recent-trip history
- Eco Mode hides the map and retains a text-first route screen

MAP LIBRARY / TILES
Leaflet 1.9.4 is loaded from jsDelivr CDN. No Google Maps API is used.
The tile URL is the requested CARTO Positron endpoint:
https://{s}.basemaps.cartocdn.com/light_all/{z}/{x}/{y}{r}.png

IMPORTANT CURRENT CARTO REQUIREMENT (checked 14 Dec 2026)
CARTO's current Basemap terms require a CARTO-issued key for its Free Basemap
service. The free key does not require a credit card. For commercial use, the
current Free tier lists up to 1,000,000 tile requests per calendar month; higher
usage requires a paid commercial tier. Terms and limits can change.

The supplied CARTO Basemaps API key is already configured in index.html and
VUKA_PASSENGER_MAP.html. The key is appended as ?key=... to each Positron tile
request. No further key setup is needed before testing.

CARTO keys are browser-visible by design when used in raster tile URLs. After
deployment, restrict this key to your production website origin in the CARTO
Basemaps dashboard where available. Do not reuse it for unrelated projects.
Keep CARTO attribution visible; it is included in the map.

IMPORTANT MAP LIMITATION
The drawn route is a straight line between the two preset area coordinates.
Fare distance is a Haversine estimate multiplied by the 1.35 road factor.
This is not turn-by-turn routing or traffic-aware navigation.

SUPABASE AND LOCAL FALLBACK
- Supabase remains the cloud source of truth for online accounts and business data.
- If Supabase/Auth/REST is unreachable, the app switches to in-memory local demo
  operation for the current page session.
- Offline demo entries are not uploaded and disappear when the page is closed.
- An offline sample driver is explicitly labeled DEMO / not live-verified.
- No business records are written to localStorage or sessionStorage. sessionStorage
  is used only for Supabase auth session tokens, as in the previous release.
- No M-Pesa API or payment gateway is connected; Cash / direct M-Pesa confirmation
  remains a user-entered record only.

DEPLOY
1. Extract the ZIP.
2. Upload every extracted file/folder to the root of the GitHub repository.
3. Make sure index.html, manifest.webmanifest, sw.js, logo.png and icons/ are at
   the deployed root.
4. Configure the free CARTO key in index.html if needed.
5. Redeploy on Vercel using HTTPS.
6. On a previously installed phone, close/reopen the app or reload once so the
   v8 service worker can replace the previous app shell.

No Supabase SQL change is required for the passenger map UI itself. Run the
included SQL only if the Supabase database has not yet been configured.
