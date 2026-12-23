# Notulis

Notulis is a macOS command-line tool that records online meetings and writes Indonesian transcripts with timestamps and speaker labels. Everything runs on your Mac: no cloud, no API keys, no audio or text leaving the machine.

> **Ringkasan.** Notulis merekam meeting online (Zoom, Google Meet, Teams) langsung dari audio Mac dan mengubahnya menjadi transkrip bahasa Indonesia lengkap dengan waktu dan nama pembicara. Semua proses berjalan di Mac, tanpa cloud. Bagian yang meragukan diberi tanda `(?)`, dan ucapan yang tidak tertranskrip tetap ditandai. Versi ini baru diuji dengan data publik dan meeting simulasi, belum dengan meeting sungguhan.

```
[00:00:09 – 00:00:14 | 5 dtk] Budi: Perkenalkan saya Budi project (?) manager disini (?)
[00:00:26 – 00:00:29 | 3 dtk] Pembicara 3: Aku berharap bisa tinggal lebih lama.
[00:00:52 – 00:00:54 | 2 dtk] Pembicara 6: [bicara bersamaan, tidak tertranskrip] (?)
```

*Output from a simulated meeting.*

## The problem

Important meetings contain details you can't afford to forget, and automatic transcripts fail in two ways that are easy to miss: speech disappears without a trace, or wrong text reads as if it were right. Notulis is built around those two failures. When it isn't sure, it keeps the text and marks it with `(?)`. When it hears speech but gets no words, it says so in the transcript.

It also handles meetings played through the laptop speaker, where the microphone hears the other participants too and a naive recorder transcribes them twice.

## How it works

1. **Record.** A Core Audio process tap captures system audio, and an aggregate device combines it with the microphone so both tracks share one clock. The recording is lossless and stays readable if the program is killed.
2. **Remove echo.** By default, [LocalVQE](https://github.com/localai-org/LocalVQE) removes the speaker sound from the microphone track. With `--earphone` this step is skipped.
3. **Transcribe.** Whisper large-v3 runs through [WhisperKit](https://github.com/argmaxinc/argmax-oss-swift), separately for each track. Speech that Whisper skipped is transcribed a second time.
4. **Label speakers.** SpeakerKit finds the speakers in each track. A speaker gets a name only after a clear introduction such as "nama saya Budi".
5. **Clean up conservatively.** A microphone word counts as leftover echo only if its text and time match the system track *and* echo removal nearly silenced it. Invented text is dropped only where nobody is speaking *and* the audio is silent.

## Requirements

- A Mac with Apple silicon. Developed and tested only on a MacBook Air M4 with 16 GB of memory and macOS 27.
- Xcode or the Command Line Tools, with Swift 6.
- About 3.2 GB of disk space for models, plus about 0.7 GB per recorded hour.

## Install

```sh
git clone https://github.com/dimaswirabakti/notulis.git
cd notulis
./scripts/pasang.sh
```

The script builds Notulis, installs it to `~/.local/bin`, builds LocalVQE, and downloads the models once.

On first use, macOS asks for two permissions for your terminal app, in **System Settings > Privacy & Security**:

- **Microphone**
- **Screen & System Audio Recording**, under **System Audio Recording Only**

Notulis refuses to start if system audio isn't actually being captured.

## Use

```sh
notulis start              # sound plays through the speaker (default)
notulis start --earphone   # sound plays only in your earphones
```

Press Ctrl+C to stop. Processing starts right away. If you might take your earphones off during the meeting, use the default mode.

If you know how many other people are in the meeting, not counting yourself, add `--peserta`. Otherwise, Notulis guesses, and one person can end up with several labels:

```sh
notulis start --earphone --peserta 1   # a call with one other person
```

Press `+` in the Terminal window when someone new joins, or `-` to undo a wrong press. Don't subtract people who leave, and don't add people who rejoin. If you forgot, correct the number afterwards with `notulis process <folder> --peserta 2`. If the number is too low, different people share a label. If it's too high, one person can be split.

```sh
notulis process ~/Meetings/2026-12-23_14-00              # process again
notulis process ~/Meetings/2026-12-23_14-00 --earphone   # with another mode
```

Each meeting gets a folder in `~/Meetings`:

| File | Contents |
|---|---|
| `transkrip.md` | Transcript without speaker labels |
| `transkrip-pembicara.md` | Transcript with speaker labels |
| `audio.m4a` | Compressed audio: system audio on the left, microphone on the right |
| `rekaman.caf` | Lossless recording |
| `rekaman.json` | Mode, number of participants, start time, gaps, and events |
| `kesehatan.txt` | Recording health report |

Notulis never deletes `rekaman.caf`. It prints the location and size so that you can delete it after checking the transcript.

While recording, Notulis shows the level of both tracks. It warns you when a track goes silent and reconnects when the audio device changes. At the end it reports the duration, gaps, silent parts, and time drift, and saves the report as `kesehatan.txt`.

### Before you record

- **Tell the participants that you're recording, and get their consent.** The law differs by place.
- **The microphone keeps recording while you're muted in the meeting app.** Conversations in your room end up in the transcript.

## Test results

**Notulis hasn't been used in a real meeting yet.** These numbers come from public datasets and simulated meetings.

### Single speakers, clean audio

On 100 sentences (1,840 words) from the FLEURS Indonesian test set, the word error rate is **6.8%**: 103 wrong words, 5 missing, and 17 extra. Sentences with digits in the reference were left out. The `(?)` mark catches 60 of the 120 wrong or extra words, and also lands on 56 of the 1,732 correct ones.

### Simulated meetings

The simulator mixes Common Voice clips with synthetic voices into two tracks. It adds echo using the speaker-to-microphone response measured on the test Mac, clock drift, a long silence, and self-introductions. About 30% of turns overlap, which is deliberately harsh.

| Meeting | WER, system audio | WER, microphone | Utterances mostly lost | Of those, unmarked | Words on the wrong speaker |
|---|---|---|---|---|---|
| Speaker, 6 min | 22.8% | 15.5% | 8 | 1 | 13% |
| Speaker, loud echo, 6 min | 11.2% | 15.8% | 2 | 0 | 13% |
| Earphone, 6 min | 19.6% | 9.0% | 6 | 0 | 16% |
| Speaker, 60 min | 15.7% | 15.7% | 47 | 13 | 13% |

The 60-minute meeting is the fairest test, because nothing was tuned on it. It has 898 utterances and 6,446 words, although some clips repeat. In it, 6 participant words were duplicated through the echo, and the cleanup rules dropped no correct words. Processing took 25 minutes 30 seconds, while other tests were running, with a peak memory use of 2.1 GB.

Across the three short meetings, 1 participant word was duplicated. "Mostly lost" means that more than half of the words are missing. The two loudspeaker meetings also informed the final cleanup rules, so they aren't fully independent; the thresholds came from other simulations.

WER is the word error rate: wrong, missing, and extra words as a share of the reference. It counts `20` instead of `dua puluh` as an error. Most errors in the system track come from two participants speaking at once.

### Tested on real hardware

- Recording system audio for 10 minutes without opening the microphone: 599.74 seconds captured in 599.84 seconds, no gaps, and the file survived `kill -9`.
- Recording both tracks for 48 seconds with an earlier prototype: no dropped frames, and a constant 42.4 ms offset between the tracks.

### Not tested

- The finished recorder with the microphone open. Only the prototype, whose audio code it's based on, recorded a real microphone.
- Real meetings in Zoom, Google Meet, or Microsoft Teams.
- Switching devices during a real recording. The reconnect logic is tested only with a simulated device.
- Recording longer than 10 minutes on real hardware.
- Echo removal with real people speaking in a real room.
- Any Mac other than the one above.

## Limits

- Don't treat the transcript as a verbatim record. Check important parts against the audio, including parts without `(?)`.
- When two remote participants speak at once, usually only one is transcribed. Most losses are marked, but not all: in the 60-minute simulation, about 1 in 4 badly damaged utterances had no mark.
- One person can get more than one speaker label, and two people can share one. A speaker who introduces themselves can stay numbered if the name wasn't heard clearly.
- "Terima kasih" is always marked `(?)`, because Whisper tends to invent it.
- The language is fixed to Indonesian. English terms inside Indonesian sentences usually work, but names and jargon are often misspelled.

## Development

```sh
swift build -c release
./scripts/tes.sh          # unit tests
```

Without Xcode, plain `swift test` can't find the Swift Testing macros. `scripts/tes.sh` passes the plugin path from the Command Line Tools.

The simulation and scoring scripts are in [`uji/`](uji). The project documents are in Indonesian: [design](docs/superpowers/specs/2026-12-23-notulis-design.md), [progress and decisions](docs/PROGRESS.md), and [changelog](CHANGELOG.md).

## License and credits

Notulis is released under the [MIT License](LICENSE). It doesn't include any models; the install script downloads them.

| Component | License |
|---|---|
| [Argmax Open-Source SDK](https://github.com/argmaxinc/argmax-oss-swift) (WhisperKit, SpeakerKit) | MIT |
| [Whisper large-v3 for Core ML](https://huggingface.co/argmaxinc/whisperkit-coreml) | MIT |
| [SpeakerKit models](https://huggingface.co/argmaxinc/speakerkit-coreml) by Argmax, derived from [pyannote speaker-diarization-community-1](https://huggingface.co/pyannote/speaker-diarization-community-1) by pyannote | [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) |
| [LocalVQE](https://github.com/localai-org/LocalVQE) | Apache 2.0 |
| [Swift Argument Parser](https://github.com/apple/swift-argument-parser) | Apache 2.0 |

Test data, not included in this repository: [FLEURS](https://huggingface.co/datasets/google/fleurs) (CC BY 4.0) and Common Voice 17 (CC0).
