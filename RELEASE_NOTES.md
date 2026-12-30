# PasteTron 0.6.5

## Changed

- **PasteTron now runs on macOS 26**, not only on macOS 27. It has not been tested on a Mac with macOS 26 yet.

## Requirements

macOS 26 or later

# PasteTron 0.6.2

## Improved

- **Help when PasteTron can't use iCloud.** Settings now shows the steps to turn on iCloud for PasteTron, with a button that opens System Settings.
- **Deleting data from iCloud changes nothing if iCloud is not available.** PasteTron now checks this first.

## Changed

- **The name is now written PasteTron**, with a capital T. Your history, settings and synced data stay as they are.

## Requirements

macOS 27

# Pastetron 0.6.1

This version adds iCloud sync, so you can have the same clipboard history on all your Macs. There was no public 0.6.0.

## New: iCloud sync (beta)

Sync is off by default. Turn it on in Settings on each Mac.

- **The whole history syncs**, including images. Removing an item removes it from all synced Macs.
- **New items arrive when you look.** Pastetron asks iCloud for changes when you open history, every 15 seconds while it is open, and every five minutes otherwise.
- **It works offline.** Changes are sent once you are connected again. If two Macs changed the same item, the latest change wins.
- **All synced Macs share the age and size limits.** If a Mac joins with different limits, you choose which ones to use.
- **The content is encrypted in iCloud**, and so are its type, source app and date. The shared limits and a random ID for each item are not.
- **Turning sync off keeps your history.** "Delete Data from iCloud" removes the copy in iCloud and turns sync off on all your Macs, which keep their own copies.

Good to know:

- **Deleting Pastetron's data in System Settings also deletes the history on every synced Mac.** The same happens if you reset the encrypted data in your iCloud account. To keep your history, use "Delete Data from iCloud" in Pastetron instead.
- **Ignored apps don't sync**, so check the list on each Mac.
- **Universal Clipboard can get around ignored apps.** A copy from an ignored app on one Mac can reach another Mac, which could record and sync it. To prevent this, turn off "Record copies from other devices" in Settings.
- **Sync is in beta** because it has not been tested between two physical Macs yet.

## Also new

- A setting for whether Pastetron records copies from your other devices.
- An About window, and a header and footer in the side panel.

## Changed

- History now takes up to 250 MB by default instead of 1 GB. You can choose up to 5 GB in Settings.

## Requirements

macOS 27
