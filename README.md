# Photo Frame

A small macOS app that adds a white square frame around photos. Pick many photos (or drop files/folders on the window), press **Frame**, choose an output folder. Each photo is saved as `<name>_framed.<ext>`; originals are never touched.

## How it keeps quality

- No resizing: the photo's pixels are copied 1:1 onto a larger white canvas (same color space, same bit depth, no interpolation).
- EXIF orientation is applied with exact 90°/180° pixel moves, so portrait phone photos come out upright.
- Metadata (EXIF, GPS, color profile) is kept.
- Format **PNG (lossless)**: output pixels are bit-identical to the source.
- Format **Same as original**: JPEG/HEIC are re-encoded at maximum quality (100%). The photo is placed on the 16px compression-block grid so its blocks stay intact and don't blur into the border. This is visually lossless but not bit-identical; use PNG if you need that.

## Border size

Set **Border** in the window (default 2%): white border on each side as a percentage of the photo's long edge; the short edge gets extra white so the result is square. The value is remembered between launches. The default lives in `Framer.defaultPaddingRatio` in `Sources/PhotoFrame/Framer.swift`.

## Development

Requires macOS 14+ and Swift 5.9+ (Xcode Command Line Tools are enough).

```bash
./build.sh      # build dist/PhotoFrame.app (does not touch the running app)
./install.sh    # quit the running app, install to /Applications, relaunch
```
