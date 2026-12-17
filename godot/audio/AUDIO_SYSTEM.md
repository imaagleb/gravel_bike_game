# Graveloop Adaptive Audio System

## Phase 01 — implemented
Existing OGG loops: gravel on gravel only, drivetrain by cadence (fallback speed), wind by speed, jump/landing events, landing intensity from previous vertical velocity, pause and smooth gain/pitch transitions. No new recordings or license claims. Pitch ratios are initial tuning, not calibrated to the source recording.

## Phase 02 — recordings
Acquire and verify commercial redistribution rights for asphalt, grass, sand, freehub ratchet, chain under load, brake, tyre skid, suspension/landing variants, clothing and trick movement. Prefer original recordings or CC0; keep source URL, author, license, edits and attribution in an asset manifest. Prepare seamless mono loops for bike emitters and stereo ambience, 48 kHz, consistent loudness and headroom. Do not ship unverified samples.

## Phase 03 — mixer
Separate Master / Bike / Environment / Wind / Impacts / UI buses, persistent volume controls, limiter, first/third person perspective mix, spatial remote riders. Freehub follows wheel speed when cadence is zero; brake depends on brake input and speed; surface crossfades, landing variants by impact and surface. No music required during riding.

## Acceptance
Test idle, trainer cadence with zero speed, coasting, all surfaces, transitions, jump and tricks, pause/resume, camera changes, route mode, and long sessions. Check clipping, seamless loops, CPU and export. Current implementation not runtime-tested. Existing recording licenses and loop quality not audited.
