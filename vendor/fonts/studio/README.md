# Studio fonts

The twelve families Studio templates may use (`Studio::TemplateSchema::FONTS`), for
`Studio::ServerRender`, which draws templates on the server with Pango and libvips.

- Source: https://github.com/google/fonts, under `ofl/<family>/` (TTF files, unmodified).
- License: SIL Open Font License 1.1. Each family folder keeps its own `OFL.txt`.
- Variable fonts are used where the family has one (Inter, Montserrat, Playfair Display, Roboto,
  Oswald, Space Grotesk, Merriweather); Poppins, Lato, DM Serif Display, Bebas Neue and
  Archivo Black are static files. Italics not included here are slanted by fontconfig.
- Which files are loaded for which family: `app/services/studio/server_render/fonts.rb`.
  A family the server does not know falls back to Inter.
