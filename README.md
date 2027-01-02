# <picture><source media="(prefers-color-scheme: dark)" srcset="docs/title-dark.png"><img src="docs/title.png" width="205" alt="ESPY"></picture>

> *Espy* (ih-SPY) is an English verb for catching sight of something, especially something far off or partly
> hidden.

A small Mac app for ESP32 boards: see what is plugged in, name each board, flash an ESP-IDF build and read its
serial log. Flashing is done by Espressif's `esptool`, taken from your ESP-IDF installation.

![ESPY showing a connected board: its details, project, backups and serial monitor](docs/screenshot.png)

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

Coming from 0.2.4 or earlier, which Homebrew built from source: move the old app in `/Applications` to the Trash and
remove the formula, then install as above. Board names, backups and settings carry over.

```bash
brew uninstall --formula --force espy
```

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

- Boards on Espressif's built-in USB are recognised by MAC without being restarted. Boards behind a USB-UART bridge
  are remembered by adapter; **Identify** reads their MAC.
- Raspberry Pi boards (RP2040, RP2350) are listed as such. Only the serial monitor works for them; ESPY cannot
  identify, flash or back them up.
- **Choose Project** takes an ESP-IDF project (or its build folder). **Build** runs `idf.py build` with the
  installation selected in Espressif's installation manager; then **Flash** writes the result.
- The **Backups** card lists a board's backups with the app each one holds. Name them, restore one, or move one
  to the Trash. Deleted backups stay readable there until you empty it.
- The **board card** shows the chip and the project and version the board runs. **Identify** reads them from the
  board, which restarts it. Backups, restores and flashes from the app update them too.
- The **file button** on the project card writes a downloaded full (“merged”) `.bin`, such as a firmware release, after checking that it is
  one and which chip it is for. App-only images are refused.
- The eraser in the Backups card **erases** the whole flash, taking a backup first if you like.
- **Drop** a project folder or a `.bin` on a board's page to use it.
- The **record** button in the monitor writes the log to a file, with times, until you stop it. The Mac does not
  idle-sleep while recording.
- **Build & Flash** asks once, builds, and flashes only if the build succeeds. Cancelling the build stops both.
- **Crashes are decoded** in the monitor: under a backtrace it adds functions, files and line numbers from the
  board's chosen project. It checks that the build is the one running, and says so if not.
- The serial monitor has a **search** field (⌘F) and can show only **warnings** or **errors**. Errors include a
  crash's backtrace lines. **Copy** takes just the lines shown.
- A **notification** says when a build, flash, backup or restore is done, if another app is in front. macOS asks
  for permission the first time.
- **Back Up** saves a board's whole flash (settings and any passwords included) under
  `~/Library/Application Support/ESPy/Backups/`; **Restore** writes one back to the same board.
  The reading is done by `Scripts/read_flash.py`: `esptool read-flash` can stall on built-in USB, depending on
  what is in the flash.
- Board names and last-flashed projects are in `~/Library/Application Support/ESPy/boards.json`.
- Flash encryption is not supported.
- The icon is drawn by `Icon/make-icon.swift`; run `swift Icon/make-icon.swift` after changing it.
  The About window offers other board colors, which also change the Dock icon while ESPY runs.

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
