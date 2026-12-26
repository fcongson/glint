<p align="center">
  <img src="docs/app-icon.png" alt="Glint app icon" width="128">
</p>

# Glint

A raw-first iPhone camera. It captures Bayer RAW (DNG) stills with no multi-frame fusion, gives you manual control of exposure and white balance, and records video with stabilization off. Captures are saved to Photos and to the app's Documents folder (Files > On My iPhone > Glint). Only the Photos copy carries the location tag, and the Documents copies are left out of iCloud and computer backups (Photos has its own).

## Features

**Capture**
- **RAW (DNG) stills:** Bayer RAW, not Apple ProRAW, with no multi-frame fusion. FILE in SET chooses RAW (the default), HEIC or RAW+HEIC; ASPECT chooses 4:3, 3:2, 1:1 or 16:9. A DNG always keeps the full sensor; the crop is applied to the HEIC.
- **HEIC and looks:** developed from the RAW with noise reduction, sharpening, contrast, detail, moire and boost off, so before a look it matches the DNG. A look is a colour and tone treatment baked into the HEIC, chosen with LOOK in SET (PHOTO) or on the tool row: Neutral (the plain develop), Standard, Muted and Mono. New installs start on Standard; settings saved before looks existed keep Neutral. The top bar names the look under the format (HEIC or RAW+HEIC only), the viewfinder itself still shows the plain develop, not the look. The look is fixed when the shutter is pressed, is named in the HEIC's EXIF user comment (Neutral too) and in a pill on the review info card, which reads it back for photos you took earlier, and is dimmed in RAW, where the DNG is saved as shot and never given a look. The three looks are placeholders from `tools/make-looks`, to be replaced by graded `.cube` files. **Imported looks:** LOOKS in SET (PHOTO) opens the list, where each look can be moved, hidden (Neutral never) and, for an imported one, renamed, deleted or given a different input under This LUT expects. Import look… reads a `.cube` file from Files (up to 10 MB; a 3D table of 2 to 65 points or a 1D curve, with an input domain) and shows it before and after on a test picture, in a sheet with a name to give and what the LUT expects to choose: sRGB / Rec.709 for ordinary photo and video LUTs, Glint photo (P3) for tables made on Glint's own photos, or F-Log2 (Fujifilm) for Fujifilm's F-Log2 looks (ETERNA, PROVIA, Velvia and the rest), which Glint recognises from the file and converts once so they work on a phone photo. Imports are saved as parsed numbers in the app group (the Lock Screen camera can't read it, so it gets compressed copies of up to three), and the photo's own EXIF comment keeps the look's name even if it is renamed or deleted later. Importing is the paid feature (not yet for sale: debug builds are unlocked, release builds locked): without it imported looks stay in the list, marked locked, and a locked look falls back to Neutral until it returns. If developing fails the DNG is kept; if Bayer RAW isn't available the camera's own HEIC is saved (fusion off), with no look.
- **AUTO | MANUAL:** in MANUAL, ISO, shutter and white balance are set on a camera-style ruler in 1/3-stop steps, offering only what the lens and mode can do (in VIDEO nothing slower than a frame). A manual photo is exposed exactly as set; right after the camera is reconfigured (a lens or mode change, or a SET switch that adds or removes an output) the shutter waits up to a second for it to settle, because the camera otherwise ignores the manual exposure and picks its own. The A at the end of the ruler hands one setting back to the camera, giving shutter priority, ISO priority or program; the ruler then sets exposure compensation.
- **Manual focus:** a rail down the side of the viewfinder, as tall as the picture allows, runs from the lens's closest focus (in cm, or MIN where the phone doesn't say) to ∞, drawn as a scale of ticks with a thin amber marker and a click at each tick like the manual rulers, with the AF | MF switch at its foot, next to the tool row (a shorter switch when the phone is held sideways). The rail only shows in MF (it slides away in autofocus), and touching it takes over from where autofocus left the lens.
- **AE/AF lock:** touch and hold the viewfinder to focus and meter once and hold both; a tap releases it.
- **Lenses:** all rear lenses, labelled by zoom factor, with a read-only aperture readout. With FILE set to HEIC, a phone with no 2× camera also offers 2×: the middle of the main camera, developed from Bayer RAW like any other HEIC, at a quarter of the pixels (about 3 MP from a 12 MP frame). The viewfinder and histogram show only that middle; auto exposure still meters the whole frame. 2× isn't offered in RAW, RAW+HEIC or VIDEO, and choosing one of those goes back to 1×.
- **Minimum shutter:** MIN SHUTTER in SET (PHOTO) is the slowest shutter speed the camera may choose for itself, in AUTO, program and ISO priority. Auto (default) is 1/(2 × the lens's 35 mm focal length), on the nearest standard speed: about 1/50 on 1×, 1/100 on 2.5×, 1/125 on 3× (long lenses ask for a little less than their full magnification). Faster is one stop quicker, or choose 1/30 to 1/500. The camera raises ISO first and only goes slower when ISO is already at its maximum and the picture is still dark. Auto also follows movement: in a still scene it may go one stop slower (1/focal length, never slower), and when the subject moves it rises up to two stops faster. Glint looks at a small copy of the preview about fifteen times a second, takes out the phone's own movement using the gyroscope, and smooths the result so the shutter doesn't flicker; the other choices are fixed. This pauses in Low Power Mode and under heat. A shutter speed you set by hand, and VIDEO, are never limited.
- **Subject autofocus:** SUBJECT AF in SET (on by default). In continuous autofocus with no tap, autofocus and, in AUTO and program, exposure follow a person in the frame instead of the centre: a face if the camera finds one, otherwise a detected body (on its upper part). With several people it takes the largest and sticks with them until they've been gone for about half a second; a dashed box shows who. A tap to focus, a long-press lock and manual focus always win, and after a tap the scene change goes back to the person rather than the centre. It looks at the preview about three times a second, and is paused in Low Power Mode, under heat, while a photo is developed and in manual focus (the camera's face detection stays on through that pause, so taking a photo doesn't reconfigure the camera).
- **Flash and light:** FLASH in SET is Off (default), Auto or On for stills; LIGHT in VIDEO turns the same LED on as a steady light.
- **Hardware buttons:** either volume button, and Camera Control where there is one, works as the capture button (iOS 17.2 and later).
- **Lock Screen:** a Lock Screen, Control Centre or Action button control opens Glint's camera without unlocking (iOS 18 and later). Photos and video go to Photos at once, turned to match how the phone is held (read from gravity, as the Lock Screen can't see the phone's orientation); the Documents copies are moved in the next time the app opens. The thumbnail in the app shows them when it comes back to the front. It opens with the app's settings (mode, formats, exposure, look, aids, tool row and rail side), and changes made there come back to the app. The system keeps the Lock Screen camera out of the app's shared files, defaults and keychain, so settings travel in the camera intent's app context. That holds 4 KB, so imported looks cross as compressed copies: choose up to three with Show on Lock Screen in LOOKS. A copy keeps the grey scale and differs a little in colour, and the list says whether it's a close or a rough match. The built-in looks are always there. If the look you're using isn't one of the three, the Lock Screen camera shows Neutral, and your choice is unchanged when you're back. A change made in the app reaches the Lock Screen once you've left the app's screen or shortly after you make it. There are no location tags there, and permissions have to be granted in the app first.

**Video**
- **Formats:** in VIDEO, SET offers resolution (4K, 1080p), frame rate (24, 25, 30, 60), format (HEVC, ProRes, ProRes RAW) and encoding (Standard, Apple Log). Choices the lens can't record are greyed out. Stabilization is off and video HDR is off.
- **Exposure while recording:** Adjustable or Locked. In MANUAL, shutter on A follows the 180° rule.

**Viewfinder aids**
- **Histogram:** HIST, Luma or RGB, with a clipping warning. It sits on a top corner of the picture as you hold the phone, on the side away from the focus rail, and turns with the phone.
- **Zebras:** ZEB marks areas at or above a level (100% by default), relative to where the frames' white actually is. The level is remembered per lens and format.
- **SET:** tabs, one page each, so every page fits the screen at the usual text size. PHOTO or VIDEO (whichever mode is on) has what's recorded; FOCUS has MAG ON RAIL, AF SQUARES and peaking; DISPLAY has the histogram style, zebra level, grid and level; LAYOUT has the tool row for each mode and the focus rail's side; DEV (debug builds only) has debug info. SET opens on the page you left it on, and the format in the top bar opens it on PHOTO or VIDEO.
- **Tool row:** four slots either side of the lens picker, set separately for PHOTO and VIDEO. PHOTO starts with HIST, ZEB, ASP and FLASH; VIDEO with HIST, ZEB, AE·L and LIGHT. The controls are HIST, ZEB, AE·L (video), PK, MAG, AF□, GRID, LEVEL, FILE, ASP, LOOK and FLASH (photo) and LIGHT (video). ASP and FLASH are lit when they're not at 4:3 and Off. SET's LAYOUT page opens the customiser for each mode: tap a slot, then a control (a control already in the row swaps places with it), Clear slot empties one, Reset to default restores the mode's row. Hold FILE, ASP, LOOK or FLASH, the chips with more than two settings, and a slider opens above the row with one stop for each, the current setting over your finger (against the edge of the screen the stops wrap round to keep it there). Keep your finger down and slide along it to choose; lifting closes it, so lifting without sliding keeps the setting. A chip that can't change (ASP or LOOK in RAW, FLASH or LIGHT on a lens without an LED, AE·L while recording) keeps its pill and dims its text.
- **Focus peaking:** outlines edges that are crisp. SHOW in SET chooses when: Off, In MF (the default, while focusing by hand) or Always. Low Power Mode and heat switch it off for a while and bring back the same choice. Standard judges each edge by itself, how fast it turns compared with its own surroundings, so outlines fade as an edge goes soft whatever its contrast and whatever else is in the frame, and are one pixel thin. Sensitivity sets how crisp an edge has to be. Mode (Standard, Sweep), sensitivity, colour and line weight are in SET too. To save battery it works on screen-sized frames, and on full-size ones only while magnifying.
- **AF squares:** AF SQUARES in SET (off by default) puts green squares on the parts of the picture that are in focus while autofocus runs, like a camera's AF points lighting up. iOS doesn't say what autofocus chose, so Glint shows what came out sharp: the frame is split into a grid about 20 cells across, and a cell gets a square when enough of it passes peaking's crisp-edge test, at peaking's sensitivity, and it's close to the frame's crispest cell, so a detailed scene shows only its sharpest parts.
- **Focus magnifier:** MAG ON RAIL in SET (on by default) punches in on the focus point while you touch the focus rail, and zooms back out a second after you let go. Magnified, a tap switches between 1:1 and 2:1 (2:1 and 4:1 on the 2× crop, so the subject is as large as at 1×).
- **Grid and level:** GRID draws rule-of-thirds lines over the frame that will be kept; LEVEL shows a horizon line that turns amber within a degree of level.
- **Exposure meter:** Leica-style LEDs in the top bar, with the offset in stops.

**Review**
- **Photo review:** swipe through every photo Glint has saved, with details (date, camera and lens, format, resolution, file size, exposure settings, place) and delete from review, which deletes from Photos. Nothing covers the photo until you ask: the ⓘ button, or a swipe up on a photo, opens the details below it and the photo makes room; ⓘ again, or a swipe down, closes them.
- **Zoom in review:** pinch, or double-tap for pixel-for-pixel, to check what the shot focused on. Zooming in fetches the photo at full resolution from Photos (photos only in the Lock Screen camera's session zoom into the review image).
- **Video review:** recordings Glint saves appear in review beside the photos, newest last, in a player with the system's controls. It starts paused, shows date, length, size, frame rate and codec, and can delete like a photo. Clips recorded before this was added, and anything recorded in the Lock Screen camera, are not listed.
- **Location tagging:** photos are tagged with the latest fix only if it is under 5 minutes old and accurate to 300 m; otherwise they're saved untagged. Place names need a network connection. Location access is optional.
- **Files:** captures are saved to Photos and to the app's Documents folder (Files > On My iPhone > Glint). Only the Photos copy carries the location tag, and the Documents copies are left out of iCloud and computer backups.

**Behaviour**
- **Remembered settings:** PHOTO or VIDEO, the formats, AUTO or MANUAL and its values, the viewfinder aids and everything in SET (except VIDEO's light) come back at launch. It starts on the main lens with autofocus.
- **Heat and load:** Glint watches the camera's system pressure and gives things up in order: at *fair*, peaking analyses every other frame; at *serious*, peaking, AF squares and zebras switch off; at *critical*, PHOTO's preview drops to 15 fps (it normally runs at 24, to save battery). Low Power Mode switches off the histogram, peaking, AF squares and zebras.
- **Interruptions:** when the system takes the camera away, the viewfinder says why until it's back. A recording that stops by itself still saves what it has.
- **VoiceOver:** Glint describes faces and the horizon, the AF | MF switch reads as a switch, and the focus rail, PK and ZEB are adjustable by swiping, as are the FILE, ASP and FLASH chips, which step through their settings. Each tool row chip says its name and value, and a dimmed one says why.
- **Text size:** Glint's text grows with the system text size, up to the largest size before the accessibility sizes so the controls still fit around the picture. SET's notes, which wrap, grow all the way.
- **Battery and memory:** the camera, location and motion updates stop behind the review screen, the looks list and look import, where the capture button is dimmed; the microphone is attached only in VIDEO; review images are kept compressed.

## Project layout
```
Glint.xcodeproj
Glint/            the app
  App/            app entry point and the camera screen
  Capture/        the camera session and the screen's state
  Exposure/       ISO, shutter and white balance scales, the meter, auto-exposure
  Viewfinder/     histogram, focus peaking, zebras, magnifier and the Metal viewfinder
  Accessibility/  VoiceOver descriptions
  Photo/          what happens to a photo after capture: develop, save, review, history
  Video/          video formats and recording outcomes
  Views/          SwiftUI views
  Resources/      the DNG decoded at launch to prepare RAW decoding
Shared/           the intent that opens Glint's camera, shared by the app and its extensions
GlintControl/     the Lock Screen control (a widget extension)
GlintCapture/     the Lock Screen camera (a capture extension): Glint/ without GlintApp.swift, built with LOCKED_CAPTURE
GlintTests/       unit tests; these are the specification of the logic
GlintUITests/     UI tests
tools/            check script and generators for the bundled DNG and the control's icon
```

## Running it
1. Open `Glint.xcodeproj` in Xcode (27 or later).
2. Under Signing & Capabilities, choose your team for all three targets: Glint, GlintCapture and GlintControlExtension.
3. Run on a real iPhone (iOS 17+). The Simulator has no camera. The volume buttons need iOS 17.2, and the Lock Screen control and camera iOS 18.
4. Allow camera and Photos access when asked. Allow location too if you want photos tagged. Microphone access is asked for the first time you switch to VIDEO.
5. For the Lock Screen: touch and hold the Lock Screen, tap Customise and put Glint on one of the two corner buttons (or add it in Control Centre).

For performance testing, run from the Home Screen or use a Release build. Debug builds from Xcode (debugger plus Metal validation) make image work much slower.

## Checks and tests
`tools/check` runs format, lint, build and the unit tests; `tools/check --fast` runs only format and lint. See `CLAUDE.md` for setup and conventions. In Xcode, run the `GlintTests` scheme (Cmd-U). The focus-peaking tests run the real GPU shaders on synthetic frames, which the Simulator's Metal is enough for.

## Notes
- The camera's image signal processor still does hardware-level basics (black level, defect correction) that can't be disabled.
- The viewfinder is processed video (drawn by the system, or by Glint while peaking, AF squares, magnifying or zebras are on); only the saved DNG is true RAW. Use the histogram and review thumbnail as a guide, not as ground truth.
- iPhone lenses have fixed apertures, so aperture is display-only.
- Lens distortion correction is disabled only on lenses that allow it (mainly Ultra Wide).
