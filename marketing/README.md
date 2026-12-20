# Demo media

Sources for `assets/demo.gif`, `assets/terminal-bar-demo.mp4` and `assets/social-preview.png`.

- `frames/`: real renders of the panel with fictional data, made by the app itself (`TerminalBar --frames`). No screen recording, no personal paths.
- `images/`: generated background images (no UI, no text).
- `video.html`: the animated timeline. Open it in a browser to preview it in real time (`video.html#t=12` jumps to 12 s).
- `social.html`: the GitHub social preview card.
- `render.mjs`: renders frame by frame with the system Google Chrome, then encodes with ffmpeg.

## Regenerate

Requires Google Chrome, ffmpeg and Node.

```sh
cd marketing
npm install
npm run frames            # after a UI change: re-render the panel images
npm run render            # MP4 + GIF, about 5 minutes
node render.mjs --social  # social preview
node render.mjs --still 12.5  # one frame, to check a moment
```
