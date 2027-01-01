#!/usr/bin/env bash
set -euo pipefail

expected_version=4.7.2.stable.official.ed1daf0bf
version=$(godot --version)
printf 'Godot %s\n' "$version"
if [[ "$version" != "$expected_version" ]]; then
    printf 'Expected Godot %s on PATH.\n' "$expected_version" >&2
    exit 1
fi

scratch=$(mktemp -d)
log="$scratch/godot.log"
player_pack="$scratch/player.zip"
trap 'rm -f -- "$log" "$player_pack"; rmdir -- "$scratch"' EXIT

run_godot() {
    printf '\n> godot --headless %s\n' "$*"
    timeout --kill-after=5s 60s godot --headless "$@" 2>&1 | tee "$log"
    # Godot can log an import or script error without returning a nonzero status.
    if grep -Eq '^(SCRIPT ERROR|ERROR):' "$log"; then
        printf 'Godot reported errors; see the output above.\n' >&2
        return 1
    fi
}

check() {
    run_godot --path game "$@"
}

check --editor --import
check --quit-after 2
check --script res://tests/game_window.gd
check --script res://tests/main_menu.gd
check --script res://tests/smoke.gd
check --script res://tests/smoke.gd -- --show-navigation
check --script res://tests/scheduler.gd
check --script res://tests/scenario_calendar.gd
check --script res://tests/nightly_checkpoint.gd
check --script res://tests/house_navigation.gd
check --script res://tests/furniture_rest.gd
check --script res://tests/scenario_loading.gd
check --script res://tests/skirmish_preparation.gd
check --script res://tests/skirmish_preparation.gd -- --rowan-house-four
check --script res://tests/contestant_dossiers.gd
check --script res://tests/second_floor.gd
check --script res://tests/dollhouse_rotation.gd
check --script res://tests/live_dollhouse.gd
check --script res://tests/participant_motion.gd
check --script res://tests/contestant_runtime.gd
check --script res://tests/activity_pacing.gd
check --script res://tests/contestant_perception.gd
check --script res://tests/contestant_sharing.gd
check --script res://tests/contestant_departure.gd
check --script res://tests/prepared_effects.gd
check --script res://tests/intervention_ledger.gd
check --script res://tests/initial_preparation_resources.gd
check --script res://tests/nightly_resources.gd -- --scenario-seed=21
check --script res://tests/creaky_floorboards.gd
check --script res://tests/natural_floorboards.gd -- --scenario-seed=21
check --script res://tests/supernatural_emergence.gd
check --script res://tests/entity_autonomy.gd
check --script res://tests/haunting_outcome.gd
check --script res://tests/skirmish_outcome.gd
check --script res://tests/rowan_house_cast.gd -- --scenario-seed=21
check --script res://tests/rowan_house_cast.gd -- --scenario-seed=21 --rowan-house-four
check --script res://tests/rowan_house_multi_day.gd
check --script res://tests/rowan_house_multi_day.gd -- --rowan-house-four
check --script res://tests/contestant_counterplay.gd
check --script res://tests/live_observations.gd
check --script res://tests/room_surveillance.gd
check --script res://tests/interactive_highlight.gd
check --script res://tests/live_speech.gd
check --script res://tests/social_audit.gd
check --script res://tests/season_persistence.gd
check --script res://tests/live_interventions.gd
check --script res://tests/intervention_bar.gd
check --script res://tests/effect_feedback.gd
check --script res://tests/causal_trace.gd
check --export-pack 'Linux privacy check' "$player_pack"
check --script res://tests/causal_trace.gd -- --verify-pack "$player_pack"
# Launch from the isolated pack and try the diagnostic arguments at the
# actual player entry point. Only the explicit source test script honors them.
run_godot --main-pack "$player_pack" --no-header --quit-after 2 -- --print-trace --seed 21
if [[ -s "$log" ]]; then
    printf 'Expected no console output from the player entry point.\n' >&2
    exit 1
fi
printf 'PASS: player pack boots without diagnostic output\n'
