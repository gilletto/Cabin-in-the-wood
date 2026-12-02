# Fireplace sounds

Real recordings of fireplaces and wood fires, downloaded from [Freesound](https://freesound.org).
**All of them are CC0 (public domain)**: they can be used, modified and sold without
asking anyone and without any obligation to credit the author. The license was checked on
the page of each sound on 2026-11-25. The authors are credited anyway, as a courtesy,
here and in `CREDITS.md`.

The files are Freesound's high-quality public previews (OGG Vorbis ~192 kbps):
the full-quality original (WAV/FLAC) requires an account. If you like a sound and want
to redo it better, log in to Freesound and download the original from the same page.

## How the game uses them

`scripts/fire/fire_audio.gd` automatically loads all the files in this folder that
start with one of the prefixes below (in alphabetical order, any number of
variants). If a group has no files, it falls back to the sound synthesized in code as before.

| Prefix | When it plays |
|---|---|
| `fire_loop_calm_` | continuous bed, comes in as soon as there is flame and drops a little when the fire gets lively (one is picked at random per fireplace) |
| `fire_loop_lively_` | continuous bed, grows with the fire's power (the roar of the draft) |
| `fire_crackle_` | short random crackles (Poisson), denser with a lively fire and with fir |
| `fire_pop_` | the combustion's `pop` event (resin/steam pops); a few also on collapses |
| `fire_sizzle_loop_` | steam loop: rises on every `hiss` event (damp wood) and dies out in ~1 s |
| `fire_sizzle_` | short sizzles on some `hiss` events and when a flame goes out |
| `fire_collapse_` | the `collapse` event (a log collapsing or settling) |
| `fire_embers_` | sparse ticks of the embers when the flames die down |
| `fire_poker_` | the `stir` event (poker) |
| `fire_puff_` | the `ignite` event: the "whoomp" when the fire catches (4 files, prepared with the bench sounds: see `assets/audio/wood/README.md`) |

Code rules: random pitch ±6%, random volume, a small shift of the
position, never the same file twice in a row, at most 10 voices at once.
The beds start from a random point in the file and alternate with crossfades; with the fire
out, only a few ember ticks remain. Overall volume: the `volume_db` property
of the FireAudio node; the levels of the individual groups are the constants
`BED_CALM_DB`, `BED_LIVE_DB`, `HISS_DB` and the numbers in `_on_event()`.

## The files

Format of all of them: WAV PCM 16 bit, 44.1 kHz, mono (in 3D the engine does the
stereo by itself). Godot imports them compressed as QOA (about 5 times smaller).

### Loop beds

| File | Duration | Source (author, section used) | Edits |
|---|---|---|---|
| `fire_loop_calm_01.wav` | 90.00 s | [484338](https://freesound.org/people/BonnyOrbit/sounds/484338/) by BonnyOrbit, 8–100 s | mono, high-pass 35 Hz, section 8-100 s, loop closed with a 2 s crossfade, perceived loudness -32 dB(A) FS, limiter at -1 dBFS |
| `fire_loop_calm_02.wav` | 90.00 s | [800660](https://freesound.org/people/Sadiquecat/sounds/800660/) by Sadiquecat, 20–112 s | mono, high-pass 40 Hz, section 20-112 s, loop closed with a 2 s crossfade, perceived loudness -32 dB(A) FS, limiter at -1 dBFS |
| `fire_loop_lively_01.wav` | 90.00 s | [496130](https://freesound.org/people/petebuchwald/sounds/496130/) by petebuchwald, 30–122 s | mono, high-pass 30 Hz, section 30-122 s, loop closed with a 2 s crossfade, perceived loudness -31 dB(A) FS, limiter at -1 dBFS |

### Steam

| File | Duration | Source (author, section used) | Edits |
|---|---|---|---|
| `fire_sizzle_loop_01.wav` | 11.00 s | [213802](https://freesound.org/people/laribum/sounds/213802/) by laribum, 0–12.5 s | mono, high-pass 900 Hz (rumble removed), loop closed with a 1.5 s crossfade, perceived loudness -30 dB(A) FS |
| `fire_sizzle_01.wav` | 4.75 s | [870180](https://freesound.org/people/bassimat/sounds/870180/) by bassimat, 0.15–4.9 s | mono, section 0.15-4.9 s, high-pass 250 Hz, final fade 0.6 s, peak -3 dBFS |
| `fire_sizzle_02.wav` | 2.20 s | [660297](https://freesound.org/people/Ambient-X/sounds/660297/) by Ambient-X, 15.35–17.55 s | mono, section 15.35-17.55 s, high-pass 1 kHz, fades 150/500 ms, peak -3 dBFS |
| `fire_sizzle_03.wav` | 2.20 s | [660297](https://freesound.org/people/Ambient-X/sounds/660297/) by Ambient-X, 18.5–20.7 s | mono, section 18.50-20.70 s, high-pass 1 kHz, fades 150/500 ms, peak -3 dBFS |

### Pops

| File | Duration | Source (author, section used) | Edits |
|---|---|---|---|
| `fire_pop_01.wav` | 0.45 s | [592380](https://freesound.org/people/cribbler/sounds/592380/) by cribbler, 28.47–28.92 s | mono, hit at 28.476 s, 450 ms window, high-pass 120 Hz, decay after 30 ms (tau 110 ms), peak -3 dBFS |
| `fire_pop_02.wav` | 0.45 s | [418274](https://freesound.org/people/29chaza/sounds/418274/) by 29chaza, 14.935–15.385 s | mono, hit at 14.941 s, 450 ms window, high-pass 150 Hz, decay after 30 ms (tau 110 ms), peak -3 dBFS |
| `fire_pop_03.wav` | 0.45 s | [499032](https://freesound.org/people/16FThumaF/sounds/499032/) by 16FThumaF, 91.643–92.093 s | mono, hit at 91.649 s, 450 ms window, high-pass 150 Hz, decay after 30 ms (tau 110 ms), peak -3 dBFS |
| `fire_pop_04.wav` | 0.45 s | [138018](https://freesound.org/people/martats/sounds/138018/) by martats, 16.002–16.452 s | mono, hit at 16.008 s, 450 ms window, high-pass 150 Hz, decay after 30 ms (tau 110 ms), peak -3 dBFS |
| `fire_pop_05.wav` | 0.45 s | [220786](https://freesound.org/people/mltrig/sounds/220786/) by mltrig, 32.16–32.61 s | mono, hit at 32.166 s, 450 ms window, high-pass 150 Hz, decay after 30 ms (tau 110 ms), peak -3 dBFS |
| `fire_pop_06.wav` | 0.45 s | [592380](https://freesound.org/people/cribbler/sounds/592380/) by cribbler, 8.055–8.505 s | mono, hit at 8.061 s, 450 ms window, high-pass 120 Hz, decay after 30 ms (tau 110 ms), peak -3 dBFS |
| `fire_pop_07.wav` | 0.45 s | [418274](https://freesound.org/people/29chaza/sounds/418274/) by 29chaza, 0.549–0.999 s | mono, hit at 0.555 s, 450 ms window, high-pass 150 Hz, decay after 30 ms (tau 110 ms), peak -3 dBFS |
| `fire_pop_08.wav` | 0.45 s | [499032](https://freesound.org/people/16FThumaF/sounds/499032/) by 16FThumaF, 84.902–85.352 s | mono, hit at 84.908 s, 450 ms window, high-pass 150 Hz, decay after 30 ms (tau 110 ms), peak -3 dBFS |
| `fire_pop_09.wav` | 0.45 s | [220786](https://freesound.org/people/mltrig/sounds/220786/) by mltrig, 22.884–23.334 s | mono, hit at 22.890 s, 450 ms window, high-pass 150 Hz, decay after 30 ms (tau 110 ms), peak -3 dBFS |

### Crackles

| File | Duration | Source (author, section used) | Edits |
|---|---|---|---|
| `fire_crackle_01.wav` | 0.18 s | [592380](https://freesound.org/people/cribbler/sounds/592380/) by cribbler, 2.161–2.341 s | mono, hit at 2.167 s, 180 ms window, high-pass 120 Hz, decay after 12 ms (tau 35 ms), peak -3 dBFS |
| `fire_crackle_02.wav` | 0.18 s | [418274](https://freesound.org/people/29chaza/sounds/418274/) by 29chaza, 9.914–10.094 s | mono, hit at 9.920 s, 180 ms window, high-pass 150 Hz, decay after 12 ms (tau 35 ms), peak -3 dBFS |
| `fire_crackle_03.wav` | 0.18 s | [499032](https://freesound.org/people/16FThumaF/sounds/499032/) by 16FThumaF, 98.992–99.172 s | mono, hit at 98.998 s, 180 ms window, high-pass 150 Hz, decay after 12 ms (tau 35 ms), peak -3 dBFS |
| `fire_crackle_04.wav` | 0.18 s | [138018](https://freesound.org/people/martats/sounds/138018/) by martats, 107.97–108.15 s | mono, hit at 107.976 s, 180 ms window, high-pass 150 Hz, decay after 12 ms (tau 35 ms), peak -3 dBFS |
| `fire_crackle_05.wav` | 0.18 s | [220786](https://freesound.org/people/mltrig/sounds/220786/) by mltrig, 18.652–18.832 s | mono, hit at 18.658 s, 180 ms window, high-pass 150 Hz, decay after 12 ms (tau 35 ms), peak -3 dBFS |
| `fire_crackle_06.wav` | 0.18 s | [563766](https://freesound.org/people/florianreichelt/sounds/563766/) by florianreichelt, 38.054–38.234 s | mono, hit at 38.060 s, 180 ms window, high-pass 150 Hz, decay after 12 ms (tau 35 ms), peak -3 dBFS |
| `fire_crackle_07.wav` | 0.18 s | [592380](https://freesound.org/people/cribbler/sounds/592380/) by cribbler, 32.342–32.522 s | mono, hit at 32.348 s, 180 ms window, high-pass 120 Hz, decay after 12 ms (tau 35 ms), peak -3 dBFS |
| `fire_crackle_08.wav` | 0.18 s | [418274](https://freesound.org/people/29chaza/sounds/418274/) by 29chaza, 10.67–10.85 s | mono, hit at 10.676 s, 180 ms window, high-pass 150 Hz, decay after 12 ms (tau 35 ms), peak -3 dBFS |
| `fire_crackle_09.wav` | 0.18 s | [499032](https://freesound.org/people/16FThumaF/sounds/499032/) by 16FThumaF, 95.722–95.902 s | mono, hit at 95.728 s, 180 ms window, high-pass 150 Hz, decay after 12 ms (tau 35 ms), peak -3 dBFS |
| `fire_crackle_10.wav` | 0.18 s | [138018](https://freesound.org/people/martats/sounds/138018/) by martats, 99.306–99.486 s | mono, hit at 99.312 s, 180 ms window, high-pass 150 Hz, decay after 12 ms (tau 35 ms), peak -3 dBFS |
| `fire_crackle_11.wav` | 0.18 s | [592380](https://freesound.org/people/cribbler/sounds/592380/) by cribbler, 6.283–6.463 s | mono, hit at 6.289 s, 180 ms window, high-pass 120 Hz, decay after 12 ms (tau 35 ms), peak -3 dBFS |
| `fire_crackle_12.wav` | 0.18 s | [499032](https://freesound.org/people/16FThumaF/sounds/499032/) by 16FThumaF, 80.466–80.646 s | mono, hit at 80.472 s, 180 ms window, high-pass 150 Hz, decay after 12 ms (tau 35 ms), peak -3 dBFS |

### Embers

| File | Duration | Source (author, section used) | Edits |
|---|---|---|---|
| `fire_embers_01.wav` | 0.05 s | [484338](https://freesound.org/people/BonnyOrbit/sounds/484338/) by BonnyOrbit, 68.857–68.907 s | mono, hit at 68.860 s, high-pass 2.5 kHz, fades 2/20 ms, peak -3 dBFS |
| `fire_embers_02.wav` | 0.05 s | [484338](https://freesound.org/people/BonnyOrbit/sounds/484338/) by BonnyOrbit, 88.058–88.108 s | mono, hit at 88.061 s, high-pass 2.5 kHz, fades 2/20 ms, peak -3 dBFS |
| `fire_embers_03.wav` | 0.05 s | [484338](https://freesound.org/people/BonnyOrbit/sounds/484338/) by BonnyOrbit, 102.554–102.604 s | mono, hit at 102.557 s, high-pass 2.5 kHz, fades 2/20 ms, peak -3 dBFS |
| `fire_embers_04.wav` | 0.07 s | [484338](https://freesound.org/people/BonnyOrbit/sounds/484338/) by BonnyOrbit, 81.226–81.301 s | mono, hit at 81.229 s, high-pass 2.5 kHz, fades 2/20 ms, peak -3 dBFS |
| `fire_embers_05.wav` | 0.07 s | [484338](https://freesound.org/people/BonnyOrbit/sounds/484338/) by BonnyOrbit, 107.267–107.337 s | mono, hit at 107.270 s, high-pass 2.5 kHz, fades 2/20 ms, peak -3 dBFS |
| `fire_embers_06.wav` | 0.05 s | [484338](https://freesound.org/people/BonnyOrbit/sounds/484338/) by BonnyOrbit, 75.131–75.181 s | mono, hit at 75.134 s, high-pass 2.5 kHz, fades 2/20 ms, peak -3 dBFS |

### Collapses

| File | Duration | Source (author, section used) | Edits |
|---|---|---|---|
| `fire_collapse_01.wav` | 1.00 s | [681416](https://freesound.org/people/ventousawins/sounds/681416/) by ventousawins, 6.524–7.524 s | mono, hit at 6.532 s, high-pass 45 Hz, final fade 250 ms, peak -2 dBFS |
| `fire_collapse_02.wav` | 1.00 s | [681416](https://freesound.org/people/ventousawins/sounds/681416/) by ventousawins, 3.202–4.202 s | mono, hit at 3.210 s, high-pass 45 Hz, final fade 250 ms, peak -2 dBFS |
| `fire_collapse_03.wav` | 1.41 s | [734628](https://freesound.org/people/Vrymaa/sounds/734628/) by Vrymaa, 10.028–11.435 s | mono, hit at 10.036 s, high-pass 45 Hz, final fade 250 ms, peak -2 dBFS |
| `fire_collapse_04.wav` | 1.41 s | [734628](https://freesound.org/people/Vrymaa/sounds/734628/) by Vrymaa, 8.17–9.577 s | mono, hit at 8.178 s, high-pass 45 Hz, final fade 250 ms, peak -2 dBFS |

### Poker

| File | Duration | Source (author, section used) | Edits |
|---|---|---|---|
| `fire_poker_01.wav` | 1.30 s | [423288](https://freesound.org/people/ninjaotter/sounds/423288/) by ninjaotter, 10.15–11.45 s | mono, section 10.15-11.45 s, high-pass 80 Hz, fades 10/150 ms, peak -3 dBFS |
| `fire_poker_02.wav` | 1.20 s | [423288](https://freesound.org/people/ninjaotter/sounds/423288/) by ninjaotter, 21.1–22.3 s | mono, section 21.1-22.3 s, high-pass 80 Hz, fades 10/150 ms, peak -3 dBFS |
| `fire_poker_03.wav` | 1.35 s | [423288](https://freesound.org/people/ninjaotter/sounds/423288/) by ninjaotter, 32.85–34.2 s | mono, section 32.85-34.2 s, high-pass 80 Hz, fades 10/150 ms, peak -3 dBFS |

License of all the sources: [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/).

## The original recordings

In `originals/` are the downloaded previews, whole and untouched, with the Freesound
number in the name (Godot does not import them: there is a `.gdignore` file). They are used
to cut a sound again in Audacity.

| Number | Title | Author | Duration | Original sample rate | Page |
|---|---|---|---|---|---|
| 484338 | Fireplace crackling wood little flame.wav | BonnyOrbit | 124.2 s | 48000 Hz | https://freesound.org/people/BonnyOrbit/sounds/484338/ |
| 800660 | Inside fireplace (Crackling) | Sadiquecat | 169.6 s | 48000 Hz | https://freesound.org/people/Sadiquecat/sounds/800660/ |
| 496130 | Fireplace for Six Minutes (Stereo) | petebuchwald | 369.5 s | 44100 Hz | https://freesound.org/people/petebuchwald/sounds/496130/ |
| 213802 | burning-fire-steam.wav | laribum | 12.5 s | 44100 Hz | https://freesound.org/people/laribum/sounds/213802/ |
| 870180 | Water Poured onto a Burning Fireplace – Hissing Steam and Sizzling Embers | bassimat | 15.4 s | 48000 Hz | https://freesound.org/people/bassimat/sounds/870180/ |
| 660297 | Campfire deer camp - hot air leaking from wet wood - part 3.wav | Ambient-X | 37.8 s | 44100 Hz | https://freesound.org/people/Ambient-X/sounds/660297/ |
| 592380 | Fireplace snappy | cribbler | 36.2 s | 48000 Hz | https://freesound.org/people/cribbler/sounds/592380/ |
| 418274 | Fire_Wood_Crackle_Dry.WAV | 29chaza | 18 s | 44100 Hz | https://freesound.org/people/29chaza/sounds/418274/ |
| 499032 | 13_Fire in fireplace.wav | 16FThumaF | 102.8 s | 48000 Hz | https://freesound.org/people/16FThumaF/sounds/499032/ |
| 138018 | fireplace | martats | 170.7 s | 44100 Hz | https://freesound.org/people/martats/sounds/138018/ |
| 220786 | Fire with wet wood.wav | mltrig | 33.8 s | 48000 Hz | https://freesound.org/people/mltrig/sounds/220786/ |
| 563766 | fire crackles | florianreichelt | 50.9 s | 48000 Hz | https://freesound.org/people/florianreichelt/sounds/563766/ |
| 681416 | wooden log drop | ventousawins | 7.8 s | 44100 Hz | https://freesound.org/people/ventousawins/sounds/681416/ |
| 734628 | Wood logs - woodshed | Vrymaa | 15.8 s | 44100 Hz | https://freesound.org/people/Vrymaa/sounds/734628/ |
| 423288 | Fire Iron, Poking Wood, Fireplace, Indoors, Clanging metal | ninjaotter | 62.9 s | 48000 Hz | https://freesound.org/people/ninjaotter/sounds/423288/ |

## How to edit them with Audacity

1. Open the `fire_....wav` file (or the original in `originals/` if you want to cut a different piece).
2. Edit. For the loop beds: leave the start and end "soft" (see below).
3. **File → Export Audio**, same name and same folder, overwriting:
   - format *WAV (Microsoft)*, encoding *Signed 16-bit PCM*, 44100 Hz;
   - mono is perfectly fine (Tracks → Mix → Mix Stereo Down to Mono, if needed).
   - Alternatively *OGG Vorbis* quality 5-6 with the same base name (`.ogg`): the game
     reads those too. But remove the `.wav` with the same name, otherwise it loads both.
4. Go back to the Godot editor: it reimports on its own. Done.

Tips:

- **Names**: the prefix decides the role. To add a variant, just use a new
  number (`fire_pop_10.wav`); to remove one, delete the file and its `.import`.
- **Volume**: the short sounds are normalized to a peak of -3 dBFS, the collapses to -2 dBFS, the beds to
  a similar perceived loudness with the peaks below -1 dBFS. If you change the volume of a
  file, keep it close to these values; for the overall mix it is better to touch the constants
  in the code or `volume_db`.
- **Click-free loops**: the four `..._loop_...` files are already closed into a ring (the tail
  fades into the start with a 2 s crossfade). If you shorten them in Audacity, redo
  the closing: copy the last 2 s, delete them, paste them into a new track at the start,
  and apply *Effect → Fade Out* to those and *Fade In* to the original
  start; then mix. Or run the script again (below).
- The loop is enabled in the `.import` (`edit/loop_mode=2`, "Forward") and also by the
  code anyway. If you add a new `..._loop_...` bed it works even without touching the `.import`.
- For the short sounds, if you hear the QOA compression on the transients, in the editor select the
  file → Import panel → *Compress Mode: Disabled* → Reimport.

## How they were prepared (to redo them from scratch)

In `tools/` is the Python script that created them from the originals (`build.py`, with
`audtools.py` and `analyze.py`; it needs numpy and ffmpeg). `manifest.json` lists, for each
file, the source, section and edits. Summary:

- everything mono, 44.1 kHz, high-pass filter to remove microphone/wind rumble;
- **beds**: 90 s taken from the most regular part, closed into a loop with a 2 s
  constant-power crossfade, perceived loudness matched (A-weighting), and a
  limiter that lowers by a few dB only the few loudest crackles (peaks at -1 dBFS):
  the "real" pops, with all their strength, come from the single files;
- **pops and crackles**: found automatically as sharp hits above the background, discarding
  those saturated in the original and those with a second hit in the tail; a window of
  450 ms (pops, with the tail of sparks) or 180 ms (crackles), then an
  exponential decay that lowers the hiss of the recorded bed under the hit;
- **embers**: the smallest, driest crackles of the almost-dead fire, only the highs (>2.5 kHz);
- **sizzle**: the loop from the steam of 213802 (highs only), the short puffs from the
  windows of 660297 where the hiss is stronger and continuous, plus the water on the fire from 870180;
- **collapses**: thuds of logs (681416) and of wood on wood (734628), 1-1.4 s with the tail;
- **poker**: three sections of 423288 where you hear the iron moving burnt
  logs (chosen where the sound is not "metallic": the rest of the file has hits on metal).

None of the recordings was listened to by whoever prepared them (they were chosen and
checked with measurements: peak, RMS, saturation, offset, loop joins, spectrum):
**it is worth listening to them** and replacing the ones that are not convincing.
