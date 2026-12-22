# Dolce

Dolce is a VNC viewer for iPhone and iPad. It connects to the Screen Sharing server that is built into macOS. The Mac needs no extra software.

## Quality

- Pixels are lossless, 24-bit colour. Dolce uses the ZRLE, Zlib and Raw encodings, never JPEG.
- Metal draws the desktop at the full resolution of the device. It uses exact pixels at 1:1, Catmull-Rom when you zoom in and area sampling when you zoom out.
- The screen shows only complete updates.

## Latency

- Dolce asks for the next frame before it decodes the current one. This saves one round trip per frame.
- The device draws the pointer, so the pointer does not wait for the network.
- Pixels unpack while they arrive, on their own thread, directly into memory that the GPU reads.
- TCP sends each input event immediately, and Wi-Fi treats the traffic as interactive video.
- The display runs at up to 120 Hz.

## Requirements

- iOS or iPadOS 26 or later
- Xcode 27 to build
- A Mac with Screen Sharing on: System Settings > General > Sharing

## Build

1. Create `Config/Local.xcconfig` with your team: `DEVELOPMENT_TEAM = YOURTEAMID`.
2. If necessary, add `PRODUCT_BUNDLE_IDENTIFIER = your.bundle.id` to the same file.
3. Open `Dolce.xcodeproj` and run the `Dolce` scheme.

## Controls

| Action | Trackpad mode | Direct Touch mode |
| --- | --- | --- |
| Move pointer | Drag one finger | Tap |
| Click | Tap | Tap |
| Right-click | Tap with two fingers | Tap with two fingers, or hold |
| Drag | Hold, then move | Drag one finger |
| Scroll | Drag two fingers | Drag two fingers |
| Zoom | Pinch | Pinch |
| Move the zoomed view | Drag three fingers | Drag three fingers |

Hardware keyboards, mice and trackpads also work. iPadOS keeps some shortcuts, such as Command-Space, for itself. Use the session menu to send them.

## Security

The login is encrypted. The standard VNC protocol does not encrypt the screen or key presses. Outside your own network, connect through a VPN. The password stays in the device Keychain.

## Licence

[MIT](LICENSE)
