# Original Island — visual audit / phase 01

Audited terrain.gd, woodland.gd and bundled license notices. Production terrain uses procedural flat-shaded woodland meshes rather than the bundled GLTF tree packs. Trees use jittered 6 m grid, grass 3000 candidates per 64 m chunk, flowers every 13th accepted candidate, rocks are low-resolution SphereMesh. MultiMesh and chunk streaming already exist. Preserve terrain height, route functions, collision placement and RNG sequence.

Pilot: select a continuous 200–300 m existing gravel route with forest and a clearing in Original Island, record coordinates after inspecting in Godot. No new map. Compare before/after at identical camera and time. First integrate five suitable textured conifer variants and broadleaf meshes from existing assets, normalize pivots and dimensions, use shared materials and MultiMesh. Keep colliders unchanged. Audit GLTF node hierarchy, triangle counts, texture alpha and export compatibility before integration. Add clustered understory in a separate deterministic visual-only pass. Do not expand island-wide until screenshots and performance are approved.

Asset notices: Gravel Rally tree pack by deni_spa (CC BY 4.0), Pine Forest at Sunset by Jagobo (CC BY 4.0); see bundled license.txt files. Preserve credits in distributed build and note modifications. Source licenses not independently verified. No runtime or visual tests performed in this audit.

Acceptance: existing route and physics unchanged; no foliage in road, buildings or jump zones; no missing textures; compare midday, sunset and rain; measure frame time, memory and loading at 1080p. Follow VISUAL_STANDARD.md.
