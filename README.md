# CaptionFloat

CaptionFloat is a free, native iPadOS / iOS app that reads **Japanese closed captions** on the screen and shows a **Traditional Chinese (`zh-Hant`)** translation in a movable floating window.

It is built for watching Japanese films in the Netflix app. Everything runs on the iPad:

- Screen capture uses Apple’s ReplayKit broadcast extension
- Japanese text is read with on-device Vision OCR
- Translation uses Apple’s on-device Translation framework (iOS / iPadOS 18+)
- The overlay uses Picture in Picture, so you can drag and resize it over Netflix

There are **no API keys**, no paid translation service, and no Mac required after you follow the Windows steps below.

This repository is a Swift / SwiftUI Xcode project generated with [XcodeGen](https://github.com/yonaskolb/XcodeGen). GitHub Actions builds an unsigned IPA on a cloud Mac. You then sideload that IPA from Windows with Sideloadly, AltStore, or SideStore.

## What you need

- An iPad (or iPhone) on **iPadOS / iOS 18.0 or later**
- A Windows PC
- A free Apple ID
- A free GitHub account
- A USB cable for the first Sideloadly install
- Netflix, with Japanese closed captions turned on

A paid Apple Developer account is **not** required. Free Apple ID sideloads expire after 7 days; just reinstall with Sideloadly when that happens.

## 1. Put this project on GitHub

GitHub’s free macOS runners build the iPad app for you.

1. Create a GitHub account at [https://github.com](https://github.com) if you do not already have one.
2. Click **New repository**.
3. Name it `CaptionFloat`.
4. Set it to **Public** if you want unlimited free macOS build minutes. Private repositories also work, but they use your monthly free Actions quota.
5. Do **not** add a README, `.gitignore`, or license on GitHub. This project already has those files.
6. Upload the project:
   - Easiest on Windows: on the empty repo page, click **uploading an existing file**, drag in every file and folder from this project, then click **Commit changes**.
   - Or, if you use Git:

```bash
git init
git add .
git commit -m "Add CaptionFloat"
git branch -M main
git remote add origin https://github.com/YOUR_GITHUB_NAME/CaptionFloat.git
git push -u origin main
```

Keep the folder layout exactly as it is. The workflow looks for `project.yml`, `CaptionFloat/`, `CaptionFloatBroadcast/`, and `Shared/`.

## 2. Build the unsigned IPA on GitHub’s Mac

1. Open your `CaptionFloat` repository on GitHub.
2. Click the **Actions** tab.
3. If GitHub asks you to enable workflows, click **I understand my workflows, go ahead and enable them**.
4. Click **Build CaptionFloat IPA**.
5. Click **Run workflow** → **Run workflow**.
6. Wait until the job turns green. The first run can take several minutes while XcodeGen and Xcode start.
7. Open the finished run.
8. Under **Artifacts**, download **CaptionFloat-unsigned-ipa**.
9. Unzip that download. Inside you will find `CaptionFloat-unsigned.ipa`.

The IPA is **not** signed with an Apple certificate. Sideloadly will sign it with your free Apple ID in the next step. The GitHub job does stamp App Group entitlements onto the app and the broadcast extension so sideload tools can keep the shared container that carries captions from the screen-capture extension to the floating window.

If the workflow fails, open the red job and read the first error. The usual causes are a missing file after upload, or GitHub Actions being disabled for the repository.

## 3. Install from Windows with Sideloadly

1. On the iPad, open **Settings → Privacy & Security** and turn on **Developer Mode**. The iPad will restart. Confirm Developer Mode after the restart.
2. On Windows, install the latest [Sideloadly](https://sideloadly.io/).
3. Also install Apple’s **Apple Devices** app from the Microsoft Store, or iTunes from Apple. Sideloadly needs Apple’s USB drivers.
4. Connect the iPad with USB. Unlock it and tap **Trust** if asked.
5. Open Sideloadly.
6. Drag `CaptionFloat-unsigned.ipa` into Sideloadly.
7. Enter your free Apple ID.
8. Open Sideloadly’s advanced options if you see them:
   - Keep **app extensions** enabled. CaptionFloat cannot read the screen without `CaptionFloatBroadcast`.
   - Leave the bundle ID as `com.captionfloat.app` unless Sideloadly reports a conflict. If it does, change it to something unique such as `com.yourname.captionfloat`.
9. Click **Start** and wait until Sideloadly says the install finished.
10. On the iPad, open **Settings → General → VPN & Device Management**, tap your Apple ID, and tap **Trust**.

AltStore and SideStore also work. Use the same IPA, keep the broadcast extension, and refresh the app before the 7-day free signature expires.

### App Group note

CaptionFloat can pass captions through the App Group `group.com.captionfloat.shared`, but a free Apple ID sideload usually strips App Groups. From version 2 the broadcast extension also sends captions to the main app directly over a local link inside the iPad (`127.0.0.1:49173`). Version 4 keeps that link, ignores the overlay and player controls if they fall inside the capture area, and scrolls new caption lines in from the bottom. This needs no App Group and no network permission. On the Status card, **Connection method** shows `Local link (free Apple ID)` and **Broadcast extension** shows `Connected` while screen capture is running. Keep CaptionFloat open (or the floating window started) before starting the broadcast, so the app is ready to receive.

## 4. First launch: download the offline language packs

Apple’s Translation framework needs Japanese and Traditional Chinese on the device. This is free and does not use an API key.

1. Connect the iPad to Wi-Fi for this first setup.
2. Open **CaptionFloat**.
3. If iOS asks to download languages, accept.
4. If it does not ask, tap **Prepare Language Packs**.
5. If you still need to download them manually:
   - Open Apple’s **Translate** app
   - Download **Japanese** and **Chinese (Traditional)**
   - Or go to **Settings → Apps → Translate → Downloaded Languages**
6. Return to CaptionFloat. The language card should say that on-device translation is ready.

After the packs are installed, translation works offline.

## 5. Watch Netflix with floating Traditional Chinese subtitles

1. Open CaptionFloat.
2. Tap the red **broadcast** button.
3. Choose **CaptionFloat Capture**, leave the microphone off, and tap **Start Broadcast**. iOS shows a recording indicator while capture is running.
4. Tap **Start Floating Window**. A small Picture in Picture window appears.
5. Open **Netflix**.
6. Play a Japanese film or series.
7. Turn on **Japanese** closed captions / subtitles in the Netflix player.
8. Drag the floating window where you want it. Pinch to resize it.
9. The window should show Traditional Chinese as the Japanese captions change.

To stop:

- Tap **Stop Floating Window** in CaptionFloat, or close the PiP window
- Stop the broadcast from the red recording indicator, or start the broadcast picker again and stop it

## 6. Choose the subtitle position if OCR misses lines

Netflix Japanese closed captions are often **vertical text on the right side** of the screen. Other titles put horizontal subtitles along the bottom. The **Subtitle position** picker on the main screen (and in Settings) chooses where CaptionFloat looks:

- **Auto** (default): checks both the right-side vertical strip and the bottom of the screen, and uses whichever contains Japanese text.
- **Right vertical**: only the right side, for vertical Japanese captions.
- **Bottom**: only the bottom 26% of the screen.
- **Custom**: only the horizontal band set by the **Band top** and **Band bottom** sliders in Settings.

The yellow preview shows the area being read. **More accurate OCR** is on by default because it reads Japanese, including vertical Japanese, much more reliably. Turning it off lowers delay slightly but may misread characters.

Other live overlay controls in Settings:

- Font size, 14–38 pt
- Background colour and opacity (default: semi-transparent black)
- Text colour (default: white)
- Show or hide the original Japanese line above the Traditional Chinese translation

## How the low-delay pipeline works

1. `CaptionFloatBroadcast` receives screen frames from ReplayKit.
2. It keeps only about 4–5 frames per second and wraps each frame in `autoreleasepool` so the extension stays well under the 50 MB broadcast memory cap.
3. It crops immediately to the selected subtitle area (right-side vertical strip, bottom band, both in Auto, or the custom band).
4. A cheap pixel-difference check skips Vision OCR when the caption area has not changed.
5. When the area changes, on-device Vision OCR reads `ja-JP` text. Vertical columns are ordered right-to-left, overlapping or repeated OCR lines are dropped, and obvious noise such as timestamps is ignored. Traditional Chinese from the floating window itself, and Netflix controls such as 音訊和字幕 / 下一集, are discarded so they cannot freeze in the overlay. The window keeps a short history: new lines enter at the bottom and older lines move up, so the caption is read from top to bottom.
6. The Japanese string is sent to the main app over the local link (`127.0.0.1`), and also through the shared App Group when one is available.
7. CaptionFloat translates `ja` → `zh-Hant` with `TranslationSession` / `.translationTask`, using a small in-memory LRU cache so repeated lines appear immediately.
8. The translated text is drawn into sample-buffer frames and shown in a custom Picture in Picture window.

## Project layout

| Path | Purpose |
| --- | --- |
| `project.yml` | XcodeGen spec for the app and broadcast extension |
| `CaptionFloat/` | Main SwiftUI app, Translation, PiP overlay, settings |
| `CaptionFloatBroadcast/` | ReplayKit Broadcast Upload Extension |
| `Shared/` | Local-link (loopback TCP) IPC, optional App Group IPC, Darwin notifications, capture settings |
| `.github/workflows/build-ipa.yml` | Free macOS cloud build that produces `CaptionFloat-unsigned.ipa` |
| `scripts/validate_project.py` | YAML / plist / source checks used by CI |

Bundle IDs and the App Group are centralized so sideload tools can patch them:

- App: `com.captionfloat.app`
- Broadcast extension: `com.captionfloat.app.broadcast`
- App Group: `group.com.captionfloat.shared`

The broadcast extension Info.plist places `RPBroadcastProcessMode` = `RPBroadcastProcessModeSampleBuffer` directly under `NSExtension`, which ReplayKit requires.

## Troubleshooting

**The GitHub artifact is missing.**  
Wait for the green check, then download **CaptionFloat-unsigned-ipa** from that run’s Artifacts section. The downloaded file is a zip; unzip it to get the IPA.

**Sideloadly cannot see the iPad.**  
Unlock the iPad, tap Trust, try another cable, and confirm Apple Devices / iTunes is installed.

**The app icon appears, but it crashes or will not open.**  
Trust the developer certificate, confirm Developer Mode is on, and reinstall. Free certificates expire after 7 days.

**The broadcast picker does not list CaptionFloat Capture.**  
The extension was not installed. Reinstall and keep app extensions enabled.

**Capture starts, but the floating window never shows Japanese or Chinese text.**  
Confirm the Status card shows **Broadcast extension: Connected** while the broadcast is running, that Netflix Japanese captions are actually on, and that **Subtitle position** matches where the captions appear.

**iOS says translation languages are missing.**  
Download Japanese and Traditional Chinese as described in section 4, then tap **Prepare Language Packs**.

**The floating window disappears when you open Netflix.**  
Start the floating window **before** switching apps. iPadOS keeps Picture in Picture alive over other apps, including fullscreen video.

**Delay feels too high.**  
Use fast OCR, tighten the capture band around the captions, and keep the iPad cool. The pipeline is designed for roughly 200–250 ms frame sampling plus on-device OCR and translation time.

## Privacy

CaptionFloat does not create an account and does not send captions to a server. Screen frames are cropped and read on the iPad. Translations use Apple’s on-device models. Stop the broadcast when you are done watching.
