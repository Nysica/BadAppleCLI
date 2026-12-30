#!/bin/bash

# Based on: Felipe Avelar (https://github.com/FelipeFMA)
# Original code: Nguyen Khac Trung Kien (https://github.com/trung-kieen)
# Web implementation by: Nysica (https://github.com/Nysica)

# Description: Plays ASCII animation of Bad Apple!! synced with optional audio

# As of 30 December 2026, an online version is available on:
# https://nysica.skydinse.net/badapple.sh
# Usage: bash <(curl -sL https://nysica.skydinse.net/badapple.sh) [options]


URL_RESOURCES="https://nysica.skydinse.net/badapple"
PLAYBACK_ACTIVE=false
CLEANUP_DONE=false
MPV_PID=""
FRAMES_DIR=""


# Usage and arguments
usage() {
    echo
    echo "Usage: command [options]"
    echo "  -h, --help              Display this help message"
    echo "  -o, --offline           Play in offline mode (only available if run locally)"
    echo "  -s, --skip              Skip connection checks"
    echo "  -m, --mpv [true|false]  Toggles playing audio using mpv"
    echo "  -u, --url (url)         Use custom base URL for online mode"
    echo
    exit 0
}


# Default values
OFFLINE=false
SKIP_CHECK=false
USE_MPV=""
FRAME_TIME=33333


# Cleanup temporary files, audio process, cursor and print farewell on exit/SIGINT
cleanup() {
    local exit_code=$?
    local signal_name="${1:-EXIT}"

    if [[ $CLEANUP_DONE == true ]]; then
        return
    fi
    CLEANUP_DONE=true

    # Kill background mpv if it's still running
    if [[ -n "${MPV_PID:-}" ]]; then
        kill "$MPV_PID" 2>/dev/null || true
        wait "$MPV_PID" 2>/dev/null || true
    fi

    # Remove temporary frames directory in online mode
    if [[ ! $OFFLINE == true && -n "${FRAMES_DIR:-}" ]]; then
        rm -rf "$FRAMES_DIR"
    fi

    # Restore cursor
    tput cnorm 2>/dev/null || true

    # Clear console and print custom farewell if playback was started
    if [[ $PLAYBACK_ACTIVE == true ]]; then
        clear 2>/dev/null || printf "\033c"
        cat << 'EOF'
Thanks for watching Bad Apple!! in your terminal.

About Me:
I'm Nysica. A marxist student into culture, political theory and tech.
I am running a Minecraft community along the way.

Some other projects:
  • Uninteressante Gedanken -> https://nysica.substack.com
    (Notes on politics, society and digital stuff)
  • Skydinse (play.skydinse.net) -> https://www.skydinse.net
    (Java & Bedrock Minecraft network)
  • BadAppleCLI -> https://github.com/Nysica/BadAppleCLI

Links:
  Web: https://nysica.skydinse.net
  Discord: https://www.skydinse.net/discord
  Feel free to support me on Ko-fi: https://ko-fi.com/nysica
EOF
        if [[ $signal_name == "INT" ]]; then
            echo -e "\n(Playback interrupted by user.)"
        fi
        echo
    fi

    if [[ $signal_name == "INT" ]]; then
        exit 130
    elif [[ $signal_name == "TERM" ]]; then
        exit 143
    else
        exit "$exit_code"
    fi
}

trap 'cleanup EXIT' EXIT
trap 'cleanup INT' INT
trap 'cleanup TERM' TERM


badapple() {
    # Parse arguments
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -h|--help)
                usage
                ;;
            -o|--offline)
                OFFLINE=true
                shift
                ;;
            -s|--skip)
                SKIP_CHECK=true
                shift
                ;;
            -m|--mpv)
                if [[ "$2" == "true" || "$2" == "false" ]]; then
                    USE_MPV=$2
                    echo "Use mpv for playback: $USE_MPV"
                    shift 2
                else
                    USE_MPV=true
                    echo "Use mpv for playback: $USE_MPV"
                    shift
                fi
                ;;
            -u|--url)
                if [[ -n "$2" ]]; then
                    URL_RESOURCES=$2
                    echo "Use base url: $2"
                    shift 2
                else
                    echo "Error: -u/--url requires a url."
                    usage
                fi
                ;;
            *)
                echo "Unknown option: $1"
                usage
                ;;
        esac
    done


    # Interactive prompt if -m/--mpv was not provided
    if [[ -z "$USE_MPV" ]]; then
        read -p "Do you want to use mpv to play sound? You need mpv installed. (y/n): " choice
        if [[ $choice =~ ^[Yy]$ ]]; then
            USE_MPV=true
        else
            USE_MPV=false
        fi
    fi


    # If mpv is to be used, check if it's installed
    if [[ $USE_MPV == true ]] && ! command -v mpv &> /dev/null; then
        echo -e "\nmpv is not installed. Please install it to use this feature.\n"
        exit 1
    fi


    # Get frames
    # Online mode
    if [[ $OFFLINE == false ]]; then
        TAR_URL="${URL_RESOURCES}/frames.tar.gz"
        AUDIO_LOCATION="${URL_RESOURCES}/bad_apple.mp3"

        # Check if server is reachable
        if [[ $SKIP_CHECK == false ]]; then
            echo "Checking server connection..."

            # Check if server is reachable
            response=$(curl -s -o /dev/null -w "%{http_code}" -L --connect-timeout 5 "$TAR_URL")
            curl_exit_status=$?

            if [ $curl_exit_status -ne 0 ]; then
                echo "Failed to reach server at $URL_RESOURCES (curl exit status: $curl_exit_status). Re-running script in offline mode."
                sleep 1
                badapple "$@" "-o"
                exit 0
            fi

            if [[ "$response" -lt 200 || "$response" -ge 400 ]]; then
                echo "Failed to reach server at $URL_RESOURCES (HTTP response code: $response). Re-running script in offline mode."
                sleep 1
                badapple "$@" "-o"
                exit 0
            fi
        fi

        echo "Playing in online mode"

        # Pre-Download all frames (Required for playing in sync)
        # Create a temporary directory in shared memory (RAM disk) for fast read times
        FRAMES_DIR="/dev/shm/badapple_$$"
        if [ ! -d "/dev/shm" ]; then
            FRAMES_DIR="/tmp/badapple_$$" # Fallback if /dev/shm doesn't exist
        fi
        mkdir -p "$FRAMES_DIR"

        echo "Buffering frames into memory for smooth playback..."
        # Fetch the tarball from server and extract it directly into RAM
        if ! curl -s -f "$TAR_URL" | tar -xzf - --strip-components=1 -C "$FRAMES_DIR"; then
            echo "Error: Could not download the frames archive from the server."
            exit 1
        fi

    # Offline mode
    else
        echo "Playing in offline mode"

        FRAMES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" >/dev/null 2>&1 && pwd)/frames-ascii"
        AUDIO_LOCATION="$(dirname "$FRAMES_DIR")/bad_apple.mp3"

        if [[ ! -d "$FRAMES_DIR" ]]; then
            echo "No local frames directory found in $FRAMES_DIR. Please clone the entire project to run this script locally."
            exit 1
        fi
    fi


    # Start audio
    if [[ $USE_MPV == true ]]; then
        mpv "$AUDIO_LOCATION" > /dev/null 2>&1 &
        MPV_PID=$!
    fi


    # Mark playback phase as active for farewell output on exit/interrupt
    PLAYBACK_ACTIVE=true

    # Clear screen and hide cursor
    printf "\033c"
    tput civis 2>/dev/null


    # Load all frame paths into a Bash array to eliminate disk I/O bottlenecks during playback
    echo "Loading frames into memory..."
    frames=()
    while IFS= read -r f; do frames+=("$f"); done < <(ls -v "$FRAMES_DIR"/out*.jpg.txt)

    # Helper function to get current timestamp in microseconds as an integer
    get_epoch_us() {
        local ts=$EPOCHREALTIME
        local sec=${ts%.*}
        local usec=${ts#*.}
        
        printf -v usec "%-6s" "$usec"
        usec=${usec// /0}
        echo "$(( 10#$sec * 1000000 + 10#$usec ))"
    }

    start_time_us=$(get_epoch_us)
    frame_idx=0
    total_frames=${#frames[@]}

    tput clear

    while [ $frame_idx -lt $total_frames ]; do
        tput cup 0 0
        # Print frame
        printf "%s" "$(<"${frames[$frame_idx]}")"
        
        ((frame_idx++))
        
        # Calculate absolute target time in microseconds for the next frame
        (( next_frame_target_us = start_time_us + (frame_idx * FRAME_TIME) ))
        current_time_us=$(get_epoch_us)
        
        (( sleep_us = next_frame_target_us - current_time_us ))
        
        # Only sleep if execution is ahead of schedule
        if (( sleep_us > 0 )); then
            # Convert microseconds back to seconds format (e.g. 12345 -> 0.012345) for GNU sleep
            (( sleep_sec = sleep_us / 1000000 ))
            (( sleep_part = sleep_us % 1000000 ))
            printf -v sleep_time "%d.%06d" "$sleep_sec" "$sleep_part"
            
            sleep "$sleep_time"
        fi
    done

    exit 0
}

badapple "$@"
exit 0
