# VocalExpression
Vocal Expression MIDI Tool for REAPER DAW

## Acoustic articulation analysis

Keep the Lua files together and run `VE_Analyze_and_Render.lua` on the original vocal and its aligned Melodyne MIDI item. The **Articulation sensitivity** slider adjusts how easily a spectral change within sounding audio triggers a new attack. The midpoint is the default. Inspect the reports even if you decline MIDI rendering. In `VE_Expression_Inspector.lua`, select **Show acoustics** and click a frame to inspect its measurements and the associated note's scores. Older reports open in the expression view.

Each 10 ms hop uses a centered 1,024-sample Hann window at 24 kHz. CSVs retain positive magnitude flux, magnitude-weighted centroid in Hz, and window-normalized mean-square energy below 500 Hz, from 500 to 3,000 Hz, and from 3,000 Hz to Nyquist. DC is excluded. HNR in dB estimates periodicity from normalized correlation one raw YIN period apart and is blank when pitch confidence is insufficient. Breath, room noise and tracking errors can all affect this estimate.

Frame events come from the audio across the phrase, including gaps between MIDI notes. An offset is the first observed drop below the closing gate. A note can therefore have an empty acoustic boundary, for example at a continuous legato transition or a cropped recording edge. Frame times are window centers. Consonant evidence combines high-band energy, brightness and weak periodicity. Short closures and spectral attacks can indicate rearticulation.

Note scores range from 0 to 1 and can coexist. Legato uses boundary voicing and timing, staccato uses an observed release and ensuing gap, marcato uses onset and attack strength, and portamento uses gradual directional pitch movement across the transition. These scores are exploratory evidence, not calibrated probabilities. The MIDI writer continues to use the existing bend, controller, velocity and release settings.

Janer and Maestre studied phonetic cues at sung note transitions and found that mappings can depend on the performer and instrument. Vocal Expression exposes acoustic evidence for later interpretation. [Phonetic-Based Mappings in Voice-Driven Sound Synthesis](https://mtg.upf.edu/files/publications/e5dbb0-SIGMAP07_jjaner_emaestre.pdf)

Run `texlua VE_selftest.lua`, `texlua VE_settings_selftest.lua` and `texlua VE_acoustics_selftest.lua` from the repository root for the DSP, settings and acoustic regression suites.
