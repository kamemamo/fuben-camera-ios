<img src="ProCam/Assets.xcassets/AppIcon.appiconset/AppIcon.png" width="128" alt="Fuben Camera icon">

# Fuben Camera (iPhone)

[日本語](README.md)

A **fully manual** camera app for learning photography. "Fuben" (不便) is Japanese for "inconvenient."

There is no auto exposure, no continuous autofocus and no auto white balance. You set ISO, shutter speed, white balance and focus yourself, and shoot by the exposure meter. It is inconvenient on purpose, so that you learn how exposure works.

**[Download on the App Store](https://apps.apple.com/us/app/id6849853076)** (free, for iPhone with iOS 18 or later)

Available in the United States, the United Kingdom, Canada, Australia, New Zealand and Japan. The English interface was added in version 1.3.

Android version: [fuben-camera-android](https://github.com/kamemamo/fuben-camera-android) (in Japanese)

<img src="store/screenshot-en-6.3-landscape.png" width="640" alt="Landscape screen: the preview in the middle, the exposure meter and the Exp., Color and Focus buttons on the left, the shutter button on the right, and arc-shaped dials in the bottom corners">

Focusing by hand in landscape. The line in the middle is the level. It turns yellow when the camera is level.

## Features

### Exposure
- **ISO and shutter speed are not linked**: you set both yourself, in 1/3-stop steps, just like M mode.
- **Exposure meter**: a bar from -3 to +3 EV shows how many stops you are from correct exposure (18% gray).
- **Metering**: average, center-weighted or spot.
- **Tap to measure**: see how many stops brighter a spot is, and its zone (0 to X) in the Zone System. The app also tells you when it is blown out or crushed.
- **F-stop and exposure value (EV)**: the f-stop (fixed), the EV of your settings and the EV of the scene.

### Color and focus
- **White balance**: color temperature from 2500 to 9000 K.
- **Tint**: from -150 (green) to +150 (magenta).
- **Compare with gray**: choose Color and tap something white or gray. The captured color appears next to a gray of the same brightness. Turn the dials until you can no longer see the border between them. Two bars show how far the color leans toward blue or yellow, and green or magenta. Tap Match to set the color temperature and tint at once.
- **Focus**: coarse on the left dial, fine on the right dial. Choose Focus and tap the preview to focus once on that spot and lock it there.
- **Focusing aids**: under Focusing aid in the settings, choose a double image like a rangefinder, or a split image like an old SLR. Tap your subject, and the camera measures that spot once to show how far off you are. Then turn the dials until the images line up. When they do, the frame turns green and your iPhone taps once. Tap again if you or the subject moves.

### Controls and display
- **Two arc-shaped dials**: turn the arcs in the bottom corners with your thumbs. Switch between Exposure (shutter speed on the left, ISO on the right), Color (tint on the left, color temperature on the right) and Focus.
- **View your last photo**: tap the small photo at the bottom left to see the last photo you took. Pinch or double-tap to zoom in and check the focus. All Photos shows your earlier photos, and Share sends the photo to other people or apps.
- Grid, level, histogram and focus peaking
- Portrait and landscape layouts
- Lens switching (0.5 ultra wide, 1 wide, telephoto) and front/back camera switching
- English and Japanese, following the language of your iPhone (English for all other languages)

### Saving
- **HEIF, RAW and RAW+HEIF**: RAW+HEIF saves two separate photos to the Photos app.
- **Minimal processing** (on by default): no Smart HDR or other multi-frame merging, and no local tone mapping. RAW is saved as standard, unmerged (Bayer) RAW. Turn it off to use ProRAW.

The app does not record video.

## Privacy

The app collects no data and does not connect to the internet. See the [privacy policy](PRIVACY.en.md).

## Building

You need Xcode and an iPhone with iOS 18 or later. The app is tested on an iPhone 16 Pro Max. It needs a camera, so you can't take photos in the simulator.

1. Open `ProCam.xcodeproj` in Xcode.
2. In "Signing & Capabilities" for the ProCam target, choose your own team (Apple ID). Change the bundle ID (`com.kamemamo.fubencamera`) to your own as well, because it belongs to the app on the App Store.
3. Connect your iPhone and run.

To build from the command line, find your device ID with `xcrun devicectl list devices`, then run:

```bash
xcodebuild -project ProCam.xcodeproj -scheme ProCam -destination 'id=<device ID>' -allowProvisioningUpdates build
```

Comments in the source code are in Japanese.

| Folder | Contents |
|---|---|
| `ProCam/App` | App-wide state (`CameraModel`) |
| `ProCam/Camera` | Camera control with AVFoundation, frame analysis (exposure meter, histogram, peaking), capture and saving |
| `ProCam/Views` | Screens (SwiftUI) |
| `ProCam/Motion` | Level |

## Viewing RAW in the Photos app

The Photos app develops RAW files in its own way and adjusts their brightness and color, so they can look different from the preview. HEIF shows the exposure you set. To check the brightness of a RAW file, compare it with a HEIF photo of the same scene.
