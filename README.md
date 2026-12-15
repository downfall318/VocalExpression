# Vocal Expression

Vocal Expression combines corrected MIDI notes from Melodyne (or another MIDI Transcriber) with pitch and dynamics from the original solo vocal. Use it in REAPER to play a virtual instrument with the singer’s phrasing.

## Features

- Extract pitch bends, vibrato, dynamics, attacks, and releases. Inspect evidence for articulations such as legato, staccato, and portamento.
- Edit pitch, velocity, vibrato depth, and articulation in the piano roll. Map articulations to your instrument’s keyswitches.
- Draw per-note curves for dynamics (CC1), expression (CC11), and volume (CC7). Use global response curves to remap velocity or controller values across the phrase.
- Reuse saved analysis to render new MIDI takes after edits or tempo changes.

## Quick start

1. Keep the Lua files and the macOS/Linux preview helper `VE_preview.sh` in one folder. In REAPER’s **Actions → Show action list**, choose **New action → Load ReaScript** and load `VE_Analyze_and_Render.lua` and `VE_Expression_Inspector.lua`.
2. Align the original vocal audio (or the corrected vocal audio) with its corrected, monophonic MIDI transcription. Stop playback and select both items.
3. Run **VE_Analyze_and_Render**, choose the expression settings, and click **Analyze**. You can render immediately or edit the saved analysis first.
4. Run **VE_Expression_Inspector** and click **Compose**. Select a piano-roll note to edit it, then select your instrument track in REAPER and click **Render new MIDI take**.

## Pitch-slide reattacks

In Compose, select a note and open **Routing → Pitch-slide reattack**. Choose **First** to place an attack when the sung pitch crosses the midpoint between semitones. Choose **Threshold** to place it when the pitch travels the specified number of cents beyond that midpoint. Both methods require the slide to reach the threshold. The detector subtracts fitted vibrato and handles rising and falling slides.

**Preview noise rhythm** plays one pass per press, with a noise burst at the onset and at each split. Press again to restart. With SWS installed the preview uses REAPER’s audio output. Otherwise it uses the desktop audio device (on Linux it needs paplay, pw-play, or aplay). **Edit boundaries** lets you add, move, or remove attacks using milliseconds from the start of the source note. The preview and render follow the current project tempo. Each detected split starts a MIDI note on the semitone reached by the slide. Manual splits use the first voiced pitch inside the new segment, carrying the previous pitch through unvoiced segments. Transposition applies to all segments, and the renderer recenters pitch bends at each change of MIDI key. Each note starts with reattacks off.

## Layered drum keys

In **Routing**, enable **Drum kit** and enter one or more space-separated MIDI keys under **Map input**. For example, `36 42` plays kick and closed hi-hat together on a General MIDI kit. **Note override** replaces the entire list for that note. Clear it to use the global map again. Slide segments look up the drum map for their own pitch.

## Fitted controller curves

Analyze and Render fits each active controller lane independently with a two-unit tolerance at the recorded samples. The initial MIDI take uses editable linear CC points with a held endpoint. Newly analyzed reports open in Compose with fitted curves. The frame report retains the recorded values, and **Curves → Restore** recovers the original lane for CC1, CC11, or CC7. Existing reports retain their previous behavior.

## Pitch bend range

Set the same range in Vocal Expression and the instrument. The range is the number of semitones from the center to either end of the pitch wheel. For a one-semitone rise, VE sends half of the upward wheel travel at ±2 or one twelfth at ±12. VE does not send a sensitivity RPN to configure the instrument.

Composer can change the range when rendering cached analysis. Accepted bends beyond the selected range saturate at the endpoint. The analyzer reports out-of-range frames and Composer warns about clipping.

If you want a slide to follow the singer’s pitch across a MIDI note change, Raw vocal pitch is the mode to use. The Pitch bend range slider sets how many semitones a full pitch-wheel movement represents in either direction. Match it to the bend range in your instrument patch.

## Recovering rejected pitches

Open **Analyze and Render → Pitch acceptance**. Start with the defaults (78% confidence, −42 dB relative gate, 100% MIDI guidance and continuity, force off). Lower confidence to try noisier estimates, move the gate toward −60 dB for quiet passages, or reduce guidance for slides far from the MIDI note. Lower continuity to allow abrupt changes. Force raw uses every available raw estimate throughout the take. It bypasses guided selection and the relative gate. The confidence cutoff, −75 dBFS analysis floor and pitch search range still apply.

For local corrections, open a new frame report in **Expression Inspector**. Click one frame or left-drag a range, then choose **Accept raw**. This replaces guided pitch wherever raw pitch exists within that range, including frames already accepted. Repeat for more regions. **Clear all regions** removes the local overrides for that take, source offset and playback rate. Save the project to retain regions.

The inspector immediately previews the accepted pitch and confidence in green and marks manually accepted frames with a green strip above the pitch plot. Clearing unsaved-to-report overrides restores the original trace immediately; clearing regions already baked into the opened report marks those frames in orange until reanalysis. No raw pitch is fabricated for frames with no estimate.

Run **Analyze and Render** again on the original audio and MIDI pair to update derived note analysis and MIDI. Open the new report before using Compose; the inspector warns if the current preview differs from the report. Existing report files and rendered MIDI stay unchanged. Choose **Raw vocal pitch** for uncentered pitch bends. If the orange raw trace is missing, try lowering minimum confidence and reanalyzing first.
