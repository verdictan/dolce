# Dolce

Dolce is a VNC viewer for iPhone and iPad. It connects to the Screen Sharing server that is built into macOS. The Mac needs no extra software.

## Two modes

| | Standard | High Performance |
| --- | --- | --- |
| Picture | Lossless, except during motion | HEVC video with full colour detail (4:4:4) |
| Frame rate | Set by the Mac's VNC server | Up to 120 frames per second, as the screen of your device permits |
| The Mac's own screen | Stays on | Goes blank, and the windows move to a display that fits your device |
| Sound | Stays on the Mac | Plays on your device |
| Encryption | Login only | Login, screen, sound and input |
| Mac | Any Mac with Screen Sharing | Apple silicon |

To change the mode, swipe left on the Mac in the list, tap Edit and set High Performance.

On an iPad Pro (M4) and a MacBook Pro (M4 Pro) over Wi-Fi, with a large window in constant motion, High Performance showed 109 to 119 frames per second. The median time from input to light on the iPad screen was 57 to 59 ms, and 48 to 56 ms on a still screen.

## Quality in Standard mode

- Pixels are lossless, 24-bit colour, never JPEG.
- While a large area moves, Dolce uses 15-bit colour to keep the picture fast. Exact pixels replace it about 0.3 seconds after the motion ends.
- Metal draws the desktop at the full resolution of the device. It uses exact pixels at 1:1, Catmull-Rom when you zoom in and area sampling when you zoom out.
- The screen shows only complete updates.

## Latency

- In Standard mode, the Mac pushes each change immediately. Dolce does not have to ask for frames.
- In High Performance mode, video comes over UDP. After a lost packet, the picture waits for a new key frame, which Dolce requests immediately. On a network that loses many packets, use Standard mode.
- The device draws the pointer, so the pointer does not wait for the network.
- Pixels unpack while they arrive, on their own thread, directly into memory that the GPU reads.
- TCP sends each input event immediately, and Wi-Fi treats the traffic as interactive video.
- The display runs at up to 120 Hz.

## Get the lowest delay

Wi-Fi causes most of the slowest responses. Apple devices leave your network for short times to use peer-to-peer Wi-Fi, for example for AirDrop. In our test, the Mac paused for about 100 ms twice each second, and the iPad paused for about 85 ms once each second. An input or a picture that meets a pause arrives late. An app cannot prevent these pauses. When they stopped, the slowest 5% of responses in motion went from about 155 ms to about 65 ms.

To see the pauses of the Mac, run `ping` from the Mac to your router and look for regular jumps above 50 ms. A wired connection for the Mac removes its part. Both devices must stay on the network to remove all of the pauses. 5 GHz channel 44 or 149 on the router can help, because peer-to-peer Wi-Fi uses these channels. We did not test that.

## Requirements

- iOS or iPadOS 26 or later
- Xcode 27 to build
- A Mac with Screen Sharing on: System Settings > General > Sharing
- For High Performance: UDP ports 5900 and 5901 open between the Mac and the device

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

High Performance encrypts the screen, sound and input. Standard mode encrypts only the login, so connect through a VPN outside your own network. The password stays in the device Keychain.

## Credits

High Performance, the push message, the 15-bit encoding, scrolling and the clipboard use Apple extensions to VNC. Dolce implements them from the protocol notes and source code of [remotex](https://github.com/andrewtheguy/remotex), now named zdesk (MIT licence, see [NOTICE](NOTICE)). Apple does not document them, so a macOS update can change them.

## Licence

[MIT](LICENSE)
