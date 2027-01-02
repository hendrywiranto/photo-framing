# 🖼️ Photo Frame

![macOS 14+](https://img.shields.io/badge/macOS-14%2B-black?logo=apple)
![Swift 5.9+](https://img.shields.io/badge/Swift-5.9%2B-F05138?logo=swift&logoColor=white)

A small macOS app that puts a white frame around your photos, many at a time, at full resolution or sized for Instagram.

```
   landscape                portrait
┌──────────────┐        ┌──────────────┐
│              │        │   ┌──────┐   │
│┌────────────┐│        │   │      │   │
││   photo    ││        │   │ photo│   │
│└────────────┘│        │   │      │   │
│              │        │   └──────┘   │
└──────────────┘        └──────────────┘
```

- **Batch framing:** add as many photos as you like, in any aspect ratio. The frame is square, or 4:5 or 3:4 for Instagram.
- **No resizing by default:** each photo keeps its full resolution.
- **Instagram mode:** optional 1080px export, resized and lightly sharpened for Instagram.
- **Originals stay untouched:** framed copies are saved as `<name>_framed.<ext>`.
- **Runs locally:** no account, no uploads, no third-party dependencies.

## Install

There is no prebuilt download, so you build the app on your Mac. It takes a few commands.

### 1. Check the requirements

- macOS 14 (Sonoma) or later
- Swift 5.9 or later, which comes with Apple's Command Line Tools (the full Xcode app is not needed)

Check your Swift version:

```bash
swift --version
```

If Swift is missing, install the Command Line Tools and follow the prompt:

```bash
xcode-select --install
```

### 2. Get the code

```bash
git clone https://github.com/hendrywiranto/photo-framing.git
cd photo-framing
```

### 3. Build and install

```bash
./build.sh
./install.sh
```

`build.sh` creates `dist/PhotoFrame.app`. `install.sh` copies it to `/Applications`, replacing any earlier version, and opens it. After that, launch **PhotoFrame** from Spotlight or Launchpad like any other app.

To try it without installing, run `open dist/PhotoFrame.app` after building.

### Update

```bash
git pull
./build.sh
./install.sh
```

### Uninstall

Quit the app, then:

```bash
rm -rf /Applications/PhotoFrame.app
defaults delete local.photoframe.app   # forget the saved output folder
```

## Use

1. Drag photos or folders onto the window, or click **Add Photos…**. Folders add the images directly inside them, not in subfolders.
2. Pick a format, or turn on **Optimize for Instagram** (both below).
3. Click **Frame**. The first time, choose where to save. The app remembers that folder; click **Change…** to pick another.

| Format | Result | Best for |
|---|---|---|
| **Same as original (max quality)** | JPEG stays JPEG, HEIC stays HEIC, saved again at 100% quality. No visible difference, but not bit-identical. | Sharing, smaller files |
| **PNG (lossless)** | Photo pixels are saved exactly as decoded. | Zero quality loss, larger files |

In both formats, EXIF data, GPS location and the color profile are carried over to the framed copy. Keep that in mind before posting photos publicly.

**Known limitation:** HDR photos from iPhone lose their HDR gain map, so they look like standard photos.

## Instagram mode

Turn on **Optimize for Instagram** to export at 1080px wide, so the photo is already at Instagram's size when you upload it. Files are saved as `<name>_ig_<ratio>.jpg`, for example `beach_ig_4x5.jpg`.

| Aspect ratio | Output |
|---|---|
| **1:1** (default) | 1080 × 1080 |
| **4:5** | 1080 × 1350 |
| **3:4** | 1080 × 1440 |

Each photo goes through these steps, in this order:

1. Center it, upright, on a pure white canvas.
2. Resize to 1080px wide with a Lanczos filter.
3. Sharpen the photo only, not the border. **Output sharpening** sets the strength: 35% by default, and 0% turns it off. Above about 50%, edges can start to show halos.
4. Convert to sRGB and embed the profile.
5. Save as JPEG at 90% quality.

The border is at least 28px in the output. EXIF and GPS data are removed. Photos smaller than the frame are enlarged to fit, which makes them softer.

To change the sharpening radius or JPEG quality, edit the defaults in `InstagramOptions` in [`Sources/PhotoFrame/InstagramExporter.swift`](Sources/PhotoFrame/InstagramExporter.swift).

## Change the border size

At full resolution, the border is 120px on the two sides along the photo's long edge: left and right for landscape, top and bottom for portrait. The other two sides get more white to make the result square. For example, a 4416×2488 photo becomes 4656×4656.

To change it, edit this line in [`Sources/PhotoFrame/Framer.swift`](Sources/PhotoFrame/Framer.swift), then build and install again:

```swift
static let borderPixels = 120
```

## Troubleshooting

| Problem | Fix |
|---|---|
| `Run ./build.sh first` | Run `./build.sh` before `./install.sh`. |
| Build fails after moving or renaming the project folder | Delete the build cache with `rm -rf .build`, then run `./build.sh` again. |
| The file picker is slow | macOS is previewing large photos. Drag them onto the window from Finder instead. |

## Project layout

| Path | What it does |
|---|---|
| `Sources/PhotoFrame/Framer.swift` | Full-resolution export: border, rotation, metadata, saving |
| `Sources/PhotoFrame/InstagramExporter.swift` | Instagram export: resize, sharpen, sRGB, JPEG |
| `Sources/PhotoFrame/App.swift` | Window, drag and drop, batch export |
| `build.sh`, `install.sh` | Build the app bundle, copy it to `/Applications` |
