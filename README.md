<p align="center"><img src="Assets/Passage.png" width="96" alt="Passage"></p>

# Passage

Read EPUBs, PDFs and articles with character voices, line highlighting and automatic page turns. Narration runs offline on Apple Silicon Macs with macOS 14 or later.

**Built with Fish Audio** for optional Drama 3 support. Model downloads and generated speech have [separate terms](THIRD_PARTY.md#optional-downloads).

## License

Passage’s original code, documentation, artwork, examples and test fixtures are licensed under the [Apache License, Version 2.0](LICENSE). Third-party materials retain their own licenses. See [third-party notices and model terms](THIRD_PARTY.md).

## Get started

[Get the latest Apple Silicon installer](https://github.com/amogiska/Passage/releases/latest) or [build from source](docs/Guide.md#build-and-verify).

**The 0.2.2 installer is ad hoc signed and has not been notarized by Apple.** macOS may block it. Review [Apple’s guidance](https://support.apple.com/en-us/102445) and keep Gatekeeper enabled.

1. Unzip the installer and open **Install Passage**. If you’re upgrading, quit Passage and move the previous `~/Applications/Passage.app` aside first. Keep your Application Support folder so your models and saved casts remain available.
2. Choose **Qwen3-TTS** (3.1 GB, requires native Python 3.12) or **Kokoro** (166 MB, no Python). One model is enough.
3. Review the downloads, install and open Passage. Press **⌘O** to open a book and **⌘R** to listen.

Change models in **Settings → Speech** or assign character voices in **Settings → Voices**.

[Reader guide](docs/Guide.md) · [Contributing](CONTRIBUTING.md)
