# My Islamic Library · مكتبتي الإسلامية

A native, offline catalog for printed books on Apple Silicon Macs. The interface is available in English and Arabic. There is no account, server, analytics SDK or network entitlement.

## Install and start

Open **dist/My Islamic Library.app** on the build Mac, or drag it into Applications. If you have the ZIP, double-click it first. The local build is ad hoc signed. A downloaded copy may be blocked by Gatekeeper on another Mac. Use a Developer ID signed and notarized build for distribution.

The first launch creates an empty collection with 20 editable disciplines. Open **Settings** to select العربية, light or dark appearance, and a local backup interval.

1. Use **Add book** or ⌘N. A title in either language is enough to save.
2. Choose an existing author or create one. Add any number of categories. The first is primary, and **Make primary** changes it. Enter tags separated by English or Arabic commas.
3. In **Edition**, enter the publisher and printing details. In **Copy**, record your inventory number, shelf and acquisition. Price is optional.
4. Add photographs or PDFs under **Attachments**. Click a thumbnail to open it in the default Mac viewer. Any photograph can be the cover. Use **Notes** for research, quotations and references. Asterisks provide a preview of *emphasis* or **bold**.
5. Choose **Save**. Canceling the editor discards the draft, including newly created profiles and pending imports. Save before quitting.

Right-click a book to add another copy or edition. You can also choose an existing work when adding a book, then select an existing edition in the Edition tab. Editing a shared work affects all its editions. Editing a shared edition affects all its physical copies. Inventory, reading, notes, classification, favorites and attachments belong to the individual copy.

### Search, organize and read

- ⌘F focuses search. Search terms combine across fields. Arabic diacritics, tatweel, common letter variants and Arabic-Indic digits are normalized for matching. Original text is preserved.
- Use **Filters** for combined conditions. Choosing a parent category includes its descendants. Switch the view menu between covers, list, table and grouped views without clearing filters. In table view use **Columns**.
- Click the book count on an author, publisher or category to see associated books. Click its name to edit the profile. Removing a category preserves the books and promotes subcategories one level. Detach an author or publisher from its works or editions before deleting its profile.
- Choose a category, then **Manual order**. Drop on the upper or lower half of a book to insert before or after it. Right-click for single-step moves. Manual order starts alphabetically. Moves save immediately. The unfiltered category picker uses a separate library-wide order. Choose an author death sort to return to chronology.
- Use **Reading → New reading session** for each new reading. Update that session to pause, resume or finish. Use the session picker to revisit older entries. The latest created session controls current status. Completed sessions count as readings. The optional percentage overrides the page ratio. A completed reading shows 100%.
- Use **Select** to mark copies for export. ⌘⇧E opens export, ⌘P prints selected copies or the library, and ⌘, opens settings.

### Historical dates

Enter AH and CE values independently. Approximate dates such as `c. 450` and `نحو ٤٥٠` retain their original strings. Sorting uses the first positive year token. If the preferred calendar is unavailable, the other calendar participates using a rough lunar-to-solar comparison coordinate. No inferred year is stored or displayed. Dates close to a calendar boundary can be ambiguous. Unknown dates sort last in either direction. For joint works the first author with a usable year determines book chronology. The chronological author view lists the book under each author.

## Backups and recovery

Use **Settings → Export or back up** and choose **Entire library** with **JSON backup** to make a portable backup. It includes catalog records, relationships, orders, sessions, notes and all referenced files. Automatic daily or weekly backups run while the app is open and catch up on launch. Each creates a new file. Keep an additional copy on another local disk. Backups contain personal information in unencrypted form.

**Restore from JSON replaces the entire library**, including when restoring a selected-books backup. It asks for confirmation and creates a safety backup first. A selected backup contains the chosen copies, shared records they need, category ancestors, related orders and media. Restore validates the schema, links and file hashes before committing. Restore decodes the full JSON in memory. Large photo collections may require substantial free memory and disk space. Automatic backups are kept until you remove them.

CSV is a spreadsheet report. The library CSV includes private copy fields and notes. The printed and PDF book catalogs omit prices and personal notes. Reading history, categories, authors, publishers and bibliographies have separate reports. Use JSON for lossless transfers.

## Build and test

Use an Apple Silicon Mac with the Apple command-line tools and Swift 5.8 or newer. The deployment minimum is macOS 13 to also support the development machine. The intended platform is macOS 14 and newer. This project uses Swift 5 language mode and system frameworks only.

Open **My Islamic Library.xcodeproj** and run the shared **My Islamic Library** scheme on My Mac. Alternatively run these commands from the repository root.

```sh
./Scripts/test.sh --scale
./Scripts/build.sh
open "dist/My Islamic Library.app"
```

The test runner is a standalone Swift executable so it also works with Command Line Tools alone. It uses a disposable library and exits with an error if an assertion fails. Omit `--scale` for the shorter suite. Add `--render` in a logged-in graphical session to capture native layout checks in `.build` for both interface languages. Run `swift Scripts/Icon.swift` to regenerate the included app icon.

The build script produces an optimized arm64 application and ZIP in the ignored `dist` directory. It verifies the ad hoc signature. Generated artifacts are local to the build machine.

### Distribution to other Macs

Use Xcode with an Apple Developer team and a Developer ID Application signing identity. Set a bundle identifier you control before first distribution. Keep the same identifier and team on upgrades so the sandbox location remains stable. Back up existing data before changing identities.

1. Select the application target, configure the team and Developer ID signing, and keep Hardened Runtime and the supplied sandbox entitlements.
2. Archive the Release configuration for Mac. In Organizer distribute with Developer ID, submit for notarization, and export the approved application.
3. Staple the notarization ticket and verify the exported app. From the export directory, run the commands below.
4. Test the archive on a clean Apple Silicon Mac before sharing it.

```sh
xcrun stapler staple "My Islamic Library.app"
codesign --verify --strict --verbose "My Islamic Library.app"
spctl --assess --type execute --verbose "My Islamic Library.app"
ditto -c -k --keepParent "My Islamic Library.app" "My Islamic Library.zip"
```

## Architecture and data storage

- **Sources/Models.swift** defines Codable records with stable UUIDs. **Library.swift** owns the observed snapshot, navigation, filters, commands and backup scheduling. SwiftUI editors operate on drafts. **Search.swift** builds normalized searchable text and comparison keys.
- **Database.swift** uses the system SQLite library. Tables store Codable scalar payloads and explicit relational keys. A work links to authors through ordered authorship rows. Each edition references one work and an optional publisher. Each book references one edition and represents one physical copy. A copy owns notes, acquisition data, ordered tags, sessions and attachment metadata. Ordered classification links implement primary and secondary categories. Categories self-reference their parents.
- The ordering table stores an ordered sequence of copy IDs for each category or the global scope. No historical fields are involved. Changes to the catalog and ordered relationships commit in a single SQLite transaction with foreign keys, full synchronous durability and a revision check against stale writes. The UI publishes the new snapshot only after commit.
- SQLite schema upgrades use `PRAGMA user_version`. Version 1 establishes the schema and editable disciplines. Version 2 indexes ordered relations. Each migration is transactional. Unknown future versions are rejected. Add subsequent migrations in sequence and retain decoding defaults for earlier scalar payloads.
- **Files.swift** manages SHA-256 named media, JSON backups, CSV and PDF reports. Files stay outside SQLite. Identical imports share the same original. Thumbnails load on demand. Removing a saved attachment detaches it from the copy. Original blobs remain on disk to protect shared files and concurrent backups. Unreferenced blobs are excluded from new backups.
- Use **Settings → Show in Finder** to locate the sandboxed Application Support directory. It contains `Library.sqlite`, `Attachments` and, after backup, `Backups`. The app uses Apple's file selection panels for user-selected imports and exports. Language, appearance and backup preferences live in local UserDefaults.

