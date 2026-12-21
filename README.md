# Photo Frame

A small macOS app that adds a white square frame around photos. Pick many photos (or drop files/folders on the window), press **Frame**, choose an output folder. Each photo is saved as `<name>_framed.<ext>`; originals are never touched.

## How it keeps quality

- No resizing: the photo's pixels are copied 1:1 onto a larger white canvas (same color space, same bit depth, no interpolation).
- EXIF orientation is applied with exact 90°/180° pixel moves, so portrait phone photos come out upright.
- Metadata (EXIF, GPS, color profile) is kept.
- Format **PNG (lossless)**: output pixels are bit-identical to the source.
- Format **Same as original**: JPEG/HEIC are re-encoded at maximum quality (100%). The photo is placed on the 16px compression-block grid so its blocks stay intact and don't blur into the border (the short-edge sides may differ by up to 15px). This is visually lossless but not bit-identical; use PNG if you need that.

## Border size

Fixed at 96px on the two sides along the photo's long edge (left/right for landscape, top/bottom for portrait); the other two sides get more white so the result is square. 96px is ~2% of a 4416px photo and a multiple of 16, so it is the same for PNG, JPEG and HEIC. Change `Framer.borderPixels` in `Sources/PhotoFrame/Framer.swift`.

## Development

Requires macOS 14+ and Swift 5.9+ (Xcode Command Line Tools are enough).

```bash
./build.sh      # build dist/PhotoFrame.app (does not touch the running app)
./install.sh    # quit the running app, install to /Applications, relaunch
```
