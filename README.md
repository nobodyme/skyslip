<p align="center">
  <img src="docs/screenshots/icon.png" width="96" alt="SkySlip app icon: a dark screen with the notch at the top and four coloured squares under it">
</p>

<h1 align="center">SkySlip</h1>

<p align="center"><b>Your morning AI news, dropped from the top of the screen.</b></p>

<p align="center"><sub><img src="docs/sections/top-story.svg" width="10" height="10" alt=""> Top story&nbsp;&nbsp;&nbsp;<img src="docs/sections/builders.svg" width="10" height="10" alt=""> Builders&nbsp;&nbsp;&nbsp;<img src="docs/sections/model-launches.svg" width="10" height="10" alt=""> Model launches&nbsp;&nbsp;&nbsp;<img src="docs/sections/product-launches.svg" width="10" height="10" alt=""> Product launches&nbsp;&nbsp;&nbsp;<img src="docs/sections/business.svg" width="10" height="10" alt=""> Business&nbsp;&nbsp;&nbsp;<img src="docs/sections/prompts.svg" width="10" height="10" alt=""> Prompts</sub></p>

<p align="center">SkySlip brings <a href="https://thecuriousengineer.dev/daily/">The Curious Engineer's Daily</a> to your Mac's notch, once each morning.</p>

<p align="center">
  <img src="docs/screenshots/peek.png" width="620" alt="The notch dropped down with the day's top story, and Hide for today and See all 15 buttons">
</p>

<p align="center">
  <img src="docs/screenshots/list.png" width="300" alt="The whole day as a list, grouped under Top story and Builders">
  <img src="docs/screenshots/cards.png" width="300" alt="The top story as a full-size blue card, with the List and Cards switch above it">
</p>

- **Never in your way.** It shows up once each morning with the top story and hides with one click (*Hide for today*). Left alone, it goes back up after 12 seconds.
- **Nothing to set up.** No account, no settings, no API key and no permissions to grant. It opens at login and works offline, from the last day it fetched.
- **Curated by AI.** Each morning's picks are gathered and curated by Grok, with every item linking straight to the source.

## Install

You need macOS 14 or later, on Apple silicon or Intel. In Terminal, run:

```sh
curl -fsSL https://github.com/nobodyme/skyslip/releases/latest/download/install.sh | sh
```

It downloads the latest release, checks it against its checksum, puts SkySlip in **Applications** (replacing any copy already there) and opens it. Run it again any time to reinstall.

## Development

How the app gets its news, and how to build, run and release it, is in [DEVELOPMENT.md](DEVELOPMENT.md).
