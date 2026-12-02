# CrewBar

**A little crew that lives on your MacBook Pro's Touch Bar: Clawd shows what
Claude Code is doing, and a cast of characters keeps you company everywhere else.**

**Claude working: a live work map, and Clawd powers up**

![Clawd fires a beam while Claude runs a command, next to the work map and your 5-hour usage](docs/work.gif)

**In another app (here WhatsApp): the app keeps its buttons, Clawd peeks in and acts out the work**

![Clawd peeks into WhatsApp's Touch Bar: a beam for commands, punches for edits, mini Clawds for agents](docs/peek.gif)

**On the desktop: the whole crew at home**

![Kiki, Mochi, Benny, Clawd, Pip, Bao and Zip on the Touch Bar; Pip flies over to visit Zip](docs/desktop.gif)

**Answer Claude from the bar**

![Permission prompt: Allow once, Hold: always, Reject](docs/permission.png)
![A multiple-choice question as buttons](docs/question.png)

**Everyday apps get their own crew** (Benny the beaver in Excel) and **minimal mode** keeps it calm

![Benny in Excel with Sum, Filter and other buttons, Clawd peeking in](docs/excel.png)
![Minimal mode: just the session, the step and usage](docs/minimal.png)

**More packs:** Teams, System Settings (Moe the mole mechanic), Instagram, Google Sheets and Gmail

![Bao in a headset in Teams: Mute, Camera, Hand, Leave](docs/teams.png)
![Moe in System Settings: Back, Search, Wi-Fi, Bluetooth, Display](docs/settings.png)
![Flo the flamingo on Instagram: previous, next, scroll, Back, Refresh](docs/instagram.png)
![Benny in Google Sheets: Fill, Date, percent, currency, Row](docs/sheets.png)
![Pip in Gmail: Compose, Reply, Forward, Archive](docs/gmail.png)

**Every other app:** Mimi the chameleon holds up its logo and takes its colours (here Notes)

![Mimi holding the Notes logo, with app buttons](docs/mimi.png)

**Tap a character 6 times fast:** a tantrum sweeps the whole bar (here a tsunami)

![A tsunami wave washing over the Touch Bar buttons](docs/tantrum.png)

**Install** (macOS, MacBook Pro with Touch Bar):

```
curl -fsSL https://raw.githubusercontent.com/spardn-oss/crewbar/main/get.sh | bash
```

Everything runs on your Mac: no account, no analytics.

Not affiliated with Anthropic.

## Claude Code on the bar

### Work map

While Claude works, the bar shows a mini **work map**: ten stations — You, Model,
Memory, Files, Shell, Remote (ssh), Network, Browser, Agents, Skills. Every tool
call lights its station: **amber** while it runs, **gold** (with a count) once
used, **red** if it failed. Next to it: the **session's full name** (the title the
Claude app shows; for terminal sessions, the start of your first message), and
under it the step in hand (`● Shell · make test · 2.4s · 4 steps`). **Tap the
strip** to see the last steps with their times.

### Powering up

While Claude works, Clawd powers up anime-style (original effects): a flickering
**flame aura**; thinking **charges an energy ball** between its hands; running a
command **charges and fires a beam** across the bar; editing is a **punch flurry**
with speed lines; skills **wave a magic wand**; and after three minutes of hard
work the aura turns **gold and spiky, with lightning**.

### Answer from the bar

- **Permission prompts:** Allow once, **hold** for Always allow (a stray tap can't
  grant permanent permission), Reject.
- **Multiple-choice questions** (`AskUserQuestion`): the options appear as
  buttons — tap one to answer. Multi-select questions show the options with a
  **Go to Claude** button.
- Buttons press keys, so they answer in the **terminal**. In any other app (or
  the Claude desktop app, whose prompts are cards) the bar shows what Claude
  needs with **Go to Claude**, which brings that window forward.

### Always there, and notifications

- **Other apps keep their own Touch Bar** while Claude works: WhatsApp, Excel,
  Netflix… show their pack with their own character, and **Clawd climbs up at
  the end of the bar** with the session name and what it's doing; Safari, Finder
  windows and the rest show their usual buttons. The
  **Control Strip Clawd** shows what Claude is doing and your 5-hour % in every
  app. The full Claude bar takes over by itself only when Claude **needs you**
  (permission, a question) or has **just finished**.
- **Want Claude instead of the app's buttons?** Tap the **Clawd peeking in** at the
  end of the app's bar (or the Control Strip Clawd): the full work map shows,
  with a **‹ WhatsApp** chip to go back. Switching apps resets it.
- **Notifications come from CrewBar**, named after the session (the title the
  Claude app shows): task complete (turns over 20 s), Claude needs permission,
  Claude asked a question, Claude is waiting for you. Click one to go back to
  Claude. To get them only from CrewBar, turn off Claude Code's own
  (`"preferredNotifChannel": "notifications_disabled"` in `~/.claude.json`) and
  the Claude app's (System Settings → Notifications → Claude).

### Plan limits and tokens

- Your plan's **5-hour and weekly usage** with reset times (the same numbers as
  "Plan usage limits"), from Claude Code's documented status line data
  (`rate_limits`, Pro / Max). The installer adds a tiny status line relay; an
  existing status line keeps working. Meters turn amber at 75% and red at 90%;
  Clawd sweats above 90% and naps at the 5-hour limit. The last numbers are
  remembered across restarts, with how old they are ("updated 12m ago"); after
  an hour the meters fade.
- **Usage button:** tap **Usage** (or the 5h meter) on the Claude bar to see both
  limits with their reset times and age; tap a meter again to go back. **Live**
  opens your official usage page (claude.ai/settings/usage) with up-to-the-minute numbers.
- **Copy Touch Bar picture:** in CrewBar's menu bar menu, puts the bar as it looks
  right now on your clipboard, ready to paste.
- **Live limits (opt-in, unofficial):** with `"liveUsage": true` (or the
  `CREWBAR_LIVE_USAGE=1` install), CrewBar also asks the endpoint Claude Code's
  `/usage` uses, signed in with your existing Claude Code login. It reads that
  login from the Keychain **only with your permission** (macOS asks once; a new
  CrewBar build asks again), never refreshes, saves or logs it, asks right after
  CrewBar starts and then at most every 5 minutes, and backs off when told to. This endpoint isn't documented and can
  change; the status line stays the main source. Needs a Claude Code login
  (`claude auth login`); the installer adds a `claude` command if only the Claude
  app's copy is installed.
- **Otherwise, limits arrive from a `claude` session in Terminal** (the Claude desktop
  app doesn't run a status line). Run `claude` there now and then — even a "hi" —
  and the numbers update after its first reply. Until then the home bar says
  "Plan limits not known yet" with a **Get limits** button that opens Terminal.
- **ctx** is how big the conversation is now; **out** is what Claude has written
  this session. Both come from the session transcript, counting each reply once.

### Clawd's moods

| Clawd | What it does | When |
|---|---|---|
| **Idle** | blinks, bobs | session open, your turn |
| **Thinking** | glances up, thought dots | prompt sent, no tool yet |
| **Researching** | magnifier, eyes scanning | `Read`, `Grep`, `Glob`, `WebSearch`, `WebFetch` |
| **Editing** | walks, sparks fly | `Edit`, `Write`, MCP tools |
| **Running** | types at a tiny terminal | `Bash` |
| **Using skills** | floats, stars orbit | `Skill` |
| **Agents** | mini Clawds follow it | `Task` / `Agent` |
| **Working hard** | double speed, sweat, `><` eyes, gold aura, more lightning | any work, turn over 3 min |
| **Asking** | hops with a **?** | permission prompt, question |
| **Compacting** | squishes in and out | `PreCompact` |
| **Done** | `^^` eyes, flag, confetti | `Stop` |
| **Sleeping** | lies down, z z z | nothing for 5 min |

While Claude works, blue and yellow lightning crackles behind Clawd now and
then, and Clawd acts out each kind of work, on the Claude bar and when it peeks
into another app's bar.

### Minimal mode

Want less on the bar? Menu bar → **Minimal mode (no animations)**. Characters
stand still, with no aura, lightning or props; the Claude bar shows only the
session, what it's doing and your usage (no work map, no skill chips); the
desktop keeps Finder's own buttons. Pick it again to turn it off
(`"minimal": true` in `config.json`).

### Tap to play

Tap the character: it gets slapped, recoils away from your finger, squints, and a
star pops where you tapped. Keep tapping fast and it gets **angry**: annoyed at 2
quick taps (a red "!"), angry at 4 (red face, steam, trembling), and at 6 it throws
a **tantrum across the whole bar** for 5 seconds, then turns away ("hmph") and calms
down. The buttons get shaken around for show and still work. Every tantrum is a
surprise, never the same one twice in a row:

- Rockets fly across the bar and explode
- A bucket of water brings a tsunami that lifts the buttons
- Glitch storm and lightning, the buttons flicker
- A run across the bar and back, scratch marks everywhere
- A storm of feathers
- "AAAAA!" with sound waves that blow the buttons
- Dive-bombs that peck every button
- A wrecking ball swings across
- Blinding camera flashes
- A tongue grabs a button and pulls it in

When calm, the crew hops, dances and stretches every few seconds. Hold for 0.6 s
to start a focus session.

## The everyday crew

When one of these apps is in front (and Claude is idle), the bar switches to its
own buttons and a character from the crew takes over. Browsers are matched by
the page title, read through the Accessibility permission CrewBar already has.

| App | Character | Buttons |
|---|---|---|
| **Netflix, Prime Video, YouTube, Hotstar, JioCinema, SonyLIV, ZEE5, Disney+…** (Chrome, Safari, Edge, Brave, Arc, Firefox) | **Mochi** the cat, watching with popcorn | **Seek dial**: drag to move the video to any point (the real time shows), flick for long jumps; hold it for the speed bar (0.5×–2×). Scrubbing uses macOS's own Now Playing service (like the Mac's own scrubber), so it needs no setting. For speed in Chrome, turn on "Allow JavaScript from Apple Events" in its Developer menu once; otherwise YouTube's own speed keys are used. Play and full screen show the video's state (▶ when paused, exit when full screen). Then play/pause, full screen (volume is on the Control Strip); Netflix **Skip intro**; YouTube **CC**, **Next** |
| **QuickTime, VLC, IINA, TV, Prime Video app** | **Mochi** | same, with the app's own full-screen shortcut |
| **Excel** | **Benny** the beaver, cells light up | Sum, Filter, Fill down, Today, ₹/$ format, %, fx. **fn** swaps in F1–F12 (F2 and F4 marked) |
| **Outlook** | **Pip** the puffin catches the mail | New, Reply, Reply all, Forward, Archive, Delete |
| **WhatsApp** (desktop app) | **Kiki** the parrot, typing bubble | New chat, Search, previous/next chat, Emoji, Mark unread, Mute |
| **Teams** (desktop app) | **Bao** the panda in a headset: sound bars while talking, hand goes up, call tiles on a laptop | Mute, Camera, Raise hand, Leave, Share screen, Chat (call buttons work during a call) |
| **System Settings** | **Moe** the mole mechanic in a hard hat: hammers (sparks), turns a big gear, a crane hook sways | Back, Search, Wi‑Fi, Bluetooth, Displays, Sound, Battery, Software Update (opens the pane) |
| **Instagram** (in any browser above) | **Flo** the flamingo poses with a camera: flash, floating hearts, a story ring | Previous/next (stories, posts), scroll up/down, Back, Refresh. Like and Save need a click, so they're not on the bar |
| **Google Sheets** (in any browser above) | **Benny** | Fill down, Today's date, %, ₹/$ format, Insert row, Comment |
| **Gmail** (in any browser above, personal or work) | **Pip** | Compose, Reply, Forward, Archive, Delete, newer/older. Turn on "Keyboard shortcuts" once in Gmail's settings |
| **Every other app** | **Mimi** the chameleon holds up the app's own logo and takes on its colors. In Chrome, Edge, Brave and Arc it's the site's logo | Apps: Search, New, Undo, Redo, Save, Close. Browsers: Back, Forward, Reload, Find, New tab, Close tab |

Play/pause and volume use the real media keys; Settings buttons open the pane;
everything else presses the app's own shortcut.

**Swipe on the bar**, in any app: two fingers left or right change the volume,
three fingers change the brightness.

**Quick page:** the switch button on the home bar opens Quiet (no messengers on the
bar), Dark (light/dark mode; macOS asks once to let CrewBar use System Events),
**Hold: lock** (hold half a second, so a brush of the bar never locks the Mac) and
Screen off. It closes by itself after 10 seconds.

**Ignore a waiting prompt:** when Claude waits on you while you're in another app,
the bar shows **Ignore** next to **Go to Claude**. Ignore gives the app its bar back
until that session asks something new; the small Clawd keeps a "?", and tapping it
shows the prompt again.
The "Finished ✓" bar has **Close** in the same place.

**On the desktop** (Finder in front with no Finder window open) the whole crew
lives on the bar, each at home: Kiki on her perch, Mochi asleep on a cushion,
Benny reading under a tree, Clawd at a desk (typing while Claude works, napping
when it doesn't), Pip by the shop with a bag, Bao at the chai stall, Zip at the
charging dock. Kiki and Pip fly over to visit, neighbours chat (one bubble at a
time), and at night the stars come out. Tap anyone to make them hop.

| Who | When |
|---|---|
| **Kiki** with a headset, live dot | the microphone is in use (calls, meetings) |
| **Zip** the firefly, her glow turns red | battery at 15% or less, unplugged |
| **Zip** plugs in: a charger clicks into her side, lightning, a green glow fills, then a spin, a hop and your battery % | just plugged in |
| **Zip**, glowing red, a fan spinning | CPU over 85% |
| **Bao** the panda, tomato draining | focus session (hold the character 0.6 s: 25 min) |
| **Bao** sipping chai | the 5-minute break after a focus session |
| **Mochi** curled up under the moon | 11 pm–5 am |

All characters are original art made for this project: Clawd in pixels, the rest of the crew drawn smooth.

**Control Strip Clawd:** a small Clawd sits at the right end of the Touch Bar in
every app and shows the same mood. Tap it for the home bar (plan limits with full
reset times, focus timer, open terminal); hold it to start a focus session. This
uses the same unofficial Control Strip functions as other Touch Bar customizers;
if a macOS update removes them, the strip Clawd just doesn't appear.

## Requirements

- A MacBook Pro with a Touch Bar (2016–2022, including the 13" M1/M2), macOS 12+
- [Claude Code](https://docs.anthropic.com/en/docs/claude-code)
- Xcode Command Line Tools (`xcode-select --install`)

## Install

**One line** (downloads the latest release and runs its installer):

```sh
curl -fsSL https://raw.githubusercontent.com/spardn-oss/crewbar/main/get.sh | bash
```

**With live plan limits** (the 5-hour and weekly % on the bar, refreshing by
themselves — see "Plan limits and tokens"):

```sh
curl -fsSL https://raw.githubusercontent.com/spardn-oss/crewbar/main/get.sh | CREWBAR_LIVE_USAGE=1 bash
```

**Or download it:** grab `CrewBar-x.y.z.zip` from
[Releases](https://github.com/spardn-oss/crewbar/releases/latest), unzip it, then in
Terminal run `./install.sh` from the unzipped folder. The app runs on both Intel and
Apple Silicon Touch Bar Macs.

**Or build from source** (needs Xcode Command Line Tools):

```sh
git clone https://github.com/spardn-oss/crewbar
cd crewbar
make signing   # optional, once: keeps Accessibility approved across rebuilds
make test      # optional: self-test
make install
```

The release app is signed with the project's own certificate, not an Apple
Developer ID, so it isn't notarized: install it with the script (which clears the
download quarantine on the copied app), not by double-clicking.

The installer also sets CrewBar to **start at login** and **restart by itself**
after a crash or when you save `config.json` (a LaunchAgent,
`~/Library/LaunchAgents/dev.crewbar.app.plist`, runs a small keep-alive script
that opens CrewBar normally, so its Control Strip item shows, and reopens it if
it stops without a Quit). Quit from the menu bar and it
stays quit until next login. The menu bar ✳ also has **Restart CrewBar**.

The installer:

1. builds `CrewBar.app` and copies it to `~/Applications`
2. backs up `~/.claude/settings.json` to `settings.json.crewbar-backup`, then adds
   a small relay hook for `SessionStart`, `SessionEnd`, `UserPromptSubmit`,
   `PreToolUse`, `PostToolUse`, `PreCompact`, `Notification` and `Stop`
   (your hooks are untouched), and the status line relay for plan limits
3. writes a starter config to `~/.crewbar/config.json`

On first launch macOS asks for **Accessibility** access. CrewBar uses it only
to press keys in your terminal when you tap a button.

## How it works

Building a control that does more than a tap (hold, drag, swipe)? Read [docs/TOUCH.md](docs/TOUCH.md) first.

```
claude ──hooks──▶ crewbar-relay.sh ──unix socket──▶ CrewBar.app ──▶ Touch Bar
                                                          │
                                       keystrokes ◀───────┘  (1 / 2 / Esc / your skills)
```

- The relay is a 10-line shell script. If CrewBar isn't running it does
  nothing, so your sessions are never affected.
- The bar only takes over while a terminal app is frontmost and a session is alive.
- Buttons send keystrokes to the frontmost app: `1` = allow once,
  `2` = always allow, Escape = reject.
- Nothing leaves your Mac: no network calls, no telemetry.

The Touch Bar UI is built with official AppKit `NSTouchBar` API, except for
the two runtime-looked-up class methods every Touch Bar customizer uses to
show a bar from a background app (see
[`SystemModalTouchBar.swift`](Sources/CrewBar/SystemModalTouchBar.swift)).
If a future macOS removes them, CrewBar does nothing instead of crashing.

## Privacy and security

CrewBar runs on your Mac. It has no account, no analytics and no telemetry.

| What | Leaves your Mac? |
|---|---|
| Hook events, work map, session names, tokens, moods | No. Claude Code → a shell script → a private unix socket (`~/.crewbar/crewbar.sock`, mode 600) → CrewBar |
| Buttons | No. They press keys in the front app, only where they make sense (skill chips only show when Terminal is in front) |
| Plan limits from the status line | No. Claude Code hands them to the relay script locally |
| **Live usage (opt-in)** | **Yes, one HTTPS request** to `api.anthropic.com/api/oauth/usage` — Anthropic's own server — at most every 5 minutes, with your Claude Code login. The login is read from the Keychain only with your permission, kept in memory, and never saved, refreshed or logged. Off unless you turn it on |
| Usage button, setup help | Opens `claude.ai/settings/usage` or the Claude Code docs in **your browser** when you tap it |
| Logos for Mimi | No. App icons come from macOS. For sites, CrewBar reads the address bar (Accessibility) and takes that one site's logo from the browser's own saved logos on your Mac, read-only |
| Install / update | `get.sh` downloads the release from GitHub |

The installer backs up `~/.claude/settings.json` (once, before CrewBar ever
touches it) and only adds its own hooks and status line; uninstall removes
exactly those.

## Configuration

`~/.crewbar/config.json`. Every key is optional:

```json
{
  "skills": [
    { "title": "Review", "send": "/code-review", "icon": "eye", "color": "#7fc8f0" },
    { "title": "Simplify", "send": "/simplify", "icon": "wand.and.stars", "color": "#ffd166" },
    "/init"
  ],
  "showUsage": true,
  "sleepMinutes": 5,
  "claudeEverywhere": true,
  "notify": true,
  "notifyAfterSeconds": 20,
  "packs": ["video", "excel", "outlook", "whatsapp", "teams", "settings", "instagram", "sheets", "gmail", "auto"],
  "everyday": true,
  "controlStrip": true,
  "staleMinutes": 30,
  "messengers": false,
  "meetings": false,
  "weather": false,
  "terminalBundleIDs": ["com.apple.Terminal", "com.googlecode.iterm2"]
}
```

`"messengers": true` turns on messengers: when an app's unread count in the Dock
goes up (WhatsApp, Mail, Outlook, Teams, Messages, Telegram, Slack, Discord…),
a character flies in, greets the one on the bar, shows the app and the count with
Open / Later for a few seconds, then leaves. It needs Accessibility (already
granted for the shortcuts), waits while you type, and shows each app at most once
every 2 minutes. Off by default.

`"meetings": true` brings your next meeting from the Mac's Calendar: Pip flies in
10 minutes before and again at 1 minute, with the title and the time left; Open
joins the call (only Teams, Meet, Zoom or Webex links are opened). macOS asks once
for Calendar access, and nothing leaves your Mac. Off by default.

`"weather": true` dresses Sonu, the pet in the Control Strip, for the weather: a
muffler under 12 °C, snow, rain or wind streaks behind him, sweat and a sun over
32 °C. macOS asks once for Location access. Your location, rounded to one decimal
(about 10 km), is sent to [open-meteo.com](https://open-meteo.com) once an hour;
nothing else is sent. Offline or without a location he just wears nothing. Off by default.

A skill is either a plain string or an object: `send` is what gets typed
(then Return), `icon` is any [SF Symbol](https://developer.apple.com/sf-symbols/) name.

Saving the file restarts CrewBar by itself, so changes apply right away.

## Known quirks

- macOS draws a small ✕ at the left of any system-modal Touch Bar. Tapping it
  hides CrewBar until the next event, and gives an app its own Touch Bar back.
  To turn a pack off for good, remove it from `"packs"` (remove `"auto"` to give
  other apps their own Touch Bar back).
- App shortcuts assume a US keyboard layout and each app's default shortcuts.
- The mic check sees any app using the default microphone, including dictation.
- Allow once / Always allow (hold) press `1` / `2`. If a prompt lists its options in
  a different order, look at the screen first.
- Plan limits appear after Claude Code's first reply in a session (that's when it
  first reports them), and only on Pro / Max plans.
- **Keep Accessibility across rebuilds:** run `make signing` once. It creates a
  local self-signed identity in its own keychain (`~/.crewbar-signing`, not your
  login keychain) and `make` signs with it from then on, so macOS ties the
  approval to the app + certificate instead of each build. Approve once more after
  the first signed install. Remove it with `rm -rf ~/.crewbar-signing`.
- Without `make signing` the app is ad-hoc signed, so every rebuild gets a new signature and the old
  Accessibility entry stops applying (the switch can look ON while the log says
  `trusted = false`). Reset just CrewBar's entry, relaunch, and switch it on again:
  `tccutil reset Accessibility dev.crewbar.app`
- Debug log: `/usr/bin/log stream --level info --predicate 'subsystem == "dev.crewbar"'`
  (in zsh, plain `log` is a shell builtin).

## Uninstall

```sh
make uninstall
```

## License

Includes [mediaremote-adapter](https://github.com/ungive/mediaremote-adapter) (BSD 3-Clause, Copyright (c) 2025 Jonas van den Berg and contributors) in `third_party/mediaremote-adapter`, used to read and move the playing video through macOS's Now Playing service.


MIT, see [LICENSE](LICENSE).
