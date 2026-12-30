<div align="center">
  <h1><img src="assets/lumivex-icon.png" alt="" width="64" align="middle"> Lumivex</h1>
  <h3>AI-assisted video editing for mobile and desktop</h3>
  <p>Edit footage, generate media, and build multilingual captions in one creative workspace.</p>
  <p><strong>Android · iOS · Windows · macOS</strong></p>
  <p>
    <a href="#actual-flutter-ui">Screenshots</a> ·
    <a href="#features-and-status">Features</a> ·
    <a href="#architecture">Architecture</a> ·
    <a href="#getting-started">Getting started</a>
  </p>
</div>

<img src="docs/screenshots/desktop-editor.jpg" width="100%" alt="Lumivex desktop timeline, preview and inspector in the signature indigo and gold theme">

> **Development preview · v0.1** — An original Flutter video editing foundation, not a production replacement for a professional NLE.

## Create, edit, caption

| Timeline editor | AI Studio | Caption workspace |
| :--- | :--- | :--- |
| Trim, split, reorder and export clips through FFmpeg. | Request image or video generation from configured providers. | Edit timed captions and request multilingual transcripts, including Hinglish and Gunglish. |

One responsive Flutter application shares the TraceBolt signature palette: deep indigo (`#1E1D3A`), purple panels (`#29274B`), lavender (`#BCB2FF`), and gold (`#FFD600`). The approved glass icon unifies the brand across every supported platform.

## Actual Flutter UI

### Windows / macOS workspace

| Captions | AI Studio |
| --- | --- |
| <img src="docs/screenshots/desktop-captions.jpg" alt="Desktop caption editing"> | <img src="docs/screenshots/desktop-ai.jpg" alt="Desktop AI Studio"> |

### Mobile workspace (Android / iOS)

<p align="center">
<img src="docs/screenshots/mobile-editor.jpg" width="260" alt="Mobile editor">
<img src="docs/screenshots/mobile-captions.jpg" width="260" alt="Mobile captions">
<img src="docs/screenshots/mobile-ai.jpg" width="260" alt="Mobile AI Studio">
</p>

Screenshots were captured from actual Flutter widget rendering at desktop and mobile viewports; they are not design mockups or evidence of native release builds.

## Features and status

| Feature | Implementation |
| --- | --- |
| Shared design system | Responsive Flutter UI, four native runner folders |
| Timeline | Sequential video/image clips, select, seek, trim, split, reorder, delete, undo/redo, volume |
| Preview | Sample still and server-generated frame scrubbing; transport moves the playhead, not real-time audiovisual playback |
| Captions | Editable timed text; Studio, Bold and Minimal templates; burned-in on export |
| AI transcription | OpenAI audio transcription integration with language detection, language hints, explicit Hinglish and Gunglish (Gujarati-English) prompts. Five-second chunks with editable timings, not word alignment or a universal language guarantee |
| AI image | OpenAI image generation integration, adds result to timeline |
| AI video | Configurable Gemini video generation adapter, adds silent result to timeline; requires compatible model/access |
| Export | FFmpeg normalization, concat, audio volume, caption burn-in, aspect ratio presets, H.264/AAC MP4; server requires FFmpeg/FFprobe |
| Delivery | CI configured for Flutter tests, backend tests, and native platform builds; hosted builds not verified yet |

**Not yet implemented:** real-time synchronized playback, overlapping video/audio tracks, waveform editing, transitions, keyframes, LUT/color grading, effects, proxies, GPU acceleration, project persistence, production multiuser storage and job queue. These are roadmap items, not claims of feature parity with commercial editors.

## Architecture

```
lib/
  domain/editor.dart       Immutable assets, clips, captions and editing state
  services/studio_api.dart HTTP API client
  ui/studio.dart           Adaptive editor workspace
  ui/studio_theme.dart     Shared TraceBolt signature palette
  main.dart               Application entry point
backend/
  app.py                  FastAPI, media validation, FFmpeg, AI integrations
  tests/                  Validation/auth and conditional real-media rendering test
android/ ios/             Native mobile runners
windows/ macos/           Native desktop runners
docs/screenshots/         Actual Flutter UI captures
```

## Getting started

Requires Flutter 3.47.8 / Dart 3.13.7, Python 3.13, FFmpeg with libx264, AAC and libass subtitles, and suitable platform SDKs. Install Noto fonts for multilingual subtitle rendering. Clone the repository, then run the Python service in one terminal and Flutter in another.

```bash
git clone https://github.com/Shaukatali72/lumivex.git
cd lumivex
```

```bash
python -m venv .venv
# Activate the environment for your OS.
python -m pip install -r backend/requirements.txt
python -m uvicorn backend.app:app --host 127.0.0.1 --port 8765
```

```bash
flutter pub get
flutter run -d macos
# On Windows: flutter run -d windows
# Android emulator: use --dart-define=LUMIVEX_API_URL=http://10.0.2.2:8765
# iOS / physical devices: use a reachable backend URL, preferably HTTPS.
```

For Android emulator HTTP development use a debug-only network security configuration; release builds should use HTTPS. Native platform compilation needs Xcode on macOS and Visual Studio C++ desktop tools on Windows. iOS signing and app distribution are separate steps.

You can also build the backend container using `docker build -t lumivex-backend .` and run it locally with `docker run --rm -p 127.0.0.1:8765:8765 -v lumivex-data:/data lumivex-backend`.

### AI provider configuration

Set secrets **only on the backend** (not in Flutter, screenshots, source or Git history):

| Environment variable | Purpose |
| --- | --- |
| `OPENAI_API_KEY` | Image and transcription access |
| `GEMINI_API_KEY` | Optional video generation access |
| `LUMIVEX_TRANSCRIBE_MODEL` | Default gpt-transcribe |
| `LUMIVEX_IMAGE_MODEL` | Default gpt-image-1 |
| `LUMIVEX_VIDEO_MODEL` | Default gemini-omni-1.2-flash; confirm currently supported model and provider response |
| `LUMIVEX_API_TOKEN` | Optional shared token for trusted development use |
| `LUMIVEX_DATA` | Backend media storage directory |

The Android, iOS and macOS package identifier is `com.shaukatali.lumivex`. Use the new `LUMIVEX_*` variables for backend and Flutter development settings.

Both provider routes require account/model access and may incur usage charges. No provider keys are bundled, and live API calls have not been exercised. Audio is sent to OpenAI only upon transcription; prompts are sent to the selected generation provider only when requested. Use only content you have permission to process. Language quality depends on available models and audio conditions; review captions before exporting.

### Editing workflow

1. Open Lumivex and explore the sample layout.
2. Select New project, then Import media to add your own assets.
3. Select a clip and trim, split or reorder. Set volume and aspect ratio.
4. Open Captions, add/edit captions or request a transcript. Choose style in Inspector (Edit on mobile).
5. Export MP4, or add AI-generated media using AI Studio.

The sample is visual-only, not an exportable video; real imported footage or stills can be rendered through the backend. The backend is deliberately restricted to trusted development use (100 MB per asset, 180-second timeline, 30 clips); use TLS, user authentication, quotas, per-user authorization and storage cleanup before exposing it to the public. Do not expose unauthenticated endpoints.

## Verification

```bash
flutter analyze
flutter test
python -m pytest backend/tests
# Optional actual UI capture:
CAPTURE_SCREENSHOTS=1 flutter test test/screenshots_test.dart
```

The media-render smoke test requires FFmpeg and FFprobe and skips if unavailable. Local verification of the Flutter UI and domain state is separate from native Windows/macOS/mobile build and external API verification.
