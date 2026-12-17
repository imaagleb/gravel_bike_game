# Original Island streaming audit

Godot 4.7.2, Forward+ Vulkan, RTX 3050 (driver 610.88), i5-12400F, 2560×1440.
The local Nature MegaKit was available. All runs used medium vegetation, uncapped
rendering, VSync off and dummy audio. No saved graphics preferences were changed.

## 240 m camera traverse

The test starts at (832, 321) in XZ, warms up for 90 frames, and moves 0.25 m
along +Z for each of 960 frames. It runs the production camera, terrain and weather
updates with scripted positions. Rider physics and the normal game update loop are
disabled. Results describe this camera path, with no guarantee of full-ride FPS.

| Build and settings | Mean FPS | Frame p95, ms | Frames over 25 ms | Streaming p95, ms | Scene ready, s |
| --- | ---: | ---: | ---: | ---: | ---: |
| 15aa625, native, high shadows, repeat | 49.58 | 28.02 | 268 | 4.29 | 5.48 |
| Updated, native, high shadows | 51.00 | 26.40 | 146 | 2.64 | 2.94 |
| Updated, native, medium shadows | 55.74 | 25.00 | 46 | 2.73 | 2.87 |
| Updated, FSR 75%, high shadows | 64.06 | 21.63 | 0 | 2.65 | 2.92 |
| Updated, FSR 75%, medium shadows | 68.36 | 20.47 | 0 | 2.62 | 2.95 |

GPU contention was substantial. An earlier baseline ran at 7.25 FPS and GPU
utilization outside the benchmark reached 99%. The repeated native comparison
shows a smaller streaming cost, but the FPS difference cannot be attributed
reliably to these changes. None of the runs reached 16.67 ms at p95.
The existing medium shadows preset also changes fog and screen-space effects.

On the repeated native baseline versus the updated native build, mean Godot
render counters were 900 vs 890 draw calls and 3.09M vs 1.04M reported primitives.
Streaming p99 was 5.26 vs 2.83 ms. The queue at frame 720 held 97 vs 27 distant
tiles. Scene ready measures adding the instantiated scene to the tree.

## Findings and checks

- Repeated height and surface sampling dominated near generation. The new grid
  reuses samples within one build. The distant mesh indexes shared vertices.
  Water and meadow batches now yield at more points in the existing budget.
- The previous mesh bake discarded imported LOD indices and switched tree
  silhouettes at distance. Single upright assets now keep their native LODs.
  All 19 blades remain in each meadow tuft at each LOD. Grass placement and
  visibility distances are unchanged.
- Terrain remains visible until its replacement is available. Tree batches fade
  during streaming, and distant batches stop casting shadows. The queue favors
  terrain in front of the camera without dropping the remaining tiles.
- The water and ground shaders skip dry-weather ripple work and noise outside
  the affected masks. The 24-step upper bound on reflections remains unchanged.
- Compared near terrain, expanded horizon vertices/normals/UVs, water mesh,
  obstacle transforms and grass transforms at (12,4), (13,5), (0,0), (-8,-1),
  (17,5), (-9,6) and (31,1). The corresponding hashes matched. Checked daylight,
  sunset, night, rain, cockpit and chase views. Reversals and teleports returned
  to nine near chunks with no pending near work or remaining temporary surfaces.

## Reproduce

Run from the repository root after import. Add `-- --bench-fsr`,
`-- --bench-medium` or `-- --bench-fsr --bench-medium` for the other presets.

```sh
godot --path godot --windowed --resolution 2560x1440 --disable-vsync --audio-driver Dummy -s res://tools/bench_stream.gd
```

During a normal Original Island ride, F3 toggles a 250 ms performance summary.
Build times accumulate CPU slices for the last completed near and distant tiles.
The separate streaming peak includes the full update call for one frame.
