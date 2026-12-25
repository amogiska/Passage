# Third-party material

This repository includes dependency notices. It contains no model weights, voice packs, Python environment or FluidAudio implementation. Each upstream project retains its own terms. The guide describes setup and the connections it makes.

## What this source tree includes

The files under `THIRD_PARTY/FluidAudio/` are unmodified upstream license and attribution texts. Retain their contents and attribution. They apply to the components named in each file. The [Passage license](LICENSE) does not replace those terms.

The worker scripts call separately installed libraries. The JSON manifests list paths, revisions, sizes and hashes. The Python lockfile lists dependencies and hashes. These files do not embed the items they describe. Regenerating the PDF fixtures separately requires ReportLab, Pillow and a system font. The fixtures contain no font programs.

Before sharing a compiled app, runtime, weights, voice assets or outputs, review the terms for what you actually include. In particular, a build links FluidAudio and copies its notices. A user who downloads models must review their separate agreements.

## Native dependencies

Use the reviewed FluidAudio revision `e2097ea7cca9e1457c927d16e3aea97053f0e3b0` via `FLUID_AUDIO_SOURCE`. The Kokoro helper links FluidAudio statically. [FluidAudio notices](THIRD_PARTY/FluidAudio/) reproduce the ten license and attribution files from the 0.2.1 reader bundle. Keep the applicable texts and notices with distributions. Review upstream changes before updating. The [Kokoro conversion notice](THIRD_PARTY/FluidAudio/ThirdPartyLicenses/KokoroANE-v3/NOTICE) describes specific adapted graphs. The notice collection covers components beyond this build, including LuxTts resources with separate terms. The Swift build excludes the LuxTts subtree.

The macOS SDK, frameworks, libarchive and libxml2 are supplied externally. Review separately before bundling any external library.

## Optional downloads

The installer retrieves selected assets separately. See [the guide](docs/Guide.md#choose-a-voice-engine), [Kokoro manifest](Packaging/kokoro.json), [Qwen manifest](Packaging/model.json), [optional manifest](Packaging/optional.json) and [Python lockfile](Packaging/requirements.lock). Verify the exact revision and upstream terms for each model, voice and conversion before redistribution.

- Kokoro uses FluidInference/kokoro-82m-coreml. Qwen uses mlx-community/Qwen3-TTS-12Hz-1.7B-CustomVoice-8bit. Check model and voice permissions separately from the software license.
- Built with Fish Audio. The Fish Audio Community License for Drama 3 imposes use, revenue, hosted-service, attribution and redistribution conditions. See the pinned [LICENSE](https://huggingface.co/mlx-community/fish-audio-drama-3-4bit/blob/2b0c8028998533972e77359cce56b8bf1c5d6d4a/LICENSE) and [NOTICE](https://huggingface.co/mlx-community/fish-audio-drama-3-4bit/blob/2b0c8028998533972e77359cce56b8bf1c5d6d4a/NOTICE).
- Breeze TTS 2 uses the BreezeBlue research and non-commercial agreement. Its restrictions also concern generated speech. See the pinned [LICENSE](https://huggingface.co/mlx-community/Breeze-TTS-2-mlx/blob/3c8829fb7fd335818f085cd2ef49b4100c0e46c8/LICENSE) and [NOTICE](https://huggingface.co/mlx-community/Breeze-TTS-2-mlx/blob/3c8829fb7fd335818f085cd2ef49b4100c0e46c8/NOTICE).
- The MLX Audio stack and other Python packages have individual licenses. A lockfile records dependency versions and hashes. It does not grant redistribution rights.

Obtain appropriate rights to input texts, voices and generated material before sharing them.
