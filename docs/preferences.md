# Distanto preferences

For administrators. These preferences are read from the app's user defaults (domain
`io.github.jk-sw.distanto`). Set them on one Mac with `defaults write` in Terminal, or on many Macs
with a configuration profile (MDM) for that domain. Quit and reopen Distanto after a change.
On Linux the same keys (except Sparkle's) are in the file `~/.config/io.github.jk_sw.Distanto.plist`
of each user; see [Linux](#linux).

Up to version 0.7.4 the app was called CardGate and used the domain `io.github.jk-sw.cardgate`.
Distanto takes over that domain's values once, at its first start; a configuration profile for the
former domain must be changed to the new one.

## Settings window

The switches in **Distanto → Settings…**. All are on unless set to `NO`.

| Key | Type | Effect |
|---|---|---|
| `KeepConnection` | Bool | Keep-alive packets to the gateway and automatic reconnection after an outage. |
| `PreventSleepWhileConnected` | Bool | The Mac does not go to sleep when idle while connected. |
| `ConfirmDisconnect` | Bool | Closing the remote desktop window (or ⌘Q in it) asks first. |
| `SUEnableAutomaticChecks` | Bool | A check for updates once a day (Sparkle; on without asking unless the user turned it off). **Check for Updates…** works either way. |

```sh
defaults write io.github.jk-sw.distanto ConfirmDisconnect -bool NO
```

## Not in the Settings window

| Key | Type | Effect |
|---|---|---|
| `DonationPromptDisabled` | Bool | `YES`: Distanto never offers to support the project. |
| `AllowKeepSessionActive` | Bool | `YES`: the connection settings offer **Keep the session active when idle** (see below). |
| `LogImportantMessagesOnly` | Bool | `NO`: the connection log opens with **Details** (the window remembers the last choice). |

### Keep the session active when idle

Off and not shown unless `AllowKeepSessionActive` is `YES`:

```sh
defaults write io.github.jk-sw.distanto AllowKeepSessionActive -bool YES
```

The switch then appears in each connection's settings under **Advanced**, off until turned on there.
For a connection where it is on, Distanto taps F15 (a key no app reacts to) in Windows after 30 s
without input (only after signing in to Windows). Windows then neither disconnects nor locks the
session for being idle. **This bypasses the idle limits of the computer** (Remote Desktop Services
time limits, screen lock): use it only where it is necessary and allowed. Removing the key turns it
off for every connection, also where the switch is on:

```sh
defaults delete io.github.jk-sw.distanto AllowKeepSessionActive
```

## Saved by Distanto

Distanto keeps its own state in these keys; do not set them: `RememberedSecurity`, `PKINITAnchors`,
`ApprovedPKCS11Modules` (smart card modules approved in the app; only approvals saved by the app
count, not values from a configuration profile or the command line).

## Linux

The preferences are in the XML property list `~/.config/io.github.jk_sw.Distanto.plist` (per user; no
system-wide setting yet). Quit Distanto, then add or change a key inside its `<dict>`, e.g. to turn off
the offer to support the project:

```xml
<key>DonationPromptDisabled</key>
<true/>
```

`SUEnableAutomaticChecks` does not apply: updates come from the system's package manager. Instead,
`CheckForNewVersions` (Bool, the switch in Settings): `false` stops the daily look for a newer version
(`linux-version.txt` of the latest release) and its notice. The data is in
`~/.config/distanto` (connections, the client's settings) and `~/.local/state/distanto/logs` (the logs of
the last five connections).

The Linux app logs errors to standard error, which the desktop session's journal keeps
(`journalctl --user`). Its other messages, which macOS does not keep by default either, are written
too when it is started with `DISTANTO_LOG=info`, for example while looking for a problem. Addresses
and names are left out or replaced by hashes, as on macOS.
