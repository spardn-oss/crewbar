# CrewBar

![Sonu and Clawd shaking hands](packaging/pkg/handshake.jpg)

**Clawd shows what Claude Code is doing. Sonu and the crew keep you company in every app.**
On a MacBook Pro's Touch Bar, in a strip above the Dock on other Macs, and above the taskbar on Windows.

## Download

| Your computer | Get | Then |
|---|---|---|
| Mac with a Touch Bar | [`CrewBar-x.y.z.pkg`](https://github.com/spardn-oss/crewbar/releases/latest) | Open it. The crew moves onto the Touch Bar |
| Mac without a Touch Bar | the same `.pkg` | The bar floats just above the Dock |
| Windows 10 / 11 | [`CrewBar-Setup-x.y.z.exe`](https://github.com/spardn-oss/crewbar/releases/latest) | Run it. Sonu sits in the tray, the bar above the taskbar |

Or on a Mac, in Terminal:

```sh
curl -fsSL https://raw.githubusercontent.com/spardn-oss/crewbar/main/get.sh | bash
```

Needs [Claude Code](https://docs.anthropic.com/en/docs/claude-code). Everything installs for you only, with no admin password; your Claude Code settings are backed up before CrewBar adds its hooks. The installers aren't signed by Apple or Microsoft, so the first time macOS asks you to allow it in Privacy & Security, and Windows shows "More info → Run anyway".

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
