# Reading Room

Read **NewsBlur** and **Instapaper** on a Kindle from one KOReader plugin. Pick a publisher or folder on the left, browse headlines on the right, then tap a story to read it full screen.

[Download the Kindle package](https://github.com/aryaneja/reading-room/releases/latest/download/ReadingRoom.zip) · [Install](#install-on-kindle) · [Try the desktop preview](#desktop-preview)

<p>
  <img src="docs/news.png" width="48%" alt="NewsBlur with unread publishers on the left and headlines from The City Desk on the right">
  <img src="docs/saved.png" width="48%" alt="An Instapaper article with an illustration and reading controls along the bottom">
</p>

*Desktop preview with sample stories. Typefaces and page breaks vary on Kindle.*

## Install on Kindle

Reading Room runs inside [KOReader](https://github.com/koreader/koreader). Start with a Kindle that already runs KOReader and back up your existing plugins before updating. The optional Kindle Library shortcut requires a working ASAP launcher setup.

1. Install and enable [RSS Reader](https://github.com/omer-faruq/rssreader.koplugin/releases) and [Instapaper](https://github.com/omer-faruq/instapaper.koplugin/releases) in KOReader. RSS Reader also provides the HTML and image helpers used by both readers.
2. Sign in through **Search → RSS Reader** for NewsBlur and **Tools → Instapaper** for saved articles. Check that each plugin can load your account.
3. Exit KOReader. Download **ReadingRoom.zip** from the [latest release](https://github.com/aryaneja/reading-room/releases/latest) and unzip it on your computer.
4. Copy the entire `readingroom.koplugin` folder into `koreader/plugins/` on the Kindle. For the single Library icon, also copy `ReadingRoom.sh` into `documents/`.
5. Disconnect USB, enable Wi-Fi and open **Reading Room** in the Kindle Library or **Tools → Reading Room** in KOReader. It starts in NewsBlur. Tap the **I** icon in the top bar to switch to Instapaper.

The final paths on the device should look like this.

```text
documents/ReadingRoom.sh
koreader/plugins/readingroom.koplugin/main.lua
koreader/plugins/readingroom.koplugin/readingroom.png
koreader/plugins/readingroom.koplugin/icons/…
```

**Upgrading from separate shortcuts?** Once the new icon works, you can remove `NewsBlur.sh`, `Instapaper.sh` and `koreader_launcher_asap.sh` from `documents/`. Keep KOReader and both service plugins installed. The top-left menu still opens KOReader or takes you back to Kindle.

**Compatibility.** The reference setup is a 12th-generation Paperwhite with KOReader 2026.07.1, RSS Reader 1.21.0 and Instapaper 1.7.1. Reading Room uses internal functions from both plugins. Other versions may behave differently.

## Reading controls

| Where | What to do |
| --- | --- |
| Home | Switch services with the two centre icons. Tap the sun (moon in dark mode) beside refresh to adjust brightness, warmth and dark mode. The download icon opens offline status. |
| NewsBlur | Filter publishers and headlines independently with **Unread** or **All**. Hold a headline to mark it read or unread, or save it to Instapaper. |
| NewsBlur article | Tap **…** to save the original link to Instapaper or change the story’s read status. Tap the document to switch between feed and full text. The choice is remembered per publication. Double arrows switch stories. |
| Web links | Tap the article title ↗ or an underlined link for [reading and browser options](#opening-links). Hold a NewsBlur article to save it. |
| Instapaper article | Tap the star to favourite, the box to archive immediately, or the bin to delete after confirmation. Archive and Delete return you to the collection. |
| Any article | Tap the left or right side or swipe to turn pages. Tap **Aa** for lighting, dark mode, typeface, size, six bold levels and line spacing. The back arrow returns to headlines. |
| Top-left menu | Resume a recent article, manage offline reading, return to KOReader or exit to Kindle. |

In **Aa**, tap or drag a brightness or warmth bar, or use **−** and **+** for single steps. The available controls and levels depend on the device. **Dark mode** uses KOReader’s night setting and also applies to the lists and menus. Changing these display settings keeps the article on the same page. The desktop preview simulates the lighting.

Lists show a site icon or initial, publisher, headline and publication age when available. Instapaper uses the date saved if it lacks a publication date. Reading times assume 220 words per minute. A short feed excerpt can underestimate the full article. Instapaper estimates use supplied word counts or downloaded text. With automatic downloads on, visible entries still missing a count can fetch text in the background without opening the article. No estimate appears if readable text and counts are both unavailable. Archiving and deleting update the cached list in place.

A single line above the text shows the headline, publisher and local 24-hour time. Tap the strip for the full title and original link options. Tap the centre of an article to hide or restore the bottom controls without repaginating. The top strip and page numbers stay visible. With controls visible, tap the page count to jump to a heading, the beginning or end, or open an image. Tap an unlinked image for KOReader’s zoom and pan viewer. Links on images keep their original destination.

Tap **Aa → Layout** (beside the font size) to adjust margins, paragraph spacing and alignment. The toolbar shows just the current and total page numbers for progress. NewsBlur retains the last 100 article positions on this device. Reopen the same story in **All** to resume it. Instapaper uses its synced positions.

### Article formatting

Short footnotes with recognizable note IDs open in a popup. Other internal links jump to the matching page when the article supplies an anchor. Long URLs and code lines wrap on small screens. If an image has a description, the reader shows it while the image is unavailable. The Instapaper **I** also saves pages opened with **Read here**.

Articles keep headings, quotes, lists, code and tables when the service supplies HTML. Compact tables show the caption above the grid. Wide tables and merged cells use a vertical layout, with short column headings repeated beside the values when possible. Newsletter layout tables flow as ordinary text.

Reading Room replaces recognized YouTube players with a linked thumbnail and caption. Tap the caption or image and choose **Watch on phone · QR code** on Kindle. Scan the code with your phone, then tap the Kindle screen to dismiss it. The link works without a downloaded thumbnail. The article view cannot play video. If NewsBlur full text drops an embed, Reading Room looks for it in the feed. A service may omit the video from both versions.

For HTML audio and video, tap the source link to open it in a browser or show a QR code on Kindle. The reader loads available poster images. Direct YouTube bookmarks in Instapaper also show a video link when Instapaper returns no article text. Playback depends on the browser or phone, and the media file is never downloaded for offline reading.

### Instapaper on this device

Below the Instapaper folders, **Continue** shows partially read downloads. **5 min or less** selects articles with a known length of up to 1,100 words. **Search** looks in downloaded unread titles, authors, URLs and article text, even without Wi-Fi. **Sort unread** orders downloads by date, length or reading progress. **Shuffle** opens a random download. Tap **Unread** to return to the regular list. Refresh a local view to include new downloads. Archive and Starred remain separate online folders.

### Publishers and folders

Hold a folder to read all its publishers together, including subfolders. A tap still expands or collapses it. Hold a publisher to pin it above the folders, change the sort direction, set full text, or mark the entire publisher read with confirmation. Folder reading uses NewsBlur’s combined feed and its account limits. Offline lists contain downloaded items only.

For a link blog, hold its name and choose **Treat as link blog**. The title and a link after the commentary open the destination directly in the reader. Back returns to the commentary. Hold the article to see other link options. **Download linked pages** is a separate opt-in per publisher. It contacts each unread post’s destination during sync and stores readable HTML on the Kindle. Paywalls and pages that need JavaScript may prevent extraction.

### Opening links

Tap a **headline marked ↗** inside an article to open the destination supplied by the feed. For link blogs this can be another site. Underlined links in the article have the same options.

- **Open in InkSurf** appears first when [InkSurf](https://github.com/pihokkerr/InkSurf) and its NetSurf engine are available. Close the browser to return to the article. JavaScript support is limited. To enable it, install the separate [InkSurf release](https://github.com/pihokkerr/InkSurf/releases) under `koreader/plugins/inksurf.koplugin/` and restart KOReader. Reading Room uses the plugin’s NetSurf interface, tested in simulation against InkSurf 1.1.0.
- **Read here** extracts readable content from ordinary HTML. Tap Back to return. Images load automatically while connected, including YouTube posters from `i.ytimg.com`.
- **Save to Instapaper** sends the destination to your account.
- **Kindle browser (exits KOReader)** closes your session and asks the Kindle to open the page. This requires the updated `documents/ReadingRoom.sh` Library shortcut and depends on firmware support. Reading Room never switches to it automatically.

### Troubleshooting NewsBlur refresh

If NewsBlur returns only a preview of the combined feed, leave automatic downloads on or tap **Offline reading → Download NewsBlur unread**. Reading Room checks unread story IDs against saved articles and requests publisher pages where needed. The download indicator shows progress.

**All unread** keeps the current headlines in place while the scan runs. When the text is ready, tap **↑ New stories** to see the updated list from page one. If only older entries disappeared or changed order, the button says **Update list**. An unchanged list needs no tap. Stories are sorted by publication time, newest first unless you selected **Oldest first**. Images and linked pages can continue downloading in the background.

The initial unread count excludes inactive subscriptions. After a successful publisher scan, **All unread** shows the number of unread stories available in the list. This can differ from the total reported by NewsBlur. If a publisher is unavailable, Reading Room keeps earlier downloads and lets you retry. After upgrading, the first scan rechecks older downloads before adding them to the live list.

Reading Room keeps the current list visible while it fetches subscriptions and headlines. It retries a transient read failure once and can renew an expired session. A rate limit means you should wait before refreshing. An authentication error means you should check your NewsBlur account in RSS Reader.

If refresh still fails, note the time, exit KOReader and connect the Kindle by USB. Look in `koreader/crash.log` for **Reading Room NewsBlur**. These lines record the operation, result category, HTTP status when available, elapsed seconds and attempt. Other log entries can contain personal information. Share only the relevant diagnostic lines and keep the complete log private.

## Offline reading

Reading Room automatically saves unread text from both signed-in services when it opens online. It checks again on reconnect, on resume and every 30 minutes while open. Refresh requests a new scan immediately. Downloads run only while Reading Room is open. A large first sync can take time and use Instapaper’s parsing allowance.

**Instapaper → Unread** opens downloaded text directly. If you start offline, this list shows saved articles and queues your reading position for sync. Once Instapaper confirms an archive or deletion, Reading Room removes the article from unread downloads.

NewsBlur starts from saved headlines and reconnects in the background. Offline, you can browse downloaded articles by publisher, mark read or unread, save links to Instapaper, and star or archive saved articles. Deletion requires a connection. Pending actions are stored locally by account, separately from downloads. They retry on reconnect or from **Offline reading → Retry pending changes**. Sync before changing accounts.

The download icon beside the menu shows sync activity and the number of articles processed, then the saved total. Tap it or open **Menu → Offline reading** for per-service counts, the last completed scan time, partial downloads and retry options. Reading through this menu leaves your online read status unchanged. Downloaded images are available offline. External links and missing images need a connection. The image cache is trimmed after a successful scan, with a choice of 32, 128 or 512 MB per account. The small download mark on a cached list indicates saved text, not a guarantee that every illustration is available.

There is no fixed article count in Reading Room. It walks the unread pages returned by NewsBlur and Instapaper v2. Instapaper v1 exposes only one batch (up to 500). NewsBlur uses your full-text preference with feed text as a fallback. Text is stored separately for each article, with a 16 MiB index per account and 128 MiB of device space held in reserve.

Exiting KOReader clears in-memory lists. Downloaded articles and the last saved NewsBlur publisher names stay on disk. A completed scan mirrors the current unread list, so articles that are no longer unread can disappear after sync. Interrupted scans keep existing copies and save progress for the next attempt. To remove copies, turn off automatic downloads and choose **Clear downloads** before signing out. **RSS Reader downloads** opens the RSS Reader plugin’s own library.

## Wi-Fi and sleep

Reading Room asks KOReader to reconnect automatically when a request needs Wi-Fi. A new network may still need setup. When a Kindle exposes its stock sleep artwork as image files and KOReader is using the default sleep message, Reading Room sets KOReader’s sleep screen to rotate those images. This affects KOReader as a whole. Existing custom sleep settings are preserved. If the artwork is unavailable, use **Back to Kindle** before sleeping to get the system lock screen.

## Accounts and privacy

The service plugins handle sign-in. Reading Room uses their existing sessions and syncs actions such as marking stories read, archiving articles and saving Instapaper progress. With automatic downloads enabled, visible list entries can request `/favicon.ico` directly from a publisher over HTTPS. The request omits article paths and account credentials. Opening an article can contact third-party image hosts. **Read here** and browsers contact the linked website. Reading preferences are stored in KOReader settings. The reader keeps recent articles in memory and uses temporary font files. With automatic downloads enabled, image files are cached locally by account. Opening a story can preload images for the next available article. Clear downloads to remove the cached images. Downloads, reading positions, linked pages and pending changes are stored unencrypted under KOReader’s settings folder in account-specific files beginning with `readingroom-`. Image files are under `cache/rssreader/rr-*`. Clearing downloads also removes cached pictures, icons, publisher names, linked pages and local NewsBlur positions. Pending changes are retained until synced. Keep that folder private.

When reporting a problem, share the plugin versions and steps to reproduce it. Remove account details, tokens, device serial numbers and personal stories from screenshots and logs.

## Desktop preview

Use Node.js 20 or newer. From a checkout of this repository, run

```sh
npm ci --ignore-scripts
npm run preview
```

The preview runs the plugin's Lua interface against fictional feeds and saved articles. It works offline after the build and never connects to your accounts. Select **Article** to try a sample video preview and timetable. The illustration and video destination are simulated locally. **← / →** turn pages, **Shift + ← / →** switch articles and **Esc** goes back.

- `npm run watch` rebuilds on changes. Refresh the browser to see them.
- `npm test` checks navigation, typography, caching, saved preferences, the clock, image handling and NewsBlur refresh failures with simulated responses.
- `npm run build` creates `dist/Reading Room.html` without opening it.

The shared interface lives in [the KOReader plugin](koreader/plugins/readingroom.koplugin/). The [preview](preview/) supplies the sample data, browser renderer and tests. Check e-ink refresh, network access and sync on a real device.

To package the Kindle files from a committed revision, run

```sh
git archive --format=zip --output=ReadingRoom.zip HEAD documents koreader/plugins/readingroom.koplugin
```
