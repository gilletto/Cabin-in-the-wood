# Footsteps

Real recordings of footsteps downloaded from [Freesound](https://freesound.org), in place of the
footsteps generated in code. **All of them are CC0 (public domain)**: they can be used,
modified and sold without asking anyone and without any obligation to credit the author. The license
was checked twice on the page of each sound on 2026-12-01. The authors are
credited anyway, as a courtesy, here and in `CREDITS.md`. The whole previews are in
`originals/` (excluded from git, ignored by Godot).

## How the game uses them

`scripts/level/player.gd` loads all the files in the folder by prefix and at every step
checks what the feet are resting on:

| Where | Prefix |
|---|---|
| floor of the cabin, porch, step, stumps and logs | `step_wood_` (every now and then also `board_creak_`, only here) |
| terrain with leaves texture | `step_leaves_` |
| terrain with grass texture | `step_grass_` |
| terrain with path or needles texture | `step_dirt_` |
| terrain with mud texture | `step_mud_` |
| terrain with gravel texture | `step_gravel_` |
| terrain with rock texture, boulders and stones of the ford | `step_rock_` |
| inside the stream (within 0.5 m of the water's center) | `step_water_` |

Outdoors, what counts is the terrain texture under the player (Terrain3D: the base one, or the
overlaid one where it dominates). If a surface has no files, the most similar one is used (in the end
`step_wood_`). Random variant, never the same one twice in a row, pitch and volume varied
slightly; when running the steps are louder. The volume of each surface is in `STEP_DB` of
`player.gd` (matched by measurement to the volume of the old steps: the leaves remain a touch
louder, the grass quieter).

**Nobody has listened to them**: chosen and checked only with measurements. The doubts are listed in
each section; the first ones to listen to are the water, the grass and wood steps 04-06.

## How to redo them

In `tools/` are the scripts (they need numpy and ffmpeg), each with its own
`manifest_*.json`:

- `python -I build_steps_wood.py ../originals ..`
- `python -I build_steps_outdoor_soft.py ../originals ..` (leaves, grass, dirt)
- `python -I build_steps_outdoor_hard.py ../originals ..` (gravel, mud, rock, water)

## Steps on the wooden floor and creaking boards

| Prefix | When it plays |
|---|---|
| `step_wood_` | a player step on the cabin's planking (and on the porch or the wooden step) |
| `board_creak_` | every now and then, together with a step: a floor board creaking under the weight |

All the clips are mono, WAV 16 bit, 44.1 kHz.

- **Steps.** They start 5 ms before the attack, because the game plays them at the exact moment of the step. They have a peak of -3 dBFS; then the louder variants were lowered so that the perceived loudness stays within 2 dB: all between -30 and -28 LUFS. The loudness is measured with 0.5 s of silence around, because the clips are shorter than the 400 ms block of the standard.
- **Creaks.** They have a peak of -6 dBFS and they too are matched within 2 dB (between -22.5 and -20.5 LUFS).

The clips are built by `tools/build_steps_wood.py` (`python -I build_steps_wood.py ../originals ..`), which also writes `tools/manifest_steps_wood.json`.

### Steps

| File | Duration | Source (author, section used) | Edits |
|---|---|---|---|
| `step_wood_01.wav` | 0.42 s | [485421](https://freesound.org/people/IENBA/sounds/485421/) by IENBA, 7.196–7.616 s | mono, attack at 7.201 s, high-pass 60 Hz, decay from 100 ms after the peak (tau 90 ms), fades 3/60 ms, peak -3 dBFS then -0.9 dB |
| `step_wood_02.wav` | 0.42 s | [485421](https://freesound.org/people/IENBA/sounds/485421/) by IENBA, 12.500–12.920 s | as above; here the step begins with the heel strike and the ball of the foot lands 100 ms later |
| `step_wood_03.wav` | 0.42 s | [485421](https://freesound.org/people/IENBA/sounds/485421/) by IENBA, 16.359–16.779 s | as above |
| `step_wood_04.wav` | 0.40 s | [614291](https://freesound.org/people/jb_stems/sounds/614291/) by jb_stems, 5.707–6.107 s | mono, attack at 5.712 s, high-pass 60 Hz, lows -6 dB below 150 Hz (shelf up to 320 Hz: the original booms much more than the others), decay from 120 ms after the peak (tau 80 ms), fades 3/60 ms, peak -3 dBFS then -3.3 dB |
| `step_wood_05.wav` | 0.40 s | [614291](https://freesound.org/people/jb_stems/sounds/614291/) by jb_stems, 12.193–12.593 s | as above, then -2.5 dB |
| `step_wood_06.wav` | 0.40 s | [614291](https://freesound.org/people/jb_stems/sounds/614291/) by jb_stems, 26.890–27.290 s | as above, then -2.0 dB |
| `step_wood_07.wav` | 0.40 s | [543685](https://freesound.org/people/Nox_Sound/sounds/543685/) by Nox_Sound, 7.846–8.246 s (boots) | mono, attack at 7.851 s, high-pass 70 Hz (removed a rumble below 60 Hz in the tail), decay from 100 ms after the peak (tau 80 ms), fades 3/60 ms, peak -3 dBFS |
| `step_wood_08.wav` | 0.40 s | [543685](https://freesound.org/people/Nox_Sound/sounds/543685/) by Nox_Sound, 11.256–11.656 s (city shoes) | as above, then -1.8 dB |
| `step_wood_09.wav` | 0.40 s | [543685](https://freesound.org/people/Nox_Sound/sounds/543685/) by Nox_Sound, 23.047–23.447 s (mountain boots) | as above, then -1.4 dB |
| `step_wood_10.wav` | 0.30 s | [521589](https://freesound.org/people/Fission9/sounds/521589/) by Fission9, 0.927–1.227 s | mono, attack at 0.932 s, high-pass 60 Hz, decay from 80 ms after the peak (tau 70 ms), fades 3/60 ms, peak -3 dBFS then -2.2 dB. It is a boot on a hollow plank: fine for the porch too |

### Creaking boards

| File | Duration | Source (author, section used) | Edits |
|---|---|---|---|
| `board_creak_01.wav` | 0.47 s | [822745](https://freesound.org/people/Nox_Sound/sounds/822745/) by Nox_Sound, 2.173–2.640 s | mono (from 96 kHz stereo), high-pass 80 Hz, fades 10/60 ms, peak -6 dBFS. Dense clicks with a low groan; ends before the next creak |
| `board_creak_02.wav` | 0.74 s | [822745](https://freesound.org/people/Nox_Sound/sounds/822745/) by Nox_Sound, 9.650–10.385 s | mono (from 96 kHz stereo), high-pass 80 Hz, fades 10/80 ms, peak -6 dBFS. Series of clicks of the wood slipping |
| `board_creak_03.wav` | 0.63 s | [802577](https://freesound.org/people/qubodup/sounds/802577/) by qubodup, whole | mono, high-pass 80 Hz, 20 ms fade-in (the original already starts at full volume) and 100 ms fade-out, peak -6 dBFS then -0.6 dB. Long, tonal squeak |
| `board_creak_04.wav` | 0.85 s | [506665](https://freesound.org/people/Rudmer_Rotteveel/sounds/506665/) by Rudmer_Rotteveel, 0.046–0.900 s | mono, high-pass 80 Hz, fades 5/150 ms, peak -6 dBFS. A single creak with a tail that dies out |
| `board_creak_05.wav` | 0.77 s | [646696](https://freesound.org/people/SoundDesignForYou/sounds/646696/) by SoundDesignForYou, 0.085–0.850 s | mono, high-pass 80 Hz, fades 5/80 ms, peak -6 dBFS. Dry, regular clicks |

The creaks start 6 ms before the first millisecond above the -30 dB peak, except 03, which starts from the beginning of the file.

License of all the sources: [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/). I checked it on the page of each sound on 2026-12-01 and then rechecked it in the verification.

### The original recordings (in `originals/`)

| Number | Title | Author | Duration | Used in | Page |
|---|---|---|---|---|---|
| 485421 | Footsteps on wood floor | IENBA | 18.0 s | `step_wood_01-03` | https://freesound.org/people/IENBA/sounds/485421/ |
| 614291 | Boot Footsteps on wooden surface | jb_stems | 57.5 s | `step_wood_04-06` | https://freesound.org/people/jb_stems/sounds/614291/ |
| 543685 | Footsteps_Wood_Walk_Mono.wav | Nox_Sound | 24.5 s | `step_wood_07-09` | https://freesound.org/people/Nox_Sound/sounds/543685/ |
| 521589 | Hiking Boot Footsteps on Wooden Planks | Fission9 | 2.5 s | `step_wood_10` | https://freesound.org/people/Fission9/sounds/521589/ |
| 822745 | Foley_Creak_Wood_Floor_Sequence_Stereo | Nox_Sound | 20.7 s | `board_creak_01-02` | https://freesound.org/people/Nox_Sound/sounds/822745/ |
| 802577 | Creaking Floorboards 05 | qubodup | 0.63 s | `board_creak_03` | https://freesound.org/people/qubodup/sounds/802577/ |
| 506665 | Wood Creak Single V10 | Rudmer_Rotteveel | 1.2 s | `board_creak_04` | https://freesound.org/people/Rudmer_Rotteveel/sounds/506665/ |
| 646696 | Creaking Wooden Floor [8] | SoundDesignForYou | 1.0 s | `board_creak_05` | https://freesound.org/people/SoundDesignForYou/sounds/646696/ |
| 459970 | Footsteps on hollow wood | florianreichelt | 27.0 s | reserve (steps on hollow wood, for the porch) | https://freesound.org/people/florianreichelt/sounds/459970/ |
| 802579 | Creaking Floorboards 07 | qubodup | 0.88 s | reserve (another tonal squeak) | https://freesound.org/people/qubodup/sounds/802579/ |

### Notes

Nobody has listened to them: the choices come only from measurements (envelope, bands, attacks, centroid, peak, LUFS, correlation between variants). It is best to listen first to:

1. **step_wood_04-05.** Even after the shelf on the lows they are the darkest steps (centroid of about 170 Hz, against 240-420 Hz for the others). If they clash next to the others, lower the lows further (`JB_SHELF` in the script) or remove these variants.
2. **step_wood_02.** It is the only step with the full hit 100 ms after the start (the heel comes first).
3. **board_creak_03.** It is a high-pitched, tonal squeak: it might sound like a door or a piece of furniture.
4. **board_creak_01, 02 and 05.** They are low groans (120-200 Hz) and on laptop speakers they might be barely audible.

The new steps are quieter than the synthetic ones: it may be worth raising the volume of the steps in the game by 2-4 dB.

## Outdoor steps: leaves, grass, dirt

One step per file, isolated from real recordings of walking (shoes or boots, normal pace). Each clip starts 6 ms before the attack, because the game plays it at the exact moment of the step, and ends before the next step with a cosine fade. All the clips are mono (average of the two channels), with the DC component removed and a 70 Hz high-pass (120 Hz for IlMotografo). Each clip was brought to a peak of -3 dBFS. Then, within each prefix, the louder clips were lowered until they were within 1.5 dB of the quietest. Nothing was raised, so no peak exceeds -3 dBFS.

The LUFS are measured with ffmpeg (ebur128) on the clip repeated 10 times back to back. A step is shorter than the 400 ms measurement block: on its own it would read as -70. The prefixes deliberately have different levels: leaves ≈ -22 LUFS, dirt ≈ -27, grass ≈ -28. The balancing between surfaces is done by the code (`STEP_DB` in `player.gd`). The dirt steps are about 5 dB quieter than the leaves.

| Prefix | When it plays |
|---|---|
| `step_leaves_` | step on dry autumn leaves: crisp crunch (0.3–0.6 s) |
| `step_grass_` | step on grass: soft rustle with a small thud (0.29–0.44 s) |
| `step_dirt_` | step on packed earth or a path: dry, slightly gritty footfall (0.25–0.45 s) |

### Dry leaves

| File | Duration | Source (author, section used) | Edits |
|---|---|---|---|
| `step_leaves_01.wav` | 0.58 s | [423377](https://freesound.org/people/troycavas/sounds/423377/) by troycavas, 5.571–6.151 s | mono, high-pass 70 Hz, start 6 ms before the attack, fades 3/120 ms, peak -3 dBFS (-22.0 LUFS) |
| `step_leaves_02.wav` | 0.58 s | [423377](https://freesound.org/people/troycavas/sounds/423377/) by troycavas, 19.439–20.019 s | as above, then -0.6 dB (-21.6 LUFS). Soft attack, maximum at 245 ms |
| `step_leaves_03.wav` | 0.45 s | [423377](https://freesound.org/people/troycavas/sounds/423377/) by troycavas, 27.880–28.330 s | as above (-21.8 LUFS) |
| `step_leaves_04.wav` | 0.42 s | [833012](https://freesound.org/people/JoelMcDaniel/sounds/833012/) by JoelMcDaniel, 2.531–2.951 s | as above, 420 ms cap to leave out a second rustle, then -3.7 dB (-21.6 LUFS) |
| `step_leaves_05.wav` | 0.38 s | [833012](https://freesound.org/people/JoelMcDaniel/sounds/833012/) by JoelMcDaniel, 20.217–20.597 s | as above, then -1.3 dB (-21.6 LUFS) |
| `step_leaves_06.wav` | 0.49 s | [833012](https://freesound.org/people/JoelMcDaniel/sounds/833012/) by JoelMcDaniel, 13.134–13.624 s | as above (-21.8 LUFS) |
| `step_leaves_07.wav` | 0.46 s | [833012](https://freesound.org/people/JoelMcDaniel/sounds/833012/) by JoelMcDaniel, 16.479–16.939 s | as above (-23.1 LUFS) |
| `step_leaves_08.wav` | 0.30 s | [861414](https://freesound.org/people/bassimat/sounds/861414/) by bassimat, 11.229–11.529 s | as above, 105 ms fade, then -3.7 dB (-21.6 LUFS) |
| `step_leaves_09.wav` | 0.53 s | [679104](https://freesound.org/people/IlMotografo/sounds/679104/) by IlMotografo, 9.689–10.219 s | high-pass 120 Hz (low thumps from the hand-held recorder), then -1.8 dB (-21.6 LUFS). Boots on chestnut leaves |
| `step_leaves_10.wav` | 0.58 s | [679104](https://freesound.org/people/IlMotografo/sounds/679104/) by IlMotografo, 8.429–9.009 s | as above, then -2.7 dB (-21.6 LUFS) |

### Grass

| File | Duration | Source (author, section used) | Edits |
|---|---|---|---|
| `step_grass_01.wav` | 0.39 s | [685286](https://freesound.org/people/emilgasi/sounds/685286/) by emilgasi, 34.136–34.526 s | mono, high-pass 70 Hz, start 6 ms before the attack, fades 3/70 ms, peak -3 dBFS (-29.6 LUFS). Drier than the others |
| `step_grass_02.wav` | 0.39 s | [682128](https://freesound.org/people/HenKonen/sounds/682128/) by HenKonen, 2.017–2.407 s | as above, then -1.8 dB (-28.1 LUFS) |
| `step_grass_03.wav` | 0.44 s | [682128](https://freesound.org/people/HenKonen/sounds/682128/) by HenKonen, 3.938–4.378 s | as above, then -1.9 dB (-28.1 LUFS) |
| `step_grass_04.wav` | 0.43 s | [682128](https://freesound.org/people/HenKonen/sounds/682128/) by HenKonen, 0.558–0.988 s | as above, then -3.6 dB (-28.1 LUFS). Growing rustle, maximum at 180 ms |
| `step_grass_05.wav` | 0.29 s | [682128](https://freesound.org/people/HenKonen/sounds/682128/) by HenKonen, 4.627–4.917 s | as above, then -2.5 dB (-28.1 LUFS) |
| `step_grass_06.wav` | 0.41 s | [485487](https://freesound.org/people/Master_64/sounds/485487/) by Master_64, 8.141–8.551 s | as above, then -0.6 dB (-28.1 LUFS) |
| `step_grass_07.wav` | 0.33 s | [485487](https://freesound.org/people/Master_64/sounds/485487/) by Master_64, 3.273–3.603 s | as above, then -2.8 dB (-28.1 LUFS) |
| `step_grass_08.wav` | 0.43 s | [485487](https://freesound.org/people/Master_64/sounds/485487/) by Master_64, 9.830–10.260 s | as above, then -1.6 dB (-28.1 LUFS) |
| `step_grass_09.wav` | 0.43 s | [485487](https://freesound.org/people/Master_64/sounds/485487/) by Master_64, 4.791–5.221 s | as above, then -4.5 dB (-28.1 LUFS) |

### Packed earth and path

| File | Duration | Source (author, section used) | Edits |
|---|---|---|---|
| `step_dirt_01.wav` | 0.35 s | [682127](https://freesound.org/people/HenKonen/sounds/682127/) by HenKonen, 0.129–0.479 s | mono, high-pass 70 Hz, start 6 ms before the attack, fades 3/70 ms, peak -3 dBFS, then -5.3 dB (-27.0 LUFS). Dirt road |
| `step_dirt_02.wav` | 0.45 s | [682127](https://freesound.org/people/HenKonen/sounds/682127/) by HenKonen, 1.095–1.545 s | as above, then -5.1 dB (-27.0 LUFS) |
| `step_dirt_03.wav` | 0.34 s | [682127](https://freesound.org/people/HenKonen/sounds/682127/) by HenKonen, 2.652–2.992 s | as above, then -5.8 dB (-27.0 LUFS) |
| `step_dirt_04.wav` | 0.32 s | [682127](https://freesound.org/people/HenKonen/sounds/682127/) by HenKonen, 3.130–3.450 s | as above, then -3.9 dB (-27.0 LUFS) |
| `step_dirt_05.wav` | 0.30 s | [580700](https://freesound.org/people/AgnesLenz/sounds/580700/) by AgnesLenz, 8.818–9.118 s | as above, then -3.3 dB (-27.0 LUFS) |
| `step_dirt_06.wav` | 0.29 s | [580700](https://freesound.org/people/AgnesLenz/sounds/580700/) by AgnesLenz, 11.810–12.100 s | as above, then -2.4 dB (-27.0 LUFS) |
| `step_dirt_07.wav` | 0.37 s | [580700](https://freesound.org/people/AgnesLenz/sounds/580700/) by AgnesLenz, 9.351–9.721 s | as above (-28.5 LUFS) |
| `step_dirt_08.wav` | 0.25 s | [580700](https://freesound.org/people/AgnesLenz/sounds/580700/) by AgnesLenz, 9.775–10.025 s | as above, then -6.4 dB (-27.0 LUFS) |
| `step_dirt_09.wav` | 0.44 s | [353799](https://freesound.org/people/monte32/sounds/353799/) by monte32, 4.182–4.622 s | as above, then -4.7 dB (-27.0 LUFS). Earth with a bit of fine gravel |
| `step_dirt_10.wav` | 0.41 s | [353799](https://freesound.org/people/monte32/sounds/353799/) by monte32, 3.207–3.617 s | as above, then -1.6 dB (-27.0 LUFS) |

The originals are in `originals/`, named `freesound_<id>_<author>.ogg`. There are also two unused reserves there:

- [419312](https://freesound.org/people/James.Keeble/sounds/419312/) by James.Keeble: steps on dry leaves in a forest.
- [389454](https://freesound.org/people/lzmraul/sounds/389454/) by lzmraul: dull thuds on earth. I removed them in the verification because, alternated with the other steps, they sounded like a different surface.

The script is `tools/build_steps_outdoor_soft.py`. It is launched from the `footsteps` folder with `python -I tools/build_steps_outdoor_soft.py originals .` and writes `tools/manifest_steps_outdoor_soft.json`.

**Notes.** The CC0 licenses were verified on 2026-12-01 on the page of each source. The things to listen to first:

1. `step_grass_01` (emilgasi) is drier and crunchier than the other grasses.
2. `step_grass_08` has a bit of high frequencies: there might be a twig.
3. The leaves are cut while the crunch is still going on, with a 120 ms fade: listen to `step_leaves_01`, `02` and `10`.
4. The loudness of the dirt is now about 5 dB below the leaves.

## Outdoor steps: gravel, mud, rock, water

One file = **one step** (the game plays one per step). Each clip starts 5 ms before
the attack of the step, found automatically near the hand-picked point, and ends
when the step has died out, always before the next step in the recording.
Format: WAV PCM 16 bit, 44.1 kHz, mono; the stereo sources were mixed down to mono.
Each clip was brought to a peak of -3 dBFS. Then, within each prefix, the louder clips
were lowered to get the same loudness (LUFS): for this reason many peaks are
below -3 dBFS.

| Prefix | When it plays | Loudness (LUFS) |
|---|---|---|
| `step_gravel_` | gravel path, pebbles | about -28.3 (from -28.3 to -28.9) |
| `step_mud_` | mud, wet earth | about -26.4 (from -26.3 to -27.8; about 2.5 dB louder than the others) |
| `step_rock_` | rock or stone outdoors | about -29.1 (from -29.1 to -30.7) |
| `step_water_` | shallow water of the brook | about -29.0 (from -28.9 to -30.6) |

The LUFS of the clips shorter than 0.4 s are measured by adding silence up to 0.4 s
(one EBU R128 measurement block), because below that duration ffmpeg gives -70.

### Gravel

| File | Duration | Source (author, section used) | Edits |
|---|---|---|---|
| `step_gravel_01.wav` | 0.42 s | [556002](https://freesound.org/people/Nox_Sound/sounds/556002/) by Nox_Sound, 3.697–4.117 s | mono, high-pass 70 Hz, fades 3/60 ms, peak -3 dBFS then -3.1 dB (group loudness) |
| `step_gravel_02.wav` | 0.37 s | [556002](https://freesound.org/people/Nox_Sound/sounds/556002/) by Nox_Sound, 4.777–5.147 s | as above, then -1.1 dB |
| `step_gravel_03.wav` | 0.45 s | [556002](https://freesound.org/people/Nox_Sound/sounds/556002/) by Nox_Sound, 7.015–7.465 s | as above, no correction (it is the quietest, -28.9 LUFS) |
| `step_gravel_04.wav` | 0.38 s | [556002](https://freesound.org/people/Nox_Sound/sounds/556002/) by Nox_Sound, 11.554–11.934 s | as above, then -2.0 dB |
| `step_gravel_05.wav` | 0.30 s | [521588](https://freesound.org/people/Fission9/sounds/521588/) by Fission9, 0.098–0.398 s | mono, high-pass 70 Hz, fades 3/60 ms, peak -3 dBFS then -4.6 dB |
| `step_gravel_06.wav` | 0.31 s | [521588](https://freesound.org/people/Fission9/sounds/521588/) by Fission9, 0.856–1.166 s | as above, then -1.1 dB |
| `step_gravel_07.wav` | 0.31 s | [521588](https://freesound.org/people/Fission9/sounds/521588/) by Fission9, 1.561–1.871 s | as above, then -4.3 dB |
| `step_gravel_08.wav` | 0.30 s | [854495](https://freesound.org/people/ser%C3%B8ut%C5%8Dnin--depriv%C9%99d/sounds/854495/) by serøutōnin--deprivəd, 0.258–0.558 s | stereo mixed down to mono, high-pass 70 Hz, fades 3/60 ms, peak -3 dBFS then -2.0 dB |
| `step_gravel_09.wav` | 0.30 s | [854495](https://freesound.org/people/ser%C3%B8ut%C5%8Dnin--depriv%C9%99d/sounds/854495/) by serøutōnin--deprivəd, 5.875–6.175 s | as above, then -1.7 dB |
| `step_gravel_10.wav` | 0.32 s | [854495](https://freesound.org/people/ser%C3%B8ut%C5%8Dnin--depriv%C9%99d/sounds/854495/) by serøutōnin--deprivəd, 11.697–12.017 s | as above, then -2.8 dB |

### Mud

The suck of the foot being pulled out stays in the clip: it is part of the same step.
All of them are walked steps (no running).

| File | Duration | Source (author, section used) | Edits |
|---|---|---|---|
| `step_mud_01.wav` | 0.53 s | [548384](https://freesound.org/people/Nox_Sound/sounds/548384/) by Nox_Sound, 1.006–1.536 s | mono, high-pass 70 Hz, fades 3/60 ms, peak -3 dBFS then -2.6 dB |
| `step_mud_02.wav` | 0.43 s | [548384](https://freesound.org/people/Nox_Sound/sounds/548384/) by Nox_Sound, 2.109–2.539 s | as above, then -5.4 dB |
| `step_mud_03.wav` | 0.60 s | [548384](https://freesound.org/people/Nox_Sound/sounds/548384/) by Nox_Sound, 3.076–3.676 s | as above, then -3.7 dB |
| `step_mud_04.wav` | 0.33 s | [548384](https://freesound.org/people/Nox_Sound/sounds/548384/) by Nox_Sound, 4.236–4.566 s | as above, no correction (it is the quietest, -27.8 LUFS) |
| `step_mud_05.wav` | 0.60 s | [488068](https://freesound.org/people/BenDrain/sounds/488068/) by BenDrain, 0.202–0.802 s | mono, high-pass 90 Hz (wind rumble), tail damped after the peak (tau 120 ms) to lower the background, fades 3/60 ms, peak -3 dBFS then -0.5 dB |
| `step_mud_06.wav` | 0.42 s | [488068](https://freesound.org/people/BenDrain/sounds/488068/) by BenDrain, 1.896–2.316 s | as above, then -1.8 dB |
| `step_mud_07.wav` | 0.30 s | [611278](https://freesound.org/people/xkeril/sounds/611278/) by xkeril, 0.389–0.689 s | mono, high-pass 70 Hz, fades 3/60 ms, peak -3 dBFS then -2.2 dB |
| `step_mud_08.wav` | 0.30 s | [611278](https://freesound.org/people/xkeril/sounds/611278/) by xkeril, 13.640–13.940 s | as above, then -1.0 dB |

### Rock

The attack is the heel strike: the rustle that sometimes precedes it was left out.

| File | Duration | Source (author, section used) | Edits |
|---|---|---|---|
| `step_rock_01.wav` | 0.20 s | [521590](https://freesound.org/people/Fission9/sounds/521590/) by Fission9, 0.096–0.296 s | mono, high-pass 70 Hz, fades 3/60 ms, peak -3 dBFS then -1.9 dB |
| `step_rock_02.wav` | 0.20 s | [521590](https://freesound.org/people/Fission9/sounds/521590/) by Fission9, 0.693–0.893 s | as above, then -1.0 dB |
| `step_rock_03.wav` | 0.20 s | [521590](https://freesound.org/people/Fission9/sounds/521590/) by Fission9, 1.256–1.456 s | as above, then -1.7 dB |
| `step_rock_04.wav` | 0.20 s | [521590](https://freesound.org/people/Fission9/sounds/521590/) by Fission9, 2.396–2.596 s | as above, no correction (-30.7 LUFS, 1.6 dB below the group: raising it would exceed -3 dBFS) |
| `step_rock_05.wav` | 0.20 s | [770085](https://freesound.org/people/Vrymaa/sounds/770085/) by Vrymaa, 0.476–0.676 s | mono, high-pass 70 Hz, fades 3/60 ms, peak -3 dBFS then -4.6 dB |
| `step_rock_06.wav` | 0.20 s | [770085](https://freesound.org/people/Vrymaa/sounds/770085/) by Vrymaa, 2.676–2.876 s | as above, then -2.1 dB |
| `step_rock_07.wav` | 0.27 s | [770085](https://freesound.org/people/Vrymaa/sounds/770085/) by Vrymaa, 3.752–4.022 s | as above, then -2.6 dB |
| `step_rock_08.wav` | 0.20 s | [770085](https://freesound.org/people/Vrymaa/sounds/770085/) by Vrymaa, 5.950–6.150 s | as above, then -2.5 dB |

### Shallow water

In water a step is a series of splashes. The clip starts from the main splash (the
foot entering), searched for within the 60 ms before the maximum; the smaller splashes before
that were left out. Recording 369580 has almost no energy below 150-200 Hz: they are
"thin" splashes, without a low thud.

| File | Duration | Source (author, section used) | Edits |
|---|---|---|---|
| `step_water_01.wav` | 0.30 s | [369580](https://freesound.org/people/Adielees9/sounds/369580/) by Adielees9, 3.768–4.068 s | stereo mixed down to mono, high-pass 70 Hz, fades 3/60 ms, peak -3 dBFS then -2.6 dB |
| `step_water_02.wav` | 0.30 s | [369580](https://freesound.org/people/Adielees9/sounds/369580/) by Adielees9, 6.077–6.377 s | as above, no correction (it is the quietest, -30.6 LUFS) |
| `step_water_03.wav` | 0.30 s | [369580](https://freesound.org/people/Adielees9/sounds/369580/) by Adielees9, 8.327–8.627 s | as above, then -1.9 dB |
| `step_water_04.wav` | 0.30 s | [369580](https://freesound.org/people/Adielees9/sounds/369580/) by Adielees9, 10.417–10.717 s | as above, then -1.5 dB |
| `step_water_05.wav` | 0.30 s | [369580](https://freesound.org/people/Adielees9/sounds/369580/) by Adielees9, 12.495–12.795 s | as above, then -2.6 dB |
| `step_water_06.wav` | 0.30 s | [531566](https://freesound.org/people/patchytherat/sounds/531566/) by patchytherat, 3.833–4.133 s | stereo mixed down to mono, high-pass 70 Hz, fades 3/60 ms, peak -3 dBFS then -2.2 dB (it is a puddle) |

### Originals (in `originals/`)

| Number | Title | Author | Duration | Used in | Page |
|---|---|---|---|---|---|
| 556002 | Footsteps_Mountain_Boots_Gravel_Mono.wav | Nox_Sound | 54.0 s | `step_gravel_01-04` | https://freesound.org/people/Nox_Sound/sounds/556002/ |
| 521588 | Hiking Boot Footsteps on Gravel | Fission9 | 2.7 s | `step_gravel_05-07` | https://freesound.org/people/Fission9/sounds/521588/ |
| 854495 | Isolated footstep sounds on gravel // Walking on rough gravel road // 18 takes | serøutōnin--deprivəd (file: `seroutonin--deprived`) | 13.1 s | `step_gravel_08-10` | https://freesound.org/people/ser%C3%B8ut%C5%8Dnin--depriv%C9%99d/sounds/854495/ |
| 548384 | Footsteps_Mountain_Boots_Mud_Mono.wav | Nox_Sound | 14.6 s | `step_mud_01-04` | https://freesound.org/people/Nox_Sound/sounds/548384/ |
| 488068 | Footsteps_Mud_01.wav | BenDrain | 5.5 s | `step_mud_05-06` | https://freesound.org/people/BenDrain/sounds/488068/ |
| 611278 | Footsteps on slush | xkeril | 19.0 s | `step_mud_07-08` | https://freesound.org/people/xkeril/sounds/611278/ |
| 521590 | Hiking Boot Footsteps on Stone | Fission9 | 3.5 s | `step_rock_01-04` | https://freesound.org/people/Fission9/sounds/521590/ |
| 770085 | Footsteps Rock - Wet boots, walk & run | Vrymaa | 30.7 s | `step_rock_05-08` | https://freesound.org/people/Vrymaa/sounds/770085/ |
| 369580 | Slow Water Footsteps | Adielees9 | 12.8 s | `step_water_01-05` | https://freesound.org/people/Adielees9/sounds/369580/ |
| 531566 | puddle footsteps.wav | patchytherat | 11.1 s | `step_water_06` | https://freesound.org/people/patchytherat/sounds/531566/ |
| 488069 | Footsteps_Mud_02.wav | BenDrain | 5.7 s | — (reserve: more steps in the mud, same session) | https://freesound.org/people/BenDrain/sounds/488069/ |
| 591732 | Walking On Rock Path 1 Slow | deadrobotmusic | 74.5 s | — (reserve: stony path, halfway between gravel and rock) | https://freesound.org/people/deadrobotmusic/sounds/591732/ |
| 627004 | Walking through water | rosenberg3 | 8.1 s | — (reserve: wading in a flowing brook, with the sound of the water underneath) | https://freesound.org/people/rosenberg3/sounds/627004/ |

All CC0: license checked on the page of each sound on 2026-12-01 and rechecked
in the verification the same day.

### How they were prepared

The script is `tools/build_steps_outdoor_hard.py` (needs numpy and ffmpeg). It is launched from the
`tools/` folder with `python -I build_steps_outdoor_hard.py ../originals ..` and writes
`manifest_steps_outdoor_hard.json` (source, section, edits, peak, LUFS and attack of
each file). Two runs give identical files. In brief:

- **attack**: first millisecond in which the envelope, with a 150 Hz high-pass, exceeds
  -20 dB relative to the step's peak. For rock and water the attack is searched only shortly before
  the peak (30 and 60 ms). In all the clips the signal passes -20 dB from the peak within 5–6 ms
  of the start;
- **end**: when the step falls 36 dB below the peak or returns to the recording's background,
  with at least 0.3 s (0.2 s for rock). It never goes past the next step,
  detected after a pause of quiet;
- **checks**: no sample close to 0 dBFS in the sections used; no duplicate step
  (inside `521590` two steps are identical copies, at 1.811 and 3.018 s, and were
  discarded; `770085` repeats identically every 7.08 s, and only steps from the first
  round were used); variants of the same prefix never nearly identical (maximum correlation 0.73, between
  two rock thuds).

Verification corrections: `step_mud_04` was a running step (6.75 s) and became
the fourth walked step (4.24 s). `step_water_02` started with the step already underway (7.26 s,
after two strong splashes) and had a second strong splash in the tail: now it is the clean splash
at 6.10 s.

Nobody has listened to these sounds: they were chosen and checked only with measurements
(envelopes, spectrograms, peaks, LUFS). **It is worth listening to them**, starting
with the water and `step_mud_05/06` (there was wind underneath).
