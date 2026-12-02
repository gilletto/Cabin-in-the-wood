# Forest sounds (tree felling and ambience)

Real recordings downloaded from [Freesound](https://freesound.org).
**All of them are CC0 (public domain)**: they can be used, modified and sold without
asking anyone and without any obligation to credit the author. The license ("Creative Commons 0") was
checked on the page of each sound on 2026-12-01. The authors are credited anyway,
as a courtesy, here and in `CREDITS.md`.

As with the fireplace, the starting files are Freesound's high-quality public previews
(OGG Vorbis ~192 kbps): the full-quality original (WAV/FLAC) requires an
account. If you like a sound and want to redo it better, log in to Freesound and download
the original from the same page.

For now no game script loads them: the names follow the same rule as the fireplace
(the prefix decides the role, the number is the variant), so a future `forest_audio.gd`
can load them all by prefix.

| Prefix | When it plays |
|---|---|
| `axe_hit_` | full axe hit in the trunk |
| `axe_hit_light_` | weak or glancing hit (6 dB quieter than the full hits, on purpose) |
| `axe_swish_` | the axe cutting through the air (4 files, prepared with the bench sounds: see `assets/audio/wood/README.md`) |
| `tree_creak_` | the tree is about to fall: the wood groans and the hinge tears |
| `tree_fall_` | the tree falls: branches whistling/rustling and the crash to the ground |
| `tree_thud_` | dry thud of a heavy trunk on the ground (bounce, roll) |
| `leaves_rustle_` | rustle of branches and leaves (canopy settling, bushes) |
| `forest_ambience_` | loop bed: calm forest, distant birds, light wind |
| `stream_` | loop bed: brook |

## The files

Format: WAV PCM 16 bit, 44.1 kHz; all mono except `forest_ambience_01` (stereo, it is an
unpositioned bed). Godot imports them compressed as QOA. Durations are in seconds; the
"section" is the part of the original used.

### Axe hits

| File | Duration | Source (author, section used) | Edits |
|---|---|---|---|
| `axe_hit_01.wav` | 0.70 s | [706978](https://freesound.org/people/JesterWhoo/sounds/706978/) by JesterWhoo, 4.456–5.156 s | mono, hit at 4.466 s, high-pass 50 Hz, decay after 100 ms (tau 160 ms) to lower the background (birds, wind), fades 5/80 ms, peak -3 dBFS |
| `axe_hit_02.wav` | 0.70 s | [706978](https://freesound.org/people/JesterWhoo/sounds/706978/) by JesterWhoo, 9.174–9.874 s | as above, hit at 9.184 s |
| `axe_hit_03.wav` | 0.70 s | [706978](https://freesound.org/people/JesterWhoo/sounds/706978/) by JesterWhoo, 14.055–14.755 s | as above, hit at 14.065 s |
| `axe_hit_04.wav` | 0.70 s | [708273](https://freesound.org/people/MioMeg/sounds/708273/) by MioMeg, 1.605–2.305 s | as above, hit at 1.615 s |
| `axe_hit_05.wav` | 0.70 s | [708273](https://freesound.org/people/MioMeg/sounds/708273/) by MioMeg, 10.05–10.75 s | as above, hit at 10.060 s |
| `axe_hit_06.wav` | 0.60 s | [753925](https://freesound.org/people/xkeril/sounds/753925/) by xkeril, 5.863–6.463 s | mono, hit at 5.873 s, high-pass 50 Hz, decay after 80 ms (tau 140 ms), fades 5/80 ms, peak -3 dBFS |
| `axe_hit_light_01.wav` | 0.60 s | [708203](https://freesound.org/people/Kate_is_yellow/sounds/708203/) by Kate_is_yellow, 1.977–2.577 s | mono, hit at 1.987 s, high-pass 60 Hz, decay after 60 ms (tau 120 ms), fades 5/80 ms, peak -9 dBFS |
| `axe_hit_light_02.wav` | 0.60 s | [708203](https://freesound.org/people/Kate_is_yellow/sounds/708203/) by Kate_is_yellow, 3.571–4.171 s | as above, hit at 3.581 s |

### The falling tree

| File | Duration | Source (author, section used) | Edits |
|---|---|---|---|
| `tree_creak_01.wav` | 3.00 s | [140047](https://freesound.org/people/felix.blume/sounds/140047/) by felix.blume, 9.25–12.25 s | mono, high-pass 35 Hz, fades 30/600 ms, peak -3 dBFS. Deep groan of the trunk (below 350 Hz) |
| `tree_creak_02.wav` | 3.00 s | [869103](https://freesound.org/people/ozymandias37/sounds/869103/) by ozymandias37, 2.45–5.45 s | mono, high-pass 60 Hz, low-pass 12 kHz (removed a high-pitched whistle from the phone), fades 10/400 ms, peak -3 dBFS. Dry snaps in a series: fibers tearing |
| `tree_creak_03.wav` | 2.85 s | [670300](https://freesound.org/people/bruno.auzet/sounds/670300/) by bruno.auzet, 0–2.85 s | mono, high-pass 50 Hz, fades 10/400 ms, peak -3 dBFS. Crackling of the trunk starting to bend |
| `tree_fall_01.wav` | 6.00 s | [670300](https://freesound.org/people/bruno.auzet/sounds/670300/) by bruno.auzet, 2.6–8.6 s | mono, high-pass 30 Hz, fades 20/1200 ms, peak -2 dBFS. Rustle of the canopy, crash at ~3.3 s; voices ("bravo") after 10 s cut out |
| `tree_fall_02.wav` | 5.20 s | [869103](https://freesound.org/people/ozymandias37/sounds/869103/) by ozymandias37, 5.5–10.7 s | mono, high-pass 30 Hz, low-pass 12 kHz, fades 50/1200 ms, peak -2 dBFS. Dry pine: crunches and crash at ~1.4 s |
| `tree_fall_03.wav` | 6.00 s | [515313](https://freesound.org/people/matt_beer/sounds/515313/) by matt_beer, 1.2–7.2 s | mono, high-pass 60 Hz (wind on the microphone), fades 20/1200 ms, peak -2 dBFS. Snap, rustle and muffled thud at ~2.4 s |
| `tree_thud_01.wav` | 1.26 s | [550918](https://freesound.org/people/Profispiesser/sounds/550918/) by Profispiesser, 0.744–2.0 s | mono, high-pass 30 Hz, fades 5/300 ms, peak -2 dBFS |
| `tree_thud_02.wav` | 1.09 s | [584891](https://freesound.org/people/KrystianPawlowski/sounds/584891/) by KrystianPawlowski, 3.911–5.0 s | mono, high-pass 30 Hz, fades 5/300 ms, peak -2 dBFS |
| `leaves_rustle_01.wav` | 3.20 s | [445788](https://freesound.org/people/DDT197/sounds/445788/) by DDT197, 5.6–8.8 s | mono, high-pass 80 Hz, fades 150/600 ms, peak -3 dBFS |

### Loop beds

| File | Duration | Source (author, section used) | Edits |
|---|---|---|---|
| `forest_ambience_01.wav` | 50.00 s | [627064](https://freesound.org/people/KaleidacousticsAudio/sounds/627064/) by KaleidacousticsAudio, 110–162 s | stereo (binaural recording), high-pass 150 Hz (wind rumble on the microphones), loop closed with a 2 s crossfade, peak -6 dBFS (about -27 LUFS) |
| `stream_01.wav` | 29.00 s | [734931](https://freesound.org/people/Vrymaa/sounds/734931/) by Vrymaa, 0.5–31.5 s | mono, high-pass 60 Hz, loop closed with a 2 s crossfade, peak -6 dBFS (about -28 LUFS) |

License of all the sources: [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/).

## The original recordings

In `originals/` are the downloaded previews, whole and untouched, with the Freesound
number in the name (Godot does not import them: there is a `.gdignore` file). They are used
to cut a sound again in Audacity. There are also a few recordings downloaded
as alternatives and not used (all CC0, checked in the same way).

| Number | Title | Author | Duration | Used in | Page |
|---|---|---|---|---|---|
| 706978 | Chopping a tree trunk with an Axe. OWI.wav | JesterWhoo | 16.0 s | `axe_hit_01-03` | https://freesound.org/people/JesterWhoo/sounds/706978/ |
| 708273 | Hitting tree stump with Axe | MioMeg | 11.5 s | `axe_hit_04-05` | https://freesound.org/people/MioMeg/sounds/708273/ |
| 753925 | Axe chopping wood | xkeril | 12.9 s | `axe_hit_06` | https://freesound.org/people/xkeril/sounds/753925/ |
| 708203 | Hitting Axe into Tree: Outside tree, large tree, birds chirping in the background, slow swings… | Kate_is_yellow | 4.8 s | `axe_hit_light_01-02` | https://freesound.org/people/Kate_is_yellow/sounds/708203/ |
| 140047 | A tree is creaking in the patagonian forest of Argentina in a deep creaky sound. | felix.blume | 272.0 s | `tree_creak_01` | https://freesound.org/people/felix.blume/sounds/140047/ |
| 869103 | Tall dead tree splintering then falling to ground with crashing Impact | ozymandias37 | 10.7 s | `tree_creak_02`, `tree_fall_02` | https://freesound.org/people/ozymandias37/sounds/869103/ |
| 670300 | tree cut down.wav | bruno.auzet | 13.7 s | `tree_creak_03`, `tree_fall_01` | https://freesound.org/people/bruno.auzet/sounds/670300/ |
| 515313 | timber tree falling 1 | matt_beer | 9.5 s | `tree_fall_03` | https://freesound.org/people/matt_beer/sounds/515313/ |
| 550918 | FXSaSc Wood Tree Trunk Impact Ground Forest 5 Variants | Profispiesser | 17.9 s | `tree_thud_01` | https://freesound.org/people/Profispiesser/sounds/550918/ |
| 584891 | big log on dirt throwing.wav | KrystianPawlowski | 14.8 s | `tree_thud_02` | https://freesound.org/people/KrystianPawlowski/sounds/584891/ |
| 445788 | Rustling foliage.WAV | DDT197 | 19.4 s | `leaves_rustle_01` | https://freesound.org/people/DDT197/sounds/445788/ |
| 627064 | Ambiance_Forest (Birds, wind).wav | KaleidacousticsAudio | 220.1 s | `forest_ambience_01` | https://freesound.org/people/KaleidacousticsAudio/sounds/627064/ |
| 734931 | River - Light stream, daytime | Vrymaa | 32.1 s | `stream_01` | https://freesound.org/people/Vrymaa/sounds/734931/ |
| 401730 | Felling a tree with an axe | tomattka | 15.8 s | — (dense, booming hits, some saturated) | https://freesound.org/people/tomattka/sounds/401730/ |
| 410768 | axe chopping (in the forest) | Selector | 191.0 s | — (lots of hits, near and far: a good reserve) | https://freesound.org/people/Selector/sounds/410768/ |
| 354104 | splitting an old tree trunk, close up, one single crack, H6.wav | Bini_trns | 5.5 s | — (a single snap at 2.4 s) | https://freesound.org/people/Bini_trns/sounds/354104/ |
| 139952 | A Tree Falling Down.wav | ecfike | 4.5 s | — (saturated in the original) | https://freesound.org/people/ecfike/sounds/139952/ |
| 515312 | timber tree falling 2 | matt_beer | 6.1 s | — | https://freesound.org/people/matt_beer/sounds/515312/ |
| 150203 | falling gumtree.wav | ianoboe | 30.6 s | — (fall at 22–27 s) | https://freesound.org/people/ianoboe/sounds/150203/ |
| 635053 | Rustling Foliage in Forest | sillygrizzlies | 7.1 s | — | https://freesound.org/people/sillygrizzlies/sounds/635053/ |
| 570492 | Ambiance_Natural_Forest_Birds_Wind_Loop_Stereo.wav | Nox_Sound | 29.9 s | — (already a loop, lots of wind) | https://freesound.org/people/Nox_Sound/sounds/570492/ |
| 405140 | Autumn leaves falling on forest floor, moderate wind (loopable) | Mjeno | 19.5 s | — (falling leaves, it already repeats by itself) | https://freesound.org/people/Mjeno/sounds/405140/ |
| 853672 | The sound of a babbling brook | hoshisato | 31.5 s | — (more babbling, but a lot of rumble) | https://freesound.org/people/hoshisato/sounds/853672/ |
| 394304 | Bubble, murmur of small stream in Sweden, Spring (01) | dankri2 | 17.4 s | — | https://freesound.org/people/dankri2/sounds/394304/ |

## How to edit them with Audacity

As with the fireplace (see `assets/audio/fire/README.md`): open the `.wav` (or the original
in `originals/`), edit, **File → Export Audio** with the same name, WAV 16 bit
44100 Hz, mono for the short sounds. To add a variant, just use a new number
(`axe_hit_07.wav`).

- **Volume**: hits, creaks and rustle at a peak of -3 dBFS; falls and thuds at -2 dBFS;
  the light hits at -9 dBFS on purpose (they are weaker). The two beds are at a peak of -6 dBFS:
  the perceived loudness (about -27/-28 LUFS) is set by the peak, so as not to squash the
  birds and the splashes with a limiter. The overall mix is done in the code.
- **Click-free loops**: the two beds are already closed into a ring (2 s crossfade).
  In the `.import` the loop must be enabled (`edit/loop_mode=2`) or the code does it.

## How they were prepared (to redo them from scratch)

In `tools/` is the script that created them from the originals (`build.py`; it needs numpy
and ffmpeg): `python -I build.py ../originals ..` . `manifest.json` lists, for each file,
the source, section, edits, peak and LUFS. Summary:

- **axe hits**: the start of the hit found automatically near the chosen point,
  10 ms before the hit, a window of 0.6–0.7 s with the natural tail; then an
  exponential decay that lowers the background (birds, wind) after the first 60–100 ms; saturated
  hits and those with a second hit in the tail discarded;
- **creaks, falls, thuds, rustle**: sections chosen by looking at the spectrogram,
  filters only (high-pass against wind rumble, low-pass at 12 kHz where there was a
  recorder whistle) and fades;
- **beds**: calmest section with no events (no voices, planes or hits), closed
  into a loop with a constant-power crossfade.

None of the recordings was listened to by whoever prepared them (they were chosen and
checked with measurements and spectrograms: peak, saturation, hits in the tail, loop
joins): **it is worth listening to them** and replacing the ones that are not convincing.
