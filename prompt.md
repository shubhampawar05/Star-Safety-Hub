Set up a global, reusable video-creation workflow on this machine using:
- HyperFrames (HeyGen's open-source HTML-to-video framework) as the Claude Code plugin + CLI for video, animation, music/SFX placement and rendering
- Kokoro (local, open-weight TTS) for voiceover
- A local sound-effects library
- A high-fidelity screenshot capture tool for product/demo videos built from screenshots

Everything must work from ANY directory, in any new terminal or Claude Code session, not just inside one project.

## Ground rules
- First, detect my OS, shell, CPU/GPU, display scaling, and what's already installed (node, npm, ffmpeg, ffprobe, python3, uv/pip, git, espeak-ng, claude, playwright/chromium, imagemagick). Show me a short plan before installing anything.
- Ask before any sudo/admin command, before modifying shell profiles, and before downloading anything over ~500 MB.
- Be idempotent: re-running this setup must not duplicate PATH entries, profile lines, or files. Back up any existing file before editing it (e.g. ~/.zshrc → ~/.zshrc.bak-<date>).
- Before running HyperFrames commands, read the current README and docs at https://github.com/heygen-com/hyperframes and https://hyperframes.heygen.com, because commands change between versions. If anything below conflicts with the current docs, follow the docs and tell me.
- Use the OS package manager where possible (brew on macOS, apt on Debian/Ubuntu, winget on Windows).

## 1. Prerequisites
- Node.js 22+ and FFmpeg (required by HyperFrames).
- Python 3.10–3.12 and espeak-ng (needed only if a standalone Kokoro install turns out to be necessary, see step 3).
- ImageMagick (or equivalent) for inspecting screenshot dimensions and quality.
- Playwright with Chromium for screenshot capture. If HyperFrames already bundles a headless Chromium, reuse it instead of downloading a second browser.

## 2. HyperFrames, globally
- Install the Claude Code plugin at USER scope so it's available in every project:
    claude plugin marketplace add heygen-com/hyperframes
    claude plugin install hyperframes@hyperframes
  Confirm it's user-scoped, not project-scoped. Don't also install the same skills via `npx skills add` (avoid duplicates).
- Install the CLI globally so `hyperframes` works from anywhere (e.g. `npm i -g hyperframes`), then run `hyperframes --version` and `hyperframes doctor` and fix anything it flags.
- Check `hyperframes render --help` and record the options for resolution, fps, codec/quality (CRF or bitrate) and pixel format. The demo-video rules in step 5 depend on them.

## 3. Kokoro voiceover
- Check `hyperframes tts --help` (or the current equivalent). If it runs Kokoro locally, use it as the TTS engine and pre-download the model so first use is fast.
- If it doesn't, or it's missing features I need, install Kokoro in a dedicated venv at ~/.video-studio/tts (use uv if available) and cache the model there.
- Either way, create a global `vo` command:
    vo "text" | -f script.txt  [-v voice] [-s speed] [-o out.wav]
  Defaults: a natural English voice (e.g. af_heart), speed 1.0, 24 kHz WAV, output to ./voiceover/ in the current directory. Add `vo --list-voices`. For long scripts, split by paragraph, generate each, and join with short natural pauses.

## 4. Sound effects library
- Create ~/.video-studio/sfx/ with category folders: whoosh, swoosh, pop, click, ui, impact, riser, transition, notification, ambience.
- Seed it with a small starter set I'm legally allowed to use in commercial videos: either sounds you synthesize with ffmpeg (whooshes, pops, clicks, risers, soft impacts) or CC0-licensed packs only. Ask me before downloading any pack and record each sound's source and license in ~/.video-studio/sfx/LICENSES.md.
- Create ~/.video-studio/sfx/index.json (file, category, tags, duration) and a global `sfx` command: `sfx list`, `sfx search <tag>`, `sfx add <file> <category> [tags]` (copies the file in, normalizes it to -1 dBTP peak, updates the index).
- Also create ~/.video-studio/music/ for background tracks I add later, with the same LICENSES.md convention.

## 5. High-fidelity screenshots for demo videos
When a demo video is built from screenshots, screenshot quality sets the quality ceiling of the whole video. No encoder setting can recover detail a screenshot never had. Apply these rules every time.

### 5a. Fidelity rules (non-negotiable)
- Never upscale. At every moment of every animation (including zooms, pans and Ken Burns moves), each screenshot must be shown at ≤ 1 source pixel per output pixel. If a planned zoom would break this, recapture at a higher scale or capture the zoomed region as its own element screenshot. Do not stretch the original.
- Capture at a minimum of 2× the output resolution for anything that zooms or pans, and at least 1× for static full-frame shots. Defaults:
    - 16:9 → viewport 1920×1080 at deviceScaleFactor 2 → 3840×2160 PNG
    - 9:16 → mobile viewport (e.g. 430×932) at deviceScaleFactor 3 → ≥1290×2796 PNG
    - 1:1  → viewport 1080×1080 at deviceScaleFactor 2 → 2160×2160 PNG
    - Close-up callouts → element screenshot at deviceScaleFactor 3
- Use lossless PNG in sRGB. Never convert screenshots to JPEG or lossy WebP at any step, and never downscale them before composition (let the renderer do the single final resample).
- Clean UI before capture: wait for network idle, `document.fonts.ready` and all images loaded; disable CSS animations/transitions and caret blink; hide scrollbars and the OS cursor; dismiss cookie/consent banners and popups; browser zoom at 100%; fixed locale, timezone, theme (light/dark) and window size across all shots so transitions line up.
- Use realistic demo data with no real personal info, emails, tokens or API keys visible. Ask me if a page shows anything that looks sensitive.
- Add cursors, click ripples, highlights, arrows and blur/redaction boxes as vector overlays (SVG/CSS) in HyperFrames, not baked into the screenshots, so they stay sharp at any scale.

### 5b. Global `shot` command (in ~/.video-studio/bin)
- `shot <url> [-o file.png] [--aspect 16:9|9:16|1:1] [--scale 2] [--full-page] [--selector "<css>"] [--dark] [--wait <ms>] [--hide "<css>,..."]`
  Applies all the clean-UI rules above by default. Defaults come from the aspect table in 5a. Output goes to ./screenshots/ in the current directory.
- `shot --batch shots.json`: captures a list of {url, name, selector?, actions?} in one browser session (so sign-in and state persist). `actions` supports simple click/type/scroll steps for multi-step flows.
- `shot --login <url>`: opens a headed browser so I can sign in once, then saves the session state to ~/.video-studio/capture/state/<domain>.json for later headless captures. Never store my passwords.
- `shot check [dir|files]`: reports each image's pixel size, format, effective DPR, and whether it meets the 2× / 1× rule for the target aspect. It flags JPEG/lossy sources, visible compression artifacts, and anything that would need upscaling. Exits non-zero on failures.

### 5c. Screenshots I supply myself
- Run `shot check` on them first. If any are too small, lossy, or blurry, don't silently upscale or "enhance" them. Tell me which ones fail and how to recapture them sharply for my OS (e.g. macOS Retina captures are already 2×; on Windows use 150–200% display scaling; in Chrome DevTools use device pixel ratio 2–3 with "Capture full size screenshot"). Only use AI upscaling if I explicitly approve it for a specific image.

### 5d. Rendering demo videos
- Text-heavy UI: render at the target resolution with the highest-quality settings HyperFrames supports (per its docs). If it exposes CRF/bitrate, use H.264 high profile, CRF 14–18, preset slow, yuv420p, `+faststart`. Offer a 1440p or 4K master when UI text is small.
- Prefer 60 fps for scroll or pan-heavy shots to avoid judder; otherwise use the project fps. Keep pans and zooms slow and eased, and never apply motion blur or filters to UI text.

### 5e. Fidelity verification (after every demo render)
- Extract full-resolution PNG frames at 3–5 key moments (including the deepest zoom) with ffmpeg and compare them against the matching source crops. Report SSIM/PSNR if available, and confirm small UI text is legible.
- Report the final bitrate and resolution from ffprobe. Re-render with higher quality if text edges show ringing, banding or blur.

## 6. Make it usable from anywhere
- Put all helper commands in ~/.video-studio/bin and add that to PATH in my shell profile (or the user PATH on Windows).
- Add a global `newvideo <name> [--aspect 16:9|9:16|1:1] [--fps 30] [--demo]` command that scaffolds a HyperFrames project in the current directory (via `hyperframes init`), with voiceover/, sfx/, music/ and assets/ subfolders. `--demo` also adds screenshots/ and a shots.json template, and sets capture defaults to match the chosen aspect.
- Create a user-level Claude Code skill at ~/.claude/skills/make-video/SKILL.md that describes my end-to-end pipeline so any session can run it:
    1. Brief → script (ask for duration, aspect ratio, tone, audience if not given; for demos, also the product URL(s), the flow to show, and whether sign-in is needed)
    2. For demo videos: plan every shot (which screen, what zoom/pan, which callouts) → capture with `shot` per section 5 → run `shot check` and fix every failure before building anything
    3. Voiceover with `vo` (Kokoro)
    4. Word-level timings from the voiceover (HyperFrames transcribe or Whisper) for synced captions
    5. Build the composition with the /hyperframes skills, checking the HyperFrames registry for ready-made blocks before hand-building. For screenshots, enforce the no-upscale rule (compute the max effective scale per image across its animation and fail the build if it's > 1.0), and use vector overlays for cursors and highlights
    6. Place SFX from ~/.video-studio/sfx on transitions, text reveals, clicks and emphasis beats (copy the used files into the project)
    7. Mix: voiceover around -16 LUFS, music ducked well under the voice, SFX clearly audible but never over the voice, no clipping
    8. Lint, preview, render MP4 (high-quality settings from 5d for demos), then verify with ffprobe (duration, resolution, audio stream present) and run the fidelity check from 5e for demos
- Add a short section to ~/.claude/CLAUDE.md (create it if missing, append if it exists) saying: for any video request, use the make-video skill and the HyperFrames plugin; voiceover = Kokoro via `vo`; SFX = ~/.video-studio/sfx via `sfx`; screenshot-based demos = capture with `shot` at ≥2× output resolution, lossless PNG, never upscale, verify with `shot check`.

## 7. Smoke tests
From a temporary directory OUTSIDE ~/.video-studio, open a fresh shell and prove it all works end to end:

Test A (motion):
- `newvideo smoke-test --aspect 16:9`
- An 8–10 second video: animated title, one Kokoro voiceover line, synced captions, two SFX (a whoosh on the title, a pop on the caption), rendered to MP4.

Test B (screenshot demo):
- `newvideo demo-test --aspect 16:9 --demo`
- Generate a small local HTML page with small UI text (buttons, a table, 11–12 px labels), serve it locally, and capture it with `shot` (one full-page shot and one `--selector` element shot at scale 3).
- Run `shot check` and show me the report.
- A 10–12 second video: the full screenshot, a slow 2× zoom into the table (must pass the no-upscale rule), a vector cursor click with a pop SFX, a one-line Kokoro voiceover and synced captions.
- Run the fidelity check from 5e and show me the extracted frames' paths alongside the source crops.

Verify both with ffprobe and tell me the output paths so I can watch them.

## 8. Final report
Give me a concise summary: what was installed and where, every new command with one example each (including `shot`, `shot --batch`, `shot --login` and `shot check`), the capture defaults per aspect ratio, how to add my own SFX and music, how to supply my own screenshots so they pass the quality check, how to update HyperFrames/the plugin/Kokoro/Playwright later, and how to uninstall all of it.
