# <picture><source media="(prefers-color-scheme: dark)" srcset="docs/title-dark.png"><img src="docs/title.png" width="205" alt="ESPY"></picture>

> *Espy* (ih-SPY) is an English verb for catching sight of something, especially something far off or partly
> hidden.

A small Mac app for ESP32 boards: see what is plugged in, name each board, flash an ESP-IDF build and read its
serial log.

![ESPY showing a connected board: its details, project, backups and serial monitor](docs/screenshot.png)

## Features

- **Boards:** see what is plugged in, name each one, and see its chip and the firmware it runs.
- **Build and flash:** choose an ESP-IDF project, then build, flash, or both in one step. You can also write a
  downloaded full (“merged”) `.bin`, such as a firmware release. Folders and `.bin` files can be dropped onto a board.
- **Backups:** save a board's whole flash, restore it later, or erase the board.
- **Serial monitor:** search, show only warnings or errors, copy, or record to a file. Crash backtraces are decoded
  to functions and line numbers.
- **Notifications:** for a finished build, flash, backup or restore, if you are in another app.
- **Coding agents:** an [MCP server](#coding-agents) lets them work with your boards, and ESPY shows what they do.

### Good to know

- **Identify** reads a board's chip and firmware, which restarts it. Boards on Espressif's built-in USB are
  recognised without that; boards behind a USB-UART bridge are remembered by adapter until identified.
- Raspberry Pi boards (RP2040, RP2350) are listed, but only the serial monitor works for them.
- Backups contain everything on the board, including any passwords. They are kept with the board names in
  `~/Library/Application Support/ESPy/`.
- Flash encryption is not supported.

## Requirements

- A Mac with Apple silicon, running macOS 14 or later
- ESP-IDF, installed with Espressif's installation manager, to build firmware. Flashing and backups use its
  `esptool`, or one installed with Homebrew.

## Install with Homebrew

```bash
brew install --cask max-power/tap/espy
```

This puts ESPY, signed and notarized, in `/Applications` and installs `esptool` with it. `brew upgrade` updates it.
The same app is a zip on the [releases page](https://github.com/max-power/espy/releases); without Homebrew you need
`esptool` or ESP-IDF yourself.

## Build from source

This needs Xcode 26 or later; the command line tools alone are not enough.

```bash
./bundle.sh && open "ESPY.app"
```

To put it in `/Applications` (run again to update that copy):

```bash
./bundle.sh --install
```

To run the tests:

```bash
swift test
```

`Scripts/read_flash.py` reads the flash for backups, because `esptool read-flash` can stall on built-in USB.
After changing `Icon/make-icon.swift`, run it with `swift` to redraw the icon.

## Coding agents

The app includes an MCP server, so an agent such as Claude Code can work with your boards. ESPY needs to be in `/Applications` (Homebrew puts it there; from source, use `./bundle.sh --install`).

The same steps are in the app under **Help → Connecting Coding Agents**.

### Connect

For Claude Code, in all your projects:

```bash
claude mcp add --scope user espy -- /Applications/ESPY.app/Contents/MacOS/espy-mcp
```

Check that it says "Connected", then start a new session:

```bash
claude mcp get espy
```

Other MCP clients usually take this in their settings file:

```json
{
  "mcpServers": {
    "espy": { "command": "/Applications/ESPY.app/Contents/MacOS/espy-mcp" }
  }
}
```

To have an agent flash through ESPY rather than on its own, say so in your project's instructions, such as `CLAUDE.md`:

```text
Flash boards with the espy MCP server, not with idf.py flash. Check the result with its read_log.
```

### Disconnect

For Claude Code:

```bash
claude mcp remove espy -s user
```

In other clients, delete the `espy` entry and restart the client. A session that is already open may keep the server until it ends.

Disconnecting takes ESPY's tools away, but an agent with a terminal can still run `idf.py` or `esptool` itself.

You don't need to disconnect to use a board yourself: ESPY's serial monitor pauses while an agent uses it and reconnects afterwards. If ESPY keeps saying an agent is using a board, end that agent's session. Don't do that during a flash, which would leave the board half written.

While an agent works on a board, ESPY shows the job with its progress and output, and grays out the buttons that
would get in its way. There is no Cancel for an agent's job. This covers only what goes through ESPY's tools: an agent
that runs `idf.py` or `esptool` itself is not shown.

### What an agent can do

- **list_boards:** names, MAC addresses, ports, what each board runs and its backups
- **read_log:** the serial output, optionally after a restart, with crashes decoded
- **flash:** writes a built project, after backing up a board that has no backup or runs something else. It refuses to replace another project until told which one.
- **back_up:** saves the whole flash

It cannot erase or restore, and it does not build; agents use `idf.py build` for that.

## License

[MIT](LICENSE)
