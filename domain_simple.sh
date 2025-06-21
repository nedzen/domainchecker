#!/opt/homebrew/bin/bash
# domain_simple.sh - Simplified Enhanced Domain Checker
#
# A working improved version with key enhancements but simpler implementation
#
# Usage: ./domain_simple.sh data.json -d com,net,org [options]
#
# Options:
#   -d, --domains     Comma-separated list of domain extensions (required)
#   -p, --parallel    Number of parallel workers (default: 3)
#   -o, --output      Output format: txt, csv, json (default: txt)
#   -f, --filter      Filter: all, available, taken (default: all)
#   -v, --verbose     Enable verbose output
#   -q, --quiet       Suppress progress output
#   --dns-check       Check DNS before WHOIS (faster)
#   -h, --help        Show help

set -o pipefail

# Script info
SCRIPT_NAME=$(basename "$0")
VERSION="1.0.0"

# Default settings
PARALLEL_WORKERS=3
OUTPUT_FORMAT="txt"
FILTER_MODE="all"
VERBOSE=false
QUIET=false
DNS_CHECK=false
DATA_FILE=""
EXTENSIONS=()
LOGFILE=""
TEMP_DIR=""

# Counters
TOTAL_CHECKS=0
COMPLETED_CHECKS=0
AVAILABLE_COUNT=0
TAKEN_COUNT=0

# Colors
GREEN='\033[0;32m'
BLUE='\033[0;34m'
YELLOW='\033[0;33m'
RED='\033[0;31m'
RESET='\033[0m'

# WHOIS patterns for common TLDs
get_whois_pattern() {
    local tld=$1
    case $tld in
        com|net) echo "No match for|NOT FOUND|No Data Found|not found in database" ;;
        org) echo "NOT FOUND|No Data Found|not found in database" ;;
        io) echo "is available for purchase|NOT FOUND|Available" ;;
        co) echo "Not Found|Status: free|Domain Status: No Object Found" ;;
        me) echo "NOT FOUND|No Data Found|available" ;;
        info) echo "NOT FOUND|Status: AVAILABLE|Not found in database" ;;
        *) echo "No match|NOT FOUND|Status: free|No Data Found|No entries found|Not Registered|is free|domain name not known|Status: AVAILABLE|Not found|Domain not found|is available for registration|does not exist" ;;
    esac
}

# Print colored message
print_msg() {
    local color=$1
    local message=$2
    if [[ "$QUIET" != "true" ]]; then
        echo -e "${color}${message}${RESET}"
    fi
}

# Verbose logging
log_verbose() {
    if [[ "$VERBOSE" == "true" ]]; then
        echo -e "${BLUE}[DEBUG] $1${RESET}" >&2
    fi
}

# Error handling
error_exit() {
    echo -e "${RED}Error: $1${RESET}" >&2
    exit 1
}

# Cleanup function
cleanup() {
    local exit_code=$?

    # Kill background jobs
    jobs -p | xargs -r kill 2>/dev/null || true

    # Remove temp directory
    [[ -n "$TEMP_DIR" && -d "$TEMP_DIR" ]] && rm -rf "$TEMP_DIR"

    # Show summary if we processed anything
    local completed=$(cat "$TEMP_DIR/completed" 2>/dev/null || echo 0)
    if [[ $completed -gt 0 && "$QUIET" != "true" ]]; then
        echo
        print_msg "$BLUE" "=== Summary ==="
        print_msg "$GREEN" "Available: $(cat "$TEMP_DIR/available_count" 2>/dev/null || echo 0)"
        print_msg "$RED" "Taken: $(cat "$TEMP_DIR/taken_count" 2>/dev/null || echo 0)"
        print_msg "$BLUE" "Total: $completed"
        [[ -n "$LOGFILE" ]] && print_msg "$GREEN" "Results: $LOGFILE"
    fi

    exit $exit_code
}

# Set up signal handlers
trap cleanup EXIT INT TERM

# Check dependencies
check_deps() {
    local deps=("jq" "whois")
    [[ "$DNS_CHECK" == "true" ]] && deps+=("dig")

    for cmd in "${deps[@]}"; do
        if ! command -v "$cmd" &> /dev/null; then
            error_exit "$cmd is required but not installed"
        fi
    done
}

# Show help
show_help() {
    cat << EOF
$SCRIPT_NAME v$VERSION - Simplified Enhanced Domain Checker

Usage: $SCRIPT_NAME data.json -d ext1[,ext2,...] [options]

Required:
  data.json         JSON file with domain array
  -d, --domains     Comma-separated TLD list

Options:
  -p, --parallel N  Parallel workers (default: $PARALLEL_WORKERS)
  -o, --output FMT  Output format: txt, csv, json (default: $OUTPUT_FORMAT)
  -f, --filter FLT  Filter: all, available, taken (default: $FILTER_MODE)
  -v, --verbose     Verbose output
  -q, --quiet       Quiet mode
  --dns-check       Check DNS first (faster)
  -h, --help        Show help

Examples:
  $SCRIPT_NAME domains.json -d com,net
  $SCRIPT_NAME domains.json -d com --dns-check -p 5
  $SCRIPT_NAME domains.json -d io -o csv -f available
EOF
    exit 0
}

# Parse arguments
parse_args() {
    while [[ $# -gt 0 ]]; do
        case $1 in
            -h|--help) show_help ;;
            -d|--domains)
                shift
                IFS=',' read -r -a EXTENSIONS <<< "$1"
                ;;
            -p|--parallel)
                shift
                PARALLEL_WORKERS=$1
                [[ ! "$PARALLEL_WORKERS" =~ ^[0-9]+$ ]] && error_exit "Invalid parallel count: $PARALLEL_WORKERS"
                ;;
            -o|--output)
                shift
                OUTPUT_FORMAT=$1
                [[ ! "$OUTPUT_FORMAT" =~ ^(txt|csv|json)$ ]] && error_exit "Invalid format: $OUTPUT_FORMAT"
                ;;
            -f|--filter)
                shift
                FILTER_MODE=$1
                [[ ! "$FILTER_MODE" =~ ^(all|available|taken)$ ]] && error_exit "Invalid filter: $FILTER_MODE"
                ;;
            -v|--verbose) VERBOSE=true ;;
            -q|--quiet) QUIET=true ;;
            --dns-check) DNS_CHECK=true ;;
            *.json) DATA_FILE="$1" ;;
            *) error_exit "Unknown option: $1" ;;
        esac
        shift
    done

    # Validate
    [[ -z "$DATA_FILE" ]] && error_exit "No JSON file specified"
    [[ ! -f "$DATA_FILE" ]] && error_exit "File not found: $DATA_FILE"
    [[ ${#EXTENSIONS[@]} -eq 0 ]] && error_exit "No extensions specified with -d"

    # Set log file
    case "$OUTPUT_FORMAT" in
        txt) LOGFILE="${DATA_FILE%.json}_log.txt" ;;
        csv) LOGFILE="${DATA_FILE%.json}_log.csv" ;;
        json) LOGFILE="${DATA_FILE%.json}_log.json" ;;
    esac
}

# Check DNS resolution
check_dns() {
    local domain=$1
    timeout 5 dig +short "$domain" @8.8.8.8 2>/dev/null | grep -q '^[0-9]' && return 0 || return 1
}

# Check single domain
check_domain() {
    local domain=$1
    local ext=$2
    local full_domain="${domain}.${ext}"
    local result_file="$TEMP_DIR/result_$$_$RANDOM"

    log_verbose "Checking $full_domain"

    # DNS pre-check if enabled
    if [[ "$DNS_CHECK" == "true" ]] && check_dns "$full_domain"; then
        echo -e "$domain\t$ext\tNo" > "$result_file"
        return
    fi

    # WHOIS check
    local pattern=$(get_whois_pattern "$ext")
    local availability="Error"

    if timeout 10 whois "$full_domain" 2>/dev/null | grep -qiE "$pattern"; then
        availability="Yes"
    else
        availability="No"
    fi

    echo -e "$domain\t$ext\t$availability" > "$result_file"
}

# Worker process
worker() {
    local worker_id=$1
    log_verbose "Worker $worker_id started"

    while true; do
        local job=""
        local lock_file="$TEMP_DIR/queue.lock"

        # Simple file-based locking for macOS compatibility
        local timeout=0
        while [[ $timeout -lt 10 ]]; do
            if (set -C; echo $$ > "$lock_file") 2>/dev/null; then
                # Got the lock
                job=$(head -n 1 "$TEMP_DIR/queue" 2>/dev/null || true)
                if [[ -n "$job" ]]; then
                    if tail -n +2 "$TEMP_DIR/queue" > "$TEMP_DIR/queue.tmp" 2>/dev/null; then
                        mv "$TEMP_DIR/queue.tmp" "$TEMP_DIR/queue" 2>/dev/null || true
                    fi
                fi
                rm -f "$lock_file"
                break
            else
                sleep 0.1
                ((timeout++))
            fi
        done

        [[ -z "$job" ]] && break

        # Process job
        IFS=$'\t' read -r domain ext <<< "$job"
        check_domain "$domain" "$ext"

        # Update counter (file-based for cross-process communication)
        echo "$(($(cat "$TEMP_DIR/completed" 2>/dev/null || echo 0) + 1))" > "$TEMP_DIR/completed"

        # Rate limiting
        sleep 0.5
    done

    log_verbose "Worker $worker_id finished"
}

# Show progress
show_progress() {
    while true; do
        local completed=$(cat "$TEMP_DIR/completed" 2>/dev/null || echo 0)
        [[ $completed -ge $TOTAL_CHECKS ]] && break

        local pct=$((completed * 100 / TOTAL_CHECKS))
        printf "\r${YELLOW}Progress: %d/%d (%d%%)${RESET}" "$completed" "$TOTAL_CHECKS" "$pct"
        sleep 1
    done
    printf "\r%-50s\r" ""  # Clear line
}

# Load existing results
load_existing() {
    local existing_file=$(mktemp)

    if [[ -f "$LOGFILE" ]]; then
        case "$OUTPUT_FORMAT" in
            txt)
                tail -n +2 "$LOGFILE" 2>/dev/null | cut -f1,2 | tr '\t' '.' > "$existing_file"
                ;;
            csv)
                tail -n +2 "$LOGFILE" 2>/dev/null | cut -d',' -f1,2 | tr ',' '.' > "$existing_file"
                ;;
        esac
    fi

    echo "$existing_file"
}

# Build work queue
build_queue() {
    local existing_file=$(load_existing)
    local domains=()

    readarray -t domains < <(jq -r '.[]' "$DATA_FILE")

    > "$TEMP_DIR/queue"
    TOTAL_CHECKS=0

    for domain in "${domains[@]}"; do
        for ext in "${EXTENSIONS[@]}"; do
            local combo="$domain.$ext"

            # Skip if already processed
            if ! grep -q "^$combo$" "$existing_file" 2>/dev/null; then
                echo -e "$domain\t$ext" >> "$TEMP_DIR/queue"
                ((TOTAL_CHECKS++))
            fi
        done
    done

    rm -f "$existing_file"
    log_verbose "Queue built: $TOTAL_CHECKS jobs"
}

# Process results
process_results() {
    local results=()

    # Collect all result files
    for result_file in "$TEMP_DIR"/result_*; do
        [[ -f "$result_file" ]] || continue

        local domain ext availability
        IFS=$'\t' read -r domain ext availability < "$result_file"

        # Update counters (file-based for summary)
        case "$availability" in
            "Yes")
                echo "$(($(cat "$TEMP_DIR/available_count" 2>/dev/null || echo 0) + 1))" > "$TEMP_DIR/available_count"
                ;;
            "No")
                echo "$(($(cat "$TEMP_DIR/taken_count" 2>/dev/null || echo 0) + 1))" > "$TEMP_DIR/taken_count"
                ;;
        esac

        # Apply filter
        case "$FILTER_MODE" in
            available) [[ "$availability" != "Yes" ]] && continue ;;
            taken) [[ "$availability" != "No" ]] && continue ;;
        esac

        results+=("$domain|$ext|$availability")
    done

    # Generate output
    case "$OUTPUT_FORMAT" in
        txt)
            if [[ ! -f "$LOGFILE" ]]; then
                printf "%-30s %-10s %-10s\n" "Domain" "Extension" "Available" > "$LOGFILE"
            fi
            for result in "${results[@]}"; do
                IFS='|' read -r domain ext availability <<< "$result"
                printf "%-30s %-10s %-10s\n" "$domain" "$ext" "$availability" >> "$LOGFILE"
            done
            ;;
        csv)
            if [[ ! -f "$LOGFILE" ]]; then
                echo "Domain,Extension,Available" > "$LOGFILE"
            fi
            for result in "${results[@]}"; do
                IFS='|' read -r domain ext availability <<< "$result"
                echo "$domain,$ext,$availability" >> "$LOGFILE"
            done
            ;;
        json)
            {
                echo "["
                local first=true
                for result in "${results[@]}"; do
                    IFS='|' read -r domain ext availability <<< "$result"
                    [[ "$first" == "true" ]] && first=false || echo ","
                    printf '  {"domain":"%s","extension":"%s","available":"%s"}' "$domain" "$ext" "$availability"
                done
                echo
                echo "]"
            } > "$LOGFILE"
            ;;
    esac
}

# Main function
main() {
    parse_args "$@"
    check_deps

    # Setup
    TEMP_DIR=$(mktemp -d)
    echo "0" > "$TEMP_DIR/completed"
    echo "0" > "$TEMP_DIR/available_count"
    echo "0" > "$TEMP_DIR/taken_count"
    build_queue

    if [[ $TOTAL_CHECKS -eq 0 ]]; then
        print_msg "$YELLOW" "No new domains to check"
        exit 0
    fi

    print_msg "$BLUE" "Checking $TOTAL_CHECKS domain combinations with $PARALLEL_WORKERS workers..."

    # Start workers
    for ((i=1; i<=PARALLEL_WORKERS; i++)); do
        worker "$i" &
    done

    # Show progress unless quiet
    [[ "$QUIET" != "true" ]] && show_progress &
    local progress_pid=$!

    # Wait for workers
    wait

    # Stop progress display
    [[ -n "${progress_pid:-}" ]] && kill "$progress_pid" 2>/dev/null || true

    # Process results
    process_results

    print_msg "$GREEN" "✓ Complete!"
}

# Run main
main "$@"
