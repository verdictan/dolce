# Dolce

Dolce shows and controls a Mac from an iPhone or an iPad. It uses the VNC protocol and connects to Screen Sharing, which is a part of macOS. You do not install software on the Mac.

This document uses the rules of ASD-STE100 Simplified Technical English.

## Before you start

You must have:

- An iPhone or an iPad with iOS 26 or iPadOS 26, or a later version.
- A Mac on the same network.
- The user name and the password of an account on the Mac.

For High Performance mode, you must also have:

- A Mac with Apple silicon.
- A network that does not block UDP ports 5900 and 5901.

## Install Dolce

You must have Xcode 27 on a Mac.

1. Make the file `Config/Local.xcconfig`.
2. In this file, write `DEVELOPMENT_TEAM = YOURTEAMID`. Use the ID of your team.
3. If Xcode cannot sign the app, add `PRODUCT_BUNDLE_IDENTIFIER = your.bundle.id` to the same file. Use your own ID.
4. Open `Dolce.xcodeproj`.
5. Select your device.
6. Run the `Dolce` scheme.

## Connect to a Mac

1. On the Mac, open System Settings > General > Sharing.
2. Turn on Screen Sharing.
3. On your device, open Dolce.
4. If iOS asks for access to the local network, tap **Allow**.
5. Tap your Mac in the list. If the Mac is not in the list, tap **+** and type its address.
6. Type the user name and the password of your Mac account.
7. Select a mode.
8. Tap **Connect**.

Dolce keeps the Mac in the list. To connect again, tap the Mac. To change its data, tap the info button (ⓘ).

## Select a mode

| | Standard | High Performance |
| --- | --- | --- |
| Picture | Exact, but with fewer colors during motion | HEVC video with full color data (4:4:4) |
| Frame rate | The VNC server of the Mac sets the rate | A maximum of 120 frames per second |
| Mac screen | Stays on | Goes blank |
| Mac windows | Stay on the Mac screen | Move to a virtual display with the size of the Dolce window when you connect |
| Sound | Stays on the Mac | Comes from your device |
| Encrypted data | Login | Login, screen, sound and input |
| Mac | All Macs with Screen Sharing | Macs with Apple silicon |

Use High Performance mode for smooth motion and a short delay. Use Standard mode in these conditions:

- You must have an exact picture.
- The Mac screen must stay on.
- The network loses many packets.

## Control the Mac

### Gestures

| Action | Trackpad | Direct Touch |
| --- | --- | --- |
| Move the pointer | Drag one finger | Tap |
| Click | Tap | Tap |
| Right-click | Tap with two fingers | Hold, or tap with two fingers |
| Drag an object | Hold, then drag | Drag one finger |
| Scroll | Drag two fingers | Drag two fingers |
| Zoom | Pinch | Pinch |
| Move the zoomed picture | Drag three fingers | Drag three fingers |

To see this list in the app, tap **Options** > **Gestures**.

### Controls

The controls are on top of the picture.

| Control | Function |
| --- | --- |
| Disconnect | Stops the session |
| Keyboard | Shows the keyboard and the Mac keys |
| Mac Shortcuts | Opens Spotlight or Mission Control, goes to the previous app, copies your clipboard to the Mac, or locks the Mac |
| Options | Changes the pointer, the zoom, the color and the position of the controls |
| Hide Controls | Makes the controls small |

If the controls are on top of an item that you must see, drag them to a different corner.

You can also use a hardware keyboard, a mouse or a trackpad. iPadOS keeps some keyboard shortcuts for its own functions. An example is Command-Space. For these shortcuts, use **Mac Shortcuts**.

## Security

**WARNING: IN STANDARD MODE, ONLY THE LOGIN IS ENCRYPTED. OTHER PERSONS ON THE NETWORK CAN READ THE SCREEN DATA AND THE KEYS THAT YOU PRESS. IF YOU DO NOT CONTROL THE NETWORK, USE A VPN.**

High Performance mode encrypts the login, the screen, the sound and the input. Dolce keeps your password in the Keychain of your device.

## Decrease the delay

Wi-Fi causes most of the long delays. For a short time, an Apple device can stop its use of your network and use peer-to-peer Wi-Fi. AirDrop is an example of a function that uses peer-to-peer Wi-Fi. Data that arrives during this pause is late. An app cannot prevent the pause.

To find the pauses of the Mac:

1. On the Mac, open Terminal.
2. Type `ping` and the address of your router.
3. Look for times of more than 50 ms that occur at regular intervals.

To decrease the pauses:

1. Connect the Mac to the router with a cable. This removes the pauses of the Mac only.
2. On the iPhone or the iPad, open Settings > General > AirDrop and select **Receiving Off**. In our test, the result was not clear.
3. Set the 5 GHz channel of the router to 44 or 149. Peer-to-peer Wi-Fi uses these channels. We did not do a test of this step.

## Test results

We did these tests with an iPad Pro (M4), a MacBook Pro (M4 Pro) and Wi-Fi. The mode was High Performance.

| Measurement | Result |
| --- | --- |
| Frame rate with a large window in motion | 109 to 120 frames per second |
| Median delay, window in motion | 52 to 59 ms |
| Median delay, no motion | 48 to 56 ms |
| Delay of the slowest 5% in motion, with Wi-Fi pauses | Approximately 155 ms |
| Delay of the slowest 5% in motion, without Wi-Fi pauses | Approximately 65 ms |

The delay is the time from an input to the light on the iPad screen.

## How Dolce works

### Standard mode

- The Mac sends each change immediately. Dolce does not ask for each frame.
- The picture has 24-bit color without loss. When a large area moves, Dolce uses 15-bit color for that area. After the motion stops, the exact picture comes back in approximately 0.3 seconds.
- Dolce decompresses the data while the data arrives.

### High Performance mode

- The Mac makes a virtual display and sends it as HEVC video through UDP.
- If a packet is lost, the picture stops until a new key frame arrives. Dolce asks for the key frame immediately.

### The two modes

- Your device draws the pointer. Thus, the pointer does not wait for the network.
- Dolce shows only full updates.
- Metal draws the picture at the full resolution of the screen.

## Credits

Some functions use Apple extensions to VNC. These functions are High Performance mode, immediate updates, 15-bit color, scroll and clipboard. The protocol notes and the source code of [remotex](https://github.com/andrewtheguy/remotex) are the basis for this work. The new name of remotex is zdesk. It has the MIT license. Refer to [NOTICE](NOTICE).

Apple does not supply documents for these extensions. Thus, a macOS update can stop these functions.

## License

Dolce has the MIT license. Refer to [LICENSE](LICENSE).
