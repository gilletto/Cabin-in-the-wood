# Wood sounds (carving bench and fireplace objects)

Real recordings downloaded from [Freesound](https://freesound.org) that took the place
of the sounds generated in code. **All of them are CC0 (public domain)**: they can be used,
modified and sold without asking anyone and without any obligation to credit the author. The license
was checked twice (by whoever chose them and by a separate verifier) on the
page of each sound on 2026-12-01. The authors are credited anyway, as a courtesy, here and
in `CREDITS.md`.

As with the fireplace and the forest, the starting files are Freesound's high-quality
public previews (OGG Vorbis ~192 kbps), in `originals/` (excluded from git, Godot does not
import them thanks to the `.gdignore` file). The full-quality original requires an account.

## How the game uses them

`scripts/fx/sfx.gd` automatically loads all the files in this folder and groups them by
prefix (the final number is the variant: to add one, just use a new number). On
every hit it picks a random variant, never the same one twice in a row, with a touch of
pitch variation. The group volumes are matched in `TRIM_DB` in `sfx.gd`; the volumes of the
individual gestures are in the `sfx.play(...)` calls.

| Prefix | When it plays |
|---|---|
| `bench_axe_` | axe hit on the piece (old name in the code: `chop`) |
| `bench_chisel_` | mallet hit on the chisel (`knock`) |
| `bench_tap_` | miss, start of the cut with the saw, rewind (`tap`) |
| `bench_knife_` | knife removing a shaving (`shave`) |
| `bench_gouge_` | gouge |
| `bench_drawknife_` | drawknife |
| `bench_scraper_` | scraper |
| `bench_saw_` | one stroke of the saw (`saw`) |
| `bench_sandpaper_` | sandpaper (`sand`) |
| `log_knock_` | a log knocking against another log, the stone or the floor (also `thud`) |
| `grate_tap_` | iron: log on the grate, poker, hot log picked up with the tongs |
| `bag_rustle_` | the wood bag when a log is taken or put back, the throw of a log |
| `firelighter_` | the firelighter is set down between the logs |

If a group has no files, `sfx.gd` uses the most similar one (for example the scraper uses the sandpaper):
no sound is generated in code anymore.

In the same preparation two sounds that live in other folders were also made (they are
in the "Objects around the fireplace" section below, because the same script builds them):
`assets/audio/fire/fire_puff_*.wav` (the "whoomp" when the fire catches, used by
`fire_audio.gd`) and `assets/audio/forest/axe_swish_*.wav` (the axe cutting through the air, used
by `scripts/felling/axe.gd`).

**Nobody has listened to them**: they were chosen and checked only with measurements (envelope,
spectrogram, attack, peak, perceived loudness, similarity between variants). It is worth
listening to them and replacing the ones that are not convincing: the doubts are listed in each section.

## How to redo them

In `tools/` are the scripts that created them from the originals (they need numpy and
ffmpeg). Each one writes its own `manifest_*.json` next to itself, with the source, section, edits,
peak and LUFS of every file:

- `python -I build_bench_hits.py ../originals ..`
- `python -I build_bench_strokes.py ../originals ..`
- `python -I build_fireplace_objects.py <assets/audio folder>` (writes into `wood/`, `fire/` and `forest/`)

To edit them by hand with Audacity: open the `.wav` (or the original), edit, **File →
Export Audio** with the same name, WAV 16 bit 44100 Hz mono.

## Carving bench hits (hatchet, chisel, taps)

These are real recordings from [Freesound](https://freesound.org), **all CC0** ("Creative Commons 0" license). The license was checked on the page of each sound on 2026-12-01, and a second time, independently, during the verification. The starting files used were the high-quality public previews (OGG, about 192 kbps).

| Prefix | When it plays |
|---|---|
| `bench_axe_` | the hatchet bites into the piece on the bench and takes off wood (today "chop") |
| `bench_chisel_` | the mallet strikes the chisel going into the wood (today "knock") |
| `bench_tap_` | a miss that does not cut, tool set down, saw being put down (today "tap") |

**Format.** WAV PCM 16 bit, 44.1 kHz, mono, no metadata.

**Start.** Every clip starts 5 ms before the attack, so the hit comes out at the instant of the gesture.

**Volume.** The clips are shorter than the 400 ms EBU block, so the LUFS is measured on the clip followed by silence up to 1 s. The variants of the same prefix are matched in volume: those louder than the median by more than 1.5 LU were lowered, and for this reason some have a peak below the nominal value.

### Hatchet on the bench

| File | Duration | Source (author, section used) | Edits |
|---|---|---|---|
| `bench_axe_01.wav` | 0.40 s | [767325](https://freesound.org/people/Hano_van_Dalen/sounds/767325/) by Hano_van_Dalen, 9.396–9.796 s | mono, high-pass 100 Hz, decay after 80 ms (tau 100 ms), fades 2/80 ms, peak -3 dBFS (-30.8 LUFS) |
| `bench_axe_02.wav` | 0.40 s | [767325](https://freesound.org/people/Hano_van_Dalen/sounds/767325/) by Hano_van_Dalen, 13.618–14.018 s | as above (-29.7 LUFS) |
| `bench_axe_03.wav` | 0.55 s | [640450](https://freesound.org/people/mael46/sounds/640450/) by mael46, 0.671–1.221 s | mono, high-pass 80 Hz, decay after 200 ms (tau 120 ms), fades 2/80 ms, peak -8.2 dBFS (lowered by 5.2 dB: the bench resonates and it would have been much louder than the others; -27.5 LUFS) |
| `bench_axe_04.wav` | 0.30 s | [847817](https://freesound.org/people/ElSchorscho/sounds/847817/) by ElSchorscho, 2.524–2.824 s | mono, high-pass 100 Hz, decay after 60 ms (tau 80 ms), fades 2/80 ms, peak -3 dBFS (-28.6 LUFS) |
| `bench_axe_05.wav` | 0.30 s | [847817](https://freesound.org/people/ElSchorscho/sounds/847817/) by ElSchorscho, 3.448–3.748 s | as above (-29.6 LUFS) |
| `bench_axe_06.wav` | 0.40 s | [847818](https://freesound.org/people/ElSchorscho/sounds/847818/) by ElSchorscho, 2.333–2.733 s | mono, high-pass 120 Hz, decay after 80 ms (tau 100 ms), fades 2/80 ms, peak -3 dBFS (-29.4 LUFS) |
| `bench_axe_07.wav` | 0.40 s | [445782](https://freesound.org/people/DDT197/sounds/445782/) by DDT197, 0.920–1.320 s | as above, peak -3.5 dBFS (lowered by 0.5 dB; -27.5 LUFS) |
| `bench_axe_08.wav` | 0.40 s | [445782](https://freesound.org/people/DDT197/sounds/445782/) by DDT197, 16.950–17.350 s | as above, peak -3.8 dBFS (lowered by 0.8 dB; -27.5 LUFS) |

### Chisel struck with the mallet

| File | Duration | Source (author, section used) | Edits |
|---|---|---|---|
| `bench_chisel_01.wav` | 0.32 s | [675978](https://freesound.org/people/craigsmith/sounds/675978/) by craigsmith, 3.103–3.423 s | mono, high-pass 80 Hz, decay after 100 ms (tau 70 ms), fades 2/80 ms, peak -3 dBFS (-25.5 LUFS) |
| `bench_chisel_02.wav` | 0.32 s | [675978](https://freesound.org/people/craigsmith/sounds/675978/) by craigsmith, 9.376–9.696 s | as above (-24.2 LUFS) |
| `bench_chisel_03.wav` | 0.32 s | [675978](https://freesound.org/people/craigsmith/sounds/675978/) by craigsmith, 10.371–10.691 s | as above (-24.5 LUFS) |
| `bench_chisel_04.wav` | 0.32 s | [675978](https://freesound.org/people/craigsmith/sounds/675978/) by craigsmith, 12.899–13.219 s | as above (-24.6 LUFS) |
| `bench_chisel_05.wav` | 0.32 s | [675978](https://freesound.org/people/craigsmith/sounds/675978/) by craigsmith, 17.551–17.871 s | as above (-25.2 LUFS) |
| `bench_chisel_06.wav` | 0.32 s | [675978](https://freesound.org/people/craigsmith/sounds/675978/) by craigsmith, 18.080–18.400 s | as above (-23.0 LUFS) |
| `bench_chisel_07.wav` | 0.32 s | [675978](https://freesound.org/people/craigsmith/sounds/675978/) by craigsmith, 20.617–20.937 s | as above (-24.2 LUFS) |
| `bench_chisel_08.wav` | 0.32 s | [675978](https://freesound.org/people/craigsmith/sounds/675978/) by craigsmith, 22.200–22.520 s | as above (-23.7 LUFS) |

### Wood taps

| File | Duration | Source (author, section used) | Edits |
|---|---|---|---|
| `bench_tap_01.wav` | 0.20 s | [319213](https://freesound.org/people/worthahep88/sounds/319213/) by worthahep88, 4.105–4.305 s | mono, high-pass 100 Hz, decay after 60 ms (tau 50 ms), fades 2/60 ms, peak -7.6 dBFS (lowered by 1.6 dB; -27.3 LUFS) |
| `bench_tap_02.wav` | 0.20 s | [319213](https://freesound.org/people/worthahep88/sounds/319213/) by worthahep88, 14.910–15.110 s | as above, peak -8.3 dBFS (lowered by 2.3 dB; -27.3 LUFS) |
| `bench_tap_03.wav` | 0.20 s | [535629](https://freesound.org/people/leo153/sounds/535629/) by leo153, 2.313–2.513 s | left channel only (the two channels are poorly correlated), high-pass 100 Hz, decay after 60 ms (tau 50 ms), fades 2/60 ms, peak -6 dBFS (-29.3 LUFS) |
| `bench_tap_04.wav` | 0.20 s | [535629](https://freesound.org/people/leo153/sounds/535629/) by leo153, 8.925–9.125 s | as above (-30.0 LUFS) |
| `bench_tap_05.wav` | 0.15 s | [704935](https://freesound.org/people/AidanSounds/sounds/704935/) by AidanSounds, 0.837–0.987 s | mono, high-pass 100 Hz, decay after 50 ms (tau 40 ms), fades 2/45 ms, peak -6 dBFS; short window to leave out a puff at 8 kHz (-30.4 LUFS) |
| `bench_tap_06.wav` | 0.18 s | [676730](https://freesound.org/people/obbus/sounds/676730/) by obbus, 26.145–26.325 s | mono, high-pass 100 Hz, decay after 50 ms (tau 50 ms), fades 2/54 ms, peak -6 dBFS (-28.3 LUFS) |

### Original recordings (in `originals/`)

| Number | Title | Author | Duration | Used in | Page |
|---|---|---|---|---|---|
| 767325 | WOODImpt_Hatchet Chopping Small Log_HvD_OwSFX | Hano_van_Dalen | 14.1 s | `bench_axe_01-02` | https://freesound.org/people/Hano_van_Dalen/sounds/767325/ |
| 640450 | chop.wav | mael46 | 1.4 s | `bench_axe_03` | https://freesound.org/people/mael46/sounds/640450/ |
| 847817 | chopping wood_light [459] | ElSchorscho | 4.1 s | `bench_axe_04-05` | https://freesound.org/people/ElSchorscho/sounds/847817/ |
| 847818 | chopping wood_medium [459] | ElSchorscho | 7.1 s | `bench_axe_06` | https://freesound.org/people/ElSchorscho/sounds/847818/ |
| 445782 | Wood chopping.WAV | DDT197 | 20.6 s | `bench_axe_07-08` | https://freesound.org/people/DDT197/sounds/445782/ |
| 675978 | S10-03 Chiseling; Striking chisel with wooden hammer.wav | craigsmith | 26.6 s | `bench_chisel_01-08` | https://freesound.org/people/craigsmith/sounds/675978/ |
| 319213 | Wood Hitting wood.wav | worthahep88 | 27.2 s | `bench_tap_01-02` | https://freesound.org/people/worthahep88/sounds/319213/ |
| 535629 | Wooden mallet | leo153 | 12.3 s | `bench_tap_03-04` | https://freesound.org/people/leo153/sounds/535629/ |
| 704935 | Wooden Tap | AidanSounds | 1.8 s | `bench_tap_05` | https://freesound.org/people/AidanSounds/sounds/704935/ |
| 676730 | Wooden Impacts.aiff | obbus | 44.0 s | `bench_tap_06` | https://freesound.org/people/obbus/sounds/676730/ |
| 536736 | Chop.ogg | egomassive | 0.5 s | — (reserve: dark, heavy hatchet hit) | https://freesound.org/people/egomassive/sounds/536736/ |

To redo them: `cd tools && python -I build_bench_hits.py ../originals ..` (needs numpy and ffmpeg). The script is reproducible: two runs give byte-for-byte identical files. `manifest_bench_hits.json` lists, for each file, the source, section, edits, peak and LUFS.

No clip has been listened to. They were chosen and checked with measurements:
- format and duration;
- saturation in the clip and in the original;
- attack at 6-10 ms from the start;
- envelope at 5 ms, to look for second hits or bounces in the tail;
- tonal peaks in the tail;
- bands and centroid;
- correlation between variants (all below 0.65);
- LUFS.

During verification two chisel hits were replaced:
- the old `_02` (4.17 s) was a double hit, with two transients 15 ms apart;
- the old `_05` (13.39 s) crackled and had a bounce at 50 ms.

In their place are single hits taken from the same recording.

**To listen to first:**
1. the chisel: it is a single vintage recording, with a band up to about 10 kHz, and it might sound dull;
2. hatchets 01-02 and 04-06: they are very dry and might sound like a "tick";
3. hatchets 07-08: the author mentions a slight metallic ringing.

**Volume between prefixes:** at equal peak the chisel is about 4-5 LU louder than the hatchet, so it must be compensated in `sfx.gd`.

## Carving bench: strokes (knife, gouge, drawknife, scraper, saw, sandpaper)

These are real recordings from Freesound, all with the "Creative Commons 0" license. The license was checked on the page of each sound on 2026-12-01. As with the other sounds, the starting files are the high-quality public previews (OGG ~192 kbps) and they are in `originals/`. The script `tools/build_bench_strokes.py` redoes them from scratch:

    python -I build_bench_strokes.py ../originals ..

The script also writes `tools/manifest_bench_strokes.json`, with the section, edits and measurements of every file.

The game retriggers these sounds **many times per second** while the tool slides:

- knife, gouge and drawknife every ~12 mm of the pass;
- scraper every ~6 mm;
- saw every ~70 px of mouse movement;
- sandpaper every 0.2 s.

The voices overlap. For this reason they are **short fragments**: a single gesture, starting 8 ms before the attack (no silence at the head), a fade-out of 50-90 ms and no second hit in the tail. The sandpaper has a soft attack (25 ms), so the copies blend into a continuous texture.

| Prefix | When it plays |
|---|---|
| `bench_knife_` | the carving knife removes a shaving |
| `bench_gouge_` | the gouge digs (darker timbre than the knife) |
| `bench_drawknife_` | drawknife / plane: long slice |
| `bench_scraper_` | scraper: a very thin veil, fine rustle |
| `bench_saw_` | one stroke of a hand saw: 01, 03 and 05 are strong strokes (cutting), 02, 04 and 06 light strokes (return), 07 and 08 come from another saw |
| `bench_sandpaper_` | one pass of hand sandpaper |

Format: WAV PCM 16 bit, 44.1 kHz, mono, no metadata. In each prefix the peak is first brought to -3 dBFS. Then the louder fragments are lowered until the perceived loudness sits in a 2 dB band above the quietest: for this reason some have a peak below -3. The fragments are shorter than the 400 ms measurement block, so the loudness (LUFS) is measured with ffmpeg `ebur128` on the fragment repeated back to back up to 3 s. The average loudness changes from one prefix to another: knife and gouge about -20/-22 LUFS, scraper -18/-20, saw -17/-19, drawknife -16/-18, sandpaper -14/-16. The balance between tools is done with the volume in the code.

### Carving knife

| File | Duration | Source (author, section used) | Edits |
|---|---|---|---|
| `bench_knife_01.wav` | 0.22 s | [594298](https://freesound.org/people/TimoCoetzee200014/sounds/594298/) by TimoCoetzee200014, 2.684–2.905 s | mono, high-pass 250 Hz (removes the background rumble), start 8 ms before the attack, tail lowered after 200 ms, fades 8/60 ms, peak -3 dBFS, then -0.5 dB |
| `bench_knife_02.wav` | 0.23 s | 594298 by TimoCoetzee200014, 3.672–3.905 s | as above, tail lowered after 170 ms, then -2.6 dB |
| `bench_knife_03.wav` | 0.19 s | 594298 by TimoCoetzee200014, 7.184–7.370 s | as above, tail lowered after 130 ms, then -3.9 dB |
| `bench_knife_04.wav` | 0.17 s | [767324](https://freesound.org/people/Hano_van_Dalen/sounds/767324/) by Hano_van_Dalen, 27.556–27.725 s | mono, high-pass 200 Hz, start 8 ms before the attack, fades 8/50 ms, peak -3 dBFS, then -2.1 dB |
| `bench_knife_05.wav` | 0.26 s | [481889](https://freesound.org/people/craigsmith/sounds/481889/) by craigsmith, 4.343–4.600 s | mono, high-pass 300 Hz, low-pass 11 kHz, tail lowered after 120 ms (tau 60 ms) against the tape hiss, fades 8/70 ms, peak -3 dBFS |
| `bench_knife_06.wav` | 0.23 s | 481889 by craigsmith, 10.003–10.230 s | as above, tail lowered after 90 ms |
| `bench_knife_07.wav` | 0.24 s | 481889 by craigsmith, 11.517–11.760 s | as above, tail lowered after 110 ms, then -0.1 dB |

### Gouge

| File | Duration | Source (author, section used) | Edits |
|---|---|---|---|
| `bench_gouge_01.wav` | 0.19 s | [443536](https://freesound.org/people/checholio/sounds/443536/) by checholio, 0.040–0.228 s (the hit already trimmed by the author) | mono, high-pass 120 Hz, start 8 ms before the attack (threshold -25 dB: the blade enters in a crescendo), fades 6/50 ms, peak -3 dBFS, then -1.9 dB |
| `bench_gouge_02.wav` | 0.34 s | [443538](https://freesound.org/people/checholio/sounds/443538/) by checholio, 0.028–0.370 s | as above (threshold -30 dB), fades 6/70 ms, then -1.8 dB |
| `bench_gouge_03.wav` | 0.30 s | [443543](https://freesound.org/people/checholio/sounds/443543/) by checholio, 0.100–0.400 s | as above (threshold -20 dB), fades 6/70 ms |
| `bench_gouge_04.wav` | 0.24 s | [256953](https://freesound.org/people/Simsym23/sounds/256953/) by Simsym23, 5.260–5.495 s | mono, high-pass 120 Hz, start 8 ms before the attack, fades 8/60 ms, peak -3 dBFS |
| `bench_gouge_05.wav` | 0.33 s | 256953 by Simsym23, 5.531–5.860 s | as above, fades 8/70 ms, then -4.2 dB |
| `bench_gouge_06.wav` | 0.34 s | 256953 by Simsym23, 6.888–7.225 s | as above, fades 8/70 ms |

### Drawknife / plane

| File | Duration | Source (author, section used) | Edits |
|---|---|---|---|
| `bench_drawknife_01.wav` | 0.49 s | [564163](https://freesound.org/people/walthamstow_walker/sounds/564163/) by walthamstow_walker, 17.070–17.560 s (small plane on walnut, full pass) | mono, high-pass 150 Hz, start 8 ms before the attack, fades 8/90 ms, peak -3 dBFS |
| `bench_drawknife_02.wav` | 0.32 s | 564163 by walthamstow_walker, 14.683–15.000 s (short pass) | as above, fades 8/80 ms |
| `bench_drawknife_03.wav` | 0.41 s | 564163 by walthamstow_walker, 16.170–16.580 s (slice that widens) | as above (threshold -12 dB), fades 12/90 ms |
| `bench_drawknife_04.wav` | 0.60 s | [204403](https://freesound.org/people/Svanne78/sounds/204403/) by Svanne78, 4.360–4.960 s | mono, high-pass 150 Hz, second half of a long plane pass, up to the exit from the piece, fades 15/60 ms, peak -3 dBFS |
| `bench_drawknife_05.wav` | 0.53 s | [847375](https://freesound.org/people/DeqstersLab/sounds/847375/) by DeqstersLab, 7.388–7.920 s (whole short pass) | mono, high-pass 150 Hz, start 8 ms before the attack, fades 8/70 ms, peak -3 dBFS |
| `bench_drawknife_06.wav` | 0.49 s | 847375 by DeqstersLab, 10.131–10.620 s (start of a long pass) | as above, fades 8/80 ms, then -1.1 dB |

### Scraper

| File | Duration | Source (author, section used) | Edits |
|---|---|---|---|
| `bench_scraper_01.wav` | 0.25 s | [649080](https://freesound.org/people/lantiphon/sounds/649080/) by lantiphon, 5.708–5.960 s | mono, high-pass 300 Hz, start 8 ms before the attack, fades 8/60 ms, peak -3 dBFS, then -1.3 dB |
| `bench_scraper_02.wav` | 0.20 s | 649080 by lantiphon, 6.912–7.110 s | as above, fades 8/50 ms |
| `bench_scraper_03.wav` | 0.21 s | 649080 by lantiphon, 13.716–13.925 s | as above, fades 8/50 ms |
| `bench_scraper_04.wav` | 0.17 s | [767324](https://freesound.org/people/Hano_van_Dalen/sounds/767324/) by Hano_van_Dalen, 29.866–30.035 s (blade held crosswise) | mono, high-pass 250 Hz, start 8 ms before the attack (the ticks preceding it skipped), fades 8/50 ms, peak -3 dBFS |
| `bench_scraper_05.wav` | 0.22 s | [847375](https://freesound.org/people/DeqstersLab/sounds/847375/) by DeqstersLab, 6.250–6.470 s (thin veil, high-pitched rustle) | mono, high-pass 400 Hz, fades 12/70 ms, peak -3 dBFS, then -3.2 dB |

### Hand saw

| File | Duration | Source (author, section used) | Edits |
|---|---|---|---|
| `bench_saw_01.wav` | 0.32 s | [566040](https://freesound.org/people/Pagey1969/sounds/566040/) by Pagey1969, 2.285–2.605 s (strong stroke) | mono, high-pass 120 Hz, start 8 ms before the attack, end in the valley before the next stroke, fades 8/60 ms, peak -3 dBFS |
| `bench_saw_02.wav` | 0.38 s | 566040 by Pagey1969, 2.617–2.995 s (light stroke) | as above, then -2.5 dB |
| `bench_saw_03.wav` | 0.32 s | 566040 by Pagey1969, 6.671–6.995 s (strong stroke) | as above |
| `bench_saw_04.wav` | 0.38 s | 566040 by Pagey1969, 8.425–8.805 s (light stroke) | as above, then -0.9 dB |
| `bench_saw_05.wav` | 0.31 s | [566037](https://freesound.org/people/Pagey1969/sounds/566037/) by Pagey1969, 3.883–4.195 s (strong stroke) | as above |
| `bench_saw_06.wav` | 0.34 s | 566037 by Pagey1969, 4.195–4.530 s (light stroke) | as above |
| `bench_saw_07.wav` | 0.23 s | [9887](https://freesound.org/people/Pingel/sounds/9887/) by Pingel, 3.021–3.255 s | mono, high-pass 150 Hz, start 8 ms before the attack, fades 8/50 ms, peak -3 dBFS, then -7.3 dB |
| `bench_saw_08.wav` | 0.30 s | 9887 by Pingel, 5.935–6.235 s | as above, fades 8/60 ms, then -4.1 dB |

### Sandpaper

| File | Duration | Source (author, section used) | Edits |
|---|---|---|---|
| `bench_sandpaper_01.wav` | 0.22 s | [594403](https://freesound.org/people/Elandre01/sounds/594403/) by Elandre01, 1.230–1.450 s (one pass, valley to valley) | mono, high-pass 200 Hz, fades 25/60 ms, peak -3 dBFS |
| `bench_sandpaper_02.wav` | 0.22 s | 594403 by Elandre01, 2.315–2.530 s | as above |
| `bench_sandpaper_03.wav` | 0.27 s | [383444](https://freesound.org/people/deleted_user_7146007/sounds/383444/) by deleted_user_7146007, 1.440–1.705 s | as above, then -0.2 dB |
| `bench_sandpaper_04.wav` | 0.21 s | [542509](https://freesound.org/people/matthewHoldenSound/sounds/542509/) by matthewHoldenSound, 0.845–1.050 s | as above |
| `bench_sandpaper_05.wav` | 0.30 s | [204948](https://freesound.org/people/CapsLok/sounds/204948/) by CapsLok, 1.000–1.300 s (central section of a long pass) | as above, then -0.9 dB |
| `bench_sandpaper_06.wav` | 0.28 s | [726831](https://freesound.org/people/reg7783/sounds/726831/) by reg7783, 1.280–1.560 s (two short passes, 60 grit) | as above |

In reserve, not used: [662152](https://freesound.org/people/Nox_Sound/sounds/662152/) by Nox_Sound ("Foley_Wood_Saw_Sequence_Mono"). It is a saw recorded up close, with fast strokes of about 250 ms and a darker timbre. It is in `originals/` in case the current saws turn out too bright. 564163 also has another 12 clean small-plane passes (9.7–22.7 s) and, further on, crosscut and ripping saws (3:32–6:54).

### Notes

- **To listen to first:** `bench_scraper_`. On Freesound CC0 there is no real cabinetmaker's scraper, so the fragments come from wood rubbing, from a blade held crosswise and from a veil of small plane. Right after it `bench_drawknife_`: there is no drawknife in CC0, so these are passes of a plane and small plane, more regular and "metallic" than a drawknife.
- `bench_gouge_04-06` are chisels that slide, not a real gouge. 05 has a jerky (stick-slip) and very low-pitched character: it is the resonance of the bench.
- `bench_knife_05-07` (craigsmith) come from an old optical-track effect: limited band and hiss lowered in the tail. 01-03 have a background about 25 dB below the hit.
- `bench_saw_07` is a bit shorter than the others: the next stroke starts 30 ms later.
- In the 2026-12-01 verification I made these corrections:
  - `bench_drawknife_01-03`: before, they came from 379482 (jandobes97, very low level and a low "thock" over the shaving) and from a section of 204403 that ended with the exit snap. Now they are three clean passes from 564163.
  - `bench_scraper_04`: the start is moved onto the real event.
  - `bench_gouge_01` and `03`: the silent lead-in is shortened.

## Objects around the fireplace and the axe swish (fireplace_objects group)

Real recordings from [Freesound](https://freesound.org), **all CC0**. The "Creative Commons 0" license was checked on the page of each sound on 2026-12-01 and rechecked by an independent verification. As with the other sounds: high-quality public previews (OGG ~192 kbps), then WAV PCM 16 bit, 44.1 kHz, mono, no metadata. The prefix decides the role, the number is the variant.

| Prefix | Folder | When it plays |
|---|---|---|
| `log_knock_` | `wood/` | a log knocking against another log, the stone or the floor (call `knock`) |
| `grate_tap_` | `wood/` | a log or the poker touching the iron grate (call `tap`) |
| `bag_rustle_` | `wood/` | the wood bag moving when a log is taken or put in |
| `firelighter_` | `wood/` | firelighter, paper and kindling set down between the logs |
| `fire_puff_` | `fire/` | the `ignite` event: the flame catching, soft "whoomp" (replaces the synthetic one) |
| `axe_swish_` | `forest/` | the axe cutting through the air (a miss) |

### Logs knocking

| File | Duration | Source (author, section used) | Edits |
|---|---|---|---|
| `log_knock_01.wav` | 0.40 s | [316728](https://freesound.org/people/rombart/sounds/316728/) by rombart, 36.765–37.165 s | mono, hit at 36.773 s (clip from 8 ms before), high-pass 50 Hz, decay after 80 ms (tau 120 ms), fades 3/60 ms, peak -3 dBFS |
| `log_knock_02.wav` | 0.40 s | [316728](https://freesound.org/people/rombart/sounds/316728/) by rombart, 6.631–7.031 s | as above, hit at 6.639 s (tau 100 ms) |
| `log_knock_03.wav` | 0.45 s | [316728](https://freesound.org/people/rombart/sounds/316728/) by rombart, 22.519–22.969 s | as above, decay after 140 ms: a log set down and settling (peak at 50 ms) |
| `log_knock_04.wav` | 0.40 s | [734628](https://freesound.org/people/Vrymaa/sounds/734628/) by Vrymaa, 3.242–3.642 s | mono, hit at 3.250 s, high-pass 50 Hz, decay after 80 ms (tau 100 ms), fades 3/60 ms, peak -3 dBFS |
| `log_knock_05.wav` | 0.40 s | [734628](https://freesound.org/people/Vrymaa/sounds/734628/) by Vrymaa, 0.408–0.808 s | as above, first contact at 0.416 s and full hit 40 ms later |
| `log_knock_06.wav` | 0.35 s | [801818](https://freesound.org/people/Sadiquecat/sounds/801818/) by Sadiquecat, 0.063–0.413 s | mono, log on a pile of logs, hit at 0.071 s, high-pass 50 Hz, decay after 70 ms (tau 80 ms), peak -3 dBFS |
| `log_knock_07.wav` | 0.35 s | [757204](https://freesound.org/people/HenKonen/sounds/757204/) by HenKonen, 11.066–11.416 s | mono, hit at 11.074 s, high-pass 50 Hz, decay after 70 ms (tau 90 ms), peak -3 dBFS |
| `log_knock_08.wav` | 0.35 s | [757204](https://freesound.org/people/HenKonen/sounds/757204/) by HenKonen, 8.098–8.448 s | as above, hit at 8.106 s |

Loudness between -22.9 and -26.6 LUFS.

### Grate iron

| File | Duration | Source (author, section used) | Edits |
|---|---|---|---|
| `grate_tap_01.wav` | 0.35 s | [423288](https://freesound.org/people/ninjaotter/sounds/423288/) by ninjaotter, 19.679–20.029 s | mono, poker on the iron, hit at 19.687 s, high-pass 120 Hz, decay after 60 ms (tau 80 ms), fades 3/60 ms, peak -3 dBFS |
| `grate_tap_02.wav` | 0.35 s | [423288](https://freesound.org/people/ninjaotter/sounds/423288/) by ninjaotter, 29.536–29.886 s | as above, single hit at 29.544 s |
| `grate_tap_03.wav` | 0.35 s | [423288](https://freesound.org/people/ninjaotter/sounds/423288/) by ninjaotter, 36.534–36.884 s | as above, single hit at 36.542 s |
| `grate_tap_04.wav` | 0.35 s | [734558](https://freesound.org/people/itinerantmonk108/sounds/734558/) by itinerantmonk108, 2.506–2.856 s | mono, wood on cast iron, hit at 2.514 s (not saturated; the file's saturated hits discarded), high-pass 100 Hz, decay after 50 ms (tau 70 ms), lowered to -25 LUFS (peak -7.6 dBFS) |
| `grate_tap_05.wav` | 0.35 s | [734558](https://freesound.org/people/itinerantmonk108/sounds/734558/) by itinerantmonk108, 9.913–10.263 s | as above, hit at 9.921 s, lowered to -25 LUFS (peak -4.4 dBFS) |
| `grate_tap_06.wav` | 0.40 s | [513887](https://freesound.org/people/shelbyshark/sounds/513887/) by shelbyshark, 1.206–1.606 s | mono, cast iron set down on the stove, hit at 1.214 s, high-pass 80 Hz, decay after 80 ms (tau 90 ms), lowered to -25 LUFS (peak -4.1 dBFS) |

Loudness between -25.0 and -27.4 LUFS. The sections of 423288 are different from those used for `fire_poker_` (10.15–11.45, 21.1–22.3 and 32.85–34.2 s).

### Wood bag and firelighter

| File | Duration | Source (author, section used) | Edits |
|---|---|---|---|
| `bag_rustle_01.wav` | 0.53 s | [435533](https://freesound.org/people/vintage2005/sounds/435533/) by vintage2005, 0.67–1.20 s | mono, leather bag being handled, high-pass 100 Hz, fades 4/150 ms, peak -6 dBFS (very quiet original: +26 dB, background at about -60 dBFS) |
| `bag_rustle_02.wav` | 0.51 s | [435533](https://freesound.org/people/vintage2005/sounds/435533/) by vintage2005, 2.54–3.05 s | as above |
| `bag_rustle_03.wav` | 0.47 s | [435534](https://freesound.org/people/vintage2005/sounds/435534/) by vintage2005, 3.735–4.20 s | mono, leather bag being lifted, high-pass 100 Hz, fades 4/150 ms, peak -6 dBFS |
| `bag_rustle_04.wav` | 0.41 s | [435534](https://freesound.org/people/vintage2005/sounds/435534/) by vintage2005, 9.295–9.70 s | as above, final fade 120 ms (cut before the next gesture) |
| `bag_rustle_05.wav` | 0.52 s | [108392](https://freesound.org/people/filmfan87/sounds/108392/) by filmfan87, 5.23–5.75 s | mono, bag set down, high-pass 100 Hz, fades 4/150 ms, peak -6 dBFS |
| `bag_rustle_06.wav` | 0.46 s | [380701](https://freesound.org/people/vckhaze/sounds/380701/) by vckhaze, 0.825–1.28 s | mono, heavy canvas with buckles, high-pass 100 Hz, fades 4/100 ms, peak -6 dBFS |
| `firelighter_01.wav` | 0.61 s | [213066](https://freesound.org/people/ErikH2000/sounds/213066/) by ErikH2000, 8.44–9.05 s | mono, kindling set down (rustle, then taps at ~250 ms), high-pass 80 Hz, fades 4/150 ms, peak -6 dBFS |
| `firelighter_02.wav` | 0.42 s | [213066](https://freesound.org/people/ErikH2000/sounds/213066/) by ErikH2000, 21.835–22.25 s | mono, 2-3 taps of kindling within 180 ms, high-pass 80 Hz, fades 4/120 ms, peak -6 dBFS |
| `firelighter_03.wav` | 0.39 s | [334201](https://freesound.org/people/WasabiWielder/sounds/334201/) by WasabiWielder, 0.06–0.45 s | mono, crumpled paper (short), high-pass 100 Hz, fades 4/120 ms, lowered to -26 LUFS (peak -9.2 dBFS) |
| `firelighter_04.wav` | 0.53 s | [151231](https://freesound.org/people/OwlStorm/sounds/151231/) by OwlStorm, 0.095–0.62 s | mono, crumpled paper, high-pass 100 Hz, fades 4/150 ms, peak -6 dBFS |

Loudness: bag between -24.3 and -27.8 LUFS, firelighter between -26.0 and -28.7 LUFS. The bag clips start 10 ms before the rustle reaches 20 dB below its maximum, so there is no wait after the gesture.

### Ignition (in `fire/`)

| File | Duration | Source (author, section used) | Edits |
|---|---|---|---|
| `fire_puff_01.wav` | 1.21 s | [87564](https://freesound.org/people/SGAK/sounds/87564/) by SGAK, 0.19–1.40 s | mono, small gasoline fire catching (two flashes in 0.6 s, very low-pitched), high-pass 40 Hz, fades 4/450 ms, lowered to -24 LUFS (peak -6.1 dBFS) |
| `fire_puff_02.wav` | 1.00 s | [637533](https://freesound.org/people/kyles/sounds/637533/) by kyles, 0–1.00 s | mono, barbecue ignition flare-up, high-pass 40 Hz, fades 4/300 ms, lowered to -24 LUFS (peak -6.9 dBFS) |
| `fire_puff_03.wav` | 0.78 s | [212458](https://freesound.org/people/unfa/sounds/212458/) by unfa, 6.02–6.80 s | mono, only the gas "puff" (without the match), high-pass 40 Hz, decay after 300 ms (tau 150 ms), fades 4/300 ms, peak -3 dBFS |
| `fire_puff_04.wav` | 1.50 s | [386166](https://freesound.org/people/ldezem/sounds/386166/) by ldezem, 0–1.50 s | mono, gas burner igniting (thud) and softly roaring, high-pass 40 Hz, fades 4/500 ms, peak -3 dBFS (-28.3 LUFS: the quietest) |

### Axe swish (in `forest/`)

| File | Duration | Source (author, section used) | Edits |
|---|---|---|---|
| `axe_swish_01.wav` | 0.32 s | [728719](https://freesound.org/people/HECKFRICKER/sounds/728719/) by HECKFRICKER, 3.345–3.62 s | mono, stick being swung, high-pass 60 Hz, slowed to 0.85× (2.8 semitones lower: heavier), final decay (tau 80 ms), fades 4/120 ms, peak -6 dBFS |
| `axe_swish_02.wav` | 0.32 s | [728718](https://freesound.org/people/HECKFRICKER/sounds/728718/) by HECKFRICKER, 0.885–1.16 s | as above |
| `axe_swish_03.wav` | 0.58 s | [352719](https://freesound.org/people/Dalesome/sounds/352719/) by Dalesome, 0.07–0.56 s | mono, long thin stick, high-pass 60 Hz, slowed to 0.85×, fades 4/120 ms, lowered to -27 LUFS (peak -8.7 dBFS) |
| `axe_swish_04.wav` | 0.28 s | [514162](https://freesound.org/people/ZHR%C3%98/sounds/514162/) by ZHRØ, 0.18–0.42 s | mono, stick swung "like an axe", high-pass 60 Hz, slowed to 0.85×, fades 4/100 ms, peak -6 dBFS |

License of all the sources: [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/).

### Originals (in `wood/originals/`, `fire/originals/`, `forest/originals/`)

| Number | Title | Author | Duration | Used in | Page |
|---|---|---|---|---|---|
| 316728 | Bois-empile.wav | rombart | 41.4 s | `log_knock_01-03` | https://freesound.org/people/rombart/sounds/316728/ |
| 734628 | Wood logs - woodshed | Vrymaa | 15.8 s | `log_knock_04-05` (already in `fire/originals`) | https://freesound.org/people/Vrymaa/sounds/734628/ |
| 801818 | Throwing a log on a pile of logs | Sadiquecat | 3.3 s | `log_knock_06` | https://freesound.org/people/Sadiquecat/sounds/801818/ |
| 757204 | Firewood, handling and clanking | HenKonen | 41.7 s | `log_knock_07-08` | https://freesound.org/people/HenKonen/sounds/757204/ |
| 423288 | Fire Iron, Poking Wood, Fireplace, Indoors, Clanging metal | ninjaotter | 62.9 s | `grate_tap_01-03` (already in `fire/originals`) | https://freesound.org/people/ninjaotter/sounds/423288/ |
| 734558 | cast iron wooden spoon | itinerantmonk108 | 21.6 s | `grate_tap_04-05` | https://freesound.org/people/itinerantmonk108/sounds/734558/ |
| 513887 | Setting Cast Iron on Stove.mp3 | shelbyshark | 4.3 s | `grate_tap_06` | https://freesound.org/people/shelbyshark/sounds/513887/ |
| 435533 | Leather bag handling | vintage2005 | 10.4 s | `bag_rustle_01-02` | https://freesound.org/people/vintage2005/sounds/435533/ |
| 435534 | Leather bag being dropped and picked up | vintage2005 | 15.5 s | `bag_rustle_03-04` | https://freesound.org/people/vintage2005/sounds/435534/ |
| 108392 | bag being placed.wav | filmfan87 | 8.5 s | `bag_rustle_05` | https://freesound.org/people/filmfan87/sounds/108392/ |
| 380701 | canvas bag metal buckels moved around.wav | vckhaze | 2.3 s | `bag_rustle_06` | https://freesound.org/people/vckhaze/sounds/380701/ |
| 213066 | Wood Jostling.wav | ErikH2000 | 22.8 s | `firelighter_01-02` | https://freesound.org/people/ErikH2000/sounds/213066/ |
| 334201 | Paper Crumple 1 | WasabiWielder | 0.7 s | `firelighter_03` | https://freesound.org/people/WasabiWielder/sounds/334201/ |
| 151231 | Crumpling Paper | OwlStorm | 2.2 s | `firelighter_04` | https://freesound.org/people/OwlStorm/sounds/151231/ |
| 87564 | Fire.wav | SGAK | 41.5 s | `fire_puff_01` | https://freesound.org/people/SGAK/sounds/87564/ |
| 637533 | flame burst ignite bbq barbecue.flac | kyles | 1.0 s | `fire_puff_02` | https://freesound.org/people/kyles/sounds/637533/ |
| 212458 | Gas Ignition with a Match | unfa | 14.1 s | `fire_puff_03` | https://freesound.org/people/unfa/sounds/212458/ |
| 386166 | Gas furnace - Ignition happy | ldezem | 3.0 s | `fire_puff_04` | https://freesound.org/people/ldezem/sounds/386166/ |
| 728719 | Medium Stick Whooshes, Multiple Takes 02 | HECKFRICKER | 6.7 s | `axe_swish_01` | https://freesound.org/people/HECKFRICKER/sounds/728719/ |
| 728718 | Medium Stick Whooshes, Multiple Takes 01 | HECKFRICKER | 7.8 s | `axe_swish_02` | https://freesound.org/people/HECKFRICKER/sounds/728718/ |
| 352719 | Woosh (stick swung in the air) | Dalesome | 0.6 s | `axe_swish_03` | https://freesound.org/people/Dalesome/sounds/352719/ |
| 514162 | Swinging axe.mp3 | ZHRØ | 0.5 s | `axe_swish_04` (file `freesound_514162_ZHRO.ogg`) | https://freesound.org/people/ZHR%C3%98/sounds/514162/ |
| 489885 | STACKING - MOVING - SPLIT FIREWOOD.wav | douglasbruce@look.ca | 47.2 s | — (reserve: stacked split wood) | https://freesound.org/people/douglasbruce@look.ca/sounds/489885/ |
| 686478 | empty frying pan movement on metal grate | heyimalush | 21.2 s | — (reserve: cast iron on grate, but long drags) | https://freesound.org/people/heyimalush/sounds/686478/ |
| 145122 | thin metal plate against wood, stone and metal.flac | qubodup | 30.1 s | — (reserve: clean sheet-metal hits) | https://freesound.org/people/qubodup/sounds/145122/ |
| 427979 | Short Whoosh, 13x | Kinoton | 14.3 s | — (reserve: 13 bamboo swishes, higher-pitched) | https://freesound.org/people/Kinoton/sounds/427979/ |

### How they were prepared

Script: `wood/tools/build_fireplace_objects.py` (numpy + ffmpeg). Usage: `python -I build_fireplace_objects.py <assets/audio folder> [<output>]`, for example from `wood/tools/`: `python -I build_fireplace_objects.py ../..`. The script looks for the originals in the three `originals/` folders and writes into `wood/`, `fire/` and `forest/` only the six prefixes above. The file `manifest_fireplace_objects.json`, next to the script, lists for each file the source, section, edits, peak, LUFS and checks. When rerun, the script redoes the same clips byte for byte. In summary:

- **hits** (logs, grate): attack found automatically (first sample above half of the local peak), clip from 8 ms before, window of 0.35–0.45 s with the natural tail, then an exponential decay that lowers the background. The script checks that the original is not saturated in the section and that there is no second hit in the tail;
- **soft gestures** (bag, firelighter, puffs, axe swishes): the clip starts 10 ms before the level rises to 20–30 dB below the gesture's peak, then high-pass and a long final fade;
- **axe**: swung sticks, slowed to 0.85× for a lower, heavier sound;
- **volume**: hits and puffs at a peak of -3 dBFS, swishes at -6 dBFS. To avoid variants that are much louder than the others there is a loudness ceiling per prefix (grate -25, firelighter -26, puff -24, axe -27 LUFS): the clips that exceed it at full peak are lowered down to the ceiling, so their peak is lower.

None of the recordings was listened to by whoever prepared them: they were chosen with measurements (envelope, bands, centroid, saturation, attack, tail). **It is worth listening to them**, starting with `fire_puff_01` and `_04` and `grate_tap_04-05`.
