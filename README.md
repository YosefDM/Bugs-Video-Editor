<p align="center">
  <img src="docs/bugs/design/logo/bugs-logo-horizontal.svg" alt="BUGS! Video Editor" width="360">
</p>

# BUGS! Video Editor

A simple, friendly video and photo editor for Windows. Open a video or photo, fix it up, and save a finished copy that is ready to share. Your original is never changed.

- **Works offline.** No internet connection and no account needed.
- **One file at a time,** like editing in WhatsApp or a phone's Photos app. No projects, tracks or timelines.
- **Never touches your originals.** Every save is a new file in the Finished tab.

![Labelling the Apollo 11 crew with the Text tool](docs/bugs/screenshots/text.png)

## What you can do

| Tool | What it does |
|------|--------------|
| **Trim** | Cut off the start or end by dragging the handles on the filmstrip, or type exact times. |
| **Cut out** | Remove one or more parts from the middle of a video. **Watch it without this part** plays across the join first, and the rest joins up seamlessly. |
| **Hide** | Black out or blur the whole picture, or just a box drawn over part of it, for a few seconds while the sound plays on. |
| **Crop** | Square, 9:16, 16:9, 4:5 or free shapes, plus rotate and flip. Works on videos and photos. |
| **Picture** | Make a video or photo lighter or darker. **Clean up an old tape** shows the last good picture where a VCR tape tears into lines, calms the fuzz and brings back the colours. |
| **Sound** | Up to four times louder without crackling, **Clearer voices**, and **Take out static** for hiss and hum. |
| **Caption** | Put a name or title across the bottom, in one of three styles. |
| **Text** | Put words anywhere, such as names next to people, in six fonts, ten colours and three sizes. |
| **Save picture** | Save any moment of a video as a full-quality photo with one click. |
| **Collage** | Pick one or more photos and get a neat layout in one of three styles. Zoom and move each photo, add words and stickers, cut it into a heart, circle or star, put a sticker behind the photos, and save it at a print size such as 4 × 6, or any size typed in inches. |

**Finish** saves the result as an MP4 that plays anywhere and shares easily, including on WhatsApp. Photos are saved as JPG or PNG.

Watch at 1.5×, 2× or 3× to find a moment faster; voices keep their own pitch. On a touch screen, a finger does everything the mouse does.

It opens videos from iPhones (including HEVC and HDR) and Android phones, videos received through WhatsApp, older formats, and JPG, PNG and HEIC photos. Light and dark mode are both built in.

For bigger jobs, such as combining clips, **Combine clips** opens the full editor with your file, and **Back to Simple** returns.

## Screenshots

| | |
|---|---|
| ![Cutting a part out of a rocket launch video](docs/bugs/screenshots/cut.png) | ![Making a collage from four photos](docs/bugs/screenshots/collage.png) |
| **Cut out** a part of a video | **Collage** several photos together |
| ![Cropping a photo to 9:16 in light mode](docs/bugs/screenshots/crop-light.png) | ![The welcome screen](docs/bugs/screenshots/welcome.png) |
| **Crop**, shown in light mode | The welcome screen on first launch |

<sub>Screenshots use public-domain images and video from NASA.</sub>

## Installing

Download `bugs-video-editor-setup-<version>.exe` from [Releases](../../releases) and run it. It installs for your user account without asking for administrator rights.

Windows may show a SmartScreen warning the first time, because the installer is not yet code signed. Choose **More info**, then **Run anyway**.

## For developers

| | |
|---|---|
| Product brief and designs | [`docs/bugs/`](docs/bugs/) |
| How to contribute | [`CONTRIBUTING.md`](CONTRIBUTING.md) |
| How the code is organised | [`AGENTS.md`](AGENTS.md) |
| Releasing a new version | [`docs/bugs/RELEASING.md`](docs/bugs/RELEASING.md) |
| What changed in each version | [`CHANGELOG.md`](CHANGELOG.md) |
| Reporting a security problem | [`SECURITY.md`](SECURITY.md) |

Set up a Linux development build with `scripts/bugs/setup-dev-linux.sh`, or build on Windows with `scripts/bugs/build-windows.ps1`. Every pull request is checked by CI and scanned by CodeQL. Every Windows build runs the tests on Windows, then installs BUGS! on clean Windows machines and uses every feature the way a person would (`scripts/bugs/windows-check/`). Pushing a `v1.2.3` tag that matches the `VERSION` file builds the Windows installer and drafts a release, but only once all of those checks pass.

## License

Copyright © 2026 Yosef. BUGS! Video Editor is free software under the [GNU General Public License v3](COPYING).

Built with open-source software, including [Shotcut](https://www.shotcut.org/) by Meltytech, LLC, [MLT](https://www.mltframework.org/), [FFmpeg](https://ffmpeg.org/) and [Qt](https://www.qt.io/). Collage layouts use the algorithm from [PhotoCollage](https://github.com/adrienverge/PhotoCollage) by Adrien Vergé. The bundled fonts are licensed under the SIL Open Font License; see `src/qml/views/simple/fonts/`.
