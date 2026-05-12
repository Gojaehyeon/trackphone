# Trackphone

Turn your iPhone into a full-featured trackpad for your Mac.

- 1-finger move / tap / drag
- 2-finger scroll / pinch-zoom / rotate / right-click
- 3-finger swipe (Mission Control, Spaces, Look Up)
- 4-finger pinch → Launchpad / Show Desktop
- Auto-discovery over Wi-Fi (Bonjour)
- Personal-use build — no developer account or distribution required

## Run it

```bash
./setup.sh
```

That installs `xcodegen` if missing, generates `Trackphone.xcodeproj`, and opens it.

In Xcode:

1. **TrackphoneMac target** → *Signing & Capabilities* → pick your Personal Team. Cmd+R.
   - On first launch, the app will prompt for **Accessibility permission**. Grant it in System Settings → Privacy & Security → Accessibility. Restart the Mac app once after granting.
2. **TrackphoneIOS target** → same: pick your Personal Team. Plug in your iPhone, select it as the run destination, Cmd+R.
   - iOS will ask for **Local Network permission** on first launch — allow it.
3. On the iPhone, your Mac shows up in the list. Tap it. You're in.

## Architecture

```
iPhone (UIKit multi-touch surface)
   │  UDP / JSON / Bonjour
   ▼
Mac (Network.framework listener)
   ▼
GestureEngine — interprets touch streams
   ▼
EventInjector — CGEvent + private gesture API
   ▼
macOS input system
```

- `Shared/TouchPacket.swift` — wire format
- `Mac/Networking/` — Bonjour publisher + UDP receiver
- `Mac/Input/EventInjector.swift` — CGEvent injection (public + private gesture fields)
- `Mac/Input/GestureEngine.swift` — touch stream → gesture intent
- `iOS/TrackpadView.swift` — multi-touch capture (`UIView`)
- `iOS/Networking/` — Bonjour browser + UDP sender

## Notes

- **Private API** (`kCGEventGesture` = 29, fields 110/113/132) is used for pinch / rotate / swipe. These field numbers are stable across recent macOS versions but Apple can change them at any major update. If a specific gesture stops working, adjust `EventInjector.GestureField`.
- For free Apple ID signing, the iOS app expires every 7 days — just re-run from Xcode.
- The Mac app is **not sandboxed** because `CGEvent` injection requires it. Don't ship this without re-evaluating.
- Latency on 5 GHz Wi-Fi ≈ 5-15 ms. If you want sub-ms latency, swap UDP for a Peertalk-style USB tunnel.
