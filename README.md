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
- **[Instagram mode](#instagram-mode):** optional 1080px export, resized and lightly sharpened for Instagram.
- **Originals stay untouched:** framed copies are saved as new files.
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
2. Pick a format, or turn on **Optimize for Instagram** (see [Instagram mode](#instagram-mode)).
3. Click **Frame**. The first time, choose where to save. The app remembers that folder; click **Change…** to pick another.

| Format | Result | Best for |
|---|---|---|
| **Same as original (max quality)** | JPEG stays JPEG, HEIC stays HEIC, saved again at 100% quality. No visible difference, but not bit-identical. | Sharing, smaller files |
| **PNG (lossless)** | Photo pixels are saved exactly as decoded. | Zero quality loss, larger files |

Files are saved as `<name>_framed.<ext>`. In both formats, EXIF data, GPS location and the color profile are carried over to the framed copy. Keep that in mind before posting photos publicly.

**Known limitation:** HDR photos from iPhone lose their HDR gain map, so they look like standard photos.

## Instagram mode

A full-resolution photo is far larger than Instagram displays, so Instagram shrinks it after you upload, and fine detail can come out soft. Instagram mode does the shrinking on your Mac instead, with a high-quality filter and a little sharpening to bring back crispness. Instagram may still compress the file again, but it should not need to resize it.

Use it for copies you plan to post. Keep the normal mode for printing, archiving or further editing.

| | Normal mode | Instagram mode |
|---|---|---|
| **Size** | Full resolution | 1080px wide |
| **Shape** | Square | 1:1, 4:5 or 3:4 |
| **Format** | Same as original, or PNG | JPEG at 90% quality |
| **Sharpening** | None | Light, adjustable |
| **Color** | Original profile | Converted to sRGB |
| **EXIF and GPS** | Kept | Removed |
| **File name** | `beach_framed.jpg` | `beach_ig_4x5.jpg` |

### How to use it

1. Add your photos and turn on **Optimize for Instagram**.
2. Pick an **Aspect ratio**. The previews change to match.
3. Leave **Output sharpening** at 35%, or adjust it (see below).
4. Click **Frame**, then upload the `_ig_` files to Instagram.

The app remembers these settings. Your originals are not changed.

### Which aspect ratio?

The whole photo is always visible. Nothing is cropped; the rest of the frame is white, and the border is about 28px at its narrowest. The ratio decides how large the photo appears:

| Ratio | Output | 3:2 landscape photo | 2:3 portrait photo |
|---|---|---|---|
| **1:1** (default) | 1080 × 1080 | 1024 × 683 | 683 × 1024 |
| **4:5** | 1080 × 1350 | 1024 × 683 | 863 × 1294 |
| **3:4** | 1080 × 1440 | 1024 × 683 | 923 × 1384 |

Portrait photos get bigger in 4:5 and 3:4. Landscape photos stay the same size and only gain white above and below, so 1:1 usually suits them.

### How much sharpening?

Shrinking a photo softens it slightly, and sharpening makes up for that. Only the photo is sharpened, never the border. These are starting points:

| Photo | Try |
|---|---|
| Most photos | 35% |
| Portraits, soft or foggy scenes | 20–25% |
| Landscapes, buildings, fine texture | 45–50% |
| Noisy shots, or photos you already sharpened | 0–20% |

Above about 50%, edges can start to show bright outlines. 0% turns sharpening off.

The previews do not show sharpening. To compare settings, export the same photo a few times and look at the files on your phone. Repeat exports get a number added to the name, so nothing is overwritten.

### What happens to each photo

1. **Frame:** the photo is turned upright and centered on pure white.
2. **Resize:** the framed image is scaled to 1080px wide with a Lanczos filter, which keeps fine detail.
3. **Sharpen:** a light unsharp mask with a 0.6px radius is applied to the photo only.
4. **Convert:** colors become sRGB, with the profile embedded, so they look consistent across phones and browsers.
5. **Save:** the result is written as a JPEG at 90% quality, without EXIF or GPS data.

Sharpening comes after resizing because resizing would blur it away.

**Small photos:** a photo smaller than its space in the frame is enlarged to fit, which makes it softer.

To change the sharpening radius or JPEG quality, edit the defaults in `InstagramOptions` in [`Sources/PhotoFrame/InstagramExporter.swift`](Sources/PhotoFrame/InstagramExporter.swift), then build and install again.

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
