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
5. Disconnect USB, enable Wi-Fi and open **Reading Room** in the Kindle Library or **Tools → Reading Room** in KOReader. It starts in NewsBlur. Tap **Instapaper** in the top bar to switch.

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
| NewsBlur | Filter publishers and headlines independently with **Unread** or **All**. Hold a headline to mark it read or unread, or save it to Instapaper. |
| NewsBlur article | Tap the envelope to mark the story unread. A filled envelope means unread. Tap the document to switch between feed and full text. The choice is remembered per publication. Double arrows switch stories. |
| Web links | Tap an underlined link and choose **Read here** or **Save to Instapaper**. Back returns to the original article. Hold a NewsBlur article to save the article itself. |
| Instapaper article | Tap the star to favourite, the box to archive immediately, or the bin to delete after confirmation. Archive and Delete return you to the collection. |
| Any article | Tap the left or right side or swipe to turn pages. Tap **Aa** for typeface, size, six bold levels and line spacing. The back arrow returns to headlines. |
| Top-left menu | Resume a recent article, manage offline reading, return to KOReader or exit to Kindle. |

Lists show the publication, headline and estimated reading time at 220 words per minute. The estimate uses the service’s word count or the available article text. A short feed excerpt can underestimate the full article. Instapaper articles without counts get estimates once opened. Archiving and deleting update the cached list in place.

**Read here** extracts the main article from ordinary HTML. It has no JavaScript engine, login session or paywall access. If full text is unavailable, you can still read the feed. Images load automatically while connected.

## Offline reading

1. Open **Menu → Offline reading**. Choose **Download NewsBlur unread** or **Download Instapaper unread**. Repeat for the other service if needed.
2. Wait for the saved count. Each download takes up to 20 articles from the first unread batch, within a 5 MiB limit per service. NewsBlur uses your full-text preference and falls back to feed text. Instapaper downloads may count against your account’s parsing allowance.
3. Open the same menu and choose the service with a saved count. These text copies survive a restart. Reading them leaves your online read status unchanged. Images and external links require a connection.

A successful download replaces the previous set for that account. Empty or failed downloads leave the last set available. Use **Clear downloads** to remove local copies before signing out. The existing RSS Reader offline library is available separately under **RSS Reader downloads**.

## Wi-Fi and sleep

Reading Room asks KOReader to reconnect automatically when a request needs Wi-Fi. A new network may still need setup. When a Kindle exposes its stock sleep artwork as image files and KOReader is using the default sleep message, Reading Room sets KOReader’s sleep screen to rotate those images. This affects KOReader as a whole. Existing custom sleep settings are preserved. If the artwork is unavailable, use **Back to Kindle** before sleeping to get the system lock screen.

## Accounts and privacy

The service plugins handle sign-in. Reading Room uses their existing sessions and syncs actions such as marking stories read, archiving articles and saving Instapaper progress. Opening an article can contact third-party image hosts. **Read here** contacts the linked website. Reading preferences are stored in KOReader settings. The reader keeps recent articles in memory and uses temporary files for images and fonts. Explicit downloads store unencrypted article text and URLs in account-specific `readingroom-*.json` files under KOReader’s settings folder. Keep that folder private.

When reporting a problem, share the plugin versions and steps to reproduce it. Remove account details, tokens, device serial numbers and personal stories from screenshots and logs.

## Desktop preview

Use Node.js 20 or newer. From a checkout of this repository, run

```sh
npm ci --ignore-scripts
npm run preview
```

The preview runs the plugin's Lua interface against fictional feeds and saved articles. It works offline after the build and never connects to your accounts. Use the screen selector to jump to a list or article. **← / →** turn pages, **Shift + ← / →** switch articles and **Esc** goes back.

- `npm run watch` rebuilds on changes. Refresh the browser to see them.
- `npm test` checks navigation, typography, caching, saved preferences and image handling with simulated responses.
- `npm run build` creates `dist/Reading Room.html` without opening it.

The shared interface lives in [the KOReader plugin](koreader/plugins/readingroom.koplugin/). The [preview](preview/) supplies the sample data, browser renderer and tests. Check e-ink refresh, network access and sync on a real device.

To package the Kindle files from a committed revision, run

```sh
git archive --format=zip --output=ReadingRoom.zip HEAD documents koreader/plugins/readingroom.koplugin
```
