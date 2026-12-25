# Reading websites and blogs locally

**Recommended workflow** — use Passage for reading. In Safari or Chrome, select the visible story and copy it. In Passage choose **Paste Article** to extract the HTML selection, or **Paste** to keep the clipboard's plain text. If the selection includes site menus, select a narrower range or use the browser's reader view first. When the browser has only a URL on the clipboard, copy the actual article instead. The page must already be available to your browser. Passage cannot retrieve new pages while offline.

For reuse, save a local HTML page, a Safari .webarchive or a PDF from the browser, then choose **Open…**. A web archive supplies only its main HTML resource. External resources and scripts are ignored. For a site populated by JavaScript, copy after it finishes displaying or print to a local PDF. Use only material you can access and copy. The system clipboard can sync independently of Passage, so prefer local files when that matters.

**Follow audio** and **Play** both operate on the imported snapshot. The yellow band, search and automatic turns work as they do in EPUBs. The original site stays untouched. Changes, images, interactions, comments loaded later and embedded frames may be absent. If the site alters the article, import again.

## When a browser companion would help

Keeping the live typography, links and illustrations requires rendering highlights in the tab itself. The practical design for Chrome would be a user-triggered extension with [activeTab](https://developer.chrome.com/docs/extensions/develop/concepts/activeTab) access. It would send selected text or ordered text nodes with stable offsets to a local host through [native messaging](https://developer.chrome.com/docs/extensions/develop/concepts/native-messaging). Chrome requires host registration. A bridge would pass offsets and playback events between that process and Passage. This avoids an HTTP listener. Speech processing and book alignment would remain in the Mac app.

The extension would map offsets back to DOM ranges, measure visual lines and reposition an overlay on scroll, resize, font changes and article updates. Web pages typically scroll instead of turning pages. A paginated view would require a separate reading layout. Replaced text nodes, embedded frames, virtualized content, restricted pages and site-specific markup complicate accurate tracking. Browser page scripts and site traffic remain outside Passage's offline restriction. Safari would need its own extension integration.

No browser extension, native host registration, browser automation or server is included. A companion is worth the added permissions and maintenance only if highlighting inside the original site is essential.
