<div align="center">

# EdgeCompanion

An all-in-one macOS app for the Corsair XENEON EDGE.

[![macOS 14+](https://img.shields.io/badge/macOS-14%2B-000000?logo=apple&logoColor=white)](#requirements)
[![Apple Silicon](https://img.shields.io/badge/Apple%20Silicon-arm64-555555)](#requirements)
[![Swift 6](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)](https://www.swift.org)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

**English** · [한국어](README.ko.md)

<img src="docs/dashboard.png" alt="EdgeCompanion dashboard on a XENEON EDGE: terminal, clock, temperatures, memory, launcher, CPU, Claude Code and Codex usage, audio output and system info" width="100%">

</div>

Corsair's iCUE doesn't support the XENEON EDGE on macOS. Touches land on the wrong display and
the panel settings can't be changed. EdgeCompanion handles both, and can turn the Edge into a
dashboard. It is an unofficial project and not affiliated with Corsair.

## Features

- Touch input mapped to the Edge. Supports tap, double tap, scrolling with momentum, hold then
  drag, and long press for right-click. Touching the dashboard doesn't move the mouse cursor.
- Dashboard widgets: clock, CPU per core, GPU, memory, network and disk, temperatures, power and
  Bluetooth device batteries, Claude Code and Codex usage limits, volume and output device,
  timer (±1 minute), app launcher, system info, and a full-height terminal widget.
- Ten machine monitors with dials, charts and bars. "System monitor" shows the whole Mac in one
  widget, from 1×1 to the full panel. The others go deeper: temperature sensors, chip clocks, power
  flow, memory pressure, storage and SSD health, network quality, app activity, battery detail and
  diagnostics.
- Each monitor has its own warning and critical limits. Past one, the whole widget flashes amber or
  red and names the reading; a sound and a banner while another page is showing are optional.
- Any widget can be placed as often as you like, each with its own settings: two clocks with
  different faces, several web pages, weather for several places, separate timers and terminals.
- A clock widget in four styles (digital, analog, flip tiles and binary), 12- or 24-hour, with or
  without seconds and the date. It can add up to four world clocks, the week number, day of the
  year, time zone, current weather, sunrise and sunset, and the moon phase, as many as fit its
  size. The analog style has eight dials: classic, minimal, railway, Roman, pilot, diver, sunburst
  and rings.
- Apple Music on the clock widget's second page: artwork, track, progress (tap to seek) and
  playback buttons. It comes to the front while music plays and steps back once playback stops.
- A Spotify widget: artwork (tap to open Spotify), track, progress (tap to seek), playback
  buttons and volume (a slider you can drag or tap; − / + on a compact 1×1), read from the
  Spotify desktop app. It never launches Spotify on its own. Optionally linked to your own
  Spotify app (Web API), the slider follows the active Spotify Connect device, and it adds a
  device picker, library browsing (playlists, albums, Liked Songs, recently played) and
  shuffle and repeat.
- A stocks widget: price, change and the day's line for up to 24 stocks, indices, currencies or
  cryptocurrencies, set as Yahoo Finance symbols in the widget's settings. A few
  symbols show as large tiles, more as a list, and more than fit on further pages. No account or
  key is needed; prices may be delayed.
- A calendar widget: what's coming up in the next two weeks and a month with each day's events,
  from the accounts in the Mac's Calendar app (iCloud, Google, Exchange and others). Tap a day for
  its events, tap an event to open Calendar. Calendars can be left out in the widget's settings.
- A web page widget showing any address you set, with logins kept between launches. A large value
  that a page keeps saving again is written to disk at most once a minute.
- Photo and video widgets: a photo, GIF or video filling the card on an
  endless loop, muted and paused while the Edge is off. Tap to pause or resume. Or an album or
  folder from Apple Photos, iCloud photos and shared albums included, as a slideshow; tap a photo
  to go back, pause or skip, mark it a favorite, remove it from its album or hide it.
- A sleep widget: keeps the Mac and its displays awake for 1, 4, 8 or 24 hours (like
  `caffeinate -d`), and swiping up on it then tapping puts the Mac to sleep.
- A weather widget: current weather, the next hours and the coming days for a place you pick in
  the widget's settings, in °C or °F. Behind it is the sky there as it is now: falling rain or snow,
  drifting clouds, fog, lightning, and the sun or moon for the time of day. No account or API key is needed.
- A Discord widget: shows when you're on a call with no setup.
  Linked to your own Discord application, it also shows the channel, who is in it and speaking,
  and controls Discord's mute, deafen and leave.
- A SmartThings widget for the house, made for the full 8 × 2 panel and working down to 2 × 1:
  lights, plugs, switches, TVs, locks, garage doors, shades, valves, thermostats and air
  conditioners as tiles you tap, with a bar for dimmers and − / + for setpoints, and sensors (doors
  and windows, motion, presence, leaks, smoke, temperature and humidity) with their readings. Room
  chips filter the tiles, more than fit turn as pages, and scenes run from a column at the side.
  Unlocking, and opening or closing doors and valves, take a second tap. Each SmartThings widget
  can show one location and leave devices out.
- An X feed widget: your X account's home timeline, the posts of the accounts you follow, with each
  author's picture and name, the time, the text, a thumbnail and the reply, repost and like counts.
  A 1×1 shows the newest post, narrow sizes a list and wide ones columns side by side, all scrolled
  by touch. It reads through your own X developer app on X's pay-per-use API, and as little as it
  can (see Usage).
- Mac notifications on the Edge (optional): when a notification banner appears, the dashboard
  blurs and shows it large for about two seconds.
- A grid of 8 columns by 2 rows per page, so up to sixteen 1×1 widgets; a widget can be up to
  8 columns wide and 2 rows high, and sit on any cells, with gaps wherever you like. Several dashboard pages, widgets with their own pages, and a
  layout editor in Settings.
- Turn the Edge upright and every page stands up with it: the grid becomes 2 columns by 8 rows, the left of a page
  goes to the top, and each widget lays itself out for its new shape. The Edge's own orientation sensor tells the
  app which way it stands, and the app turns the picture to match, as System Settings › Displays › Rotation would
  (Settings › General, on by default). The layout editor in Settings stands up with it.
- 80 dashboard themes in eight families of ten (Essentials, Nature, Sky, Space, Technology,
  Futuristic, Materials and Abstract), 12 of them light. Each has its own background, widget and
  terminal colors and widget borders. Transparency is adjustable per theme and per widget, and 39 of
  the themes have a moving background.
- Any theme can stand on the sky as it is now over a place you choose, in place of its own background:
  it follows the sun, the moon and the weather through the day.
- Panel white balance over DDC/CI. The values are stored in the panel, so they stay after the
  app quits. The D65 preset corrects the bluish factory white.
- In dashboard mode the mouse pointer can't enter the Edge (hold <kbd>Option</kbd> to let it in),
  the Dock stays off it, and other windows that end up there are moved to the main display.
- The panel is recognized by its serial number; settings are applied again after reconnecting
  or waking from sleep.
- Uses about 1–2% of one CPU core while the dashboard is visible, and stops sampling while the
  Edge is asleep or unplugged. With the system monitor on screen it is about 4%. Monitors share their
  readers, so more of them add little.
- English and Korean UI.

## Widgets

<p align="center">
  <img src="docs/widgets.png" alt="Dashboard widgets: clock, temperatures, memory, launcher, CPU, Claude Code and Codex usage, volume, system info, power, network, a looping video, GPU, Discord on a call, the sleep widget and the timer" width="100%">
</p>

## In use

<p align="center">
  <img src="docs/setup.jpg" alt="A XENEON EDGE below a monitor, running the EdgeCompanion dashboard" width="85%">
</p>

## Requirements

- Apple Silicon Mac with macOS 14 or later (tested on macOS 26, MacBook Air M5 15-inch)
- XENEON EDGE connected over USB-C (DisplayPort Alt Mode) for DDC/CI
- Xcode or the Command Line Tools (Swift 6)

## Install

There are no prebuilt releases yet. Build it from source:

```sh
git clone https://github.com/Seol-JY/xeneon-edge-companion.git
cd xeneon-edge-companion
scripts/make-cert.sh            # once: creates a local self-signed code-signing certificate
scripts/build-app.sh --install  # builds, copies to ~/Applications and launches
```

macOS ties privacy permissions to the code signature. With the local certificate they survive
rebuilds; with ad-hoc signing they have to be granted again after every build. To use another
certificate, set `SIGN_ID` or write its name to `.signing-identity`. Set `BUNDLE_ID` to build
under your own bundle identifier.

Permissions requested on first launch:

| Permission | Used for |
|---|---|
| Input Monitoring | Reading the touch controller |
| Accessibility | Touching other apps' windows, the pointer guard, moving windows |
| Automation (Music) | Artwork, position and playback buttons for Apple Music. Asked the first time music plays; without it the track still shows |
| Automation (Spotify) | Artwork, position, playback buttons and volume for the Spotify widget. Asked the first time the widget sees Spotify running; without it the track still shows after the next change |
| Photos | Media widgets showing a Photos album. Asked the first time you click "Photos album…" |
| Calendars | The calendar widget's events. Asked when you tap Allow on the widget or in Settings; without it the month still shows |
| Local Network | Pinging your router. Asked when a Network quality widget is set to ping the router |

## Usage

The menu bar menu shows the Edge and touch status, switches between dashboard mode and regular
display mode, applies color presets and opens Settings.

- Moving a finger scrolls. Holding briefly and then moving drags. Holding still right-clicks.
- Settings → Touch → Sound on touch plays a short sound each time a finger lands on the Edge, on the
  dashboard or on another app. There are seven: Tap, a soft fingertip on glass and the default; Tick,
  like a phone keyboard; Click, like a mouse button; Pop, a soft bubble; Wood, a wood-block knock;
  Glass, a light tap on a glass; and Chirp, the rising chirp of earlier versions. Choosing one plays
  it.
- Two more sounds there go with what moves on the dashboard. Sound on page turns plays as a swipe or a
  tap on the dots turns the page, rising for the next page and falling for the previous one: Swish, a
  soft swish of air and the default; Slide, a smooth low glide; Paper, a page's rustle; or two short
  electronic ones, Blip, a tight synth blip that snaps to a second pitch, and Data, a burst of four tiny
  blips. Sound on opening and closing widget settings plays a pair, one as a widget turns over to its
  settings and a softer one as it turns back: Page, a large sheet of paper turning, the default; Swoosh, a
  breath of air rising and falling; Notes, two soft notes going up and down; or two short electronic ones,
  Servo, the zip of a small motor, and Switch, a two-stage digital click. Nothing sounds when no page
  turns or when the page is changed in Settings. If you already had the touch sound on, both start on.
- All the sounds come out of the Mac's sound output, so the system volume and mute apply. They share one
  volume of their own, with a button that plays those that are on, one after another.
- Swipe sideways on the dashboard to change pages. Widgets with dots at the bottom have their own
  pages; swipe on the widget or tap a dot.
- Every dashboard widget has its bottom-right corner turned up like a page. Touch the corner and the
  widget's page turns away from it like a book's, uncovering its settings: what it shows, its size, column,
  row and page, or removing it. Small widgets' settings then spread to 2×2. Settings that don't fit scroll;
  drag anywhere on them. Touch the ✕ tab in the corner of the settings, or tap Done, to turn the widget's page
  back over them.
  Text is typed on the Mac's keyboard after touching the field.
- Settings → Dashboard → Widget layout: drag a tile to any cell. The others stay where they are; only
  tiles in the way move, as little as possible. Click a tile to change its width and height, move it a
  cell at a time with the arrows, move it to another page or remove
  it. The settings below the layout are those of the tile you clicked, and change only that widget.
  Removing a widget removes its settings and leaves its cells free.
  Sizes, widgets and pages without enough room are disabled. With the Edge upright the layout stands
  up beside the tile's controls, and dragging, the arrows, width and height all go by the screen; laid
  down again, the Edge shows the same layout lying down.
- Drag a page's tab above the layout to change the order of the pages. The Edge keeps showing the page
  it is on.
- "Add widget…" lists the widgets by family: Monitors, Time & date, Weather, Photos & video, Music &
  sound, Web pages, News, Social, Finance, Home, Developer, Mac controls and Layout. Pick a family, or search all
  of them by name or by what a widget shows. "Add all" beside a family adds one of each of its widgets:
  to the current page if they fit on it together, otherwise to a new page at the end.
- Web page widget: click its tile in the widget layout and set the address and zoom. "Open"
  shows the same page in a window on the main display, for signing in with a keyboard; all web
  page widgets share its cookies. Links that leave the page show a home button on the widget.
- Photo and video widgets: click the tile in the widget layout, then "Choose file…". The file is
  copied into `~/Library/Application Support/EdgeCompanion/Media`, so the original can be moved or
  deleted. Fill crops to the card; Fit shows the whole picture.
  "Photos album…" picks an album, a folder (all the albums in it) or a shared album instead, with
  how often the photo changes and shuffle. It shows still photos only, and picks up changes to the
  album after about five minutes, when the photo next changes. macOS gives apps only the system photo library: to use another
  `.photoslibrary`, open it in Photos and choose Settings → General → Use as System Photo Library.
  For iCloud photos, turn on iCloud Photos (and Shared Albums) in Photos → Settings → iCloud.
  On the Edge, tapping a photo holds it and shows its date and album with back, pause and next,
  Favorite, Remove and Hide. Remove takes the photo out of the album it came from (for a folder,
  the album in it) and leaves it in the library; Hide moves it to Hidden in Photos. Both ask for a
  second tap. Remove shows only for albums you made, and none of the three for shared albums.
  Each change plays a short macOS sound once Photos has made it: Hero for a new favorite, Bottle
  when one is taken off, the Dock's poof for Remove and Blow for Hide. Tink asks for the second tap,
  and Basso means Photos refused the change.
- Spotify widget: works as is with the Spotify app on this Mac, including volume. For devices,
  library, shuffle, repeat and volume on a Spotify Connect device, click its tile in the widget layout: create an app at developer.spotify.com/dashboard,
  add the redirect URI shown there (`http://127.0.0.1:47823/callback`), tick Web API, add your
  account under User Management while the app is in development mode, paste its Client ID and
  click Connect Spotify. No client secret is needed (PKCE). Devices and Library buttons then show
  on the widget and open a full-width sheet. Controlling playback needs Spotify Premium.
- Discord widget: works as is. To see members, click its tile in the widget layout and open How to link.
  Discord only opens voice data to an application's own testers, so each user creates an
  application on the developer portal, adds `http://localhost` to its OAuth2 redirects, pastes its
  Client ID and Client Secret, and approves the prompt in Discord. Once linked, the second widget
  page shows and changes Discord’s microphone and output devices.
- SmartThings widget: click its tile in the widget layout and connect. With your own SmartThings
  API app (the link renews itself; since November 2026 making one needs a paid SmartThings
  Developer Plan on the account, chosen on the Developer Workspace's plans page): install the
  SmartThings CLI (`brew install smartthingscommunity/smartthings/smartthings`), run
  `smartthings smartapps:create` to make an API Access app, and pick the scopes `r:devices:*`, `x:devices:*`, `r:locations:*`, `r:scenes:*` and
  `x:scenes:*`, and the redirect URI `https://httpbin.org/get` (or any https address you control).
  Paste the Client ID and Client Secret it prints and click Connect SmartThings, allow access in the
  browser, then paste the address the browser lands on back into Settings. A personal access token
  from account.smartthings.com/tokens works too, but tokens made since December 30, 2024 expire
  after 24 hours, and SmartThings means them for testing. Below the account, pick the widget's location, whether it shows scenes, and which
  devices it shows; the same settings are on the widget's back.
- X feed widget: click its tile in the widget layout. It needs your own X developer app:
  1. Sign in at console.x.com with your X account and open your app, or create one.
  2. Under User authentication settings, turn on OAuth 2.0 with app type Native App and Read
     permission, and add the callback URL `http://127.0.0.1:47824/callback` exactly.
  3. Set a spending limit under billing.
  4. Copy the OAuth 2.0 Client ID (not the API key, secret or bearer token) and paste it in Settings.
  5. Click Connect X and allow access in the browser.

  No client secret is needed (PKCE), and all X feed widgets share the connection. Below it, each
  widget can hide replies and reposts, turn thumbnails off, and read every 15, 30 or 60 minutes;
  the same settings are on the widget's back. Tap the arrow on the widget to read new posts now, at
  most once a minute.

  What it costs: X bills pay-per-use from your credits for every resource it returns, about $0.005
  a post, $0.010 a user and $0.005 a media object, and doesn't bill again for what it already
  returned that UTC day. The widget keeps reads down. It reads only while it is on screen and the
  Edge is awake, and asks only for posts newer than the newest it has, at most 10 at a time. Hidden
  replies and reposts are left out by X, so they aren't billed. Authors' names and pictures are
  looked up once and kept for a month instead of with every read. Widgets with the same settings
  share one feed, and the last 50 posts are kept, so a relaunch doesn't read them again. On screen
  all day at 15 minutes, that is at most 96 reads of 10 posts, 960 posts or about $4.80, and far
  less when fewer new posts come in; thumbnails can add a media read each. Signing in reads your
  account once (one user). Settings shows the posts loaded today (UTC) and an estimate; X's
  Developer Console has the real bill. When the credits run out or the spending limit is reached,
  the widget stops reading and says so until you tap Try again or the next UTC day. If X stops
  accepting the sign-in, the widget asks you to reconnect in Settings.
- Monitors: the settings on a widget's back, or below its tile in the widget layout, have a warning and a critical limit
  for each reading, how long it has to stay past the limit, the sound and the banner. Coloured marks
  on the gauges and dashed lines in the charts show the limits. Tap a flashing widget to silence it
  until its level changes. Limits of CPU load, GPU load, system power, disk latency and single apps start
  switched off. They are checked while the dashboard is visible, for the widgets on every page.
  Readings a Mac doesn't report show "—" or are left out; on macOS 27 the chip no longer reports the
  power of its CPU, Neural Engine and memory.
- Network quality widget: it pings nothing until you pick the router or the internet (1.1.1.1).
- Terminal widget: its height fills both rows; set its width (2–8 columns) and font size by clicking its tile in the widget layout. The session stays alive when switching pages.
- Notifications on the Edge: turn on Settings → Dashboard → Notifications. Only banners macOS
  actually shows are picked up, so Focus, apps with banners off and the "Show previews" setting
  all apply as they do on the Mac.
- If tmux is installed, terminals run in their own tmux server and keep running when the app
  restarts. Attach from another terminal with `tmux -L edge attach -t edge`; further terminals are
  `edge-2`, `edge-3` and so on. A terminal that is removed and added again returns to its session.

### Claude Code, Codex and Grok usage

The usage widget has one page per tool: swipe it or tap its dots to switch. Claude Code and Codex
show their 5-hour and weekly limits, Grok its plan usage window. It does not read any login
tokens. Tools whose CLI isn't installed have no page, and each widget remembers the page you last viewed.

- Claude Code 2.1.80 and later pass rate-limit data to the configured status line command.
  Click the AI usage tile in Settings → Dashboard, then Connect, to register EdgeCompanion as that command. It backs
  up `~/.claude/settings.json` first and won't replace an existing status line. Only the
  percentages and reset times are stored. Claude Code's status line then shows `5h 12% · 7d 30%`.
- For Codex, the app asks the Codex CLI's `app-server` (`account/rateLimits/read`); the CLI makes
  the authenticated request itself. Without the CLI, the last session log is used.
- For Grok, the app runs the Grok Build CLI's `grok usage --json` every few minutes (backing off
  after failures); the CLI makes the authenticated request itself. The reply is read without
  depending on exact field names. Until the installed CLI can report plan usage (it currently
  prints "can't show your plan's usage here yet"), the Grok page shows "Usage not available yet"
  and starts showing the usage on its own once the command works. If the JSON has no usage window
  it shows "unrecognized usage format" and logs only the top-level key names.

Anthropic's terms don't allow using a Claude subscription's OAuth token in other apps, which is
why the status line is used instead.

### Themes

Settings → Color → Dashboard theme changes the whole dashboard at once: background image or color,
card color, transparency, border and corners, text, the color of every reading, figures and the
terminal's colors. Pick a family, then one of its ten themes. It applies immediately and doesn't need
the Edge to be connected. Midnight (Essentials) is the default. Light themes also switch the web page
widget and notifications to their light appearance; a program in the terminal that assumes a dark
background needs its own light color scheme there.

Every theme frames the widgets in its own way: thin lines in Essentials, leaf-shaped corners, ice and
snow in Nature and Sky, instrument bezels, circuit pads and screws in Technology, neon and cut corners
in Futuristic, bevels, rivets, gold inlays and stitching in Materials. Frames never change a widget's
size.

The Transparency slider below the themes goes from solid to clear and is remembered for each theme;
Default returns to the theme's own value. To change one widget only, click it in Settings → Dashboard
or touch its turned-up corner on the Edge; that value stays in every theme until you choose Same as theme.
A card made clearer than the theme's own puts a soft halo behind its text. Terminals stay solid until
you change the transparency, and a web page or a weather widget's sky covers its whole card.

The themes marked ▶ have a moving background instead of a still image: drifting clouds and mist, rain,
snow, a turning galaxy, signals on a circuit board, a grid rushing by. Moving backgrounds in the same place
turns them all off. They stand still with macOS's Reduce Motion or Low Power Mode on, behind a page filled
by a web page or solid terminals, and while the dashboard is hidden or the Edge is asleep; on battery alone
they keep moving. They are drawn 15 to 30 times a second, depending on how fast they move. On an M4 the
drawing took 0.5–3.5% of one CPU core in a test window and, depending on the theme, 0.3–7% of the GPU
off screen. macOS's own work of putting them on the panel comes on top and isn't in these figures.

Settings → Color → Weather and time of day background puts the sky over a place behind the dashboard, in
every theme, in place of the theme's background. Dawn, daylight, dusk and night follow the sun there, with
the moon in its phase and the stars; clouds, rain, snow, fog and lightning follow the weather. The light is
updated every minute and the weather every 15 minutes, and new weather comes in over a few seconds. The
place is the one of your weather widget, or of a clock showing the weather, unless you choose another.
Until the first forecast arrives, or without internet, the sky is clear or keeps the last weather, and still
follows the time. Cards, text and colors stay the theme's, but the cards let more through than usual, as far
as text stays readable; the Transparency slider still has the last word. Behind light themes a day is as
bright as outside, behind dark ones it is held back. It moves and stands still by the same rules as the
themes' moving backgrounds, at 10 to 30 frames a second, and goes on following time and weather while it
stands still.

The sky behind a weather widget looks the same in every theme. It moves and stands still by the same
rules, at 10 to 30 frames a second. Sky background in the widget's settings turns it off, and the widget
stands on the theme's card again.

| Family | Themes (☀︎ = light, ▶ = moving) |
|---|---|
| Essentials | Midnight, Graphite, Daylight ☀︎, Slate, Navy, Onyx, Espresso, Burgundy, Porcelain ☀︎, Linen ☀︎ |
| Nature | Aurora ▶, Forest ▶, Ember, Ocean ▶, Glacier ☀︎, Canyon, Autumn ▶, Meadow ☀︎, Lagoon ▶, Lavender |
| Sky | Dawn, Azure ☀︎ ▶, Overcast ☀︎, Golden Hour, Dusk, Moonlight ▶, Starlight ▶, Storm ▶, Rain ▶, Snowfall ▶ |
| Space | Nebula ▶, Galaxy ▶, Eclipse ▶, Lunar, Mars, Saturn, Orbit ▶, Supernova ▶, Solar ▶, Deep Space |
| Technology | Circuit ▶, Blueprint, Oscilloscope ▶, Amber Terminal ▶, Data Center ▶, Fiber ▶, Silicon, Radar ▶, Network ▶, Binary ▶ |
| Futuristic | Synthwave ▶, Neon City ▶, Hologram ▶, Hyperspace ▶, Reactor ▶, Quantum ▶, Lattice ▶, Wireframe, Chrome ▶, Plasma ▶ |
| Materials | Marble ☀︎, Nero, Walnut, Birch ☀︎, Steel, Copper, Carbon Fiber, Velvet, Concrete, Malachite |
| Abstract | Silk ▶, Prism ▶, Mosaic, Papercut ☀︎, Bauhaus, Ink Wash ☀︎ ▶, Bloom ▶, Zen ☀︎, Origami, Halftone ▶ |

### Color

Settings → Color also writes the panel's RGB gains (VCP 0x16, 0x18 and 0x1A, under the User 1 preset
set with 0x14). No other VCP codes are written, including input select, power and factory reset,
which could turn off a panel that has no buttons. Brightness is left to tools such as
MonitorControl.

## Privacy and security

- Network requests are made only by features you turn on: the web page widget loads its page,
  and for Apple Music tracks without artwork the track's title and artist are sent to Apple's
  iTunes Search API to find the cover. The Codex and Grok CLIs make their own requests when the
  usage widget is shown. A linked Discord widget exchanges its token with discord.com and loads avatars from
  Discord's CDN.
- Discord is read over the desktop client's local RPC socket; the Client Secret and tokens are
  kept in the login keychain. Without a link, only Core Audio's list of which apps use the
  microphone is checked.
- Notification banners are read with the Accessibility permission, only as they appear on screen.
  Their contents stay on this Mac.
- The weather widget uses [Open-Meteo](https://open-meteo.com/) (data under CC BY 4.0). Searching
  for a place sends what you typed. While the widget, a clock showing the weather or the weather
  background is on screen, the chosen place's coordinates are sent every 15 minutes. The Mac's own location is
  never read.
- Apple Music is read through its own notifications and AppleScript; macOS asks once for
  Automation permission.
- Spotify is read the same way, through the desktop app's notifications and AppleScript, only
  while it is running. Volume uses Spotify's sound volume (0–100) and never launches the app;
  when the Web API is connected it sets the active device's volume instead, and falls back to
  AppleScript for the local app if that request fails. Covers load from Spotify's image CDN;
  without Automation the cover is looked up on Spotify's public oEmbed page for the track. The
  Spotify Web API is used only once you connect your own Spotify app: sign-in uses PKCE through
  a one-shot listener on 127.0.0.1:47823, tokens are kept in the login keychain, and playback
  state is polled every 30 s only while a Spotify widget is on screen.
- The SmartThings widget talks only to SmartThings' cloud API (api.smartthings.com), once you
  connect it: the devices with their state once a minute, scenes every 30 minutes and rooms and
  locations every hour, only while the widget is on screen and the Edge is awake, plus the commands
  you tap. Left on screen all month, that is under half of the Developer Plan's 100,000 calls. The Client Secret and tokens are kept in the login keychain. Signing in with an app opens
  SmartThings' consent page in your browser, which then goes to the redirect address you registered
  (by default httpbin.org, which only shows that address back).
- The X feed widget talks only to X's API (api.x.com), with your own app's Client ID and the access
  you granted, once you connect it: your account's name once at sign-in, then your home timeline's
  newest posts every 15 minutes (or the interval you pick) only while the widget is on screen and
  the Edge is awake, plus the names and pictures of authors it hasn't seen in a month. Pictures and
  thumbnails load from X's image CDN (pbs.twimg.com) and are cached in
  `~/Library/Caches/EdgeCompanion/XImages`. Sign-in uses PKCE through a one-shot listener on
  127.0.0.1:47824, and the tokens are kept in the login keychain and never logged. The last 50
  posts, their authors and the day's read count are kept in
  `~/Library/Application Support/EdgeCompanion/x-feed.json`. Disconnect ends the sign-in on X and
  forgets the posts.
- The stocks widget sends the symbols you set to Yahoo Finance's public chart endpoint, without an
  account or cookies: every minute while a market is open and every 15 minutes otherwise, only while the
  widget is on screen, plus once when you apply new symbols in Settings. The endpoint is
  undocumented and could change.
- The machine monitors read everything on this Mac and send nothing, with one exception you turn on:
  a Network quality widget can ping your router, or Cloudflare's 1.1.1.1, every 2 seconds. Of crash and
  panic reports only the file names and dates are read. The name of your Wi-Fi network isn't read.
- Calendar events are read through Apple's EventKit, only while the calendar widget is on screen.
  They stay on this Mac and are never changed.
- Connecting Claude Code rewrites `~/.claude/settings.json` after saving a timestamped backup next
  to it. Disconnect removes the entry.
- Without the Codex CLI, the newest Codex session log is read for its `rate_limits` record only.
- Grok usage comes from running `grok usage --json`; `~/.grok/auth.json` is never read.
- Settings are stored in user defaults and logs in `~/Library/Logs/EdgeCompanion`.
- Photos albums are read through Apple's PhotoKit only for widgets you give an album. The library
  changes only through the Favorite, Remove and Hide buttons on a photo. macOS downloads photos
  that are only in iCloud as they come up. Only the album's identifier and name are saved.
- The app isn't sandboxed, because SMC sensors, DDC and the touch controller need direct hardware
  access.
- Some features use private macOS APIs (DDC through `IOAVService`, chip clocks through IOReport, hiding
  the cursor from the background). They are optional, and the app keeps working if they fail.

## FAQ

<details>
<summary><b>Does multi-touch work?</b></summary>

No. The panel firmware enables multi-touch only for Windows and reports a single contact on
macOS, so all gestures use one finger.
</details>

<details>
<summary><b>Touch status says another app is using the controller.</b></summary>

Only one app can open the touch controller at a time. Quit other XENEON EDGE touch drivers.
</details>

<details>
<summary><b>Where are the logs?</b></summary>

In `~/Library/Logs/EdgeCompanion/EdgeCompanion.log`, and in Settings → Diagnostics.
</details>

## Development

```
Sources/EdgeCore        Logic with unit tests: touch reports, gestures, mapping, DDC packets, pointer and grid geometry
Sources/EdgeCompanion   The app: display, color, touch, pointer guard, dashboard, telemetry, usage, settings
Tests/EdgeCoreTests     Unit tests (swift-testing)
scripts/                Build, signing and test scripts
```

The theme families are in `Sources/EdgeCore/ThemeCatalog.swift`. Most themes are a short recipe of key
colors, from which `ThemeRecipe.swift` derives the rest; the tests check that text and colors have
enough contrast, also over the images. `ThemeFrames.swift` describes each theme's frame, and
`CardChrome.swift` draws it. The images (`Resources/Themes`) are drawn by the code in
`scripts/theme-backgrounds`. Widgets take every color from `Theme`, so they follow the selected theme.
The moving backgrounds are Metal shaders in `Resources/Themes/Live.metal`, one function per theme.
`LiveScene.swift` says which themes have one and compiles them when first needed, so building the app
doesn't take Xcode. The tests draw every scene at several moments and check the text over it.
The weather widget's sky is in `Weather.metal`, and `WeatherScene.swift` turns the weather, the sun's
height and the moon's phase at the place into what it draws. The sky behind the whole dashboard is in
`Sky.metal` and `SkyBackdrop.swift`, which also decides how clear each theme's cards are over it.

```sh
scripts/test.sh                                   # unit tests
```

## Acknowledgements

Parts of the code and approach come from [exelban/stats](https://github.com/exelban/stats),
[vladkens/macmon](https://github.com/vladkens/macmon),
[MonitorControl](https://github.com/MonitorControl/MonitorControl),
[DockAnchor](https://github.com/bwya77/DockAnchor) and
[SwiftTerm](https://github.com/migueldeicaza/SwiftTerm). The touch protocol details come from the
community XENEON EDGE driver projects. The terminal font is
[JetBrains Mono](https://github.com/JetBrains/JetBrainsMono) with
[Nerd Fonts](https://github.com/ryanoasis/nerd-fonts) icons, and dashboard text is set in
[Pretendard](https://github.com/orioncactus/pretendard). See
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

## Feedback

Bug reports and suggestions are welcome in [Issues](../../issues). Please include your macOS
version and the log from Settings → Diagnostics. If you find the project useful, a star helps
other XENEON EDGE owners find it.

## Disclaimer

This software is provided as is, without warranty of any kind. It writes settings to the display
over DDC/CI, takes over the touch controller, posts input events and uses private macOS APIs. Use
it at your own risk. The authors are not responsible for any damage, data loss, hardware problems
or other issues that result from using it.

## License

[MIT](LICENSE). CORSAIR and XENEON are trademarks of their owner and are used here only to name
the hardware.
