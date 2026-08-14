# ChapterMarker

A VLC Lua extension for marking video chapter points live, while you're watching — no separate tool, no tabbing out of VLC.

![Main window](Main-window.png)
![Edit window](Edit-window.png)

## Features

- **Add chapters on the fly**: click "Add chapter" during playback to mark the current position; each defaults to a time-based name you can rename later.
- **Two output formats**: Matroska/OGM (`CHAPTERxx=`/`CHAPTERxxNAME=`) or FFmpeg metadata (`;FFMETADATA1` / `[CHAPTER]` blocks), chosen from a dropdown at save time.
- **Edit chapters**: select any chapter in the list and click Edit to change its time and/or name together, or delete it.
- **Auto-detect existing chapters**: on opening, ChapterMarker looks for an existing `<video>.chapters.txt` / `<video>.ffmeta.txt` next to the video, and for chapters already embedded in the file itself, offering to import whichever is found.
- **Unsaved-changes guard**: warns before closing the dialog, switching videos, or quitting VLC with unsaved chapters (best-effort on full VLC quit — see Known limitations).

## Install

1. Download the latest version from the [Releases](../../releases/latest) page and put it in VLC's Lua extensions folder:
   - Windows: `%APPDATA%\vlc\lua\extensions\` (or the shared install path, e.g. `C:\Program Files\VideoLAN\VLC\lua\extensions\`)
   - Mac: `/Applications/VLC.app/Contents/MacOS/share/lua/extensions/` or `~/Library/Application Support/org.videolan.vlc/lua/extensions/`
   - Linux: `~/.local/share/vlc/lua/extensions/`
2. Restart VLC.
3. Open it via **View → ChapterMarker**.

## Usage

1. Play a video, open the extension, click **Add chapter** wherever you want a mark.
2. Pick a **Format** (Matroska/OGM or FFmpeg metadata) and click **Save** — this writes a chapter file next to the video (`<video>.chapters.txt` or `<video>.ffmeta.txt` by default; editable in the Filename field).
3. Mux the saved chapter file into the actual video with `ffmpeg` or `mkvmerge`:

   ```sh
   # Matroska/OGM chapters into an MKV
   ffmpeg -i input.mkv -i chapters.txt -map 0 -map_metadata 1 -c copy output.mkv

   # FFmpeg metadata chapters into an MP4
   ffmpeg -i input.mp4 -i chapters.ffmeta.txt -map 0 -map_metadata 1 -map_chapters 1 -c copy output.mp4
   ```

   `-map_chapters 1` is required for MP4 if the source already has embedded chapters — without it, ffmpeg silently keeps the old ones instead of using the new file.

## Known limitations

- VLC's dialog API only allows one dialog per extension at a time, and doesn't expose click/selection events on list widgets — editing works via select-a-row + a separate Edit button rather than double-click.
- The dialog can't be reliably resized from Lua; its size is forced wider/taller via an invisible monospace spacer rather than a documented API.
- The unsaved-changes warning on full VLC quit (not just closing the dialog) is best-effort — VLC may not always give the extension a chance to intervene before exiting.

## Development

Originally written five years ago; picked back up and extended (second chapter format, in-place editing) in 2026 with AI assistance.

## Compatibility

Tested with VLC 3.0.23.

## License

MIT — see [LICENSE](LICENSE).
