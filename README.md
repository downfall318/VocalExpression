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

### Experimental Continuous (audio-led) mode

Choose **Continuous (audio-led)** in Pitch expression. Select the same solo vocal and guide MIDI; minor overlaps and timing differences are accepted. Use Natural release and a matching +/-12 semitone instrument range. VE estimates a global guide-only offset/scale (within +/-1 second and +/-10%); it uses the correction only when pitch agreement improves substantially. Original items are never moved.

Continuous mode builds new gates from accepted voiced gestures, bridges bounded audible pitch-tracking gaps (up to 300 ms, estimated from adjacent pitch), splits on acoustically supported reattacks, corroborated discrete MIDI pitch changes, genuine silence, unresolved gaps or bend-range limits, and chooses a minimax integer MIDI anchor. The guide supplies velocity and a soft pitch prior. Audio beyond the last guide note can be reconstructed. This is not a score-transcription mode: a long legato melody may become one note with extensive bends. Composer loads the reconstructed notes in Raw mode; changing range there rescales bends but does not rebuild anchors, so re-analyze for a different range. Inspect metadata for alignment, note counts, interpolation and split diagnostics.

Run `texlua VE_continuous_selftest.lua`. Compare Raw and Continuous first on a simple sustaining synth at matching volume. No automatic RPN or guaranteed legato behavior across new gates.

Continuous uses balanced articulation: guide onsets are checked against nearby acoustic attacks or rapid changes between stable measured pitches. Smooth glides and repeated MIDI notes without attack evidence stay connected. Articulation sensitivity adjusts acoustic thresholds; larger values accept weaker evidence. Interpolated frames are flagged in the report; they are estimates, not measured F0. Use Raw if preserving the original MIDI note attacks is more important.

### Original note structure: Raw and Centered continuity

Raw and Centered retain the source MIDI note gates. Centered now blends per-note tuning corrections across connected boundaries rather than resetting the correction abruptly; the analysis report retains both the original centered deviation and the new centered_render_cents. Both modes bridge short audible F0 holes (up to 100 ms) and hold the last valid bend through unresolved gaps rather than returning to neutral mid-note. Rendered pitch-bend points use explicit sampled shapes, so REAPER does not interpolate across changes of MIDI base note. Re-analyze before testing; old cached reports do not contain the revised centered contour. Instrument attack behavior and MIDI/audio alignment still matter. Run `texlua VE_pitch_selftest.lua`.
