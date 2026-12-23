# AI score

Scores how AI-written an English passage reads, from its letter patterns. It runs
in the browser: post text is not sent anywhere.

- Source: `source/rank.json` in https://github.com/context-dot-dev/slopsans at
  commit `5773ac559bea48bc2d12abc88c2ef1474c092f9d`. `weights.json` is its
  `weights`; its `threshold`, 1292, is `CUTOFF` in `aiScore.ts`. The font's `ss03`
  feature encodes the same weights as letter spacing.
- Derived from EcoGPT's DualDet-v3-9B (https://ecogpt.com,
  https://huggingface.co/ecogpt/dualdet-v3-9b). `EcoGPT-LICENSE.txt` requires a
  visible credit with a link to https://ecogpt.com wherever the score is used, so
  keep the credit in `AiScore.tsx`. It must not imply that EcoGPT endorses Olli.

What it can and cannot say:

- It needs 45 words and reads the first 160.
- At the cutoff, the authors' benchmark flagged 47 of 1,850 human passages (2.5%)
  and caught 1,291 of 1,850 AI passages (70%). None were social posts.
- The 0 to 100 number is our display scale with the cutoff at 50. It is not the
  probability that AI wrote the post.
