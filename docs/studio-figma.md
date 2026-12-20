# Studio: importing from Figma

A member pastes a link to one Figma frame and Studio brings it in as a template. Each member signs in to Figma themselves, because Figma opens only the files that person can open.

## Setting it up

Imports stay off (the Studio page says "not set up on this server yet") until the API has a Figma app's details.

1. In Figma, create an OAuth app at https://www.figma.com/developers/apps under the team that owns Olli.
2. Add the redirect URL `https://api.ollisocial.com/v1/integrations/figma/callback`.
3. Select the scopes `file_content:read` and `current_user:read`. Olli asks for nothing else and never writes to Figma.
4. Set `FIGMA_CLIENT_ID`, `FIGMA_CLIENT_SECRET` and `FIGMA_REDIRECT_URI` (the URL above) on the API and its worker.
5. Publish the app. A private app works only for people in the team or organisation that owns it; customers need a public app, which Figma reviews before anyone outside can sign in. A draft app works for its owner only.

## What comes in

| In Figma | In Studio |
|---|---|
| The frame | The canvas, at the frame's size (a frame under 600 px is drawn larger; one over 4000 px smaller), with its plain or linear-gradient background |
| Text | A text layer and a field to fill in, with its size, weight, alignment, line height, case and colour. A font Studio does not have is set in the template's heading or body font |
| Rectangle, ellipse or line in one plain colour | A shape, with its corner radius and stroke |
| Rectangle or circle filled with a picture | An image field holding that picture, saved to the Library |
| Vectors, icons, gradients on shapes, masks, anything rotated | A flat picture that Figma draws, saved to the Library and not editable |
| Hidden layers | Left out |
| Text that contains a feed token, such as `{{title}}` or `By {{author}}` | A text layer bound to the RSS feed with those words. Its sample wording shows a plain word in place of each token ("Title", "By Author") |
| A text layer whose *name* contains a feed token | Bound the same way; the layer's own words stay as its sample |
| A picture-filled layer whose name contains `{{image}}` | An image field that takes the feed item's picture |

The tokens are the ones in [studio-feed-fields.md](studio-feed-fields.md). A token the feed does not have, such as `{{price}}`, is left as plain words to fill in.

A template holds 40 layers. A frame with more has its text-free groups flattened into pictures; if that is still too many the import says so.

The frame's own picture is kept as the template's source, so the editor's "Compare with the original" works.

## Limits

Figma counts file reads per person, by their seat and the file's plan. One import makes two reads of the heavily limited kind (the frame, then its pictures). Viewer seats and files on Figma's free plan get very few a month; when Figma refuses, the template fails with how long to wait. An import is never retried on its own.

Importing uses no AI request.
