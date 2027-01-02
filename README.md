# DevLynq POS — mobile app

One Flutter app for every DevLynq POS store. Staff link the app to their store, then sign in with their normal username and password. What each person sees depends on their role's permissions, the same as on the website.

**Repositories:**
- **This app:** `https://github.com/freddy101e/devlynq-pos-mobile` (branch `main`). Locally it is checked out inside the POS folder, at `C:\wamp64\www\mixsip-studio\mobile`, and the POS repository ignores this folder. Commit and push app changes from here.
- **The server side:** the POS repository, `https://github.com/freddy101e/devlynq-pos`. It holds:
  - `routes/api/mobile.php` (API `/api/mobile/v1`);
  - `app/Services/MobileApp.php` and `app/Http/Controllers/Mobile/`;
  - the **Settings → Mobile app** page;
  - the plan and decisions, in `docs/MOBILE_APP_PLAN.md`.
- An API change needs a commit in each repository.

## How a device finds its store

Each store is its own install, so its web address is its identity.

- **Scan:** Settings → Mobile app on the store's website shows a QR code (`devlynq://link?store=https://…`). In the app, tap **Scan the code**.
- **Type:** the store's address, for example `mixandsip.devlynq.com`. `https://` is added. Addresses ending in `.test` or `.local`, and IP addresses, use `http://` for local testing.

The app calls `GET /api/mobile/v1/store` and shows the store's name and logo to confirm. Then:
- the store's theme colors, light and dark, style the whole app;
- **More → Settings → Account & store** links more stores on the same device.

## Screens

| Area | What it does | Shown when the role has |
| --- | --- | --- |
| POS | Categories with stickers, search, camera barcode scan, sizes, cart, customer, hold, pay (cash/card/split, change), receipt | `devlynq.create.orders` |
| Today | Sales today vs yesterday, orders, average, open orders, sales by hour, top products, payments | `read.dashboard` |
| Orders | Themed cards, search/status/date filters; Details, Payments, Returns, Installments and History tabs; take payment, return items, manage/pay installments, open in POS, print and void | an orders read permission; mutations need matching permissions |
| Cash register | Open and close by counting bills and coins, cash in/out, daily cash counts | `devlynq.use.registers` (registers on) |
| My shift | Clock in/out and breaks, own person only | `devlynq.team.clock` |
| Reports | Sales by category, payments, low stock | report permissions |
| More | Products, categories, units, stock history, customers, groups, coupons, rewards, unpaid orders, instalments, payment types, suppliers, procurements, transactions, accounts, taxes, registers, users | each table's own read permission; create, edit and delete follow its other permissions |

**More → Settings** groups account and store linking, device preferences, and store setup. Taxes and tax groups share tabs, as do units and unit groups. More search still opens the matching page directly.

**Edited on the website only:** products, procurements and users. Their forms are too detailed for the app, so the app shows their lists and details only.

Return/installment controls require the Dec 11 mobile workflow API update. They use server-advertised abilities, so older servers hide unsupported writes. Confirmed mutations reuse the web's order, stock and register services. Saved store light/dark colors and corners refresh on resume; Flutter does not share web CSS. These changes are in source/debug builds until the next signed release.

## Printing

Receipts print to 58 mm or 80 mm ESC/POS printers three ways:
- **Bluetooth and USB** (Android only). The native code is `android/app/src/main/kotlin/com/devlynq/devlynq_pos/MainActivity.kt` and `UsbPrinterBridge.kt`, carried over from the original Mix & Sip app.
- USB lists only devices that look like printers: printer class first, then USB serial (CDC-ACM), then vendor-specific "possible printer" devices. Network adapters, hubs, storage and input devices are skipped. If none is found, the error lists what Android sees.
- **Network** (any phone, since 1.0.2). The app opens the printer's IP on port 9100 and sends the bytes (`lib/printing/network_send_io.dart`). Use it for printers with an Ethernet port, such as the Rongta RP326 (ESC/POS, 80 mm, cutter, cash-drawer port).
  - The phone must be on the same network as the printer.
  - A new printer often ships with a fixed IP from another network (the RP326 came as `10.1.100.130`). Set its IP to the shop's network first with the maker's tool, and check it on the self-test page (hold Feed while turning it on).
  - Covered by `test/network_printing_test.dart`.

The receipt layout comes from `GET /api/mobile/v1/orders/{id}/receipt`.

Set it up in **Settings → Printer**:
- pick Bluetooth, USB or Network (for Network, the IP and port, then **Save and print a test**);
- the paper width (80 mm = 48 characters per line);
- "Print after every sale".

Payment and refund documents use `GET orders/{order}/payments/{payment}/receipt` and `GET orders/{order}/refunds/{refund}/receipt` under `/api/mobile/v1`. Reprint from Payments, Returns or a paid Installment. Auto-print follows Printer settings after a successful mutation; failures leave the financial action saved and can be retried with Reprint. Receipts rasterize PNG/JPEG and other engine-supported logos within the paper width, with transparent areas printed white. A printed logo replaces the business name; a missing/unusable image falls back to the name. Deploy the matching server API before releasing this build. Cash register closing displays the server's expected/count/over-short values.

## Run and build

Flutter 3.44+ (installed at `%USERPROFILE%\develop\bin`).

```powershell
Set-Location C:\wamp64\www\mixsip-studio\mobile
flutter pub get
flutter analyze
flutter run                      # a connected Android phone or emulator
flutter build apk --release      # Android package in build\app\outputs\flutter-apk\
```

- **Against the local store** (WAMP must be running; development builds only):
  1. Build with `--dart-define=DEV_HOST=mixsip-studio.test`, for example `flutter run --dart-define=DEV_HOST=mixsip-studio.test`. In Android Studio, add that to the run configuration's "Additional run args".
  2. In the app, link `mixsip-studio.test` (or `10.0.2.2`).

  Requests to that site, and its product photos and logo, go to `DEV_IP`, with the Host header still naming the site. `DEV_IP` defaults to `10.0.2.2`, the emulator's name for the PC.
  - **On a real phone on the same Wi-Fi,** also pass `--dart-define=DEV_IP=<the PC's network address>`. WAMP only accepts the PC itself (`Require local`) until that site's settings allow the local network.
  - The first request after WAMP starts can take ~30 s.
- **Plain http:** debug builds allow it (see `android/app/src/debug/AndroidManifest.xml`); release builds need `https`.
- **Browser preview (no printing or camera):** `flutter build web`, then serve `build/web`.
  - For a preview that starts signed in, build with `--dart-define-from-file=<file>` holding `PREVIEW_STORE` and `PREVIEW_TOKEN`, a token from a `mobile:` sign-in.
  - Never commit that file or the built output.
  - Product photos won't show in a browser preview unless the store sends CORS headers for `/storage`; the phone app is not affected.

## Release checklist

- **Version:** bump `version:` in `pubspec.yaml` and `appVersion` in `lib/core/app_state.dart` (same value).
- **Breaking API changes:** add `/api/mobile/v2` and keep v1 working until devices update. Raise `DEVLYNQ_MOBILE_MIN_APP_VERSION` on the server to ask old apps to update.
- **Handing the app to staff (no Play Store for now):**
  1. Build it with `flutter build apk --release` (about 70 MB, `build\app\outputs\flutter-apk\app-release.apk`).
  2. Upload it in **Settings → Mobile app → Android app** on the store's website.
  3. Staff open `https://<store>/app/android` on their phone (or scan the code on that page) and install it.
- **Signing (since Dec 1, 2026):** release builds are signed with the DevLynq POS upload key (certificate SHA-256 `fd23dfb8…91dbb3`).
  - **Files, none of them in git:**
    - the key: `%USERPROFILE%\.devlynq\devlynq-pos-upload.jks`;
    - its settings and password: `mobile/android/key.properties`, with a copy in `%USERPROFILE%\.devlynq\key.properties`.
  - **To build on another PC,** copy both files there and set `storeFile` in `key.properties` to the key's path. Without them, `flutter build apk --release` stops with a message on purpose.
  - **Every update must use this same key,** or phones refuse to install it over the installed app.
  - **Keep a backup of the `.devlynq` folder** somewhere safe, for example a password manager or an encrypted drive. If the key is lost, staff must uninstall and reinstall to get updates.
- **App icon and logo:** the DevLynq "D" logo.
  - `assets/branding/` holds:
    - `logo.png`: transparent, shown on the Link screen;
    - `app_icon.png`: the logo on white, for the launcher, iOS and web;
    - `app_icon_foreground.png`: Android's shaped icon, on a white background.
  - After changing those files, run `dart run flutter_launcher_icons` (settings at the end of `pubspec.yaml`).
  - The Android 11-and-older launch screen uses `android/app/src/main/res/drawable-*/splash_logo.png`.
