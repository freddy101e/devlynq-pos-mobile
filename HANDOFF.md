# DevLynq POS mobile app — Handoff (pick up here)

**Last updated:** December 18, 2026, by Claude Code.

**In-app install (Dec 18, in source, not in an APK yet):** Update to x.y.z (launch notice, More banner, Settings → App updates) no longer opens the browser. A dialog downloads the APK with a progress bar (MB and %, Cancel) into the app's `cache/updates/` (`.part` until complete, size checked against the store's), then hands it to Android's installer through a `FileProvider` (`${applicationId}.updates`, `res/xml/update_paths.xml`); the user taps Update in Android's prompt (Android never allows a silent install). The first time, the app explains and opens Android's "Install unknown apps" page. **Android kills the app when that switch is turned on**, so a finished download of the same version is kept and reused: after the restart, Update goes straight to the installer. If the download fails: Try again, or Use the browser (the old way). New permission `REQUEST_INSTALL_PACKAGES`. Code: `lib/features/settings/app_update_install.dart`, native `AppUpdateBridge.kt` (channel `devlynq_pos/updates`). `flutter analyze` clean, 49 tests pass. **Checked on the Pixel 9 emulator** with a debug APK numbered 1.0.8 (`1.0.8+9`, 179 MB) offered by the local store: progress bar to 100%, the permission page, the app restart, and Android installed 1.0.8 over 1.0.7 (version code 9). **Not checked yet:** the reuse after the restart (written after that run; the emulator lost its link when it was set back to 1.0.7), and a real phone with a signed release APK.

**Update notice (Dec 18, in source, not in an APK yet):** Settings → App updates already had the installed version, Check for updates and Download (since 1.0.5). New: when the store offers a newer version, an **Update available** dialog (Later / Download) shows when the app opens, once per version per launch (also when a resume brings a newer one), and **More** shows an "Update available: x.y.z" banner under the profile card until it is installed. Code: `showAppUpdateDialog` and `AppUpdateBanner` in `lib/features/shell/home_shell.dart`; `downloadAppUpdate` and `canInstallAppUpdates` in `settings_screen.dart`. Also `PanelSection` now paints its card with a `Material`, so list rows show their tap ripple (debug builds flagged it on every screen). No server change. `flutter analyze` clean, 49 tests pass. **Checked on the Pixel 9 emulator against the local store**, which offered a test APK labelled 1.0.8: the dialog at launch, the More banner, and Settings → App updates. Reaches phones with the next APK (1.0.8); phones on 1.0.7 still update from Settings → App updates.

**1.0.7 built and uploaded on Operator → Mobile app (Dec 17, 03:27 UTC):** Make free, the loyalty card question and More → Search (below). `1.0.7+8`, permanent key (cert SHA-256 `fd23dfb8…91dbb3`), APK SHA-256 `f4997e6b…0aff984b`, 74,405,502 bytes; `https://pos.devlynq.com/api/devlynq/mobile-app` reports 1.0.7 and `/app/android` serves it. 49 tests pass. Phones on 1.0.6 get it from Settings → App updates. **Before: 1.0.6 built and uploaded (Dec 16).** **Drink add-ons (in 1.0.6):** when the store turns on Settings → Features → Drink add-ons, an add-on sheet follows the size (defaults preselected, required groups, Extra shot ×N, limits checked), cart lines show their add-ons and a tap changes them, lines with different add-ons stay apart, add-ons go out with the order (`addons: [{option_id, quantity}]`, the store works out the price) and come back when an order is reopened, order details show them, and the barista ticket prints after the sale receipt (not on a reprint) when the store turned it on. Needs the web POS commits of Dec 15 on the store. `flutter analyze` clean, `flutter test` 41/41 (new `test/drink_addons_test.dart`). Not tried on a phone yet.

**Rewards (Dec 16, in source, not in an APK yet):** when the store turns on Settings → Features → Rewards, cart lines get **Make free**: a sheet asks how many (whole units; fewer than the line splits it) and why (Birthday treat / Loyalty reward). The free line shows "Loyalty reward · Free (was $12.00)", costs nothing, and a tap reopens the sheet to change the reason or *Charge the regular price*. Free lines never merge with paid ones and go out as `complimentary_reason` with `unit_price` 0 (the store prices them). With the **loyalty card question** on (only between the store's dates), a sale paid in full first asks: Loyalty card received / given / Continue anyway / Back to the order, sent as `loyalty_card_status`. Not asked for holds or part payments. Reopened orders keep their free lines and answer; order details show the free tag and "Loyalty card: …". Needs the web POS commit `68af90eab` on the store. `flutter analyze` clean, `flutter test` 46/46 (new `test/rewards_test.dart`). **Checked on the Pixel 9 emulator against the local store:** 3× Mango Chamoyada, 1 made free as Loyalty reward → $24; paid cash, answered "received"; the store saved it paid, $24, card received, the free line at $0 with the regular $12 (test order deleted afterwards).

**Dec 12, 2026:** **1.0.4 released and live**; till counts by bills and coins, daily cash counts, full-screen closing with the cash breakdown.
**Repository:** `https://github.com/freddy101e/devlynq-pos-mobile`, branch `main`. Locally it is checked out at `C:\wamp64\www\mixsip-studio\mobile`, inside the web POS folder, which ignores it.
**Read with:** `README.md` (screens, printing, build and release steps). For the server side, see the web POS repository's `HANDOFF.md`, `DEVLYNQ_POS_GUIDE.md` and `docs/MOBILE_APP_PLAN.md`, one folder up.

This file says where the app stands right now. Any AI tool (Claude Code, Codex, ChatGPT) or developer reads it first, then updates it in the same commit as each finished piece of work.

---

## 1. Where things stand

| Area | State |
| --- | --- |
| Version | **1.0.7** (`1.0.7+8`, `appVersion` `1.0.7`), uploaded Dec 17: Rewards (Make free, card question) and More → Search; APK SHA-256 `f4997e6b…0aff984b`. Before: **1.0.6** (`pubspec.yaml` `1.0.6+7`, `appVersion` `1.0.6`), built Dec 16 with the drink add-on picker and the barista ticket. Same permanent key (`CN=DevLynq POS`, cert SHA-256 `fd23dfb8…91dbb3`); APK SHA-256 `d92d65eb…0a687d1b`, 70.9 MB (74,372,738 bytes). 41 tests pass. **Uploaded Dec 16** on the operator (copied over SSH and registered with `MobileApp::finishApk`, the same step as the upload page); `https://pos.devlynq.com/api/devlynq/mobile-app` reports 1.0.6. Phones on 1.0.5 get it from Settings → App updates once their store reports it (stores cache the panel's app for 10 minutes). Before: **1.0.5** (`1.0.5+6`), built Dec 14. It adds Settings → App updates. Signed with the permanent key (`CN=DevLynq POS`, cert SHA-256 `fd23dfb8…91dbb3`); APK SHA-256 `8194bd88…11edd993`, 70.8 MB. Analyzer clean, 36 tests pass. **Not uploaded yet:** the owner uploads it on Operator → Mobile app with version 1.0.5. Phones on 1.0.4 install it once by hand from `<store>/app/android`. 1.0.4 (Dec 12) had everything from Dec 11–12. |
| Live | **1.0.4 is the APK on `https://pos.devlynq.com` (Dec 12)**: staff get it from `/app/android` (file `DevLynq-POS-1.0.4.apk`, SHA-256 `f8b07f42…a7f76142`). Uploaded over SSH into `storage/app/private/mobile/` with its `.json` (same result as Settings → Mobile app). The 1.0.3 APK is kept in `~/backups` on the server. The live web server has the matching API (deployed the same day). The owner's phone still runs 1.0.3 until updated from `/app/android`. |
| Printer | The shop's printer is a **Rongta RP326**: ESC/POS, 80 mm, cutter, cash-drawer port, USB + serial + Ethernet. It shipped at `10.1.100.130`. On Dec 8 it was moved (its web page → Configure Interface) to **`192.168.18.200:9100`** on the shop network (`192.168.18.x`, router `192.168.18.1`), DHCP off, cabled to the router. **Tested Dec 8 and working:** a sample receipt, and a real sale's receipt printed automatically from the app on the emulator (order 261208-001, local store). **USB works on the owner's device with 1.0.3** (Dec 8; with 1.0.2 it picked a USB network adapter and the permission prompt got stuck). Cable: USB-A to USB-B printer cable plus a USB-C OTG adapter. Still to check: network printing from a real phone on the shop Wi-Fi. |
| Signing | Permanent upload key `%USERPROFILE%\.devlynq\devlynq-pos-upload.jks`; its password is in `android/key.properties`, with a copy in `%USERPROFILE%\.devlynq\`. **Neither is in git.** Every update must use this key, or phones refuse to install it over the old app. The owner should keep a backup. |
| Distribution | No Play Store for now. From Dec 14 (web POS `eb7d2674f`), upload the APK once on the operator panel, **Operator → Mobile app**, with its version; every enrolled store offers it and the app shows it under Settings → App updates. Before that, it was uploaded in each store's **Settings → Mobile app → Android app**. Staff download it from `https://<store>/app/android`. Android's Play Protect asks to scan it the first time. |
| Unreleased on `main` | The update notice at launch and the More banner, and the in-app download and install with a progress bar (Dec 18). Before that, `main` was 1.0.7. (Rewards and More → Search went out in 1.0.7; the More groups come from the store.) |
| Web/app alignment | Orders now uses themed cards and a visible date filter. Details has five tabs and a compact Total/Paid/Due summary. Native returns and installment create/edit/delete/pay reuse the new mobile API. Payment history uses friendly labels. Saved store palettes/corners refresh when the app resumes. |
| Tested | Browser preview (sale, Today, Orders, order edit history, data lists and forms, Settings, tablet, dark); Android emulator (link screen, icon, till counts by bills and coins and daily cash counts, network printing to the Rongta, auto-print after a sale); install from live on a real phone; USB printing to the Rongta on a real device. |
| Not tested yet | A full sale on a real phone, the camera barcode and QR scan on a real phone, Bluetooth printing, iOS. |

## 2. What the app is

- **One app for every store.** Staff link it to their store by scanning the QR code in Settings → Mobile app, or typing the address. They sign in with their store login. Each person sees only what their role allows.
- **Code:** Flutter 3.44, Riverpod 3, dio.
  - `lib/core/`: theme bound to the store's colours, API client, saved stores and sign-in.
  - `lib/features/`: link, sign-in, shell, POS, orders, register, clock, reports, data lists and forms, settings.
  - `lib/printing/`: ESC/POS over Bluetooth/USB. The native side is `android/app/src/main/kotlin/com/devlynq/devlynq_pos/`.
- **The server API** is `/api/mobile/v1` in the web POS repository (`routes/api/mobile.php`). Keep it backward compatible: phones run old versions for a while. A breaking change goes into `/v2`.
- **Branding:** the DevLynq logo is in `assets/branding/`. Icons are regenerated with `dart run flutter_launcher_icons`.

## 3. History

| Commit | What |
| --- | --- |
| `ab0860c` | App version 1: link, sign-in, POS, Today, Orders, register, my shift, reports, data lists and forms, settings, printing. |
| `97742f1` | `DEV_HOST`, so the Android emulator can reach a local store at `10.0.2.2`. |
| `d144231` | README: how staff download the APK from the store. |
| `f4dff3d` | Release builds signed with the permanent DevLynq POS key. |
| `f57d708` | DevLynq logo as the app icon (Android, iOS, web) and on the Link and launch screens. |
| `3f865eb` | Link screen redesign: the logo on a white tile over a soft blue wash. |
| `f116174` | Version 1.0.1. |
| Dec 15 | Drink add-ons (`lib/features/pos/addons.dart`, `addons_sheet.dart`), session `pos.features`, barista ticket printing (`ReceiptLayout.barista`). For 1.0.6. |
| Dec 16 | Rewards: `free_item_sheet.dart`, `CartLine.freeReason`, `CartController.makeFree`/`setLoyaltyCard`, `showLoyaltyCardDialog` in `pay_sheet.dart`, session `freeItemsOn`/`loyaltyCardsOn`, order details tags. Test `test/rewards_test.dart`. |
| (Dec 8) | `DEV_IP`: development builds can reach the local store from a real phone, not only the emulator. Made outside this Claude Code session and committed by Claude Code. |
| (Dec 8) | Version 1.0.2: **Network printers** (Settings → Printer → Network: IP + port, Save and print a test), with `test/network_printing_test.dart`. |
| (Dec 8) | Version 1.0.3: **USB printer fixes** in `UsbPrinterBridge.kt`. (1) The USB permission request is now mutable on Android 12+, so the answer reaches the app (it was stuck on "already in progress"). A prompt left unanswered stops blocking after 30 s. (2) Network adapters, hubs, storage and input devices are no longer listed as printers; printer-class devices are listed first; USB serial (CDC-ACM) printers are supported. |
| (Dec 11) | **Order edit history** on the order screen (`lib/features/orders/order_history.dart`). It reads `GET /api/mobile/v1/orders/{id}/history` (added to the web POS the same day). An "Edit history" row ("Edited 2 times · Last edit …") shows only when the order has edits; it opens a screen with each edit (number, time, who, Web/App/System), its changes worded like the web's History tab (added, removed, quantity, price, customer/type/name/discount/coupons/shipping/taxes/total), and the items before and after. Covered by `test/order_history_test.dart`. Checked in the browser preview against the local store with two test edits, removed afterwards. Not in an APK yet; no version bump. |
| (Dec 11) | **Web POS changes of the day, in the app.** (1) Times follow the store's Settings → General → Date → Time Format (`time_format` in the store info): `formatTime()` / `formatHour()` in `lib/core/models.dart`, set from `main.dart`; stores that don't send it keep the phone's setting. (2) The order screen shows *Created …* and, once paid, *Paid …* (`paid_at`). (3) Edited orders get a history marker with the count in the orders list (`edit_count`, `EditedMark`). (4) Reports → *Count sales by: Order date / Payment date* (sends `date_basis` to the sales report). Needs the web POS with the same changes (commit `f3d3f65db`). Covered by `test/store_time_format_test.dart`; checked on the Pixel 9 emulator against the local store: order 261128-009 shows Created Nov 28, 4:29 PM / Paid Today, 7:22 PM and the edited marker; Today's sales $0 by order date, $44 by payment date. No version bump. |
| (Dec 12) | **Till counts by bills and coins, and daily cash counts**, like the web POS (web commit `991147068`). Opening and closing a register now count each bill and coin ($100, $50, $10, $5, $2, $1, 25¢: the store's list from `pos.cash_denominations` in the session, with that default for older servers): a row each with how many and the row amount, the total, and when closing the expected cash and over/short as you count. The Save button stays in view. It sends `counts` plus the total as `amount` (older servers read only the amount). Cash in/out still take a typed amount. **Cash register → calendar icon → Daily cash counts:** each till session opened or closed on a day (previous/next day, date picker): opening and closing totals with who and when, the bill and coin rows, expected, counted, over/short and the closing note. Needs the web POS endpoint `GET /api/mobile/v1/registers/daily-counts` and `pos.cash_denominations` (web commit of Dec 12, after `94ee05522`). `lib/features/register/cash_count.dart`; tests `test/cash_count_test.dart` and the updated `test/register_reconciliation_test.dart` (counts $58 and checks the request). **Checked on the Pixel 9 emulator against the local store (Dec 12):** closed Till 1 counting $75 against $76 expected ($1 short, red, in the sheet, the result dialog and the daily list); reopened by counting $76 including four 25¢; closed again counting $76 exactly ("Even", green); reopened at $76 (Till 1 is left open at $76, as before). Daily cash counts showed today's sessions with times and who, the bill and coin rows, a typed (not counted) older opening, and the previous day (Fri, Dec 11). The keyboard's Next moves from row to row. The close dialog now words over/short the same way ("$1.00 short", "Even") instead of "-$1.00". No version bump. |
| (Dec 12) | **Closing a till is a full screen** (`lib/features/register/close_register_screen.dart`), as in the original Mix & Sip app, so the cashier can balance it: (1) *Cash that should be in the drawer*, the expected cash, with when and by whom it was opened and the number of orders; (2) *How the drawer adds up*: opening cash + cash sales − change given − cash refunds + cash in − cash out = expected (change and refunds only when there are any; "Other cash" only if something else moved cash); (3) *Not in the drawer*: card, transfer and other non-cash payments by type, and all sales; (4) *Count the drawer*: the bill and coin rows and a note. Every total is closed by default and opens to show its entries (order, time, who, note; the opening's bill and coin rows). A bar at the bottom shows *Counted* and over/short (or "Count the drawer below") with **Close register**; closing with nothing counted asks first. Opening a till stays a bottom sheet. Reads `GET /api/mobile/v1/registers/{id}/closing-summary` (web POS, Dec 12); if it can't be loaded the screen still counts against the till's balance. The count rows are shared (`CashCountFields`). Tests: `test/register_reconciliation_test.dart` (breakdown, opening cash out entries, count, request; nothing-counted prompt). **Checked on the Pixel 9 emulator (local store):** Till 1 expected $41 = opening $76 − cash out $35 (ice $10, expenses $25, each with time and who); opening rows $50×1, $10×2, $5×1, $1×1; counting $41 shows "Even" in green. Not yet seen on the emulator with real sales in the session (the server test covers cash vs card). Till 1 was left open. No version bump. |
| (Dec 14) | **Settings → App updates** (`AppUpdatesSection` in `lib/features/settings/settings_screen.dart`). It shows the installed version (`appVersion`) and the newest one the store offers: `latest_app` in `GET /api/mobile/v1/store`, read into `StoreInfo.latestApp` (`LatestApp` in `lib/core/models.dart`). **Check for updates** asks the store again. When a newer version is offered on Android, **Download x.y.z** opens the store's `/app/android` in the browser; the store sends it on to the operator panel's copy, and the user opens the file to install. The manifest got a `VIEW https` query so the browser can be opened on Android 11+. Tests: `test/app_updates_test.dart`. Analyzer clean, 36 tests pass. Needs the web POS commit `eb7d2674f` on the store. Released as **1.0.5**. Not yet checked on the emulator or a phone. |

**Dec 11, Codex — native order parity implemented:**

- Orders: themed cards, wrapping status filters, a visible date filter, and separate customer/table and date/cashier lines. Stale search/filter requests cannot replace newer results.
- Details: Details, Payments, Returns, Installments and History tabs; compact summary; wrapping long values; right-aligned amounts; friendly payment labels; explicit empty/error states.
- Returns: select remaining quantities, resellable/damaged condition, optional note and delivery refund, then payment type and confirmation. Installments: create/edit dates and amounts, delete unpaid entries, and take payments under existing open-register rules. Paid entries cannot be edited/deleted. Server abilities and permissions control actions; older servers do not advertise new writes.
- Appearance refreshes on resume using the saved web light/dark palettes and corners. The local API returned the default blue palette during checks; no store theme setting was changed.
- Verified: analyzer clean, 20 Flutter tests including 11 order UI/interaction tests, Android debug build installed on Pixel 9, and standard web build. Inspected the real local Orders list, details, Payments, Returns and return form; dismissed the form without submitting. No store transactions, real-phone update, signed release, live upload or push.

The first five came from the web POS repository's `mobile/` folder, history kept with `git subtree split`.

**Dec 11, Codex — transaction receipts and cash closing:**

- Payment, refund and paid-installment history offer document reprints. Successful payments/refunds/installments auto-print when a configured printer has auto-print enabled. Print failures are reported separately and never resubmit the saved transaction.
- Receipt endpoints enforce order access and child ownership. Amounts, timestamps and cashiers belong to the document. Full-order receipts remain compatible with older servers.
- Thermal receipts print receipt/store logos as bounded monochrome rasters over USB/Bluetooth/network. A rendered logo replaces the business name; missing/unusable images fall back to the name. No added packages or native changes.
- Closing a till shows expected cash, counted cash and over/short. Server reconciliation excludes non-cash methods from drawer cash and records new refunds against the cashier's own open till.
- Verification: clean analyzer, all 28 Flutter tests, Android debug build installed in the Pixel 9 emulator. Physical Rongta logo/payment/refund checks remain pending. Version/release remains 1.0.3+4.
- Matching backend: "Reconcile cash drawers and provide transaction receipts". Deploy its migration, balance repair command and rebuilt route cache before the signed 1.0.4 release. Nothing pushed or deployed.

## 4. Pending (priority order)

**Dec 16:** Rewards is in source only. After the store gets web commit `68af90eab` (release 1.0.3), raise the app to 1.0.7+8, build, and upload it on Operator → Mobile app (owner's go-ahead first). Not done: the card question when the rest of a partly paid order is paid from the order's Take payment.

**Dec 15:** raise the version to 1.0.6+7, build the signed APK and upload it on Operator → Mobile app (owner's go-ahead first). Then check on a phone: a drink with a required group, changing add-ons on a cart line, holding and reopening, printing the receipt and the barista ticket on the Rongta.

**Alignment checkpoint — Dec 11, Codex (updated after implementation):**

- The app receives the store's light/dark palettes and corners through `/api/mobile/v1/store`; Flutter builds its own theme. Web CSS, tab layouts and the separate Phosphor stylesheet are not shared with the app.
- The native order screen already shows items, totals, payment status, payment history, Take payment, Open in POS, print and void. Edit history, Created/Paid dates and edited markers are in source, released in 1.0.4 (Dec 12).
- **Implemented:** the five order sections, dedicated return/installment workflows, friendly payment labels, neutral cards and confirmation/permission states. Widget checks cover light/dark at 320/768 widths with larger text, cancellation, API errors and form validation.
- **Remaining:** real-device checks (server deployed and 1.0.4 live on Dec 12), and real-printer checks for the implemented payment/refund receipts and raster logos. Customer-account methods remain excluded from the native payment pickers, as in the existing Take payment sheet.

1. ~~**Release 1.0.4**~~ Done Dec 12 (live on `/app/android`). Install it on the shop phones from `https://pos.devlynq.com/app/android`, then do the real-phone test below.
2. **Real-phone test:** link by QR, a sale, the camera barcode scan, a Bluetooth printer, reprint, hold and open order.
3. **Cash drawer:** the Rongta has a drawer port. Add "open the drawer after cash sales" (ESC/POS `ESC p`) once a drawer is connected.
4. **Drink add-ons and modifiers.** Once they exist on the server (web HANDOFF §5, item 1), the POS needs a picker for them.
5. **Offline queue** (take orders without internet). Not started.
6. **iOS build:** it needs a Mac. Bluetooth printing needs a different plugin there; USB isn't possible.
7. **Play Store:** only if wanted later. It needs a store listing, privacy policy and screenshots.
8. **Known limits:**
   - products, procurements and users are edited on the website only;
   - photos don't show in the browser preview (CORS on `/storage`);
   - the first request after the local WAMP starts takes ~30 s.
   - with registers on, **Take payment** on an existing order needs the signed-in person to have a register open; otherwise the server answers "Open your cash register before taking a payment.", which the app shows as is (web POS change of Dec 11, commit `ad7e15085`). The payment then goes into that person's register under their name.

## 5. Rules (owner instructions)

- The app is called **DevLynq POS**. Never use the original upstream product name of the web POS anywhere.
- Never commit `android/key.properties`, `*.jks`, tokens or customer data.
- Push only when the owner says so.
- The owner signs in themselves. Don't type real passwords.
- Before any release:
  - bump the version in **both** `pubspec.yaml` and `appVersion`;
  - run `flutter analyze` (must be clean);
  - build with `flutter build apk --release` (no `DEV_HOST`);
  - check the signer is `CN=DevLynq POS`.

## 6. Before you hand off

1. Delete temp files you made.
2. Commit so `git status` is clean.
3. Update this file: the date, sections 1, 3 and 4.
4. If the server side changed, update the web POS repository's `HANDOFF.md` too, and commit there separately.
