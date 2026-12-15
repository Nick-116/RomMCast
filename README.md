<div align="center">
  <img src="docs/img/icon.png" width="160" alt="RomMCast icon">

  <h1>RommCast</h1>

  <p><strong>A native client for <a href="https://github.com/rommapp/romm">RomM</a>, for Mac, iPhone, iPad and Apple TV.</strong><br>
  Browse your RomM library and stream your games with hardware video decoding and real game controller support.</p>

  <p>
    <img alt="License" src="https://img.shields.io/badge/license-AGPL--3.0-8B6BFF?style=flat-square">
    <img alt="Platforms" src="https://img.shields.io/badge/platforms-macOS%20%7C%20iOS%20%7C%20iPadOS%20%7C%20tvOS-4FC3FF?style=flat-square">
    <img alt="Swift" src="https://img.shields.io/badge/Swift-SwiftUI-F05138?style=flat-square&logo=swift&logoColor=white">
    <img alt="RomM" src="https://img.shields.io/badge/RomM-5.5%2B-B44BFF?style=flat-square">
    <a href="https://testflight.apple.com/join/AKds1yu7"><img alt="TestFlight" src="https://img.shields.io/badge/TestFlight-join%20the%20beta-B44BFF?style=flat-square&logo=apple&logoColor=white"></a>
  </p>

  <p>
    <a href="#features">Features</a> •
    <a href="#install">Install</a> •
    <a href="#controllers">Controllers</a> •
    <a href="#build-from-source">Build</a> •
    <a href="https://nick-116.github.io/RommCast/privacy.html">Privacy</a> •
    <a href="https://nick-116.github.io/RommCast/support.html">Support</a>
  </p>

  <img src="docs/img/mac-home.jpg" width="900" alt="RomMCast on the Mac">
</div>

> [!NOTE]
> RomMCast is an **unofficial** client. It is not made, endorsed or supported by the RomM project.
> "RomM" and the RomM logo belong to the RomM project; RomMCast uses the name only to say what it connects to.
> Its look, design tokens and platform artwork come from RomM ([AGPL-3.0](https://github.com/rommapp/romm/blob/master/LICENSE)). Thank you to everyone who builds RomM.

I built this client (With Claude!) specifically for the Apple TV's at my house, so I could play games with family, directly streaming from my RomM server. At the point of building this, there is no other client that supports the new RomM webstreaming functionality, so I built my own. I also had some issues with controller mapping on the web portal for RomM, so I built this app to handle the controller mapping by itself. I am in the RomM Discord if anyone has any questions.

## Features

- **Your library, RomM-style.** Home shelves (continue playing, recommended, recently added), platforms, collections,
  search and full game pages, in RomM's own design language.
- **Native streaming.** Plays games through RomM's [emulator streaming](https://docs.romm.app/latest/using/emulator-streaming/):
  H.264 video decoded on the GPU, Opus audio and low-latency input, with no browser tab in the way.
- **Real controllers.** Xbox, PlayStation, Switch Pro and MFi pads everywhere, plus generic USB and Bluetooth gamepads on the Mac.
  Several controllers can play at once.
- **Safe sign-in.** Uses RomM's device-code pairing: you approve the device in RomM, and the app never sees your password.
  On Apple TV, scan a QR code with your phone.
- **Keeps your progress.** *Save and Exit* returns the session to RomM with your progress saved. Quitting or backgrounding
  the app does the same, and a session left behind by a crash is released at the next launch.
- **Pause menu anywhere.** Hold **Start + Select** (or **Home**) on a controller, press **Esc** on the Mac, press **Back** on
  the Siri Remote, or tap the pause button on iPhone and iPad.

<div align="center">
  <img src="docs/img/iphone-1.jpg" width="200" alt="iPhone home">
  <img src="docs/img/iphone-2.jpg" width="200" alt="iPhone game page">
  <img src="docs/img/iphone-4.jpg" width="200" alt="iPhone platforms">
  <br><br>
  <img src="docs/img/tv-home.jpg" width="820" alt="RomMCast on Apple TV">
</div>

## Install

| Platform | Get it |
| --- | --- |
| Mac, iPhone, iPad, Apple TV | **TestFlight beta:** [join the public beta](https://testflight.apple.com/join/AKds1yu7) |
| Build it yourself | See [Build from source](#build-from-source) |

**Requirements:** a RomM 5.5+ server with emulator streaming set up, with the streaming containers served on the same
origin as RomM (for example at `/streaming` and `/streaming2`); macOS 14, iOS/iPadOS 17 or tvOS 17 or later.

## Controllers

| | Mac | iPhone / iPad | Apple TV |
| --- | :---: | :---: | :---: |
| Xbox, PlayStation (DualShock 4, DualSense), Switch Pro, Joy-Con, MFi | ✅ | ✅ | ✅ |
| Other USB / Bluetooth gamepads (8BitDo, Logitech, PowerA, retro USB pads…) | ✅ via [SDL GameControllerDB](https://github.com/mdqinc/SDL_GameControllerDB) | Only if iOS supports it | Only if tvOS supports it |
| Siri Remote | | | Menus and pause menu |

On the Mac, if a pad's buttons are wrong, add a mapping line for it (from the database or
[SDL2 Gamepad Tool](https://generalarcade.com/gamepadtool/)) to
`~/Library/Application Support/RomMCast/gamecontrollerdb.txt`; your lines override the bundled ones.
If your server gives this client more than one player slot, each controller becomes its own player.

## Build from source

You need Xcode 16+ and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```bash
cp Config/Signing.local.xcconfig.example Config/Signing.local.xcconfig   # add your Apple team ID
xcodegen generate
xcodebuild -project RomMCast.xcodeproj -scheme RomMCast -configuration Debug -derivedDataPath build build
open build/Build/Products/Debug/RomMCast.app
```

The iPhone/iPad and Apple TV apps are the `RomMCast-iOS` and `RomMCast-tvOS` schemes. App icons are generated from
`Branding/rommcast-logo-source.png` with `python3 Branding/generate_icons.py` (needs Pillow).

## Privacy

RomMCast collects nothing. It talks only to the RomM server you enter, keeps your sign-in token in the Keychain, and has
no analytics, ads or tracking. Read the full [privacy policy](https://nick-116.github.io/RommCast/privacy.html).

## Support

Found a bug or have an idea? [Open an issue](https://github.com/Nick-116/RommCast/issues). The
[support page](https://nick-116.github.io/RommCast/support.html) covers common fixes.

## Credits

- [RomM](https://github.com/rommapp/romm): the server this app talks to, and the source of its design and of the
  platform icons and artwork it loads from your server (AGPL-3.0).
- [SDL_GameControllerDB](https://github.com/mdqinc/SDL_GameControllerDB) (zlib): community controller mappings in
  `Resources/gamecontrollerdb.txt`.
- [SwiftDraw](https://github.com/swhitty/SwiftDraw) (zlib): draws RomM's SVG platform icons on iPhone, iPad and Apple TV.
- [Selkies](https://github.com/selkies-project/selkies) and [linuxserver.io](https://www.linuxserver.io/): the streaming
  protocol and the webstation container RomM streams through.

## License

[GNU Affero General Public License v3.0](LICENSE), the same license as RomM.
The RomMCast name, logo and app icon (in `Branding/`) are this project's own.
