# Feature 2: POS billing: completion report

## What was verified, and what was not

No Flutter SDK was available where this was written (only a Dart SDK).

| Check | Result |
|---|---|
| `dart format` on all new/changed POS files | done |
| `dart run tool/check_imports.dart` (layering) | passes |
| POS domain + cubit tests (126 tests) on the Dart VM with the project's own fakes | **pass** |
| `flutter analyze` | **not run** |
| Widget tests, DB tests, PDF renderer test | written, **not run** |
| Android / iOS builds | **not run** |
| Real camera, Bluetooth and printer hardware | **not tested** |

Files that depend on Flutter/plugins and were never compiled: everything in
`lib/features/pos/presentation/{pages,widgets}`, `lib/features/pos/data/*`
(except TCP/routing, which compile on plain Dart), `lib/app/di/register_pos.dart`
and the router/sales/settings edits. Run `flutter pub get`, `flutter analyze`
and `flutter test` first; expect a few small API fixes there.

Plugin APIs written from memory and most likely to need adjusting:
`mobile_scanner` (`MobileScannerController`, `torchState`, `errorCode`),
`print_bluetooth_thermal` (`pairedBluetooths`, `macAdress`, `writeBytes`),
`printing` (`Printing.layoutPdf`).

## Behaviour

* **Entry**: Sales page shows "New sale" (unchanged) and "POS billing"; the
  setting *Default billing mode* decides which is the filled button.
  Also in More → Operations and Settings → POS billing. The POS route is
  full-screen (`/pos`), outside the tab shell, so leaving it closes the camera.
* **Scanning**: `mobile_scanner`; EAN-13/8, UPC-A/E, Code 128/39/93, ITF, QR.
  Lookup uses the existing `products.barcode` / `products.sku` (new
  `ProductRepository.findByCode`). UPC-A/EAN-13 leading-zero and UPC-E
  variants are tried. QR payloads are untrusted: plain codes, JSON
  (`sku`/`barcode`/`code`...), URLs with such a query parameter, and
  `inventrix://product/<code>` are understood; anything else shows "not a
  product code". URLs are never opened.
* **Duplicate callbacks**: `ScanGate` (same code ignored while in view and
  for a configurable cooldown) plus a serial queue in the cart cubit.
* **Camera lifecycle**: stops on app background, on dispose, and while a sheet
  or screen covers POS; pause/resume and torch buttons; permission-denied and
  no-camera messages; manual/keyboard-scanner field always available.
* **Unknown barcode**: "Assign" opens a product picker and saves the barcode
  on the chosen product (`AssignProductBarcode`: same format rule as the
  product form, refuses a barcode another product has, audited).
* **Cart**: one line per product; +/−, typed quantity, remove, clear with
  confirmation; unit price and discount editable only if the POS setting
  allows; stock checked on every add/increase via `SalesStockCheck`.
* **Posting**: `PostPosSale` runs the existing `SaveSalesDraft` +
  `PostSaleWithPayments` in **one transaction**: numbering, stock, credit
  limit, payments and audit entries all commit or all roll back, and no
  orphan draft is left. Double taps are rejected by a flag set before the
  first `await`; a completed checkout cannot post again.
* **Payments**: cash gives change, only cash can be over-tendered; split
  payments; pay-later for registered customers (credit-limit override dialog
  reused) or walk-in when the existing walk-in credit rule allows. Change is
  never recorded as a payment.
* **Receipts**: one layout (`ReceiptComposer`) for 58 mm (32 columns) and
  80 mm (48 columns) feeds ESC/POS bytes, a roll-sized PDF and the preview.
  Tax rows come from the stored tax snapshots (CGST/SGST, IGST, several
  rates). Printing is separate from the sale; no printer → clear message,
  never a fake success; Bluetooth/network get one automatic reconnect.

## Dependencies added (`pubspec.yaml`)

`mobile_scanner`, `printing`, `print_bluetooth_thermal` (wide ranges: pub.dev
was unreachable).

## Database

**No migration.** POS settings are rows in the existing `app_settings` table
(`pos_*` keys), so backup/restore and import/export are unaffected.

## Platform permissions

See `platform_setup.md` (camera, Bluetooth, local network).

## Changed existing files

`pubspec.yaml`, `tool/check_imports.dart`, `app/di/injection.dart`,
`app/router/{app_router,route_names,route_paths,more_destinations}.dart`,
`features/sales/presentation/pages/sales_page.dart` (two buttons instead of
one; New Sale form untouched), `features/settings/.../settings_page.dart`
(one tile), products: `product.dart` (`withBarcode`),
`product_repository.dart` + Drift impl (`findByCode`),
`product_validator.dart` (shares `BarcodeRules`), `test/support/fakes.dart`.

## Tests added

`test/features/pos/*` (scan resolver, gate, payment calculator, lookup and
barcode assignment, receipts 58/80 mm, ESC/POS, receipt service incl. printer
unavailable / failure after sale, atomic posting incl. rollback, cubits incl.
double checkout), `test/data/pos_data_test.dart`, `test/support/pos_fixture.dart`.

## Follow-up: limitations addressed

* **Reprint with the real payment details**: cash received, change and the
  payment lines of each POS sale are now remembered (`pos_rcpt_*` rows in
  `app_settings`, newest 50 kept). POS header → *Recent sales* opens a list;
  pick a sale to preview, print again or share as PDF. Sales from before this
  version reprint without payment lines. The sale itself never depends on this:
  a failure to remember is ignored.
* **Unpaid cart survives a restart** (`pos_cart_draft`): restored on opening POS;
  lines whose product is gone, archived or out of stock are dropped with a
  note. The saved cart is cleared the moment a sale is posted, so it can never
  be billed twice.
* **Printer problems are reported**: network printers are asked for their
  real-time status (`DLE EOT`) before printing; "offline / cover open" and
  "out of paper" stop the print with a clear message. A printer that does not
  answer is treated as OK. Bluetooth printing cannot read status through the
  plugin.
* **Assign barcode on the product page**: *Assign barcode / Change barcode*
  under the Barcode row (type, paste, keyboard scanner or camera scan);
  duplicates are refused.
* **Platform permissions**: `dart run tool/apply_pos_platform_setup.dart`
  adds the camera / Bluetooth / local-network entries to
  `AndroidManifest.xml` and `Info.plist` (idempotent; tested on sample files).

## Remaining limitations

* Receipts are ASCII only (non-Latin names print as `?`): not required.
* No direct USB thermal printing (needs a USB plugin and real hardware to
  test); USB printers work through the system print dialog where the OS
  supports it. Bluetooth printing is Android-first.
* "Sent to the printer" is confirmed by the connection and, for network
  printers, the status check; no printer can prove paper came out.
* There is no user/role system, so price/discount editing is a single POS
  setting and the cashier name is a setting, not a login.
* Still not compiled or run with Flutter: see the verification table.
