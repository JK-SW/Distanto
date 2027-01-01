# Distanto – user guide

Distanto connects your Mac or Linux computer to the remote desktop of your work computer through a Remote
Desktop Gateway that requires smart card (or token) sign-in.
You can also open this guide from the app: **Help → Distanto User Guide**, on Linux in the main menu (☰) or with F1.

## Requirements

- A **Mac** with Apple silicon (M1 or later), macOS 15 or later, **or a Linux computer** (64-bit Intel or AMD
  processor) with Ubuntu 24.04 or later, Linux Mint 22, Fedora 45, or RHEL / AlmaLinux / Rocky Linux 10.
  On Linux Distanto is tested on GNOME; it works on KDE Plasma, where opening on a chosen display and the
  hotkeys are less tested.
- Smart card with a reader, or a USB token.
- Smart card software with a PKCS#11 module for your system, e.g. **ProID+** (for macOS and Linux). On Linux
  Distanto also uses OpenSC if it knows your card.
- Address of your work computer and of the gateway (from your IT department, or in an `.rdp` file).

## Installation

### Mac

1. Download `Distanto-X.Y.Z-macOS-arm64.zip` from the Releases page and unzip it (double-click).
2. Move **Distanto** to the **Applications** folder.
3. On first launch macOS blocks the app because it is not notarized by Apple. Click **Done**, open
   **System Settings → Privacy & Security**, scroll down to the message about Distanto and click
   **Open Anyway**. Confirm with your password and click **Open**. This is needed only once.

### Linux

1. From the Releases page download the package for your system: `distanto_X.Y.Z_amd64.deb` (Ubuntu,
   Linux Mint) or `distanto-X.Y.Z-1.x86_64.rpm` (Fedora, RHEL, AlmaLinux, Rocky Linux).
2. Install it in a terminal, in the folder with the downloaded file:

   ```sh
   sudo apt install ./distanto_X.Y.Z_amd64.deb       # Ubuntu, Linux Mint
   sudo dnf install ./distanto-X.Y.Z-1.x86_64.rpm    # Fedora, RHEL, AlmaLinux, Rocky Linux
   ```

   The smart card reader service (pcscd) is installed with it.
3. Install the card software for Linux (from the card's issuer or your IT department).
4. Start Distanto from the applications menu. Open an `.rdp` file in the file manager with
   **Open With → Distanto**.

The package adds Distanto's repository to the system, so new versions come with the system's updates
(see [Updates](#updates)). The repository is signed with the project's key with the fingerprint
`5F63 9D07 057C 0578 B297 7BA3 69A8 0465 D32B 304C`; on Fedora and RHEL `dnf` asks about it at the first update.

<img src="images/en/linux-main-window.png" width="560" alt="Distanto on Linux (GNOME)">

## Setting up a connection

1. Start Distanto and click **Set Up Connection** (or **Import .rdp File…**). Connect only to
   addresses from your IT department: while connected, the remote computer can use your card.
2. Enter the **Computer** (e.g. `pc01.example.com`) and the **Gateway**.
3. Optionally choose the display mode (full screen by default, or a window), for full screen with several
   displays also the display (**Main display** = the system's main display, on the Mac the one with the menu bar; if the chosen display is not
   connected, it opens on the main one), initial window size (**Automatic** = 80 % of the screen), scale (size
   of text and apps in Windows; **Automatic** = the scale the system sets for the display, e.g. 200 % on a Retina display), clipboard, sound
   and scroll direction.
   Click **Save**.

You can have several connections: they are listed on the left. Edit one with the button next to its
name; add another with **New Connection…** below the list. A right click on a connection opens a menu, where
you can also duplicate or delete it. The copy opens for editing and can be saved once it differs from the other
connections in something besides the name.

Settings you rarely change are under **Advanced** (click to open; card certificate, security, sign-in to
Windows and card module). Leave **Security** at **Automatic**: Distanto uses the strongest security the
computer accepts (NLA, TLS or RDP Security), remembers it and after about a month tries whether the computer
accepts stronger security. The parentheses show what is used now, e.g. **Automatic (NLA)**. Choose NLA, TLS
or RDP Security only if your IT department tells you to.

**Sign in to Windows**: the default **With the card** signs you in to Windows with the card (with NLA
without another PIN). If Windows on the computer does not accept the card (e.g. it shows an error before its
sign-in screen), choose **With user name and password**: the card still signs you in to the gateway, but
Windows shows its sign-in screen and asks for your password. If Windows offers the card's PIN, choose
**Sign-in options** and the password; next time it usually offers the password right away. The card stays
available in Windows (e.g. for signing).

<img src="images/en/welcome.png" width="560" alt="Distanto welcome screen">
<img src="images/en/connection-settings.png" width="560" alt="Connection settings">

## Connecting

1. Insert your card or token.
2. Click **Connect**. Until the desktop opens, **Cancel** stops the attempt.
3. Enter the **PIN** of your card. Several wrong attempts lock the card.
   With NLA this PIN signs you in to Windows too. Without NLA, Windows asks for the PIN once more on its
   sign-in screen (if it offers a password, choose the smart card sign-in).
4. The remote desktop opens.
   - **Mac:** the Distanto window hides. The Dock still shows only Distanto: click it (or use ⌘Tab) to return
     to the remote desktop. The green button in the window's title bar switches full screen. Right-click
     the Dock icon for **Disconnect**. On the right of the title bar is the scale of the remote desktop
     (e.g. 150%): the magnifiers make it smaller or larger, a click on the number offers a list (including
     the scale when connected). The button next to it opens the connection log. In full screen, move the
     pointer to the top edge to show the title bar.
   - **Linux:** the Distanto window stays open (with **Disconnect**), the panel shows one Distanto icon.
     Closing the Distanto window ends the connection; Distanto asks first.
     At the top of the remote desktop is the connection bar: it shows when you move the pointer to the top
     edge (and for a moment on its own after switching to full screen); its pin keeps it shown. It has the
     scale of the remote desktop (⊖, the percentage with a list, ⊕), the connection log, switching between
     window and full screen, minimize and **Disconnect**.

   Windows resizes text and apps at once, without disconnecting; the next connection uses the scale of
   the connection settings again.
5. On the Mac the Distanto window comes back when you disconnect or close the remote desktop. With more desktops
   open, the one you used before shows instead.

**Several computers at once:** start another connection the same way as the first one. **Show Distanto** in the
remote desktop's title bar (on Linux in the connection bar) takes you back to the Distanto window: select another
connection there and click **Connect** (or double-click it in the list).
- The card signs connections in one after another: the next one waits in the queue while the previous one uses
  the card, then continues by itself. Windows reads the card even after the desktop opens, so it may take a minute or two. You enter the PIN for each connection; the PIN dialog shows which one it is for.
- Switch between the desktops with the buttons named after the connections in the remote desktop's title bar (on Linux
  in the connection bar). With more than three desktops, or in a narrow window, one button with a list takes their
  place. A keyboard shortcut goes to the next desktop too.
- An icon in the list of connections shows how each one is doing; point at it to see it in words. Double-click a
  connected one, or click **Show Desktop**, to go to its desktop.
- On the Mac the Dock icon and ⌘Tab return to the desktop you used last. Right-click the icon to choose any of them,
  the Distanto window or to disconnect.
- You cannot connect to the same computer twice: Windows would hand the first session over to the second connection.

**Clipboard** (when it is on in the connection's settings): text and images copy between your computer and Windows
both ways. Files too on the Mac – a file copied in the Finder pastes in Windows Explorer, and back. On Linux files copy
to Windows only for now (copy in the file manager, paste in Explorer); from Windows to Linux they do not yet.

**Distanto → Settings…** (⌘,), on Linux the main menu (☰) → **Settings…** (Ctrl+,), has three options, all on
by default:
- **Keep the connection alive and restore it after an outage** – after a short network outage
  Distanto connects again on its own, without a new PIN. Meanwhile the desktop shows its last picture
  and does not respond. On a Mac, a small window over it says "The connection was interrupted.
  Reconnecting…" and has a Disconnect button; on Linux, the main window of Distanto shows this message.
  It gives up after 2.5–5 minutes. The card must be in the reader: without
  it reconnecting fails (Distanto says no certificate was found on the card).
- **Keep the Mac awake while connected** (on Linux **the computer**) – the computer does not sleep when
  idle and the connection stays up; the display may turn off as set in the system. Closing the lid or
  choosing Sleep still puts it to sleep.
- **Ask before disconnecting** – closing the remote desktop window (on the Mac also ⌘Q in it) asks first.
  **Disconnect** in Distanto, in the Dock or in the connection bar does not ask.

<img src="images/en/main-window.png" width="560" alt="Main window with a ready card">
<img src="images/en/pin.png" width="290" alt="PIN dialog">

Client hotkeys (full screen, disconnect…) use **left Control + left Option + left Shift** (on Linux
**Ctrl + Alt + Shift**) plus a key (e.g. **Return** = full screen). **+** and **−** increase or decrease the
scale of the remote desktop by one step, **0** goes back to the scale set for the connection (the keypad works
too). **N** goes to the next remote desktop, **H** shows the Distanto window. The button with a keyboard in the Distanto window's title bar lists them all.

## Updates

### Mac

Distanto looks for new versions automatically once a day; turn it off in **Distanto → Settings…** (⌘,).
Manually: **Distanto → Check for Updates…**. A new version installs with one click; the app only
accepts updates signed with the author's key. A check only downloads the list of versions from
GitHub and sends nothing about you.

<img src="images/en/settings.png" width="420" alt="App settings">

### Linux

New versions come with the system's updates (Software Updater, or `sudo apt update && sudo apt upgrade`,
`sudo dnf upgrade`) from Distanto's repository. It holds only the newest version; older ones are on the
Releases page. Once a day Distanto looks on GitHub whether a new version is out and tells you about it once
(it sends nothing about you); turn it off in **Settings**.

To uninstall:

```sh
sudo apt remove distanto     # Ubuntu, Linux Mint: the repository stays set up
sudo apt purge distanto      # … with the repository and its key
sudo dnf remove distanto     # Fedora, RHEL: with the repository
```

Your connections and settings stay in the folders `~/.config/distanto`, `~/.local/state/distanto` and in the
file `~/.config/io.github.jk_sw.Distanto.plist`; delete them if you no longer need them.

## Security

- The PIN is never stored. The PIN dialog accepts only PINs of the length the card allows and warns
  when a wrong PIN was entered before or this is the last attempt. While connected the PIN stays
  only in the client's memory (to sign in to Windows and to reconnect after an outage); a PIN the
  card rejected is never used again. No other open desktop signed in with the
  same card then sends it the PIN entered before.
- While connected, the card is made available to the remote computer (for the Windows sign-in).
  Programs in the remote session can use it as if it were inserted there. Disconnect when you are
  done, or remove the card.
- The app connects only to a gateway with a trusted certificate. If it reports an untrusted
  certificate, do not continue and contact your IT department.
- On the Mac the gateway's certificate must be issued by a publicly trusted certificate authority. The app
  does not accept a certificate of an internal (company) authority, even if the Mac trusts it (for
  example in Keychain or through device management): it reports that the gateway's certificate is
  not publicly trusted.
- With NLA and TLS the connection between the gateway and the computer is encrypted with TLS. RDP
  Security uses the older RC4 cipher; Automatic uses it only for a computer that accepts nothing else.
  With NLA the computer also verifies your card before it shows its sign-in screen.
- Distanto remembers the computer's certificate on the first connection. If it changes later, the
  connection is stopped (**The computer's certificate changed**). Accept it with **Trust the New
  Certificate** only if the computer's administrator confirms it was renewed and its SHA-256
  fingerprint matches the one in the message. With NLA, Distanto accepts a renewed certificate by
  itself: when you sign in with the card (Kerberos), the computer proves it is still the same one
  before Distanto sends it your sign-in credentials.
- Automatic security never silently switches to weaker security. If the computer used to accept TLS or
  NLA and now offers only weaker security, Distanto does not connect until you click **Connect with
  Weaker Security**; do not do that without the administrator's confirmation.

## Troubleshooting

| Message | What to do |
|---|---|
| No certificate found on the card | Remove the card or token, insert it again and retry. |
| The card is not available to sign in | The card does not answer, e.g. after the computer woke up. On a Mac Distanto first tries to recover it by itself; if you still see this message, remove the card or token and insert it again. |
| No smart card software found | Install the software for your card – your IT department can help you with it. |
| The inserted card cannot be read | The card is in the reader, but the installed software does not know it (e.g. the generic OpenSC instead of the software from the card's issuer), or it is another card. If it is your sign-in card, install the software for it, or remove the card and insert it again. |
| Wrong PIN | Enter the correct PIN – repeated mistakes lock the card. |
| The card refused the sign-in | The PIN may have been wrong, or the card or reader failed. Remove the card, insert it again and connect. Repeated wrong PINs lock the card. |
| The card is locked | A wrong PIN was entered too many times. Unlock the card with the PUK or contact your IT department. |
| The PIN must be entered again | A wrong PIN was used with the card since you connected, or the PIN was changed. Distanto did not use the one you entered before, so the card does not get locked. Connect again and enter the current PIN. |
| Another connection or program is using the card | Wait: connecting continues by itself as soon as the card is free. If it takes long, close the programs that use the card. |
| The card's key type is not supported | Only cards with an RSA key can sign in to the gateway. Contact your IT department. |
| The gateway cannot be reached | Check your internet connection and the gateway address. |
| The connection has no gateway | Distanto connects only through an RD Gateway. Click **Edit Connection** and add the gateway address. |
| The connection was interrupted | The network failed and reconnecting did not succeed (or it is off in Settings). Check your internet connection and connect again. |
| The smart card module is not from a verified publisher | The card module does not come from a verified maker. Use it (**Use This Module…**) only if you know where it is from (e.g. your IT department). |
| The smart card module set for this connection was not found | Fix the path in **Edit Connection** (section Advanced), or leave it empty. |
| The computer requires stronger connection security | In the connection settings choose **Security: Automatic**. If it is already chosen, the computer requires NLA, which could not be used – follow the message or contact your IT department. |
| The computer offers only weaker connection security | If the computer's administrator changed this on purpose, click **Connect with Weaker Security**. Otherwise do not connect and contact your IT department. |
| The computer's certificate changed | Trust the new certificate only when the administrator confirms its renewal and fingerprint (see Security). |
| Your account may not connect to this computer | Ask the computer's administrator to add you to the Remote Desktop Users. |
| This Mac's (This computer's) time differs from the domain's | Check the date and time (on the Mac in System Settings → General → Date & Time, on Linux in the system's date and time settings), then connect again. |
| The domain does not know this computer | Enter the computer's full name with its domain (e.g. `pc01.example.com`) in the connection settings. |
| The gateway does not allow connecting to this computer | Check the computer's full name; if it is correct, contact your IT department. |
| The gateway is temporarily unavailable | The gateway is overloaded or in maintenance. Try again in a while. |
| Your account is disabled / locked, Your account has expired | Contact your IT department. |
| The computer has no remote desktop license | Contact your IT department. |
| The remote desktop program quit unexpectedly | Connect again. If it happens again, report it in Issues and attach the archive from **Save Log…** (see below). |
| Windows shows an error when signing in with the card (e.g. "Hash generation … is not enabled on the server") | Windows on this computer does not accept the card. In the connection settings choose **Sign in to Windows: With user name and password**. |
| Signing in to the computer with the card failed | Connect again; Distanto then connects without NLA. If the computer requires NLA, contact your IT department (the gateway needs a KDC proxy). |
| NLA cannot be used for this connection | Enter the computer's full name with its domain (e.g. `pc01.example.com`) and check your internet connection, or the connection to your organization's network (the card's certification authority is downloaded). |
| Linux: Distanto sees no reader or card | Check that the smart card reader service runs: `systemctl status pcscd.socket` (if needed `sudo systemctl enable --now pcscd.socket`), and plug the reader in again. |

Details are in the connection log: the button with a document in the Distanto window's title bar opens it
(on the Mac also **Window → Connection Log**). It shows the log of the connection selected in the list. By default (**Important**) it shows the course of the
connection in words: warnings in orange (e.g. weaker RDP Security, a network outage or the card
removed from the reader), errors in red.
**Details** shows every line of the log; known harmless messages are gray. **Copy Log** copies what the
window shows (the important messages, or the whole log). **Save Log…** saves a ZIP archive with three
files – the important messages (`important.txt`), the whole log with every detail (`connection.log`) and
anonymous diagnostic information (`diagnostics.txt`: app and system versions, computer model, displays, the
card's software and type, connection settings without addresses) – to send it to your IT department. The
computer's and gateway's names, the connection's name and the Windows account are replaced with `***` in
the archive, so it can be sent as it is. The log never contains the PIN.
The logs of the last ten connections are also in the folder `~/Library/Logs/Distanto` (on Linux
`~/.local/state/distanto/logs`).

Report a bug or an idea in [Issues](https://github.com/JK-SW/Distanto/issues) and attach the archive from
**Save Log…** (a copied log contains the computer's and gateway's names). Report a security problem privately
([Report a vulnerability](https://github.com/JK-SW/Distanto/security/advisories/new)).

## For IT administrators

After a while (20 successful connections, at the earliest after a week) the app once shows an
unobtrusive offer to support the author; once closed it never appears again. To turn it off on the Mac:

```sh
defaults write io.github.jk-sw.distanto DonationPromptDisabled -bool true
```

(or with a configuration profile for the `io.github.jk-sw.distanto` domain). On Linux quit Distanto and add the
lines `<key>DonationPromptDisabled</key>` and `<true/>` inside the `<dict>` of the user's file
`~/.config/io.github.jk_sw.Distanto.plist`.

**Security of the connection to the computer.** Distanto supports NLA, TLS and RDP Security; Automatic
uses the strongest one the computer accepts. NLA is recommended (one PIN, the computer verifies the card
before the sign-in). NLA with the card needs:
- the KDC proxy published on the RD Gateway (`https://<gateway>/KdcProxy`), through which Distanto
  authenticates the card with a domain controller (Kerberos PKINIT),
- the computer's name in the Active Directory DNS domain: the realm is the name's suffix in upper case
  (`pc01.example.com` → `EXAMPLE.COM`); for a computer in another DNS zone NLA fails and Distanto connects
  without it,
- domain controller certificates issued under the same root certification authority as the card
  certificates (Distanto downloads it from the addresses in the card certificate and keeps it),
- users allowed to sign in through Remote Desktop,
- the clock of the Mac or Linux computer in step with the domain's (Kerberos; otherwise Distanto reports the time difference and
  connects without NLA).

On the computer, security is set by Group Policy in **Computer Configuration → Administrative Templates →
Windows Components → Remote Desktop Services → Remote Desktop Session Host → Security**: "Require use of
specific security layer for remote (RDP) connections" = **SSL** and "Require user authentication for remote
connections by using Network Level Authentication" = **Enabled**.

**Linux:** the packages install from the repositories `https://jk-sw.github.io/Distanto/deb` (APT, `stable main`)
and `https://jk-sw.github.io/Distanto/rpm` (DNF), which the package sets up itself
(`/etc/apt/sources.list.d/distanto.sources`, `/etc/yum.repos.d/distanto.repo`). The repository's public key is in
the project's repository (`app/linux-repository-key.asc`, fingerprint above).
