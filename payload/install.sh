#!/bin/bash
# Runs on the tablet, started by install.py: check | install | uninstall
ACTION=$1; AUTOSTART=$2
HERE=$(cd "$(dirname "$0")" && pwd)
H=${RD_HOME:-/home/root}   # another folder only for tests
X=$H/xovi; Q=$X/exthome/qt-resource-rebuilder
D=$H/.local/share/remarkable-dictionary; C=$H/.config/remarkable-dictionary
QMD=dictionarySettings.qmd; BACKUP=$X/remarkable-dictionary-backup; HELPER=$HERE/app/rmdict
EXEC=$X/extensions.d/qt-command-executor.so
ok(){ echo "  [ok] $*"; }
no(){ echo "  [missing] $*"; FAILED=1; }

checks(){
  FAILED=
  echo "Checking the tablet (software $(sed -n 's/^IMG_VERSION=//p' /etc/os-release | tr -d '"')):"
  if [ "$(uname -m)" = aarch64 ]; then ok "64-bit reMarkable"; else no "a 64-bit reMarkable (Paper Pro or Paper Pro Move); this one is $(uname -m)"; return 1; fi
  [ -f $X/xovi.so ] && [ -x $X/start ] && ok "xovi" || no "xovi"
  ls $X/extensions.d/qt-resource-rebuilder.so >/dev/null 2>&1 && [ -d $Q ] && ok "qt-resource-rebuilder" || no "qt-resource-rebuilder"
  if [ -s $Q/hashtab ]; then
    ok "hashtab"
    if m=$("$HELPER" check-qmd $Q/hashtab "$HERE/$QMD" 2>&1); then ok "extension compatible with this software version"
    else no "compatibility: $m. If you have just updated the tablet, run $X/rebuild_hashtable first."; fi
  else no "hashtab (run $X/rebuild_hashtable)"; fi
  if systemctl is-enabled --quiet xovi-tripletap 2>/dev/null; then ok "xovi-tripletap, which starts xovi after a reboot"
  elif [ "$AUTOSTART" = skip ]; then echo "  [skipped] xovi-tripletap: you will have to start xovi yourself after a reboot"
  else no "xovi-tripletap, which starts xovi after a reboot (use --no-autostart-check if you start it another way)"; fi
  [ -f $EXEC ] && ok "qt-command-executor" || echo "  [to install] qt-command-executor, needed for downloads"
  [ -z "$FAILED" ]
}

# Earlier versions had the API key inside the qmd file. Copy it to its new
# place, unless there is one already, so nobody has to type it again.
migrate_key(){
  [ -s $C/anthropic.key ] && return
  for f in $Q/*.qmd $BACKUP/*.qmd; do
    [ -f "$f" ] && grep -qE 'glyph(Dictionary|Translate)([^A-Za-z]|$)' "$f" || continue
    k=$(grep -oE 'sk-ant-[A-Za-z0-9_-]{20,250}' "$f" | head -n 1)
    [ -n "$k" ] || continue
    (umask 077; printf '%s\n' "$k" > $C/.key.new) && mv -f $C/.key.new $C/anthropic.key && ok "Claude API key taken from ${f##*/}: no need to enter it again"
    return
  done
}

restart(){
  # On 3.28 and later xochitl can crash while it closes, and the system would
  # reboot without xovi. This holds only until the next reboot.
  systemctl mask --runtime rm-emergency.service >/dev/null 2>&1
  systemctl reset-failed xochitl 2>/dev/null
  $X/start >/dev/null 2>&1
  sleep 15; a=$(pidof xochitl); sleep 8; b=$(pidof xochitl)
  systemctl is-active --quiet xochitl && [ -n "$a" ] && [ "$a" = "$b" ] && grep -q xovi /proc/${b%% *}/maps
}

case $ACTION in
check) checks; exit $?;;
install)
  checks || { echo; echo "Nothing was changed. Install what is missing and try again."; exit 3; }
  echo "Installing:"
  if [ ! -f $EXEC ]; then
    "$HELPER" get-executor $EXEC || { echo "Nothing was changed: the tablet needs Wi-Fi for this step."; exit 4; }
    ok "qt-command-executor"
  fi
  # Keep a copy of everything that is about to change
  rm -rf "$HERE/old"
  mkdir -p "$HERE/old/app" "$HERE/old/qmd" $BACKUP $D $C && chmod 700 $BACKUP $C || exit 5
  for f in "$HERE"/app/*; do [ -f "$D/${f##*/}" ] && cp -p "$D/${f##*/}" "$HERE/old/app/"; done
  migrate_key
  # Two extensions that add the same buttons would clash
  for f in $Q/*.qmd; do
    [ -f "$f" ] && grep -qE 'glyph(Dictionary|Translate)([^A-Za-z]|$)' "$f" || continue
    cp -p "$f" "$HERE/old/qmd/" || exit 5
    if [ "${f##*/}" != $QMD ]; then cp -p "$f" $BACKUP/ || exit 5; ok "${f##*/} moved to $BACKUP"; fi
    rm -f "$f"
  done
  for f in "$HERE"/app/* "$HERE/$QMD"; do
    n=${f##*/}; t=$D; [ "$n" = $QMD ] && t=$Q
    if ! { cp "$f" "$t/.$n.new" && mv -f "$t/.$n.new" "$t/$n"; }; then BAD=1; fi
  done
  chmod 755 $D/rmdict
  ok "files copied"
  echo "Restarting the interface (up to a minute)..."
  if [ -z "$BAD" ] && restart; then ok "running"; echo; echo "Done. Select some text in a PDF or EPUB to see the buttons."; exit 0; fi
  echo "Something went wrong: putting everything back."
  rm -f $Q/$QMD; cp -p "$HERE"/old/qmd/* $Q/ 2>/dev/null; cp -p "$HERE"/old/app/* $D/ 2>/dev/null
  restart && echo "The previous setup is running again." || echo "The interface did not restart cleanly: reboot the tablet."
  exit 6;;
uninstall)
  rm -f $Q/$QMD
  for f in "$HERE"/app/*; do rm -f "$D/${f##*/}"; done
  if [ -d $BACKUP ] && ls $BACKUP/*.qmd >/dev/null 2>&1; then mv $BACKUP/*.qmd $Q/ && ok "previous dictionary extension restored"; fi
  echo "Restarting the interface (up to a minute)..."
  restart && echo "Removed. Settings, API key and dictionaries are still in $C and $D/packs." || { echo "The interface did not restart cleanly: reboot the tablet."; exit 6; };;
*) exit 2;;
esac
