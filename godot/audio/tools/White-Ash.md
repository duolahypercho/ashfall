# White Ash sound

All new audio is baked ahead of time. Godot loads the signals in `audio/cues` and the existing instruments and combat sounds in `audio/bank`. No voice model or Python packages are required to play.

## Hearing the mix

The recordings and checks named here are not in the repository. Rebuilding below says how they were made.

Open the interactive soundtrack to play the score and drag health from full to 5%. For a recording, try the countdown, music build or one complete round. The round mix is also available as WAV and MP3. In the round, the first voice starts around 3.4 seconds. Watch Enma's health at 22 seconds and listen for the final push through the beam clash and knockout.

* In standard rounds, three drum hits and spoken numbers land 0.75 seconds apart. A taiko strike lands with “Fight!” and the knockout gong leads the spoken “K.O.” by about 160 ms. Training skips the count.
* Fourteen synchronized stereo tracks share a 96-second loop at 160 BPM. [The score](../score.gd) tracks the lower fraction of the two fighters’ health. After a gentle four-bar opening, declining health brings in accented percussion, doubled melody and the short repeating string figure. A close timer can raise the pressure independently. The opening changes slightly in the deciding round.
* The first crossing of 25% health in either corner triggers a heartbeat. A recovery lets the arrangement ease down over several beats. A second crossing in the same round keeps the music responsive without repeating the warning.
* The 3rd, 5th, 8th and 12th hits have different reward chords. Game effects, music, the announcer and the overall level have separate controls in Settings. Pausing suspends active and pending speech. A reset clears the previous round’s calls.

## Fight and knockout accents

The two extra effects came from OpenAI Sound. The edited game files are `audio/cues/taiko.wav` and `audio/cues/bronze.wav`. Leading silence was cut to less than 10 ms and the level, bass and fades were adjusted before import. The [event handlers](../reactions.gd) play the drum at 0.63 gain and gong at 0.26 on the effects bus. Their timing has no random variation, and the Announcer setting only changes the voice. The two WAV files are part of the project and can be reused directly.

## Rebuilding

From the Godot project, run the following with Python, NumPy, SciPy, SoundFile and FFmpeg including libvorbis on PATH. The original bake used NumPy 2.5.5, SciPy 1.18.1 and SoundFile 0.14.0. The two Node commands check the decoded files and build the local listening preview. The preview also needs FFmpeg with libmp3lame.

```sh
python3 audio/tools/crescendo.py
python3 audio/tools/announcer.py
node audio/tools/levels.mjs --table
node audio/tools/preview.mjs
```

[The percussion and strings](crescendo.py) are synthesized from oscillators, filtered noise and seeded room responses. [The announcer bake](announcer.py) uses the included [dry take](arena-dry.wav), which contains the six calls in sequence. It splits the calls, lowers the pitch, adjusts their lengths, applies equalization and adds stereo reflections. Reuse that file to keep the exact performance.

The dry take is an original synthetic voice generated locally with `mlx-community/Qwen3-TTS-12Hz-1.7B-VoiceDesign-4bit` via MLX Audio 0.6.13. The selected take used seed 85, English, temperature 0.72 and a 178-token limit. There was no speaker recording or voice clone. The script was “THREE! TWO! ONE! FIGHT!! K.O.! PERFECT!” The direction was a deep, slightly gravelly American baritone, a punchy martial arts countdown, distinct pauses between calls and a roar on “Fight!”

The listening preview renders all four arrangements from the same 14 instruments. It blends them in Web Audio using the first-round health curve with the round clock held at 99. The 24-second WAV and the videos are recordings of Godot’s live audio mix.

### Preparing combat sounds

From the Godot project, run the following after changing compressed short effects in the bank. The script uses FFmpeg to rebuild the 181-entry PCM resource. Music stays compressed. The loader can fall back to the original stream when no matching sample is available.

```sh
../godot-engine/Godot.app/Contents/MacOS/Godot --headless --audio-driver Dummy --path . --script audio/tools/predecode.gd
```

## Testing

```sh
export LAB_TIMEOUT=500
GODOT=audio/tools/godot-muted.sh python3 tools/lab.py "only=game,audio size=960x540" @audio/score_test.gd
GODOT=audio/tools/godot-muted.sh python3 tools/lab.py "only=game,audio size=640x360" @audio/test.gd
GODOT=audio/tools/godot-muted.sh python3 tools/lab.py "only=game,audio size=640x360" @audio/weapons_test.gd
GODOT=audio/tools/godot-muted.sh python3 tools/lab.py "size=640x360" @audio/scenes_test.gd
```

The tests use Godot's dummy output. The score test covers 30, 60 and 120 Hz, healing, the count, a paused KO, the perfect-win call, training and reuse of looping sound players. For a synchronized recording, use [the capture script](../../ui/white_ash/export.py) from the project with `python3 ui/white_ash/export.py showcase hud`.

Timing and true peaks were checked against the isolated cues in the rendered files. The frames show the countdown, low-health cinematic and knockout. The track enters the count at 3.41 seconds. The taiko and “Fight!” arrive together at 5.65 seconds. The 3-, 5- and 8-hit counters coincide with their individual rewards at 9.96, 10.35 and 11.10 seconds. The heartbeat enters at 22.63 seconds. The gong follows at 35.78 seconds and “K.O.” at 35.93. The MP4 has 2 dB of extra headroom before encoding to allow for the transient peaks introduced by AAC.

```sh
python3 audio/tools/check_round.py ../output/white-ash/Round.wav ../output/white-ash/Round.mp3 ../output/white-ash/fight.mp4
```
