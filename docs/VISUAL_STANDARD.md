# Graveloop Visual Standard — Stylized Naturalism v1.0

Mandatory art direction for all maps, procedural generators, assets and future visual changes. Applies to Original Island first, then Alpine Coast and Frostland. Preserve gameplay, road network, terrain sampling, routes and trainer integration.

## Reference hierarchy
Reference A: lush alpine valley, layered irregular conifers, dense grass, broadleaf crowns, blue and yellow flower clusters, rounded fractured rocks, pale mountain faces, cyan atmospheric depth.
Reference B: coastal gravel cycling, readable warm road, natural shoulders, blue sea, layered mountain silhouettes, timber fences, anatomically credible cyclist. Use its composition, not its simplified cone trees.

## Mandatory asset rules
- No visible cone-stack trees, sphere crowns, uniform green carpets, identical repeated silhouettes or primitive rocks as final near-field assets.
- Conifers: irregular tiered branch silhouettes, visible trunk, tapered drooping branch tips, at least 5 distinct meshes per biome; broadleaf trees: clustered irregular crowns and branching trunks. Use textured foliage meshes with alpha scissor, varied scale, rotation and hue.
- Grass: clustered blade meshes with tapered tips, subtle wind, root-to-tip color variation; flowers in irregular patches, never uniform random confetti. Leave riding surface clear.
- Rocks: asymmetric fractured silhouettes, bevels and varied scale; coherent stone colors, subtle normal and roughness detail. Mountains: connected ridges and erosion-like gullies, snow by altitude and slope, never isolated cones.
- Roads: warm compacted gravel with fine detail normal, wheel tracks, scattered small stones, gradual shoulder transition; asphalt distinct. Preserve physical road width and collision.
- Water: layered waves, Fresnel, shallow turquoise shore and foam where water meets land; no flat blue slab.
- Rider: credible anatomy, fitted jersey, vented helmet, proper gravel drop bars and consistent scale; keep existing IK and tricks. Brand blue #487FFF, graphite #222A36.
- Lighting: soft directional sun, cool ambient shadows, atmospheric perspective, readable night and weather. Avoid excessive bloom, saturation, fog and motion blur. Use ACES and SSAO where supported and measured.
- Palette: foliage #315D38 / #719D45, grass #83A94D, rock #929DA7, gravel #BC9674, sky #62B9E0, water #2679B4. Seasonal variants retain material language.

## Generation contract
Use deterministic seeded biome patches, slope/altitude/moisture masks and road-distance exclusions. Cluster trees and understory naturally; reserve sightlines, intersections, buildings and lamp clearance. Use real asset variants rather than recolored primitive substitutes. Near-field detail is highest within 40 m, medium LOD 40–120 m, simplified distant silhouettes beyond; tune distances with profiling. MultiMesh per species/material/LOD, chunk streaming, limited shadows and collision only where needed. Keep visual meshes independent of physics. Never regenerate the island layout to change art.

## Delivery gates
1. Audit existing assets and redistribution licenses; no unlicensed assets.
2. Build a 200–300 m representative section on Original Island using production terrain generator.
3. Capture identical camera screenshots at midday, sunset, night and rain; compare to both references.
4. Verify first/third person, road clearance, collisions, trainer, routes, tricks and map loading.
5. Measure frame time and memory on target hardware; provisional target 60 FPS at 1080p, not a guarantee. Record hardware and settings.
6. Only after approval extend to whole island and other maps. No claims of visual completion without actual Godot captures and runtime checks.

## Agent instruction
Read this standard before modifying world visuals. Reject changes that introduce primitive near-field placeholders as final art. If suitable meshes or runtime validation are unavailable, report the blocker instead of claiming reference-quality graphics. Keep changes small and testable; preserve unrelated local work.
