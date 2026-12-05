# VocalExpression
Vocal Expression MIDI Tool for REAPER DAW

## Acoustic articulation analysis

Keep the Lua files together and run `VE_Analyze_and_Render.lua` on the original vocal and its aligned Melodyne MIDI item. The **Articulation sensitivity** slider adjusts how easily a spectral change within sounding audio triggers a new attack. The midpoint is the default. Inspect the reports even if you decline MIDI rendering. In `VE_Expression_Inspector.lua`, select **Show acoustics** and click a frame to inspect its measurements and the associated note's scores. Older reports open in the expression view.

Each 10 ms hop uses a centered 1,024-sample Hann window at 24 kHz. CSVs retain positive magnitude flux, magnitude-weighted centroid in Hz, and window-normalized mean-square energy below 500 Hz, from 500 to 3,000 Hz, and from 3,000 Hz to Nyquist. DC is excluded. HNR in dB estimates periodicity from normalized correlation one raw YIN period apart and is blank when pitch confidence is insufficient. Breath, room noise and tracking errors can all affect this estimate.

Frame events come from the audio across the phrase, including gaps between MIDI notes. An offset is the first observed drop below the closing gate. A note can therefore have an empty acoustic boundary, for example at a continuous legato transition or a cropped recording edge. Frame times are window centers. Consonant evidence combines high-band energy, brightness and weak periodicity. Short closures and spectral attacks can indicate rearticulation.

Note scores range from 0 to 1 and can coexist. Legato uses boundary voicing and timing, staccato uses an observed release and ensuing gap, marcato uses onset and attack strength, and portamento uses gradual directional pitch movement across the transition. These scores are exploratory evidence, not calibrated probabilities. The MIDI writer continues to use the existing bend, controller, velocity and release settings.

Janer and Maestre studied phonetic cues at sung note transitions and found that mappings can depend on the performer and instrument. Vocal Expression exposes acoustic evidence for later interpretation. [Phonetic-Based Mappings in Voice-Driven Sound Synthesis](https://mtg.upf.edu/files/publications/e5dbb0-SIGMAP07_jjaner_emaestre.pdf)

Run `texlua VE_selftest.lua`, `texlua VE_settings_selftest.lua` and `texlua VE_acoustics_selftest.lua` from the repository root for the DSP, settings and acoustic regression suites.

## Compose from saved analysis

Open **Compose** in the inspector, or register `VE_Composer.lua` as a separate REAPER action. Keep the matching frame and note CSVs together. The pair is the reusable analysis cache. Per-note edits and composition options are stored in the current REAPER project, keyed by report path. Save the project to keep them. Moving a report changes its edit key.

- Click a block in the piano roll to select its note. The highlighted block and output pitch menu show the pitch name after transposition. Prev and Next step through the phrase, and the page-size menu changes how many notes are visible. Instrument setup holds routing, keyswitch and render settings.
- Select a note to adjust transposition, velocity, pitch movement, vibrato depth and articulation override. The entry and ending readouts compare the median pitch at each edge with the middle of the note after removing its fitted vibrato.
- New analyses retain the phase, amplitude and fitted span of the existing vibrato estimate. This lets the composer scale vibrato separately from the remaining pitch gesture. Older reports still load. Rerun analysis to enable independent vibrato editing on eligible notes.
- Render after a tempo-map edit to place notes at the original project quarter-note positions under the current tempo. Short attack/release regions retain their physical duration, and fitted vibrato retains its frequency through a stretched sustain. CC curves come from the report. The composer defaults to centered bend, baseline velocity and zero extra gate. Raw and Off are available. Match the receiving patch to a two-semitone bend range.
- Select an instrument track before rendering to route the new MIDI track to it. With no track selected, the composer creates an unrouted take. Extra gate adds an explicit resonance duration in seconds. Overlapping gates get independent MIDI channels. This requires a receiver that applies controllers and bends per channel. Release audio after MIDI note-off remains under control of the receiving instrument.
- For a keyswitch library, select a destination and choose each articulation and its MIDI switch note. Use **Track mapping** for a project-specific patch or **Library A–D** for reusable mappings across projects. All switches start disabled. **Auto** chooses the highest score above 0.55, with sustain as fallback. Configure sustain for patches that latch switches. Switches target the note's channel with up to 12 ms lead time; a note at project zero has no pre-roll. Confirm the library accepts this timing and channel layout.
- Renders create a new MIDI take in one undo step. Frame reports and source items retain the original performance. Cached controls reflect the settings used when the report was generated.

Run `texlua VE_composition_selftest.lua` for cache loading, vibrato rate under tempo changes, channel allocation, transposition, and the mocked graphical render path.

### Expression curves

Select a note in the Composer, open **Curves**, and switch between CC1, CC11 and CC7. The graph shows the recorded controller values when available. Choose **Shape → Swell**, **Accent**, or **Fade out**, or click an empty horizontal position to insert a point. Drag a point to adjust its time and value. Endpoints stay at the start and end of the note. The bright curve is the edited output and the muted trace is the original. **Restore** removes just this note's override for the selected lane. Render a new take to hear edits.

CC1 behavior depends on the instrument mapping. CC11 controls expression and CC7 controls channel volume when the patch supports them. A simple listening test is to select a long note, apply **CC11 → Swell**, and solo the newly rendered performance. If the MIDI editor shows the ramp but the patch sounds steady, verify the patch's controller assignment. CC7 is MIDI channel volume, independent from REAPER's audio track fader. Articulation choices drive mapped keyswitches; they do not automatically apply these shapes.

**Global curves** apply one input-to-output MIDI response across the loaded phrase. Choose note velocity, CC1, CC11 or CC7. The horizontal axis is the incoming value and the vertical axis is the rendered value. For example, place a velocity point at input 64 and output 90 to lift medium-strength attacks. Hover to read the input and output. **Identity** restores the original response. Velocity uses 1–127 and controllers use 0–127.

Per-note time curves feed the global controller response. A lane with no source data or note override emits no new stream. The project remembers each report's global mappings and individual point positions. Earlier five-point edits load at their original time positions (0%, 25%, 50%, 75%, 100% of the note).
