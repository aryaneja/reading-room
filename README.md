# Reading Room

A KOReader home screen with two-pane NewsBlur and Instapaper browsers and a shared article reader for Kindle. Two Library shortcuts open NewsBlur or Instapaper. The starting point is `v1.2.0`, the version tested on a 12th-generation Paperwhite.

## Try changes on desktop

Use Node.js 20 or newer. From the repository root run

```sh
npm ci --ignore-scripts
npm run preview
```

This opens a self-contained local HTML file in your default browser. Once built, it works offline. To iterate, run `npm run watch`, edit the plugin Lua files, and refresh the browser after each rebuild. Stop the watcher with Ctrl+C.

- Tap **Home**, **NewsBlur** or **Instapaper** in the device header to switch services without losing your place. The desktop toolbar restarts at any of these screens or at **Article**, **Full text** or **Saved article**. The selection becomes the starting screen on refresh. **Rotate** restarts the selected screen in the other orientation. **Reset** clears the sample state.
- Choose **Unread** or **All** beside **Publishers** to filter the left pane. This is independent of the story filter. The preview starts with unread publishers. Reading the last story hides a publisher and any empty parent folders.
- Open a headline and tap **Aa** for typeface, spacing, size and bold. Tap **Done** to close the panel. The preview remembers your choices until you reset or reload. The Kindle saves them in KOReader settings.
- The outer footer arrows move between stories. The middle arrows and swipes turn pages. On desktop, press **Shift + ← / →** to switch stories and **← / →** to turn pages. Escape goes back.
- Run `npm test` for navigation checks at three resolutions. Use `npm run build` to create `dist/Reading Room.html` without opening it.

### Reading and saving

Home shows recent books and the most recent article from each service while its list is still in memory. Launching either service directly skips the book lookup. The Kindle Library shortcuts still work.

In Instapaper, tap **Unread**, **Starred**, **Archive** or a folder to browse. Tap a title to read its parsed text. **Star** saves a favourite. Switching articles or closing the reader after turning a page queues the approximate position through the Instapaper plugin. Quick reading does not create an EPUB or run after-download actions. To keep an offline copy or use the original workflow, hold a title or tap **More** and choose **Download** or **Open**. The same menu offers archive and delete.

Reading Room reuses up to six Instapaper lists and six article bodies (5 MiB combined for bodies) in memory for ten minutes. **Refresh** reloads the selected list and clears the text cache. Images are temporary. Use **Files** to access the original plugin menus.

### What carries over

The desktop preview runs the plugin's actual Lua home, browser, article layout and touch handlers through Fengari. Edit the files under `koreader/plugins/readingroom.koplugin/` for changes that should reach the Kindle. The code in `preview/` only runs on desktop.

The preview substitutes synthetic stories, local artwork, a canvas and browser HTML columns for the network, device screen and MuPDF. Font metrics and page breaks may differ. Confirm e-ink refresh, speed, sync, image downloads and real full-text retrieval on the device. Offline downloads, the native actions menu and the rest of KOReader are outside the simulator. The preview has no access to account settings and makes no requests to either service.

### Fonts and images

**Aa** lists available faces, preferring Bookerly, Amazon Ember and Caecilia. Each platform uses its own installed fonts. The Kindle reads KOReader’s font list and stages selected font files in its local RSS cache for MuPDF. Device fonts are excluded from the package and repository.

Opening an Instapaper article or a NewsBlur story in Feed or Full text starts background image downloads. The Kindle contacts the image hosts directly. Successful images are shared between views while the article is open, then removed on close. Tap **Images** to hide or show them. Missing images get a second attempt, using an alternate URL if available. Tap **Retry** to try the remaining images again. An offline reader can continue with the text. A publisher can block an image or serve a format the renderer cannot display.

## Kindle package

The current setup uses KOReader, RSS Reader with a signed-in NewsBlur account, and the Instapaper plugin. To export just the installed parts of a committed revision, use

```sh
git archive --format=zip --output=ReadingRoom.zip HEAD documents koreader/plugins/readingroom.koplugin
```

Use `v1.2.0` in place of `HEAD` to export the original baseline. Keep the folder layout when transferring. Never copy the desktop tools or dependencies to the Kindle. Keep device settings, books, credentials and caches out of this repository.
