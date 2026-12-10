# Play once through the desktop audio device when SWS is unavailable.
wave=$1
trap 'rm -f -- "$wave.play" "$wave"' EXIT
[ -f "$wave.play" ] || exit 0
for player in afplay paplay pw-play aplay; do
    if command -v "$player" >/dev/null 2>&1; then
        "$player" "$wave" &
        child=$!
        while kill -0 "$child" 2>/dev/null; do
            if [ ! -f "$wave.play" ]; then
                kill "$child" 2>/dev/null
                break
            fi
            sleep 0.02
        done
        wait "$child"
        exit $?
    fi
done
exit 1
