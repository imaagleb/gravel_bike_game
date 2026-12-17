# Graveloop interactive audio

Open **Звук** from the main menu or **Пауза → Настройки → Звук** on Original Island.
The sliders control Master, Bicycle, Environment, Weather and UI. The mixer saves levels
to `user://audio.cfg` after 350 ms of inactivity and flushes pending edits on exit.
The volume curve is quadratic. Master has a hard limiter with a −1 dB ceiling.

## Signal sources

- `scripts/audio_manager.gd` runs one player per loop. Contact, cadence, coasting,
  braking, wind and rain change gains and playback rates. Jump and landing are one-shots.
  The hub reference speed is four wheel revolutions per second. A negative cadence
  falls back to speed. Without measured cadence or power, coasting on a trainer cannot
  always be distinguished from pedalling. The audio code never writes to the trainer.
- Original Island uses the existing surface IDs, tree positions from completed chunks,
  distance to water and coastline, wind vector, precipitation and solar elevation.
  A 3D water emitter follows the local distance gradient. Manual distance attenuation
  avoids large gain changes when the camera moves. The sample interval is at most
  120 ms during normal updates, with an earlier refresh after two metres of travel.
- Alpine Coast uses the gravel strip, grass verges and an approximate sea edge at
  27 m to the right of the road centre. Frostland uses snow and fixed daylight.
  Both mountain scenes estimate tree cover from road offset.

## Assets and provenance

All eleven new mono PCM resources in `audio/synth/` are rendered from seeded noise,
oscillators and envelopes by `tools/render_audio.gd`. No external recordings, sample
packs or third-party audio libraries were added. The renderer is offline and uses
Godot's built-in WAV resource format at 24 kHz with 16-bit samples.

| Resource | Synthesis |
| --- | --- |
| asphalt, grass, sand, snow | Filtered rolling noise, tread tone and grains of different sizes |
| hub, chain | Paired metallic transients at 18 strikes per wheel turn and 42 teeth per crank revolution |
| brake | Friction noise and two modulated tones |
| rain, leaves | Filtered noise with overlapping drops or rustling grains |
| night | Groups of short insect chirps |
| click | Two decaying UI tones |

The eight existing OGG files are unchanged. Git history includes `00f7111` and
`97d4c49`. A local generator named `build/sound.py` describes corresponding synthesis,
but an exact match and the original rights records have not been independently verified.

## Reproduction

Run these commands from the repository root with Godot 4.7 after importing the project.
The first command replaces the generated resources. The second runs the checks without
changing the player's preferences.

```sh
godot --headless --path godot -s res://tools/render_audio.gd
godot --headless --path godot -s res://tools/check_audio.gd
```

The check covers surface transitions, cadence, brakes, air time, day and night, weather,
water continuity, pause, slider persistence and nonzero audio on all five buses.
Listen on the target equipment to evaluate timbre, balance and spatial direction.
