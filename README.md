# MicCheck

MicCheck is a local macOS utility for learning which microphone works best in each place you record. Every sample is tagged with a freeform environment, analyzed with transparent audio-quality measurements, and kept in a library you can rank with your own ears.

The core loop is deliberately small:

1. Choose any microphone visible to macOS, including an iPhone connected through Continuity.
2. Type an environment such as `office` or `coffee shop — loud`.
3. Record a nine-second sample: two seconds of room tone followed by one fixed phrase.
4. Listen, adjust either your global or environment-specific personal ranking, and click **Use** to make that microphone the macOS default input.

MicCheck also lives in the Mac menu bar so the recorder is easy to reopen.

## State and scoring

- Recordings, editable environment tags, global rankings, and per-environment rankings persist across launches in SQLite.
- The last library scope and ranking mode persist in local preferences.
- A custom recording phrase can be saved from the Settings tab and persists across launches.
- `RecordingAnalyzer` extracts measurements from the waveform; `AudioQualityScorer` independently applies the documented weights and thresholds. This keeps signal processing separate from product scoring policy.

## Requirements

- macOS 14 or later
- Swift 6 / Xcode 16 or later

## Install

```sh
./script/build_and_run.sh --install
```

This builds a signed local release, installs it at `~/Applications/MicCheck.app`, and launches it.

## Development

```sh
./script/build_and_run.sh
```

Run tests with `swift test`. Recordings and SQLite metadata are stored under `~/Library/Application Support/MicCheck`; there is no account, cloud upload, or background recording.

## Roadmap

- Per-recording detail page: a sample's `AudioScoreBreakdown` (SNR, voice level, clipping, dropouts, detail sub-scores) is already computed and stored but only the aggregate score and summary are shown in the library. Add a view to inspect the full breakdown per recording. Not urgent.
