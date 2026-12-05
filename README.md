# ExtraDisplay

ExtraDisplay is a native macOS prototype that uses WebRTC to stream a Mac display to a Tesla browser over the Wi-Fi network created by Internet Sharing. It also forwards Tesla taps back to macOS as left-clicks.

Use your Tesla car display as external monitor for your MacBook!

## What this build does

- Native SwiftUI macOS app
- Uses the app as a local signaling and control server
- Uses WebRTC between a Mac sender page and the Tesla viewer page
- Lets the Tesla browser view the stream from `http://<mac-ip>:8080`
- Converts taps on the Tesla page into macOS click events
- Includes an experimental `CGVirtualDisplay` path for software-created extra displays
- Helps the user check Screen Recording and Accessibility permissions

## What this build does not yet do

- It does not make `car.display` resolve automatically on every hotspot setup
- It does not yet create the sender video natively inside the macOS app process
- The `CGVirtualDisplay` path is experimental and may create a display object before macOS surfaces it as an active display

The current media pipeline uses a browser sender page on the Mac because WebRTC is browser-native and gives much lower latency than image polling. The long-term architecture is still the one you outlined: Internet Sharing plus a software virtual display plus WebRTC.

## Build

```bash
cd ExtraDisplay
swift build
./create_app_bundle.sh
```

The app bundle is created at `dist/ExtraDisplay.app`.

## Usage

1. Connect the iPhone to the Mac over USB and enable Personal Hotspot.
2. In macOS, enable Internet Sharing from `iPhone USB` to `Wi-Fi`.
3. Launch `ExtraDisplay.app`.
4. Grant Accessibility permission if you want touch-click forwarding.
5. Press `Start`. ExtraDisplay will open a sender page in your Mac browser.
6. If you want a software-only extra monitor, create the experimental virtual display first.
7. In the sender page, click `Share Display` and choose the screen you want the Tesla to see.
8. In the Tesla browser, open the URL shown by the app, typically `http://<mac-ip>:8080`.

## Notes

- This is a prototype intended for local use on your own Mac.
- This version is WebRTC-first and is designed around Tesla browser support for real-time browser media.
