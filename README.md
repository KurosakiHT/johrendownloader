# johrendownloader

Search the Android games on [Johren](https://www.johren.games) and download their `.apk` with
your Johren account, from the command line. Runs on Linux and on Android in
[Termux](https://termux.dev). Unofficial fan tool, not affiliated with Johren.

> [!NOTE]
> Johren's PC versions run in the browser, so only the Android `.apk` files can be downloaded.

## Requirements

- **Linux**: bash 4.2+, curl, fzf and GNU coreutils.
- **Android**: Termux from [F-Droid](https://f-droid.org/packages/com.termux/) or
  [GitHub](https://github.com/termux/termux-app/releases). The script installs what is missing
  (curl, fzf) with `pkg install` on its first run.

## Install

In Termux (or any Linux shell), download the script into your home folder:

```sh
curl -fsSLo ~/johrendownloader.sh https://raw.githubusercontent.com/KurosakiHT/johrendownloader/HEAD/johrendownloader.sh && chmod +x ~/johrendownloader.sh
```

Run the same command again to update it. On Android, keep the script in Termux's home:
shared storage such as `~/storage/downloads` cannot hold executable files (a copy there has
to be run with `bash`).

## Usage

```sh
~/johrendownloader.sh [option]... [name]
```

| Option | Effect |
|:---:|:---|
| `name` | Search text for fzf; a single match is picked without asking |
| `-i GAME` | Download this game, by its name in the Johren link (e.g. `muvluv-ggx`) |
| `-d DIR` | Save into `DIR` (created if needed) instead of the current folder |
| `-l` | List the games, then exit |
| `-n` | Show what would be downloaded, download nothing |
| `-y` | Download without asking |
| `-L` | Forget the saved login and log in again |
| `-h`, `--help` | Show help |

```console
$ ~/johrendownloader.sh muv
Log in to Johren (the password is not saved; the session is kept in /home/user/.config/johrendownloader/cookies).
Email: you@example.com
Password:
Logged in.
Game:  Muv-Luv Girls Garden X (muvluv-ggx)
File:  muvluv-ggx_91.apk, 233.9 MB
Into:  /home/user/Games
Free:  242.7 GB
Download and install? [Y/n]
```

## Login

Johren only gives the `.apk` to logged-in users. The first time a download needs it, the
script asks for your Johren email and password and logs in like the website does, with
"Keep me logged in" on.

- The password is not saved and is not put on any command line. Only the session cookie is
  kept, in `${XDG_CONFIG_HOME:-~/.config}/johrendownloader/cookies`, readable only by you.
- Later runs reuse that session. When it has expired, the script asks to log in again.
- `-L` forgets the session, for example to switch accounts.
- After a few failed logins Johren asks for a captcha, which the script cannot answer: log in
  once on johren.games in a browser, then try again.
- A run without a terminal (e.g. with `-y` from cron) cannot ask, so it stops if there is no
  valid session.

## How it works

- **Games**: the list is read from Johren's mobile games page (there is no public API), so a
  change to that page can break the script.
- **Download**: the game's app page redirects a logged-in user to the `.apk` on
  `download.johren.games`. The whole file is downloaded with curl; an interrupted download
  resumes when the same command is run again. Free space is checked first.
- **Files**: the `.apk` is saved into the current folder (or `-d`). An `.apk` already there with
  the same name (which holds the version) and size is not downloaded again.
- **Install**: on Android the installer opens by itself when the download is done (it still
  asks before installing), then the script asks whether to delete the `.apk` (default: keep
  it). Elsewhere, install it with `adb install <file>`.

> [!NOTE]
> Opening the installer on Android needs `allow-external-apps = true` in
> `~/.termux/termux.properties` (then run `termux-reload-settings`). Termux warns that this
> setting can be a security risk, since it also lets apps you grant the `RUN_COMMAND`
> permission run commands in Termux. Without it the script prints the `termux-open` command.

## Notes

- On Android the script holds a Termux wake lock while it downloads, so the screen can be
  turned off. Set Termux to **No restrictions** in its battery settings for long downloads.
- Downloading with your account through a script may be against Johren's terms of use.
