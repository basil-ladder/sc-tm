#!/usr/bin/env bash
# Plays short real games with the TM DLLs and checks what they log. Usage: ./test-linux.sh [dll-dir]
# Needs the starcraft:game image (or another one in SC_IMAGE) and the bots and maps of scbw in ~/.scbw, which are only mounted read-only.
set -euo pipefail
cd "$(dirname "$0")"

DLLS=$(realpath "${1:-Release}")
SCBW=${SCBW_DIR:-$HOME/.scbw}
IMAGE=${SC_IMAGE:-starcraft:game}
MAP="/app/sc/maps/sscai/(2)Benzene.scx"
FRAMES=3000
# A game keeps about three cores busy; more games at once would hit the real-time limit.
PARALLEL=$(($(nproc) / 3)); [ $PARALLEL -gt 0 ] || PARALLEL=1
RUN=sctm-test-$$
mkdir -p Release
LOGS=$(mktemp -d "$PWD/Release/test-XXXXXX")

cleanup() {
  docker ps -aq --filter "name=^$RUN-" | xargs -r docker rm -fv >/dev/null
  docker network ls -q --filter "name=^$RUN-" | xargs -r docker network rm >/dev/null
}
trap cleanup EXIT

play() { # game bwapi dll race bot bot-file max-no-command-frames
  local game=$1 bwapi=$2 dll=$3 race=$4 bot=$5 file=$6 no_command=$7 n dir role
  [ -f "$DLLS/$dll" ] && [ -f "$SCBW/bots/$bot/AI/$file" ] || { echo "$game: $dll or bot '$bot' is missing" >&2; return 1; }
  # Players find each other by broadcast, which fails on an --internal network.
  docker network create "$RUN-$game" >/dev/null
  for n in 0 1; do
    dir=$LOGS/$game/$n
    mkdir -p "$dir"/{logs,replays,crashes,write}
    chmod 777 "$dir"/*
    role=(--join); [ $n = 1 ] || role=(--host --map "$MAP")
    docker run -d --name "$RUN-$game-$n" --network "$RUN-$game" --memory 2g --cpus 2 \
      -v "$DLLS/$dll:/app/tm/$bwapi.dll:ro" -v "$SCBW/bots/$bot:/app/bot:ro" -v "$SCBW/maps:/app/sc/maps:ro" \
      -v "$SCBW/bwapi-data:/app/bwta-cache:ro" -v "$dir/logs:/app/logs" -v "$dir/replays:/app/sc/maps/replays" \
      -v "$dir/crashes:/app/sc/Errors" -v "$dir/write:/app/sc/bwapi-data/write" \
      -e PLAYER_NAME="player$n" -e PLAYER_RACE="$race" -e NTH_PLAYER=$n -e NUM_PLAYERS=2 -e GAME_NAME="$game" \
      -e MAP_NAME="$MAP" -e GAME_TYPE=MELEE -e SPEED_OVERRIDE=0 -e SEED_OVERRIDE= -e HIDE_NAMES=0 -e DROP_PLAYERS=1 \
      -e TM_LOG_RESULTS=../logs/scores.json -e TM_LOG_FRAMETIMES=../logs/frames.csv \
      -e TM_LOG_UNIT_EVENTS=../logs/unit_events.csv -e TM_SPEED_OVERRIDE=0 -e TM_ALLOW_USER_INPUT=0 \
      -e TM_TIME_OUT_AT_FRAME=$FRAMES -e TM_MAX_NO_COMMAND_FRAMES="$no_command" -e PLAY_TIMEOUT=120 \
      -e CAPTURE_MOUSE_MOVEMENT=0 -e HEADFUL_AUTO_LAUNCH=0 -e JAVA_DEBUG=0 -e JAVA_DEBUG_PORT= -e JAVA_OPTS= \
      -e BOT_FILE="$file" -e BOT_BWAPI="$bwapi" \
      "$IMAGE" /app/play_bot.sh --game "$game" --name "player$n" --race "$race" --lan "${role[@]}" >/dev/null
  done
  timeout 140 docker wait "$RUN-$game-0" "$RUN-$game-1" >/dev/null || true
  for n in 0 1; do docker logs "$RUN-$game-$n" >"$LOGS/$game/$n/logs/container.log" 2>&1; done
}

has() { grep -qs "\"$2\": $3" "$1/logs/scores.json"; }

reached_limit() { # game
  local n dir
  for n in 0 1; do
    dir=$LOGS/$1/$n
    has "$dir" timed_out true && has "$dir" is_crashed false && [ -z "$(ls -A "$dir/crashes")" ] &&
      tail -n 1 "$dir/logs/frames.csv" | grep -q "^$FRAMES," &&
      grep -q ",unitCreate," "$dir/logs/unit_events.csv" || return 1
  done
}

# Only one player needs to hit the limit, because the game ends for the other one when it leaves.
left_without_commands() { # game
  [ -z "$(find "$LOGS/$1" -path '*/crashes/*')" ] || return 1
  has "$LOGS/$1/0" is_nostart true || has "$LOGS/$1/1" is_nostart true
}

start() {
  while [ "$(jobs -rp | wc -l)" -ge $PARALLEL ]; do wait -n || true; done
  play "$@" &
}

# BWAPI 3.7.4 has no TM of its own and uses the 3.7.5 one.
start tm374 3.7.4 TM_375.dll T "Martin Rooijackers" LetaBot.dll 0
start tm375 3.7.5 TM_375.dll P "Andrew Smith" binary_aimodule.dll 0
start tm412 4.1.2 TM_412.dll T "Iron bot" Iron.dll 0
start tm420 4.2.0 TM_420.dll T NiteKatT ExampleAIModule.dll 0
start tm440 4.4.0 TM_440.dll P BananaBrain BananaBrain.dll 0
# A limit of -1 triggers on frame 0, before any bot can have issued a command.
start nocommand 3.7.5 TM_375.dll P "Andrew Smith" binary_aimodule.dll -1
wait

failed=0
check() { # check game description
  if "$1" "$2"; then echo "ok    $2: $3"; else echo "FAIL  $2: $3"; failed=1; fi
}
for game in tm374 tm375 tm412 tm420 tm440; do check reached_limit $game "plays $FRAMES frames, logs them and leaves"; done
check left_without_commands nocommand "leaves when the no-command limit is hit"
echo "logs: $LOGS"
exit $failed
