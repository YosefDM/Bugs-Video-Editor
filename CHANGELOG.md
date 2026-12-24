# Changelog

BUGS! Video Editor uses version numbers like `1.2.3`: the middle number goes up for new features,
the last for fixes, and the first for big changes. Each release notes the Shotcut version it builds on.

## Unreleased

## 1.2.0

Built on Shotcut 26.9.27. Every feature was tried on Windows before release, and every Windows build now checks them again on its own.

### Added
- **Bugs mode**, on Levi's laptop only. During seder (Sunday to Thursday, 10 am to 1 pm and 4 to 6:30 pm), or once BUGS! has been in use for three hours in a day, real bugs crawl over the window and now and then a spider jumps out. Clicks go straight through them. **Turn off the bugs…** in the title-bar menu (right-click the title bar) asks for a code from Yosef.
- **Hide**: black out or blur the picture for a few seconds while the sound keeps playing, such as when the camera turns to the ladies during a speech. It covers the whole picture, or only a box drawn over the part to hide. Black takes that part right out.
- **Picture**: make a video or photo lighter or darker, and **Clean up an old tape** for a video of a VCR tape. Where the picture tears into lines, it shows the picture from just before instead while the sound plays on, and it calms the fuzz and brings back the colours. The first time, it looks through the video for the torn parts, with a progress line, and Finish waits for that.
- **Sound**: up to 4 times louder without crackling, **Clearer voices**, and **Take out static** for hiss and hum.
- Watching at **3×**. Voices keep their own pitch at every speed instead of sounding squeaky.
- **Watch it without this part** in Cut out plays across the join before anything is removed.
- In Cut out, Back 10 moves the start of the red box earlier and Forward 30 moves its end later.
- **Close** in the header clears the screen to start afresh. The Originals and Finished lists stay as they are.
- Collages: tap photos in the list to add them or take them out at any time, or **Take this photo out**. One photo is enough for a collage.
- Collage sizes 4 × 6, 6 × 4, 5 × 7 and 8 × 10, or any size typed in inches. The saved picture prints at that size.
- Collages can be cut into a heart, circle or star, and any sticker can go behind the photos, as big as fits.

### Fixed
- Tapping a time box on a touch screen did nothing, and sliders could not be dragged with a finger. A finger now works everywhere the mouse does.
- Back 10 and Forward 30 paused the video. Playing carries on.
- The white line on the strip has a handle above it, so it can be dragged without moving the red box.
- Files went missing from Originals: the X on a tile took a file off the list at the first tap, with no way back. It now asks first.
- A videos-only or photos-only filter stayed on when switching lists, so files looked gone. Each list now opens showing everything.
- Files on a USB stick that came back as a different drive letter showed as Missing. BUGS! now finds them again.
- With the USB stick taken out while BUGS! was open, its files still looked fine. They now show as Missing straight away, and come back when the stick goes back in.
- The X that takes a file off the list only showed under the mouse pointer, so a finger could not reach it. It also shows on the tile of the file that is open.
- On a 1920 × 1080 screen at 150%, as on Levi's laptop, the window could open taller than the room above the taskbar, hiding the last options of a tool such as **Remove this text**. It now fills the screen when it does not fit, and the options end with some room to tap.
- An iPhone photo sometimes showed in Originals but did not open. It now opens every time.
- 1.5× played at normal speed.
- After **Finish** on a collage nothing seemed to happen. The list now shows Finished, with the new collage marked.

## 1.1.0

### Added
- **Collages with text and stickers.** Add words, or a ready phrase such as "Mazel Tov!", "מזל טוב" or "Good Shabbos", in six fonts and ten colours, and pick from 1,600 stickers: a Jewish group (Magen David, menorah, candle, kiddush cup, challah, the Israel flag and more), then faces, people, animals, food, celebrations, places, things and symbols. Drag them into place, pull the corner dot to resize, turn them with the knob, bring them to the front or back, or remove them. Anything not tznius or inappropriate is left out, and every figure of a person was checked by eye.
- Collage spacing and rounded corners sliders, and ten background colours, in place of the three border choices.
- Three collage layouts to pick from, each shown as a small picture: **Columns** (as before), **Mosaic**, which shapes each frame to fit its photo, and **Grid**.
- Tap a collage photo to zoom it (slider or mouse wheel), drag it to move it in its frame, or make it the big photo.
- Undo and redo on the collage screen, for everything on it: layout, shape, shuffle, swaps, zoom, text, stickers and look.
- Buttons by Play to go back 10 seconds and forward 30 seconds.
- A speed button by the strip: watch at 1×, 1.5× or 2× to find a moment faster. The saved video stays normal speed.
- **Cut out** has **From** and **To** boxes, so a part can be cut by typing its times, such as 11:13 to 12:33.
- **Save picture** lists the pictures saved from the video, with **Don't keep** to take one back. It goes to the Recycle Bin.

### Fixed
- Saving a video is faster: frames are prepared on several cores at once, as Shotcut's own export does.
- Saving a picture while another was still saving could replace it, even though both said "Picture saved". Each picture now gets its own name, with tenths of a second in it.
- When a video finished saving while another file was open, the list jumped to Finished and hid the file being worked on. It now stays put.
- A save could fail at the very end if another program, such as a virus scanner, was looking at the new file. BUGS! now waits a few seconds for it.
- Checking a long video after saving no longer holds up the screen.
- Adding or moving text froze BUGS! for a moment on long videos while it picked a colour. The words now show straight away and take their colour a moment later.
- Typing a caption no longer holds up the screen each time you pause.
- Making a collage reads the photos in the background, and the button says "Making…" meanwhile.
- Switching tools, and undoing changes that don't show in the picture, no longer reload the video when nothing on screen changes.
- The yellow trim frame and handles only show while **Trim** is picked.
- Words typed near the edge of the picture grew off it. They now stay on the picture, in the preview and the saved file.
- After typing a time in **Trim** and pressing Enter, Space typed into the box instead of playing, and the box stopped following the strip.
- Space, the arrow keys and Ctrl+Z work after clicking any button or the strip, not only the video.
- In the Text tool, the words box could show the text from before, and typing then replaced the wrong words.
- Adding a file BUGS! can't open, such as an empty or damaged one, no longer puts a blank tile in Originals. BUGS! says which files it couldn't add.
- While picking photos for a collage, the open file no longer stays on screen, and **Finish** waits until the collage is made. Going to the Finished tab stops picking.
- **Finish** on a photo with no changes saves a copy under its own name instead of a re-compressed "edited" one. iPhone photos still become a JPG.
- A free crop can no longer be made so small that its corners overlap; the smallest is a fifth of the picture.
- **Cut out** shows tenths of a second, so a short part no longer reads "0:00 → 0:01" next to "less than a second".
- The filmstrip no longer ends in a dark gap for some videos BUGS! saved.
- Tiny pictures, such as icons, are not opened; they showed as random colours.
- After removing the open file, or coming back from Combine clips, the preview no longer shows the old picture or a black box.
- The window no longer stays wider after Combine clips.
- The full editor's Elements panel no longer has animated emoji that aren't tznius, such as the bikini, kissing couples, same-sex families and the middle finger.

### Changed
- The About box says BUGS! was made for Levi by Yosef.
- BUGS! starts in light mode. Dark mode is still one click away in the header, and a choice made there is remembered.
- BUGS! says once, in the note under the tools, that your original is never changed, instead of in the title bar, the file list and every message.

## 1.0.3

### Fixed
- Work done in **Combine clips** was lost: going back and in again started over. Now the video starts on the timeline, and **Keep it** keeps your work for the next time you press Combine clips for that file.
- If a video or photo was moved or deleted while open, **Finish** saved a video that just said "INVALID". It now says the file can't be found.
- Closing BUGS!, or restarting it for a setting, from Combine clips now warns about changes you haven't finished.
- Resetting settings in Combine clips no longer empties your list of videos and photos.
- Clicking a file while a collage was open threw the collage away. BUGS! now asks first.
- The space bar plays and pauses again after clicking the picture.
- Double-clicking **Finish** stopped the save straight away. Double-clicking **Save this picture** saved it twice.
- In **Cut out**, dragging the red box at the very start or end could trim the video instead.
- The list of videos and photos jumped back to the top after opening one.
- Text could be dragged partly off the picture and was then cut off in the saved file.
- Choosing Hebrew in Combine clips swapped Simple mode's panels around.
- On small screens, the Text tool's colours and sizes were hidden, and tool names overlapped in a narrow window.
- The title bar said "Untitled - Automatic". The close warning now names the files with unsaved changes.
- **Combine clips** with nothing open showed the full editor's "New Project" screen; it now waits until a video or photo is open.
- On a small laptop screen, Combine clips could run off the edges of the screen. It now fills the screen instead.
- When a collage leaves out a photo BUGS! can't open, the message names it, and problem messages stay up longer.

## 1.0.2

### Fixed
- The taskbar, title bar and the Advanced About box showed Shotcut's logo instead of BUGS!'s.
- Small icons, such as in the title bar, use a simpler BUGS! mark that stays sharp.

### Changed
- The Advanced About box credits Yosef.

## 1.0.1

The first release. Built on Shotcut 26.9.27. Version 1.0.0 was tagged, but its Windows
installer build stalled, so it was never released.

### Fixed
- The Windows installer build: it now uses the build machine's own Inno Setup, and stops after
  15 minutes instead of hanging.

## 1.0.0

Not released. Everything below first ships in 1.0.1.

### Added
- Simple mode, which opens by default: a library of Originals and Finished files, a preview, a filmstrip, and six tools: Trim, Cut out, Crop, Caption, Text and Save picture.
- Text: put words anywhere on a photo or video, such as names next to people. Add as many as you like, drag them into place, and pick from six fonts (two with Hebrew), ten colours and three sizes. New text takes whichever colour stands out best against the picture behind it.
- Collage: pick several photos and get a neat layout, in Square, Story (9:16), Wide (16:9) or 4:5. Shuffle for another arrangement, tap two photos to swap them, and choose a border. The layout comes from PhotoCollage by Adrien Vergé.
- Finish saves a new H.264/AAC MP4 (or a JPG/PNG for photos) to the Finished folder. Originals are never changed, and existing files are never overwritten.
- Phone videos (including HEVC, portrait and HDR), WhatsApp videos, older formats, and JPG, PNG and HEIC photos.
- Light and dark mode, remembered between sessions.
- A first-launch welcome screen.
- Combine clips opens the full Shotcut editor with the current file; Back to Simple returns.
- BUGS! names, logo and installer artwork, separate from any Shotcut install on the same computer.
- Works fully offline: no update checks.
