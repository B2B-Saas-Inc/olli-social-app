"""Rebuilds SlopSans-Underlines.woff2 from the upstream SlopSans.woff2. See README.md."""

import sys

from fontTools import subset
from fontTools.ttLib import TTFont

source, output = sys.argv[1:3]
font = TTFont(source)

options = subset.Options()
options.flavor = "woff2"
# Everything but ss01, ss02 and ss03, the passage scores.
options.layout_features = ["calt", "kern", "mark", "mkmk", "ccmp", "locl"]
options.name_IDs = ["*"]
options.notdef_outline = True
options.recalc_timestamp = False

subsetter = subset.Subsetter(options)
subsetter.populate(unicodes=list(font.getBestCmap()))
subsetter.subset(font)
subset.save_font(font, output, options)
