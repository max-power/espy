# ESPy

A small Mac app for ESP32 boards: see what is plugged in, name each board, flash an ESP-IDF build and read its
serial log. Flashing is done by Espressif's `esptool`, taken from your ESP-IDF installation.

![ESPy showing a connected board: its project, backups and serial monitor](docs/screenshot.png)

```bash
./bundle.sh && open "ESPy.app"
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
- **Choose Project** takes an ESP-IDF project (or its build folder). **Build** runs `idf.py build` with the
  installation selected in Espressif's installation manager; then **Flash** writes the result.
- **Manage…** lists a board's backups with the app each one holds. Name them, restore one, or move one to the
  Trash. Deleted backups stay readable there until you empty it.
- **On board** shows the project and version the board runs. The button next to it reads them from the board,
  which restarts it. Backups, restores and flashes from the app update them too.
- **Flash File** writes a downloaded full (“merged”) `.bin`, such as a firmware release, after checking that it is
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
  `bundle.sh` also sets it as a custom Finder icon, so macOS does not put it on a grey tile.

## Coding agents

The app includes an MCP server, so an agent such as Claude Code can work with your boards. To add it to Claude Code:

```bash
claude mcp add --scope user espy -- /Applications/ESPy.app/Contents/MacOS/espy-mcp
```

It offers four tools:

- **list_boards:** names, MAC addresses, ports, what each board runs and its backups
- **read_log:** the serial output, optionally after a restart, with crashes decoded
- **flash:** writes a built project, after backing up a board that has no backup or runs something else. It refuses to replace another project until told which one.
- **back_up:** saves the whole flash

It cannot erase or restore, and it does not build; agents use `idf.py build` for that. ESPy's serial monitor pauses while an agent uses a board.

## License

[MIT](LICENSE)
