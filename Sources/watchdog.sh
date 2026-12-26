#!/bin/sh
# Embedded into the application at compile time. No user-writable scripts are executed as root.
# Parameters are a random stop token path, owner PID, absolute deadline, battery limit.
set -u
flag=$1
owner=$2
deadline=$3
limit=$4
owns=0
restore() {
  if [ "$owns" -eq 1 ]; then /usr/bin/pmset -a disablesleep 0 >/dev/null 2>&1 || true; fi
}
trap restore EXIT
trap 'exit 0' HUP INT TERM
sleep_disabled() {
 /usr/sbin/ioreg -r -n IOPMrootDomain -d 1 | /usr/bin/grep -q '"SleepDisabled" = Yes'
}
safe() {
 [ -f "$flag" ] && /bin/kill -0 "$owner" 2>/dev/null && [ "$(/bin/date +%s)" -lt "$deadline" ] || return 1
 battery=$(/usr/bin/pmset -g batt 2>/dev/null) || return 1
 case "$battery" in *"AC Power"*) return 0;; esac
 percent=$(printf '%s\n' "$battery" | /usr/bin/sed -nE 's/.*[[:space:]]([0-9]+)%.*/\1/p' | /usr/bin/head -1)
 case "$percent" in ''|*[!0-9]*) return 1;; esac
 [ "$percent" -gt "$limit" ]
}
# Do not take over a sleep override from another app.
fail() { printf '%s\n' "$*" >&2; exit 1; }
safe || fail 'The session, timer, or battery check failed.'
sleep_disabled && fail 'Sleep is already disabled outside MacAwake.'
owns=1
/usr/bin/pmset -a disablesleep 1 || fail 'macOS rejected the pmset command.'
# powerd publishes the live IOKit property asynchronously.
attempt=0
while ! sleep_disabled; do
  safe || fail 'The session was cancelled before sleep was disabled.'
  attempt=$((attempt + 1))
  [ "$attempt" -lt 40 ] || fail 'pmset returned successfully, but macOS did not set SleepDisabled.'
  /bin/sleep 0.25
done
while safe && sleep_disabled; do /bin/sleep 5; done
