# Reading Room

A KOReader plugin for browsing NewsBlur and Instapaper in two panes and reading articles on Kindle. One Reading Room shortcut opens both services. The starting point is `v1.2.0`, the version tested on a 12th-generation Paperwhite.

## Try changes on desktop

Use Node.js 20 or newer. From the repository root run

```sh
npm ci --ignore-scripts
npm run preview
```

This opens a self-contained local HTML file in your default browser. Once built, it works offline. To iterate, run `npm run watch`, edit the plugin Lua files, and refresh the browser after each rebuild. Stop the watcher with Ctrl+C.

- Tap **NewsBlur** or **Instapaper** at the top to switch services. The desktop toolbar restarts at either list or at **Article**, **Full text** or **Saved article**. The selection becomes the starting screen on refresh. **Rotate** restarts the selected screen in the other orientation. **Reset** clears the sample state.
- Choose **Unread** or **All** beside **Publishers** to filter the left pane. This is independent of the story filter. The preview starts with unread publishers. Reading the last story hides a publisher and any empty parent folders.
- Open a headline and tap **Aa** for a floating panel with typeface, size, bold and spacing controls. Tap **Aa** again or tap outside to dismiss it. Opening and closing the panel preserves the current page. The preview remembers your choices until you reset or reload. The Kindle saves them in KOReader settings.
- In NewsBlur, double chevrons switch stories. Swipe or tap the left or right side of the article to turn pages. The page count is informational. The single back arrow returns to the headlines. On desktop, press **Shift + ← / →** to switch stories and **← / →** to turn pages. Escape goes back.
- Run `npm test` for navigation checks at three resolutions. Use `npm run build` to create `dist/Reading Room.html` without opening it.

### Reading articles

Open **Reading Room** in the Kindle Library to start in NewsBlur. Tap **Instapaper** or **NewsBlur** in the top bar to switch services. The top-left menu lets you resume the most recent cached article from each service, open offline stories, return to KOReader or exit to Kindle. Reading Room no longer scans your library or opens books. KOReader and its plugins remain available separately.

Hold a NewsBlur headline to mark it read or unread. Tap a headline to read. The bottom document icon toggles between the feed (outline) and full text (filled). Reading Room remembers the last successful choice per NewsBlur feed ID, including in All unread. If full text is unavailable, you can keep reading the feed. The preference stays on your device. The desktop preview stores sample feed choices in browser storage where available. Reset clears them.

In Instapaper, choose **Unread**, **Starred**, **Archive** or a folder. Tap the star in an article to favourite it. Tap the archive box to archive an article immediately, or tap the trash can and confirm to delete it. Both actions return you to the collection. The archive button is disabled in Archive. Holding a headline opens the same actions. Switching articles or closing the reader after turning a page queues the approximate position through the Instapaper plugin.

Reading Room reuses up to six Instapaper lists and six article bodies (5 MiB combined for bodies) in memory for ten minutes. The refresh icon reloads the selected list and clears the text cache. Images are temporary.

### What carries over

The desktop preview runs the plugin's Lua browsers, article layout and touch handlers through Fengari. Edit the files under `koreader/plugins/readingroom.koplugin/` for changes that should reach the Kindle. The code in `preview/` only runs on desktop.

The preview substitutes synthetic stories, local artwork, a canvas and browser HTML columns for the network, device screen and MuPDF. Font metrics and page breaks may differ. Confirm e-ink refresh, speed, sync, image downloads and real full-text retrieval on the device. Offline downloads and the rest of KOReader are outside the simulator. The preview has no access to account settings and makes no requests to either service.

### Fonts and images

**Aa** lists available faces, preferring Bookerly, Amazon Ember and Caecilia. Each platform uses its own installed fonts. The Kindle reads KOReader’s font list and stages selected font files in its local RSS cache for MuPDF. Device fonts are excluded from the package and repository. The plugin and preview use the same original monochrome SVG controls, with no system icon font required.

**Bold** has six levels, from 0 (original strokes) to 5 (heaviest). The Paperwhite thickens strokes within the rendered text bounds. The browser uses a similar text stroke, so exact weights can differ. Changing boldness preserves line breaks. Typeface, size and spacing changes repaginate the article.

Opening an Instapaper article or a NewsBlur story in Feed or Full text starts background image downloads. The Kindle contacts the image hosts directly. Successful images are shared between views while the article is open, then removed on close. Missing images get a second attempt, using an alternate URL if available. Reading Room retries missing images automatically when Wi-Fi reconnects. An offline reader can continue with the text. A publisher can block an image or serve a format the renderer cannot display.

## Kindle package

The current setup uses KOReader, RSS Reader with a signed-in NewsBlur account, and the Instapaper plugin. To export just the installed parts of a committed revision, use

```sh
git archive --format=zip --output=ReadingRoom.zip HEAD documents koreader/plugins/readingroom.koplugin
```

Use `v1.2.0` in place of `HEAD` to export the original baseline. Keep the folder layout when transferring. After verifying that `documents/ReadingRoom.sh` and its plugin are installed, remove the older `NewsBlur.sh`, `Instapaper.sh` and `koreader_launcher_asap.sh` shortcuts from `documents` if you want only one Library entry. Leave the KOReader installation and service plugins in place. Never copy the desktop tools or dependencies to the Kindle. Keep device settings, books, credentials and caches out of this repository.
