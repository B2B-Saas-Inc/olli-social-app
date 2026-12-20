# Studio feed fields

A Studio template can take its words and picture from an RSS item. In the design panel, give a text layer a binding such as `{{title}}` or `By {{author}} · {{published_at}}`, or turn on **Use the feed item's picture** for an image layer. In Fill, choose a feed and an item, or **Latest item**, and press **Fill**. The bound fields take the item's values. Every field can still be edited before export.

Studio is on the Team plan and above, behind the `studio` flag. Feeds are added under **Settings → RSS feeds**.

## Tokens

| Token | Value |
|---|---|
| `{{title}}` | The item's headline. |
| `{{description}}` | The summary or opening text, without HTML. |
| `{{link}}` | The item's web address. |
| `{{author}}` | The writer: RSS `<author>` (the name in "email (Name)"), `<dc:creator>`, or Atom `<author><name>`. |
| `{{published_at}}` | The publication date in the viewer's locale, for example "Dec 8, 2026". |
| `{{feed_name}}` | The name of the feed. |
| `{{image}}` | The item's picture. Image layers only. |

Tokens are case-insensitive and may contain spaces (`{{ Title }}`). Text around tokens is kept. Whitespace is collapsed, and text longer than the field's character limit is cut at a word break and ends with "…".

The post text (caption) uses the template's caption binding. Without one, it uses `{{title}}`.

## When a value is missing

A token is missing when its name is unknown or the item has no value for it.

When some of a layer's tokens have values, the layer shows those and leaves the missing ones out, with what joins them to the rest:

- a label in words just before the token, such as "by" in `{{published_at}} by {{author}}`;
- one separator, such as " • " or ", ": the one before the token, or the one after it when nothing before it was kept.

So `{{published_at}} • {{author}}` and `By {{author}} · {{published_at}}` both show "Dec 9, 2026" for an item without an author. Text is a separator when it has no letters or digits.

When none of a layer's tokens has a value, the layer does what its `if_empty` says:

- **Show the sample** (default): the layer keeps the template's own text or picture.
- **Hide the layer**: the layer is not drawn. In Fill, the field shows as hidden, with a **Show** button that brings back the sample.

After filling, Fill lists the missing tokens for each field and what it did about them.

## Fitting

- **Safe area.** A template can set a margin on each side of the canvas (**Design → Safe area**; presets *Even margin* and *Stories & Reels*). Text and pictures are drawn inside the part of their layer box that lies within the safe area. The box's background still fills the whole box. Turn off **Keep inside the safe area** on a layer, such as a full-bleed photo, to draw it in its whole box. The editor outlines the safe area in pink; exports do not show it.
- **Text.** Text is wrapped at the design size. If it does not fit the box or the line limit, Studio uses the largest size down to the layer's minimum that fits, to within half a pixel. If even the minimum is too big, the last line ends with "…". Text is measured on a canvas with the template's own fonts, so preview and export break lines in the same places.
- **Pictures.** *Cover* fills the box and crops the picture. *Contain* shows the whole picture inside the box. The focal point (**Focus**, centre by default) keeps that part of the picture in view when cropping, and positions the picture in the spare space when containing.

## Feed pictures

The browser never loads a feed's picture URL directly. Studio asks the app server for it: `GET /v1/studio/feed_items/:id/image`. The server fetches the item's picture once, checks and re-encodes it, and stores it with the item. Later requests serve the stored copy, so the canvas is never tainted and exports always work.

The server fetch:

- uses the item's `og_image_url` (from `media:content`, `media:thumbnail`, the enclosure, or the page's `og:image`), resolved against the item's link if relative;
- accepts `http` and `https` on the default port only, without user names or passwords;
- resolves the host and refuses private, loopback, link-local and cloud-metadata addresses, and connects to the address it checked, on every redirect (at most 3);
- stops after 10 seconds in total and 8 MB;
- accepts JPEG, PNG, WebP and GIF only, checked by the response's content type and by the file's own bytes; pictures over 40 megapixels are refused;
- re-encodes to at most 2400 px on the long side (PNG when the picture has transparency, otherwise JPEG).

A failure returns `404 IMAGE_UNAVAILABLE` and is remembered for 15 minutes, so a broken picture is not fetched again on every preview. The layer then shows its sample, or is hidden, as `if_empty` says. The endpoint is limited to 120 requests per 10 minutes per token.

## Export

Export saves the picture to the Library as usual, and records which feed item it was filled from. **Export and open Compose** adds the item's link at the end of the post text, unless the text already contains it.

## Where bindings come from

- **The editor.** Any template, whatever it started from.
- **Describe it.** When the description says the template is for posts made from articles, a blog or an RSS feed, Olli is told the tokens and can bind the headline, byline, summary and photo. Check the bindings in the editor: the model decides which layers get one.
- **From Figma.** A token written in a text layer's words or in a layer's name binds that layer. See [studio-figma.md](studio-figma.md).

## Filling on the server

`Studio::ServerRender::FeedFill` fills a template from an item the way the editor does. Automations use it, and so does the server-drawn image: `POST /v1/workspaces/:workspace_id/studio/templates/:id/renders/draw` takes `feed_item_id` (an RSS item's id, or `latest` for the newest item, of the feed `feed_id` when given). Bound layers take the item's values first and `values` go on top. With `compose`, the draft's text is the given `caption`, or else the template's caption for the item (its title by default), followed by the item's link. The avatar's and the MCP server's `create_studio_image` take the same two parameters.

## Operator setup

Apply migration `20261209400000`. It adds `rss_feed_items.author` and `studio_renders.rss_feed_item_id`. Authors fill in as feeds sync; items synced earlier have none until they are fetched again.

## Not included

- Feeds whose enclosure is audio or video (podcasts) store that file as the item's picture URL. The proxy refuses it and the layer falls back, but the page's `og:image` is not tried for those items.
