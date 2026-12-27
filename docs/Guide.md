# Passage guide

[Quick installation](../README.md) · [PDF narration diagram](Passage-PDF-flow.svg)

## Install Passage

Follow the [installation steps](../README.md#get-started). Passage selects Qwen by default. You can choose Kokoro alone for a smaller setup without Python.

Setup shows what’s missing before downloading. Models come from Hugging Face. Qwen, Breeze and Fish share an MLX Audio environment. Fresh setup requires native Python 3.12 and downloads packages from PyPI. Sizes below exclude these packages.

Setup verifies the files, tests each selected model with muted playback and installs Passage in `~/Applications`. Run the same installer again to add models. Unchecking a model leaves its files in place. If a different build is installed, quit and move that app aside first.

## Choose a voice engine

**Settings → Speech** lists model sizes and links. Each link opens a model page in your browser only when clicked. Review the terms before acquiring or using a model. Use the installer for managed downloads. To reuse checkpoints stored outside Passage, follow the folder instructions below.

| Speech engine | Approximate files | Why choose it |
| --- | ---: | --- |
| Kokoro v1.0 | 166 MB | Lightweight option. Uses local pace, pitch, level and pause adjustments. |
| [Qwen3-TTS CustomVoice](https://huggingface.co/mlx-community/Qwen3-TTS-12Hz-1.7B-CustomVoice-8bit) | 3.1 GB | Preset speakers and delivery instructions, tested with 1.7B 8-bit. |
| [Breeze TTS 2](https://huggingface.co/mlx-community/Breeze-TTS-2-mlx) | 7.6 GB | Described voices and style instructions, BF16. [Research and noncommercial terms](https://huggingface.co/mlx-community/Breeze-TTS-2-mlx/blob/3c8829fb7fd335818f085cd2ef49b4100c0e46c8/LICENSE) apply to the model and generated speech. |
| [Fish Audio Drama 3](https://huggingface.co/mlx-community/fish-audio-drama-3-4bit) | 23.8 GB | Inline acting cues, 4-bit. Built with Fish Audio. Review its [Community License](https://huggingface.co/mlx-community/fish-audio-drama-3-4bit/blob/2b0c8028998533972e77359cce56b8bf1c5d6d4a/LICENSE) and usage restrictions. |

To reuse existing files, open **Settings → Speech**. For Qwen, Fish or Breeze, use **Locate folder** to select a trusted Python environment with `bin/python` and MLX Audio. It will process book text locally. We tested Python 3.12 with mlx-audio 0.6.13. Choose **Locate model** for the folder with `config.json`, then **Use**. Passage remembers your choice. If files are missing, it prefers Qwen among available models.

The installer contains no model weights. Fish needs substantial free memory. Tests ran on a 48 GB M4 Max. Review each license before distribution or commercial use.

## Read a book or article

- **Open** (⌘O) accepts DRM-free EPUBs, PDFs, Safari webarchives, UTF-8 text and HTML. For Apple Books, use the original file.
- PDF scans use local English OCR when a page has no readable letters. Columns and tables can read out of order. Locked or copy-restricted PDFs are unsupported.
- For websites, copy the article and choose **Paste Article** or paste plain text with ⌘V. Passage never visits a URL or runs webpage scripts. Use saved files to avoid clipboard sharing.
- Click a line or search for a phrase. Return finds the next match. The arrow keys turn pages. Navigation stops playback.
- Widen the window for facing pages. Page numbers follow the reader layout and can change when you resize. The yellow highlight tracks the spoken line.

## Follow an audiobook

Open the matching edition. Play your audiobook through speakers near the Mac and choose **Follow audio** (⌘L). Allow microphone and speech recognition access if you want to use this mode. Nearby speech can also be picked up. Headphones alone usually won’t work.

Give Passage a few distinctive words. If it loses track, select the right passage and restart. Pause the external player and Passage separately. [Audible](https://help.audible.com/s/article/title-won-t-play-has-poor-audio-quality?language=en_US) may need internet. Passage doesn’t control Audible or highlight inside [Apple Books](https://support.apple.com/en-asia/guide/books/ibks3975f128/mac).

## Read aloud

Press **Play** (⌘R). Space stops playback. Restarting can repeat part of the current sentence. Passage remembers the cast, but not the reading position across launches.

The **Speed** control runs from 1× to 2× in 0.1× steps. Click the speed to reset. Playback starts after a short buffer fills. Qwen aims to prepare up to 90 seconds ahead. Busy Macs, new voices or faster playback can still cause waits. Highlight timing is approximate.

Passage uses pronouns, titles and some common names to suggest masculine or feminine voices. It can miss or misread clues. On macOS 26 or later, an available on-device language model helps with attribution and delivery. Unclear dialogue may use the narrator. The eight character voices can be reused with variations in larger casts. Use **Settings → Voices** to change a voice for this book or restore **Automatic**. Changing models preserves assignments but changes how voices sound.

## Privacy and storage

Passage blocks network access at startup and fails closed if it cannot apply the restriction. Workers inherit it and communicate over pipes. Only the installer requests missing files from Hugging Face and, for MLX engines, packages from PyPI with your approval. No API keys, analytics or local servers are required.

- `~/Library/Application Support/Passage/Kokoro-1.0` holds Kokoro voices. The shared environment lives in `Runtime/venv`. Managed Qwen, Fish and Breeze checkpoints live in `Runtime/model`, `Drama3` and `Breeze2` respectively.
- `~/Library/Application Support/Passage/Casts` stores hashed source and speaker identifiers, slots, variants, overrides and inferred turns. Hashes can be matched against guesses. Renaming identical content can preserve a cast. Edits and different editions can start a new cast.
- Model paths and selected engine are app preferences. Uninstalling the app leaves support files and separately managed checkpoints in place.

## Build and verify

Use an Apple Silicon Swift toolchain with macOS 26 SDK or newer and the system libarchive and libxml2 headers. Point `FLUID_AUDIO_SOURCE` at an existing reviewed FluidAudio checkout at commit `e2097ea7cca9e1457c927d16e3aea97053f0e3b0`. The build checks the revision and fetches nothing.

```sh
bash build.sh                 # build/Passage.app
bash Packaging/installer.sh   # build/Install Passage.app
bash Packaging/package.sh --local  # unnotarized test ZIP under build/local
bash integration.sh           # Qwen integration
bash integration.sh --kokoro  # lightweight alternative
bash integration.sh --all     # all four installed engines, fails on missing assets
bash Checks/selected-installer.sh  # one engine per temporary home, set the five paths below first
bash Checks/transcribe.sh --all --long   # optional local ASR on generated test fixtures
```

The suite defaults to installed paths. For alternate test folders set absolute paths in `PASSAGE_KOKORO` (base directory), `PASSAGE_VENV` (environment), `PASSAGE_QWEN`, `PASSAGE_BREEZE`, and `PASSAGE_FISH` (individual model directories). Environment overrides have priority over saved paths. Use a normal launch without overrides to change folders.

After building, `bash Checks/installer.sh "/absolute/path/to/Kokoro-1.0"` exercises consent, cancellation, offline installation into a disposable home, real muted playback, reuse and refusal to overwrite altered files. Only use the separate network-test mode with permission. Integration uses invented fixtures for import, OCR, following, model selection, playback, casts, reopening, spread changes and speed. It writes synthetic WAVs and logs under build. Language model and ASR checks require already available local assets and report skips. The tests do not exercise live microphones, real Audible playback or every voice in every model.

For an optional long-book regression, run `bash test.sh --speech-backend qwen --long-book "/path/to/book.pdf" "Name"` after building tests. Use a book of at least 50,000 words with an English name followed by speech tags in the first and last fifths. This checks selected turns and saved assignments, without rendering an entire book or saving its audio. It assumes a narrator tag within three clips of the final quote.

## Preparing a notarized Mac release

Use a clean checkout and an up-to-date macOS build host with Xcode or the matching command line tools. Local builds use ad hoc signatures. Never ship a local test ZIP.

1. In Xcode, use a **Developer ID Application** signing identity. Get its fingerprint from `security find-identity -v -p codesigning` and export it as `PASSAGE_SIGN_ID`.
2. Store notarization credentials interactively with `xcrun notarytool store-credentials Passage` and export `PASSAGE_NOTARY_PROFILE=Passage`. Keep credentials in Keychain.
3. Run `bash Packaging/package.sh --release`. This sends the reader and installer to Apple's notary service separately. The script signs the helper first, staples the reader before signing its enclosing installer, and checks both apps again after extracting the final ZIP. Only verified release artifacts go to `dist/`. The script does not publish them.
4. Test the final ZIP through a browser download on a clean Mac. Open it from Finder with Gatekeeper enabled. Test the installer and the installed reader independently. With network use approved, run `bash Checks/installer.sh --approved-network-test "/absolute/path/to/Install Passage.app"` to fetch Kokoro in a disposable home. Also test the default MLX setup without a preexisting environment. Tests using cached files alone cannot verify downloads.

For a fresh single-engine test, run `bash Checks/selected-installer.sh "/absolute/path/to/Install Passage.app" --approved-network-test qwen`. This downloads the full checkpoint and Python packages into a temporary home and deletes them after the test. Substitute another engine ID only after checking its size and accepting the applicable terms. Omit the flag and engine ID for the offline four-engine test.

## Adding an engine

Implement `SpeechBackend` or define another `MLXBackend` and register it in `VoiceRuntime.swift`. Supply nine slot labels in cast order and a local worker. Package the worker in `build.sh`. One JSON line from `Protocol.swift` goes in per utterance. Return a complete base64 WAV, ordered word starts in seconds and the assigned label. Keep model-specific prompts and synthetic voice references in the worker. Extend director guidance, the installer catalog and pinned manifests, and the integration matrix. Streaming output and arbitrary cast sizes require additional work.
