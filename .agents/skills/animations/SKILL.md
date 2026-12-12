---
name: animations
description: Rules for GIFs, videos and animated SVGs in SkySlip's README, docs or PRs. Use whenever you make, change or check an animation or demo for them.
---

# Animations for the README, docs and PRs

- The README's notch animation, `docs/notch-demo.svg`, is built by `scripts/notch-demo/make.sh` from the app's own renders. Re-run it, rather than editing the SVG, whenever the pill, peek, List or Cards look different (DEVELOPMENT.md has how).
- Animate an SVG with SMIL (`<animate>`) over plain SVG shapes and `<image>`s rather than making a GIF.
- Never wrap HTML in a `<foreignObject>`: WebKit draws that half blank or in the wrong place.
- Keep them small, under about 1 MB, and tell me the size: everything committed stays in the repo's history.
- They must work on a phone too, not only on desktop. Check them in the iPhone simulator's Safari (it's WebKit, like the GitHub app): open the page on GitHub, in light and dark, and watch the whole loop.
