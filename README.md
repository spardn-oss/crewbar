# CrewBar

![Sonu and Clawd shaking hands](packaging/pkg/handshake.jpg)

**Clawd shows what Claude Code is doing. Sonu and the crew keep you company in every app.**
On a MacBook Pro's Touch Bar, in a strip above the Dock on other Macs, and above the taskbar on Windows.

## Download

**Mac** (with or without a Touch Bar): paste this in Terminal. It's the quickest way, and macOS won't block it.

```sh
curl -fsSL https://raw.githubusercontent.com/spardn-oss/crewbar/main/get.sh | bash
```

Prefer a file? Get `CrewBar-x.y.z.pkg` from [Releases](https://github.com/spardn-oss/crewbar/releases/latest). If macOS says it's from an unidentified developer, open System Settings → Privacy & Security, scroll down, click Open Anyway and enter your password.

**Windows 10 / 11:** run `CrewBar-Setup-x.y.z.exe` from [Releases](https://github.com/spardn-oss/crewbar/releases/latest). If Windows says it protected your PC, choose More info → Run anyway.

With a Touch Bar the crew lives there; on other Macs it floats above the Dock, and on Windows above the taskbar. [Claude Code](https://docs.anthropic.com/en/docs/claude-code) is optional: without it you still get the crew, Sonu, the video dial, app buttons, weather and messengers; with it, the bar follows your sessions too. Everything installs for you only, with no admin password, and your Claude Code settings are backed up before CrewBar adds its hooks.

## What it does

![Claude working: Clawd fires a beam next to the work map and your 5-hour usage](docs/work.gif)

- **Watch Claude work.** A live work map lights up each tool Claude uses, with the session's name and the step in hand.
- **Answer from the bar.** Allow once, hold for Always, Reject; multiple-choice questions become buttons.
- **Your limits at a glance.** The 5-hour and weekly use of your plan, with reset times.
- **Shortcut buttons.** One tap types `/code-review`, `/simplify` or any command you add.
- **A crew for every app** (Mac). Mochi with a seek dial for videos, Benny's Excel buttons, Pip in mail, Bao in Teams, Mimi in everything else.
- **Notifications** when Claude needs you or finishes a long task.
- **Sonu**, the pet at the end of the bar, shows your usage and dresses for the weather if you like.

![Answer a permission prompt from the bar](docs/permission.png)
![Benny in Excel](docs/excel.png)

## Settings

Menu bar or tray → **Settings…**. Changes show on the bar right away, no restart. They live in `~/.crewbar/config.json` if you prefer editing the file.

## Privacy

Everything runs on your computer: no account, no analytics. Claude Code's events reach CrewBar locally and never leave the machine. The only optional network calls are the weather (rounded location, hourly) and live usage (your Claude login to Anthropic's own server), both off until you turn them on. Details in the [guide](docs/GUIDE.md#privacy-and-security).

## More

- [The full guide](docs/GUIDE.md): every mood, every app pack, configuration, how it works, known quirks
- Build from source: `make install` (Mac) or `windows\build.ps1` (Windows); see the [guide](docs/GUIDE.md#build-from-source)
- Building a control that does more than a tap? Read [docs/TOUCH.md](docs/TOUCH.md) first

## License

MIT, see [LICENSE](LICENSE). Includes [mediaremote-adapter](https://github.com/ungive/mediaremote-adapter) (BSD 3-Clause, Copyright (c) 2025 Jonas van den Berg and contributors) in `third_party/mediaremote-adapter`.

Not affiliated with Anthropic.
