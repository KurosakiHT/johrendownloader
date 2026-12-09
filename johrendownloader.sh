#!/usr/bin/env bash
# johrendownloader: search Johren's Android games and download their .apk with your Johren account.
# Needs bash, curl, fzf (for the search) and GNU coreutils. Runs on Linux and on Android in Termux.
# Run with -h for usage and options.
set -euo pipefail

B=https://www.johren.games
UA="Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/140.0 Mobile Safari/537.36"
CONF=${XDG_CONFIG_HOME:-$HOME/.config}/johrendownloader
JAR=$CONF/cookies                     # the login session; the password itself is never saved

die() { echo "Error: $*" >&2; exit 1; }
msg() { echo "$*" >&2; }

usage() {
  cat <<EOF
johrendownloader: search Johren's Android games and download their .apk.

Usage: ${0##*/} [option]... [name]
  name     search text for fzf; a single match is picked without asking
  -i GAME  download this game (its name in the Johren link, e.g. muvluv-ggx) instead of searching
  -d DIR   save into DIR (created if needed) instead of the current folder
  -l       list the games, then exit
  -n       show what would be downloaded, download nothing
  -y       download without asking
  -L       forget the saved login and log in again
  -h, --help  show this help

See README.md for the login, the install step and the notes.
EOF
}

# Size in bytes $1 as B/KB/MB/GB/TB.
human() { awk -v b="$1" 'BEGIN { split("B KB MB GB TB", u); i = 1; while (b >= 1024 && i < 5) { b /= 1024; i++ }; printf (i == 1 ? "%d %s" : "%.1f %s"), b, u[i] }'; }

# Ask question $1; Enter means default $2 (y or n). Returns 0 for yes. No input at all counts as no.
ask() {
  local ans
  if ! read -r -p "$1 " ans && [[ -z $ans ]]; then return 1; fi
  [[ -n $ans ]] || ans=$2
  [[ $ans == [yY] ]]
}

# Free bytes on the filesystem that holds path $1 (or would, once it is created). df -Pk: Termux has no -B.
avail() { local d=$1; while [[ ! -d $d ]]; do d=$(dirname "$d"); done; df -Pk "$d" | awk 'NR == 2 {printf "%.0f\n", $4 * 1024}'; }

# curl with the saved session; cookies Johren sets are written back to it.
jcurl() { curl -sS --max-time 30 -A "$UA" -b "$JAR" -c "$JAR" "$@"; }

# The games list: one "slug<TAB>title" line per game with an Android app.
games() {
  awk '
    match($0, /href="\/games\/app\/[a-z0-9-]+\/"/) { slug = substr($0, RSTART + 17, RLENGTH - 19) }
    slug != "" && match($0, /alt="[^"]*"/) { print slug "\t" substr($0, RSTART + 5, RLENGTH - 6); slug = "" }
  ' | sed "s/&amp;/\\&/g; s/&#0*39;/'/g; s/&quot;/\"/g" | sort -t $'\t' -u -k1,1 | sort -t $'\t' -k2,2f
}

# The .apk link of game $1, from the redirect of its app page; empty if that needs a login.
# The redirect also sets the CloudFront cookies (valid 24 hours) that the download needs.
apk_link() {
  local loc
  loc=$(jcurl -o /dev/null -w '%{redirect_url}' "$B/games/$1/app/") || die "could not reach Johren"
  case $loc in
    https://download.johren.games/*) echo "$loc" ;;
    *[sS]ign[uU]p* | */login*) ;;
    *) die "unexpected answer for $1: ${loc:-no redirect} (is it an Android game? see -l)" ;;
  esac
}

# Log in with email and password, asked here. Only the session cookie is kept.
login() {
  local page token email pw
  [[ -t 0 ]] || die "not logged in to Johren: run ${0##*/} in a terminal once to log in"
  page=$(jcurl "$B/login/") || die "could not reach Johren"
  # Johren shows a captcha after failed attempts; this script cannot answer it.
  grep -q 'id="captcha-id"' <<< "$page" \
    && die "Johren asks for a captcha: log in once on johren.games in a browser, then try again"
  token=$(grep -o -m 1 'name="page" value="[0-9a-f]*"' <<< "$page" | sed 's/.*value="//; s/"$//')
  [[ -n $token ]] || die "could not read Johren's login form"
  echo "Log in to Johren (the password is not saved; the session is kept in $JAR)."
  read -r -p "Email: " email
  read -r -s -p "Password: " pw; echo
  [[ -n $email && -n $pw ]] || die "no email or password given"
  # The password goes to curl on stdin, not on its command line.
  printf '%s' "$pw" | jcurl -o /dev/null --data-urlencode "mailAddress=$email" --data-urlencode "password@-" \
    -d autoLogin=1 --data-urlencode "page=$token" -d url= -d scheme= -d appId= "$B/login/failed/" \
    || die "could not reach Johren"
  pw=
  # Read the whole page first: with pipefail, curl | grep -q fails when grep stops reading early.
  page=$(jcurl "$B/home/") || die "could not reach Johren"
  grep -q 'href="/logout/"' <<< "$page" \
    || die "login failed: wrong email or password? (after a few failures Johren asks for a captcha)"
  echo "Logged in."
}

[[ ${BASH_SOURCE[0]} != "$0" ]] && return 0   # sourced for tests

SLUG="" DIR="" LIST=0 DRY=0 YES=0 RELOGIN=0
ANDROID=0; [[ $(uname -o 2> /dev/null) == Android ]] && ANDROID=1
[[ ${1-} == --help ]] && { usage; exit 0; }   # getopts has no long options
while getopts ':i:d:lnyLh' o; do
  case $o in
    i) SLUG=$OPTARG ;;
    d) DIR=$OPTARG ;;
    l) LIST=1 ;;
    n) DRY=1 ;;
    y) YES=1 ;;
    L) RELOGIN=1 ;;
    h) usage; exit 0 ;;
    :) die "-$OPTARG needs a value (see -h)" ;;
    *) die "unknown option: -$OPTARG (see -h)" ;;
  esac
done
shift $((OPTIND - 1))
QUERY="$*"
(( YES && DRY )) && die "-y and -n cannot be used together"
[[ -z $SLUG || $SLUG =~ ^[a-z0-9-]+$ ]] || die "-i needs the game's name from its Johren link, e.g. muvluv-ggx"

# In Termux, install what is missing (each command comes in a package of the same name).
if (( ANDROID )); then
  need=(); for c in curl fzf; do command -v "$c" > /dev/null || need+=("$c"); done
  if (( ${#need[@]} )); then
    command -v pkg > /dev/null || die "${need[*]} not installed, and Termux's pkg was not found"
    msg "Installing what johrendownloader needs: ${need[*]}"
    pkg install -y "${need[@]}" || die "could not install ${need[*]}; try: pkg upgrade && pkg install ${need[*]}"
  fi
fi
command -v curl > /dev/null || die "curl is not installed"

(umask 077; mkdir -p "$CONF"; (( RELOGIN )) && rm -f "$JAR"; touch "$JAR")
# The adult pages need the age confirmation cookie first.
grep -q AGE_VERIFY "$JAR" || jcurl -L -o /dev/null "$B/index/verify/?backUrl=%2Fhome%2F" || die "could not reach Johren"

rows=$(jcurl "$B/games/mobile/all-genres/all-tags/all-soft/newest/all-game-related/" | games) \
  || die "could not get the game list from Johren"
[[ -n $rows ]] || die "found no Android games on Johren (has the page changed?)"
if (( LIST )); then
  awk -F '\t' '{printf "%-24s %s\n", $1, $2}' <<< "$rows"
  exit 0
fi

if [[ -z $SLUG ]]; then
  command -v fzf > /dev/null || die "fzf is not installed (or pick a game with -i; -l lists them)"
  pick=$(fzf <<< "$rows" --delimiter='\t' --with-nth=2 --query="$QUERY" --select-1 --exit-0 \
      --prompt='game> ' --header='Enter: download   Esc: cancel') && rc=0 || rc=$?
  case $rc in
    0) SLUG=${pick%%$'\t'*} ;;
    1) die "no game matches \"$QUERY\" (see -l)" ;;
    130) echo "Cancelled."; exit 0 ;;
    *) die "fzf failed (exit $rc)" ;;
  esac
fi
name=$(awk -F '\t' -v s="$SLUG" '$1 == s {print $2; exit}' <<< "$rows")
[[ -n $name ]] || name=$SLUG

url=$(apk_link "$SLUG")
if [[ -z $url ]]; then
  login
  url=$(apk_link "$SLUG")
  [[ -n $url ]] || die "Johren still asks for a login; try again with -L"
fi
# The link and its file name come from the server: accept only a plain https .apk link.
[[ $url =~ ^https://download\.johren\.games/[A-Za-z0-9._/-]+\.apk$ ]] || die "unexpected download link: $url"
file=${url##*/}
[[ $file =~ ^[A-Za-z0-9._-]+$ && $file != .* ]] || die "unexpected file name in the link: $url"
size=$(jcurl -I "$url" | tr -d '\r' | awk 'tolower($1) == "content-length:" {n = $2} END {print n}')
[[ $size =~ ^[0-9]+$ ]] || die "could not get the size of $url"

dest=$PWD; [[ -z $DIR ]] || dest=$(realpath -m -- "$DIR")
part=$dest/.$file.part
# An .apk already there with the same name (which holds the version) and size is not downloaded again.
ready=0; [[ -f $dest/$file && $(stat -c %s "$dest/$file") == "$size" ]] && ready=1
have=0; [[ -f $part ]] && have=$(stat -c %s "$part")
(( have <= size )) || { rm -f "$part"; have=0; }   # the file on the server changed: start over
(( ready )) && have=$size
free=$(avail "$dest")
echo "Game:  $name ($SLUG)"
if (( ready )); then echo "File:  $file, $(human "$size"), already downloaded: no download needed"
else echo "File:  $file, $(human "$size")$( (( have )) && echo ", $(human "$have") already downloaded" || true)"; fi
echo "Into:  $dest"
echo "Free:  $(human "$free")"
(( free >= size - have )) || die "not enough free space for the download"
if (( DRY )); then echo "Dry run (-n): nothing downloaded."; exit 0; fi
if (( !YES )); then
  ask "$( (( ready )) && echo Install || echo "Download and install")? [Y/n]" y || { echo "Cancelled, nothing changed."; exit 0; }
fi

mkdir -p "$dest"
if (( !ready )); then
  # On Android keep the CPU awake while downloading, so the screen can be turned off.
  if (( ANDROID )) && command -v termux-wake-lock > /dev/null; then
    termux-wake-lock
    trap 'termux-wake-unlock' EXIT
  fi
  if (( have < size )); then
    progress=-s; [[ -t 2 ]] && progress=-#
    curl -fSL "$progress" --retry 3 -A "$UA" -b "$JAR" -C - -o "$part" "$url" \
      || die "download failed; run the same command again to resume"
  fi
  (( $(stat -c %s "$part") == size )) || die "the download has the wrong size; delete $part and try again"
  mv -f "$part" "$dest/$file"
  echo "Saved: $dest/$file"
else
  echo "Using: $dest/$file"
fi

if (( ANDROID )); then
  # Open Android's installer, which still asks before installing (also with -y). termux-open hands
  # the file over through Termux's content provider, which works only with allow-external-apps on;
  # without it the installer just shows "There was a problem parsing the package".
  if grep -qsE '^[[:space:]]*allow-external-apps[[:space:]]*=[[:space:]]*true[[:space:]]*$' \
        ~/.termux/termux.properties ~/.config/termux/termux.properties \
      && command -v termux-open > /dev/null \
      && termux-open --content-type application/vnd.android.package-archive "$dest/$file"; then
    # Android blocks it, without telling termux-open, while Termux is not on screen.
    echo "Opened the Android installer. If it did not show up (Termux was in the background), run:"
    echo "  termux-open \"$dest/$file\""
    # termux-open returns at once, so the user says when the install is done; the default keeps the file.
    if ask "When the install is done: delete the .apk? [y/N]" n; then
      rm -f "$dest/$file" && echo "Deleted $dest/$file"
    fi
  else
    echo "Install it with: termux-open \"$dest/$file\""
    echo "(this needs allow-external-apps = true in ~/.termux/termux.properties, then termux-reload-settings)"
  fi
else
  echo "Install it with: adb install \"$dest/$file\""
fi
