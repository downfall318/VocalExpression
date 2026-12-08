# Vocal Expression

Vocal Expression combines corrected MIDI notes from Melodyne (or another MIDI Transcriber) with pitch and dynamics from the original solo vocal. Use it in REAPER to play a virtual instrument with the singer’s phrasing.

## Features

- Extract pitch bends, vibrato, dynamics, attacks, and releases. Inspect evidence for articulations such as legato, staccato, and portamento.
- Edit pitch, velocity, vibrato depth, and articulation in the piano roll. Map articulations to your instrument’s keyswitches.
- Draw per-note curves for dynamics (CC1), expression (CC11), and volume (CC7). Use global response curves to remap velocity or controller values across the phrase.
- Reuse saved analysis to render new MIDI takes after edits or tempo changes.

## Quick start

1. Keep the Lua files in one folder. In REAPER’s **Actions → Show action list**, choose **New action → Load ReaScript** and load `VE_Analyze_and_Render.lua` and `VE_Expression_Inspector.lua`.
2. Align the original vocal audio (or the corrected vocal audio) with its corrected, monophonic MIDI transcription. Stop playback and select both items.
3. Run **VE_Analyze_and_Render**, choose the expression settings, and click **Analyze**. You can render immediately or edit the saved analysis first.
4. Run **VE_Expression_Inspector** and click **Compose**. Select a piano-roll note to edit it, then select your instrument track in REAPER and click **Render new MIDI take**.

## Development: wide pitch slides (dev branch)

- Analyze the uncorrected, aligned solo vocal with **Raw vocal pitch**, Natural release and a bend range matching the instrument. Start at +/-12 semitones if supported; otherwise use the instrument's actual range.
- Composer's routing tab lets you change the bend range without re-analyzing cached pitch. Re-analyze to benefit from updated tracking. Keep Pitch movement and Vibrato depth at 100% for reconstruction.
- The renderer now saturates out-of-range values instead of discarding them; analysis reports count out-of-range frames and Composer warns about saturated bend events. Raw mode estimates connected boundary pitch from adjacent accepted frames.
- Manually match the destination's pitch bend sensitivity. No automatic RPN messages are sent. Not all orchestral patches support large bends or smooth note retriggers.
- Test with a plain sustaining synth before orchestral patches: sing a steady note, then a slow 2-, 5-, and 8-semitone glide. Use a deliberately long single MIDI anchor and then a split MIDI transcription. Compare analyzer and Composer output, with CC disabled where possible. Repeat with range +/-2 to verify the warning and saturation rather than a snap to center.
- Run `lua VE_selftest.lua` and `lua VE_composition_selftest.lua` (Lua 5.3+ or texlua) for regression checks. Real REAPER/VST playback still needs listening tests.

### Original note structure: Raw and Centered continuity

Raw and Centered retain the source MIDI pitches and note structure, with optional acoustic subdivision. Centered now blends per-note tuning corrections across connected boundaries rather than resetting the correction abruptly; the analysis report retains both the original centered deviation and the new centered_render_cents. Both modes bridge short audible F0 holes (up to 100 ms) and hold the last valid bend through unresolved gaps rather than returning to neutral mid-note. Rendered pitch-bend points use explicit sampled shapes, so REAPER does not interpolate across changes of MIDI base note. Re-analyze before testing; old cached reports do not contain the revised centered contour. Instrument attack behavior and MIDI/audio alignment still matter. Run `texlua VE_pitch_selftest.lua`.

### Split on reattack

Enabled by default; disable **Split on reattack** next to Articulation sensitivity for exact source note gates. On/Off, Raw and Centered use the same optional segmentation before expression analysis; Ring disables splitting. The detector subdivides a source note only on corroborated new attacks or internal quiet gaps, with minimum child duration about 60–100 ms depending on sensitivity. A smooth slide, vibrato, or missing F0 alone cannot split a note. Child notes retain the parent's MIDI pitch, velocity reference and tuning center. Pitch, dynamics, velocity and articulation are analyzed for each child, and genuine internal silence is left as a gap. Original media items are never edited. Re-analyze to change the split policy; Composer uses the resulting cached note boundaries. The note report identifies source note index, split reason (0 original/first child, 1 reattack, 2 quiet gap) and tuning center; metadata counts splits. Old saved Continuous settings migrate to Raw; the experimental Continuous mode was removed.

Run `texlua VE_articulation_split_selftest.lua` for isolated segmentation regressions.

Reattack detection also checks sharp envelope recovery independently of the spectral onset flag, with broader measured-voicing windows before/after the attack. The pitch detector may recover tens of milliseconds later than the actual consonant. A constant-level pitch dropout alone still does not split a note. Frame reports include `split_attack`; metadata counts envelope-fallback splits.

The Split on reattack option now also detects syllable attacks before consulting the MIDI grid. Strong attacks within 220 ms of an existing adjacent MIDI boundary can retime that boundary (without changing pitches); unmatched internal attacks can add gates. Confirmed attacks have a 6 ms release gap to prevent note-off/note-on ties. Composer's auto articulation selects rearticulation and extra gate cannot override a confirmed nearby attack. Existing boundaries are unchanged when there is no corroborating envelope event. Frame reports include `reattack_candidate`; metadata counts matched and retimed onsets (split reason 3 = matched existing onset). Disable Split on reattack to preserve exact input timing. Run `texlua VE_reattack_selftest.lua`.

### Soft voiced reattacks

Split on reattack additionally samples a short pitch-cycle-scale peak/RMS envelope at 5 ms intervals (pitch tracking remains 10 ms). Soft candidates require a local dip and recovery with measured voicing on either side. They can subdivide notes but cannot retime existing onsets; hard acoustic attacks take priority. Articulation sensitivity controls the minimum soft dip (3.25 dB at 50%, 1.45 dB at 90%). High settings can mistake amplitude tremolo for articulation, so compare reports and use lower settings for sustained vocals. Frame reports include soft envelope and candidate columns; metadata counts soft splits. Run `texlua VE_soft_attack_selftest.lua`.

### Independent soft articulation review

Hard attack sensitivity and soft attack sensitivity are now independent. Soft attacks default to **Review**: the Inspector marks envelope dips (orange), relative spectral changes (blue), corroborated events (purple), and actual subdivisions (green). Select a frame and use Seek cursor to locate the timestamp in REAPER. For a missed articulation, split the guide note at the edit cursor in a copy of the MIDI and re-analyze. **Auto (2 cues)** only promotes soft amplitude candidates when there is also a nearby normalized spectral-change candidate; spectral-only changes never automatically split a note. **Off** disables the soft candidate pass. The spectral evidence is a normalized 10-band Hellinger distance with a local baseline and a pitch-motion guard, not a phoneme classifier. It can still confuse articulation and timbre modulation. Reports include candidate types and corroboration counts.
