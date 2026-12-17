/// Text of the privacy policy and terms. Review with a lawyer before release,
/// and update whenever the app starts collecting or sending data.
library;

// TODO(release): confirm these four values.
const String _company = 'RKInventrix';
const String _email = '[add support email]';
const String _courts = 'Chennai, Tamil Nadu';

/// Date shown on both documents.
const String legalUpdated = '17 December 2026';

/// A titled part of a legal document.
typedef LegalSection = (String title, String body);

/// The privacy policy.
const List<LegalSection> privacyPolicy = [
  ('Overview', '$_company (“we”) provides Inventrix, an inventory and billing app that works offline. This policy explains what the app handles and where it stays. It is written with India’s Information Technology Act, 2000 and Digital Personal Data Protection Act, 2023 in mind.'),
  ('Information the app handles', 'Information you enter: your business profile, tax registration details, products, stock, customers, suppliers, contact details, invoices, purchases, payments, expenses, returns, settings and activity history.'),
  ('Where it is stored', 'Your records are stored on your device in an encrypted database. The app has no advertising or analytics, and does not upload your records to our servers. We cannot see, recover or delete them for you.'),
  ('Device permissions', '• Camera: to scan barcodes.\n• Bluetooth and local network: to reach receipt printers.\n• Files: only those you choose to import, export or back up.\nA barcode scanner’s input is used to find products.'),
  ('Sharing', 'We do not sell your information. Data leaves the app only when you print, export, share or back up. The app or service you send it to then handles it under its own terms.'),
  ('Backups', 'Backup files are encrypted. You decide where to keep them and who can open them. A backup made without a recovery passphrase cannot be restored after reinstalling the app, and a forgotten passphrase cannot be recovered.'),
  ('Your customers’ and suppliers’ data', 'You decide what personal data to record about other people and why. You are responsible for having a lawful basis, giving any required notice, keeping it accurate and answering their requests.'),
  ('Retention and deletion', 'Data stays on your device until you delete it or remove the app’s data. Some posted records are kept for accounting history. Uninstalling may not remove files you exported, or, on desktop, all app data. Keep records for as long as tax law requires.'),
  ('Security', 'Protect your device with a screen lock, keep it updated and store backups safely. No method of protection is completely secure.'),
  ('Contacting support', 'If you email us, we receive your address and whatever you send, and use it only to help you and meet legal duties. You may ask us to access, correct or erase it. Avoid sending customer data you do not need to share.'),
  ('Children', 'The app is for business use by people aged 18 or over.'),
  ('Changes and contact', 'We may update this policy with the app. The date above shows the latest version. Questions and grievances: $_email (www.rkinventrix.com).'),
];

/// The terms and conditions.
const List<LegalSection> termsAndConditions = [
  ('Acceptance', 'By using Inventrix you agree to these terms with $_company. If you use it for a business, you confirm you may accept them for that business. You must be 18 or over.'),
  ('Licence', 'We give you a limited, non-exclusive, non-transferable right to use the app for your business. You may not copy, resell, reverse engineer or tamper with it, except where the law allows.'),
  ('Your data and backups', 'Your business data belongs to you. It is held on your device, so you are responsible for taking regular backups, testing that they restore and keeping your recovery passphrase safe.'),
  ('Tax and accounting', 'The app is a record-keeping tool, not tax, legal or accounting advice. Check tax rates, invoice contents, numbering, calculations and reports, and file your returns yourself or with a qualified professional.'),
  ('Acceptable use', 'Do not use the app for unlawful activity, false invoicing, tax evasion or processing data you have no right to hold.'),
  ('Devices and hardware', 'Printers, scanners and other hardware are supplied by third parties. We do not guarantee that every model works with the app.'),
  ('Fees', 'Any price or plan shown when you obtain the app applies, along with the refund rules of the seller or store.'),
  ('Updates and availability', 'We may change, add or remove features. Keep the app updated for fixes and security improvements.'),
  ('Disclaimer', 'To the extent the law allows, the app is provided “as is”, without warranties of uninterrupted or error-free operation or fitness for a particular purpose.'),
  ('Limitation of liability', 'To the extent the law allows, we are not liable for indirect or consequential loss, lost profit, data loss, or tax penalties. Our total liability is limited to what you paid for the app in the 12 months before the claim. Rights that cannot be limited by law are unaffected.'),
  ('Ending use', 'You may stop using the app at any time. We may end your licence if you seriously breach these terms. Export any data you need first.'),
  ('Law and disputes', 'Indian law governs these terms. The courts at $_courts have jurisdiction, subject to any mandatory consumer rights.'),
  ('Changes and contact', 'We may revise these terms. Continued use after an update means you accept it. Contact: $_email.'),
];
