# Writing check

Spelling, grammar and style suggestions in every post text box, from
[Harper](https://github.com/Automattic/harper) (`harper.js`, Apache-2.0). English
only. It runs in a worker in the browser: post text is not sent anywhere.

- `rules.ts` decides which findings suit a social post. Harper is written for
  essays: unfiltered, it expands "FYI", flags hashtags and handles, and wants
  "its" in "It's not aggression, it's confidence."
- `engine.ts` runs Harper; `worker.ts` and `client.ts` put it on its own thread.
- The checker is a 20 MB file, about 8 MB to download. It loads once a text box
  with the check on has text in it, and the browser then caches it.
- The switch and added words are kept in the browser (`writingCheckStore`).

Before updating `harper.js`, run `npm test`: `writingCheck.test.ts` runs the real
checker, so it shows what a new version changes.
