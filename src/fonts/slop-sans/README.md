# Slop Sans

A build of Inter that underlines English clichés as you type, with OpenType
contextual alternates. The post editor uses it (`MentionTextarea`).

- Source: https://github.com/context-dot-dev/slopsans, `dist/SlopSans.woff2` at
  commit `5773ac559bea48bc2d12abc88c2ef1474c092f9d` (version 3.100).
- License: SIL Open Font License 1.1, in `OFL.txt`. Keep it beside the font.

`SlopSans-Underlines.woff2` is the upstream file without its `ss01`, `ss02` and
`ss03` features. Those score whole passages as AI-written and are two thirds of
the file. The underlines do not use them. Olli's AI score uses the weights behind
`ss03` directly: see `src/lib/aiScore`.

To update, download the new `SlopSans.woff2` and run:

```sh
uvx --from 'fonttools[woff]' python trim.py SlopSans.woff2 SlopSans-Underlines.woff2
```
