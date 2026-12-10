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

## Pitch-slide reattacks

In Compose, select a note and open **Routing → Pitch-slide reattack**. Choose **First** to place an attack when the sung pitch crosses the midpoint between semitones. Choose **Threshold** to place it when the pitch travels the specified number of cents beyond that midpoint. Both methods require the slide to reach the threshold. The detector subtracts fitted vibrato and handles rising and falling slides.

**Preview noise rhythm** plays a short white-noise burst at the note onset and at each proposed split. **Edit boundaries** lets you add, move, or remove attacks using milliseconds from the start of the source note. The preview and render follow the current project tempo. Reattacks retrigger the selected output pitch while its pitch bend and controller envelopes continue. Each note starts with reattacks off.

## Fitted controller curves

Analyze and Render fits each active controller lane independently with a two-unit tolerance at the recorded samples. The initial MIDI take uses editable linear CC points with a held endpoint. Newly analyzed reports open in Compose with fitted curves. The frame report retains the recorded values, and **Curves → Restore** recovers the original lane for CC1, CC11, or CC7. Existing reports retain their previous behavior.

## Pitch bend range

Set the same range in Vocal Expression and the instrument. The range is the number of semitones from the center to either end of the pitch wheel. For a one-semitone rise, VE sends half of the upward wheel travel at ±2 or one twelfth at ±12. VE does not send a sensitivity RPN to configure the instrument.

Composer can change the range when rendering cached analysis. Accepted bends beyond the selected range saturate at the endpoint. The analyzer reports out-of-range frames and Composer warns about clipping.

If you want a slide to follow the singer’s pitch across a MIDI note change, Raw vocal pitch is the mode to use. The Pitch bend range slider sets how many semitones a full pitch-wheel movement represents in either direction. Match it to the bend range in your instrument patch.
