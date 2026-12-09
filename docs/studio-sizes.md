# Studio sizes

Every Studio template comes in the four common post shapes:

| Key | Name | Pixels |
|---|---|---|
| `1:1` | Square | 1080 × 1080 |
| `4:5` | Portrait | 1080 × 1350 |
| `9:16` | Story | 1080 × 1920 |
| `16:9` | Landscape | 1920 × 1080 |

The **main design** is the one the template was made in. When its shape is one of the four, it stands for that shape. When it is another shape (such as 1200 × 628), it is kept as an extra size, so the template has five.

## Editing

The size buttons above the canvas pick the size that is shown. In **Edit design**, changes to the canvas and its layers (position, size, text style, adding or removing a layer) apply to that size only. The palette, the fonts, the fields and the post text are shared by every size.

A size with no layout of its own is laid out from the main design each time it is shown:

- layers that span the canvas, such as backgrounds and full-bleed photos, stretch with it;
- other layers keep their proportions, scaled by the smaller of the two stretches, and keep their place: the same distance from an edge they were near, or the same position within the content area (the canvas inside its safe area);
- the Story size keeps clear of the top 14% and bottom 20%, where Stories and Reels show their own controls.

Until the design is saved, such a size follows changes to the main design. **Saving the design stores a layout for every size**, so from then on each size changes only when it is edited. **Lay it out again from the main design** drops a size's own layout.

A field shown in any size stays a field. Filling it in fills every size that shows it.

## Exporting

- **Open in Compose** and **Save** draw every size and keep them in the Library as one stack: the main design's size is the asset the Library lists, and the others are its sizes (`assets.rendition_of_id`), as with merged videos. One render row records the values.
- **Download** saves the size on show as a PNG.

Compose sends each network the size that fits it best, and the person can choose another. For images the shapes are 4:5 on Instagram, Facebook and Threads (Instagram takes images from 4:5 to 1.91:1 only), 1:1 on LinkedIn and Bluesky, and 16:9 on X. `Assets::SizeChoice` and `src/lib/mediaSizes.ts` hold the same table.

## API

`POST /v1/workspaces/:workspace_id/studio/templates/:template_id/renders` takes `files[]`: PNGs with the main design's shape first, then any of the other standard shapes, each once and at most five in all. A stack that breaks these rules is refused with `422 INVALID_SIZE`, and nothing is kept. A single `file` is still accepted and kept as it is.

The template definition holds the stored layouts in `sizes`: `[{ key, canvas, layers }]`. `Studio::TemplateSchema.normalize` keeps standard shapes only, each once and never the main design's own shape, and keeps a field while a layer in any size shows it.
