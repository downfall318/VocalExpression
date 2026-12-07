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
