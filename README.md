# Dolce

See and control your Mac from your iPhone or iPad.

Dolce connects to Screen Sharing, which is part of macOS. You do not install anything on the Mac.

## What you need

- An iPhone or iPad with iOS 26 or iPadOS 26, or later
- A Mac on the same network
- The user name and password of an account on the Mac

## Connect

1. On the Mac, open **System Settings > General > Sharing** and turn on **Screen Sharing**.
2. Open Dolce on your device. If iOS asks for access to the local network, tap **Allow**.
3. Tap **Add Mac**. Under **On Your Network**, tap your Mac. If you do not see it, type its address.
4. Type the user name and password of your Mac account, then tap **Connect**.

Next time, tap the picture of the Mac to connect. To change or delete a Mac, tap its name.

All your Macs are in one grid. To find a Mac, type its name or address in the search field.

You can also connect without the first screen:

- Hold the Dolce icon and select the Mac.
- Say "Connect to Studio with Dolce" to Siri. Use the name of your Mac.
- Use the **Connect to Mac** action in Spotlight or in the Shortcuts app.
- Add the Dolce widget to the Home Screen or the Lock Screen, or the Dolce button to Control Center. Then select the Mac.

If the Mac is in sleep, Dolce tries to connect again two times, because a connection can wake a Mac. On the Mac, turn on **Wake for network access** in the Energy or Battery settings. Dolce does this only for a Mac that it connected to before.

## Control the Mac

Touch the picture to control the Mac directly. The pointer goes to your finger and follows it.

| To do this | On the picture |
| --- | --- |
| Move the pointer | Slide one finger |
| Click | Tap |
| Right-click | Tap with two fingers, or hold one finger and lift it |
| Drag an object | Hold one finger, then slide |
| Scroll in all directions | Slide two fingers |
| Zoom | Pinch |
| Move the zoomed picture | Drag three fingers |

Tap the small gray handle, or swipe it, to show the keyboard, shortcuts and **Disconnect**.

The Dolce keyboard is also a trackpad. It opens at the start of a session if no hardware keyboard is connected. If you close it, it opens again when you tap text on the Mac, such as a text field. You can also tap the keyboard button at the edge of the screen. On an iPhone in landscape, it has two halves, with the picture between them. The Mac changes the shape of its screen to fill the space.

| To do this | On the Dolce keyboard |
| --- | --- |
| Type | Tap a key |
| Move the pointer | Slide one finger over the keys |
| Scroll in all directions | Slide two fingers |
| Click | Tap **Click** or **Right** |
| Drag an object | Hold **Click** and slide a different finger |
| Type an accent, such as é | Hold the letter, slide to the accent and lift the finger |

The letters follow the language of your device: QWERTY, AZERTY, QWERTZ or Spanish. To use other places, open **Shortcuts > Keyboard Layout**, or tap the gear on the first screen.

The first launch opens a demo Mac and shows the gestures and the keyboard step by step. To practice again, tap the gear on the first screen and then **Open the Demo Mac**.

To see all gestures in the app, tap the gear on the first screen.

To see how well a session works, open **Shortcuts > Connection Details**. It shows the mode, the network, the time to the first picture, the frames per second, the picture delay, the time from a key to the next picture and, in High Performance mode, the video rate and the lost packets.

On an iPad, Apple Pencil draws and drags on the picture as soon as it touches the screen, and Dolce ignores your hand while you draw. If your iPad supports hover, the pointer follows the tip above the screen. To right-click, squeeze Apple Pencil Pro. For a Pencil with double tap, turn on **Shortcuts > Double-Tap Pencil to Right-Click**. Dolce obeys the Apple Pencil settings of iPadOS that turn off these actions. It does not send pressure, tilt or barrel roll to the Mac.

You can also use a hardware keyboard on an iPhone or iPad, and a mouse or trackpad on an iPad. When you connect a hardware keyboard, the Dolce keyboard closes. If iOS or iPadOS keeps a keyboard shortcut for itself, such as Command-Space, use **Shortcuts**.

### Your own shortcuts

To save a key combination, such as Shift-Command-4, open **Shortcuts > My Shortcuts**. It then appears in the **Shortcuts** menu.

If you type the name of a Mac app, the shortcut appears in **Shortcuts > App Shortcuts** with the other shortcuts of that app. Dolce has shortcuts for the Finder, Safari, Xcode, Final Cut Pro, Keynote and Terminal.

### Dictate and saved texts

To dictate, tap the microphone key of the Dolce keyboard or **Shortcuts > Dictate**, and speak. Dolce types each part on the Mac when it is final. Tap **Stop** or the key to end. Your device changes the speech into text itself, in the language of the device. The first time, iOS can download the language.

To type an address or a command with one tap, open **Shortcuts > Saved Texts > Edit Saved Texts** and save it. It then appears in **Saved Texts**. Do not save passwords there.

### Picture in Picture

To watch the Mac while you use other apps, open **Shortcuts > Picture in Picture**. Dolce keeps the connection while the small window is open, and closes the window when you return. The window has no control, and does not show the pointer.

### View only

To watch the Mac without control, open **Shortcuts > View Only**. Dolce then sends no keys, clicks or pointer movements. You can still zoom. To control the Mac again, tap the eye button.

### Two Macs on an iPad

On the first screen, open the menu of a Mac and select **Connect in New Window**. Each window shows one Mac. Open a Mac in only one window, because a second connection can stop the first one.

### External display

Connect a display to your iPhone or iPad and start a session. The Mac fills the external display, and your device stays the trackpad and keyboard. If two windows show Macs, the external display shows the one that you opened last.

### More than one display

In Standard mode with a hardware keyboard, the Mac shows all its displays side by side. To see one display, open **Shortcuts > Choose Display**. When the Dolce keyboard changes the shape of the Mac screen, one virtual display contains all windows, and this item does not show.

### Copy and paste

Copy and paste work in both directions, for text, formatted text, images and files.

- **From the Mac:** copy on the Mac as usual, with Command-C or **Shortcuts > Copy**. The content is then on your device.
- **To the Mac:** copy in an app on your device. Then use Command-V or **Shortcuts > Paste**. If iOS asks, tap **Allow Paste**.
- **Files from the Mac:** select them in the Finder and use **Shortcuts > Copy Files**. Then paste in an app on your device, such as Files. The Mac does not send files with a usual copy.
- **Text in a picture or a video:** open **Shortcuts > Copy Text from Picture** and select the text. This needs a device with Live Text.
- **From the Share menu:** in a different app, tap **Share > Dolce** and select the Mac. Then open Dolce. It connects, puts the text, link or files on the clipboard of the Mac and shows **Paste**. Content that you do not send goes away after one day.
- **Files to the Mac:** copy them in the Files app and paste in a Finder window. On an iPad, you can also drag them onto the picture of the Mac. Dolce clicks there and pastes them. Dolce keeps a copy in `/private/tmp` on the Mac, and macOS deletes it later.

## Modes

Dolce uses High Performance mode when it can. If not, it uses Standard mode and tells you.

| | High Performance | Standard |
| --- | --- | --- |
| Best for | Smooth motion and short delay | An exact picture, or a poor network |
| Works with | Macs with Apple silicon | All Macs with Screen Sharing |
| Mac screen | Goes blank | Goes blank when the Dolce keyboard opens. With a hardware keyboard, it stays on |
| Sound | Plays on your device | Plays on the Mac |
| Encrypted | Login, screen, sound and input | **Login only** |

In Standard mode, the Mac sends only the pixels that your device can show. If you zoom in, it sends more detail.

To always use Standard mode, edit the Mac and select **Standard**.

If the picture is slow, edit the Mac and select **High Performance**.

If a Mac accepts the connection but sends nothing for 15 seconds, Dolce stops and tells you to turn Screen Sharing off and on again.

If you go to a different app without Picture in Picture, Dolce keeps the connection for approximately 30 seconds. iOS does not let it stay longer. After that, Dolce connects again when you return.

High Performance mode needs UDP ports 5900 and 5901 open on your network. If the video does not arrive in 5 seconds, Dolce uses Standard mode. This occurs, for example, when two devices connect through the same VPN gateway. If you use a Tailscale subnet router, install Tailscale on the Mac and use the Tailscale address of the Mac in Dolce.

## Security

> [!WARNING]
> Standard mode encrypts only the login. Other people on the network can read your screen and the keys that you press. If you do not control the network, use a VPN.

Dolce keeps your password in the Keychain of your device. It also saves the last picture of the Mac screen on your device. If you delete the Mac, Dolce deletes the picture.

To protect your Macs, tap the gear on the first screen and turn on **Require Face ID or Passcode**. Dolce then asks before it connects to a Mac or shows its login.

To see the same Macs on all your devices, turn on **Sync Macs with iCloud** on each device. iCloud gets the name, address and user name of each Mac. It does not get the passwords and the pictures, so each device asks for the password one time.

Refer to [PRIVACY.md](PRIVACY.md) for more.

## If the picture is slow

Short Wi-Fi pauses cause most long delays. Try these steps:

1. Connect the Mac to the router with a cable.
2. On your device, open **Settings > General > AirDrop** and select **Receiving Off**. This does not always help.

## Build from source

You need Xcode 27.

1. Make the file `Config/Local.xcconfig` with this line. Use your own team ID.

   ```
   DEVELOPMENT_TEAM = YOURTEAMID
   ```

2. Open `Dolce.xcodeproj`, select your device and run the `Dolce` scheme.

If Xcode cannot sign the app, add `APP_ID = your.bundle.id` to the same file. Use your own ID. The app, the widget, the share extension and their App Group use it.

To run the unit tests, select an iPhone simulator and press Command-U.

## Measure the performance

**In the app:** in a session, select **Shortcuts > Connection Details**. **Picture delay** is the time from the arrival of a picture to its appearance on the screen. It shows only on a device, not in the simulator.

**With Instruments:** Dolce marks each stage of a picture with a signpost. Connect your device, start a session, and record:

```
xcrun xctrace record --template 'Time Profiler' --device 'YOUR DEVICE NAME' --attach Dolce --time-limit 30s
```

Open the `.trace` file. The **Points of Interest** track shows these intervals:

| Interval | Stage |
| --- | --- |
| Decode | VideoToolbox decodes one strip |
| Compose | Dolce waits for the other strips of the frame |
| Convert | The GPU converts the strips to RGB |
| Update | Dolce reads and decodes one update in Standard mode |
| Draw | Dolce draws the picture and the pointer |
| Presented | The picture is on the screen, with the picture delay |

**With benchmarks:** these tests measure the video path without a Mac. Use the Release configuration.

```
xcodebuild test -project Dolce.xcodeproj -scheme Dolce -configuration Release ENABLE_TESTABILITY=YES -destination 'platform=iOS Simulator,name=iPhone 17' -only-testing:DolceTests/Benchmarks | grep -E 'BENCHMARK|average'
```

## Release a version

Each push to `main` makes a build in Xcode Cloud and sends it to TestFlight. A version tag sends that build to App Review.

Apple accepts no build with the number of an approved version. Thus, each build compares `MARKETING_VERSION` with the approved versions in App Store Connect. If the number is not higher, the build uses the subsequent number: after the approval of `1.1`, the builds have version `1.2`. The number in the repository does not change.

1. In each file of `ci_scripts/WhatsNew`, write the version of the TestFlight build on the first line and the changes below it. The App Store gets the file of its language, or `en.txt` if there is none.
2. Push to `main` and test the build in TestFlight.
3. Push the tag of that version, for example `v1.2`, on the same commit.

To use a different number, for example `2.0`, set `MARKETING_VERSION` in the Xcode project.

The two Xcode Cloud workflows, for `main` and for the tags, must have the environment variables `ASC_KEY_ID`, `ASC_ISSUER_ID` and `ASC_PRIVATE_KEY`.

## Credits

Dolce uses Apple extensions to VNC that Apple does not document. A macOS update can stop some functions, such as High Performance mode.

The work on these extensions is based on [remotex](https://github.com/andrewtheguy/remotex), now named zdesk. Refer to [NOTICE](NOTICE).

## License

MIT. Refer to [LICENSE](LICENSE).
