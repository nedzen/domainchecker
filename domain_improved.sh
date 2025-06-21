#!/opt/homebrew/bin/bash
# domain_improved.sh - Enhanced Domain Availability Checker
#
# An improved version of domain.sh with parallel processing, better error handling,
# and additional features for production use.
#
# Usage:
#   ./domain_improved.sh data.json -d com,net,io [options]
#
# Options:
#   -d, --domains        Comma-separated list of domain extensions (required)
#   -p, --parallel       Number of parallel workers (default: 5)
#   -r, --rate-limit     Delay between queries in seconds (default: 0.5)
#   -o, --output         Output format: txt, csv, json, tsv (default: txt)
#   -f, --filter         Filter output: all, available, taken (default: all)
#   -v, --verbose        Enable verbose output
#   -q, --quiet          Suppress all output except results
#   --dns-check          Pre-check DNS before WHOIS (faster for registered domains)
#   --retry              Number of retries for failed queries (default: 2)
#   --timeout            Timeout for WHOIS queries in seconds (default: 10)
#   -h, --help           Show this help message
#
# Features:
# - Parallel domain checking with configurable workers
# - Rate limiting to avoid WHOIS abuse
# - Multiple output formats (TXT, CSV, JSON, TSV)
# - DNS pre-check to skip WHOIS for obviously registered domains
# - Retry logic for failed queries
# - Progress tracking with ETA
# - Comprehensive WHOIS pattern matching
# - Interrupt-safe with resume capability
#
# Requirements:
# - bash 4.0+
# - jq (for JSON parsing)
# - whois
# - dig (optional, for DNS pre-check)
# - bc (for calculations)
#
# Author: Enhanced Version
# Date: 2024-01-20

set -eo pipefail

# Global variables
declare -r SCRIPT_NAME=$(basename "$0")
declare -r VERSION="2.0.0"
declare -a WORKERS=()
declare -i TOTAL_CHECKS=0
declare -i COMPLETED_CHECKS=0
declare -i AVAILABLE_COUNT=0
declare -i TAKEN_COUNT=0
declare -i ERROR_COUNT=0
declare -i START_TIME=0

# Default configuration
PARALLEL_WORKERS=5
RATE_LIMIT=0.5
OUTPUT_FORMAT="txt"
FILTER_MODE="all"
VERBOSE=false
QUIET=false
DNS_CHECK=false
RETRY_COUNT=2
TIMEOUT=10
DATA_FILE=""
EXTENSIONS=()
LOGFILE=""
TEMP_DIR=""

# WHOIS availability patterns by TLD
declare -A WHOIS_PATTERNS
WHOIS_PATTERNS["default"]="No match|NOT FOUND|Status: free|No Data Found|No entries found|Not Registered|No Found|is free|No Object Found|domain name not known|No information available|Status: AVAILABLE|nothing found|Not found|Domain not found|is available for registration|No matching record|does not exist|Status: inactive"
WHOIS_PATTERNS["com"]="No match for|NOT FOUND|No Data Found"
WHOIS_PATTERNS["net"]="No match for|NOT FOUND|No Data Found"
WHOIS_PATTERNS["org"]="NOT FOUND|No Data Found"
WHOIS_PATTERNS["io"]="is available for purchase|NOT FOUND"
WHOIS_PATTERNS["co"]="Not Found|Status: free"
WHOIS_PATTERNS["me"]="NOT FOUND|No Data Found"
WHOIS_PATTERNS["info"]="NOT FOUND|Status: AVAILABLE"
WHOIS_PATTERNS["biz"]="Not found|No Data Found"
WHOIS_PATTERNS["us"]="Not found|No Data Found"
WHOIS_PATTERNS["uk"]="No match|not found"
WHOIS_PATTERNS["de"]="Status: free|not found"
WHOIS_PATTERNS["fr"]="No entries found|domain does not exist"
WHOIS_PATTERNS["eu"]="Status: AVAILABLE|NOT FOUND"
WHOIS_PATTERNS["nl"]="is free|not found"
WHOIS_PATTERNS["ca"]="Not found|Status: AVAILABLE"
WHOIS_PATTERNS["au"]="No Data Found|NOT FOUND"
WHOIS_PATTERNS["jp"]="No match|not found"
WHOIS_PATTERNS["cn"]="No matching query|not found"
WHOIS_PATTERNS["in"]="NOT FOUND|No Data Found"
WHOIS_PATTERNS["ru"]="not found|No entries found"
WHOIS_PATTERNS["br"]="No match|not found"

# Color codes for output
declare -r COLOR_GREEN='\033[0;32m'
declare -r COLOR_RED='\033[0;31m'
declare -r COLOR_YELLOW='\033[0;33m'
declare -r COLOR_BLUE='\033[0;34m'
declare -r COLOR_RESET='\033[0m'

# Cleanup function
cleanup() {
    local exit_code=$?

    # Kill all worker processes
    for worker in "${WORKERS[@]:-}"; do
        kill "$worker" 2>/dev/null || true
    done

    # Remove temporary directory
    [[ -n "$TEMP_DIR" && -d "$TEMP_DIR" ]] && rm -rf "$TEMP_DIR"

    # Show summary if not quiet
    if [[ "$QUIET" == "false" && $COMPLETED_CHECKS -gt 0 ]]; then
        show_summary
    fi

    exit $exit_code
}

# Error handler
error() {
    echo -e "${COLOR_RED}Error: $1${COLOR_RESET}" >&2
    exit 1
}

# Print colored message
print_color() {
    local color=$1
    local message=$2
    if [[ "$QUIET" == "false" ]]; then
        echo -e "${color}${message}${COLOR_RESET}"
    fi
}

# Verbose logging
log_verbose() {
    if [[ "$VERBOSE" == "true" && "$QUIET" == "false" ]]; then
        echo -e "${COLOR_BLUE}[DEBUG] $1${COLOR_RESET}" >&2
    fi
}

# Check dependencies
check_dependencies() {
    local deps=("jq" "whois" "bc")
    [[ "$DNS_CHECK" == "true" ]] && deps+=("dig")

    for cmd in "${deps[@]}"; do
        if ! command -v "$cmd" &> /dev/null; then
            error "$cmd is required but not installed. Please install it first."
        fi
    done

    # Check bash version
    if [[ "${BASH_VERSION%%.*}" -lt 4 ]]; then
        error "Bash 4.0+ is required. Current version: $BASH_VERSION"
    fi
}

# Print help
print_help() {
    cat << EOF
$SCRIPT_NAME v$VERSION - Enhanced Domain Availability Checker

Usage: $SCRIPT_NAME data.json -d ext1[,ext2,...] [options]

Required Arguments:
  data.json            JSON file containing array of domain names
  -d, --domains        Comma-separated list of domain extensions

Options:
  -p, --parallel NUM   Number of parallel workers (default: $PARALLEL_WORKERS)
  -r, --rate-limit SEC Delay between queries in seconds (default: $RATE_LIMIT)
  -o, --output FORMAT  Output format: txt, csv, json, tsv (default: $OUTPUT_FORMAT)
  -f, --filter MODE    Filter output: all, available, taken (default: $FILTER_MODE)
  -v, --verbose        Enable verbose output
  -q, --quiet          Suppress all output except results
  --dns-check          Pre-check DNS before WHOIS (faster for registered domains)
  --retry NUM          Number of retries for failed queries (default: $RETRY_COUNT)
  --timeout SEC        Timeout for WHOIS queries in seconds (default: $TIMEOUT)
  -h, --help           Show this help message

Examples:
  # Basic usage
  $SCRIPT_NAME domains.json -d com,net,org

  # Fast mode with DNS pre-check and 10 parallel workers
  $SCRIPT_NAME domains.json -d com,net --dns-check -p 10

  # Save available domains to CSV
  $SCRIPT_NAME domains.json -d io,co -o csv -f available > available.csv

  # Verbose mode with custom rate limit
  $SCRIPT_NAME domains.json -d com -v -r 1.0

EOF
    exit 0
}

# Parse command line arguments
parse_args() {
    while [[ $# -gt 0 ]]; do
        case $1 in
            -h|--help)
                print_help
                ;;
            -d|--domains)
                shift
                IFS=',' read -r -a EXTENSIONS <<< "$1"
                ;;
            -p|--parallel)
                shift
                PARALLEL_WORKERS=$1
                if ! [[ "$PARALLEL_WORKERS" =~ ^[0-9]+$ ]] || [[ "$PARALLEL_WORKERS" -lt 1 ]]; then
                    error "Invalid parallel workers count: $PARALLEL_WORKERS"
                fi
                ;;
            -r|--rate-limit)
                shift
                RATE_LIMIT=$1
                if ! [[ "$RATE_LIMIT" =~ ^[0-9]*\.?[0-9]+$ ]]; then
                    error "Invalid rate limit: $RATE_LIMIT"
                fi
                ;;
            -o|--output)
                shift
                OUTPUT_FORMAT=$1
                if ! [[ "$OUTPUT_FORMAT" =~ ^(txt|csv|json|tsv)$ ]]; then
                    error "Invalid output format: $OUTPUT_FORMAT"
                fi
                ;;
            -f|--filter)
                shift
                FILTER_MODE=$1
                if ! [[ "$FILTER_MODE" =~ ^(all|available|taken)$ ]]; then
                    error "Invalid filter mode: $FILTER_MODE"
                fi
                ;;
            -v|--verbose)
                VERBOSE=true
                ;;
            -q|--quiet)
                QUIET=true
                ;;
            --dns-check)
                DNS_CHECK=true
                ;;
            --retry)
                shift
                RETRY_COUNT=$1
                if ! [[ "$RETRY_COUNT" =~ ^[0-9]+$ ]]; then
                    error "Invalid retry count: $RETRY_COUNT"
                fi
                ;;
            --timeout)
                shift
                TIMEOUT=$1
                if ! [[ "$TIMEOUT" =~ ^[0-9]+$ ]]; then
                    error "Invalid timeout: $TIMEOUT"
                fi
                ;;
            *.json)
                DATA_FILE="$1"
                ;;
            *)
                error "Unknown parameter: $1"
                ;;
        esac
        shift
    done

    # Validate required arguments
    [[ -z "$DATA_FILE" ]] && error "No JSON data file specified"
    [[ ! -f "$DATA_FILE" ]] && error "Data file '$DATA_FILE' not found"
    [[ ${#EXTENSIONS[@]} -eq 0 ]] && error "No domain extensions specified with -d"

    # Set log file based on output format
    case "$OUTPUT_FORMAT" in
        txt)  LOGFILE="${DATA_FILE%.json}_log.txt" ;;
        csv)  LOGFILE="${DATA_FILE%.json}_log.csv" ;;
        json) LOGFILE="${DATA_FILE%.json}_log.json" ;;
        tsv)  LOGFILE="${DATA_FILE%.json}_log.tsv" ;;
    esac
}

# Initialize temporary directory
init_temp_dir() {
    TEMP_DIR=$(mktemp -d "${TMPDIR:-/tmp}/${SCRIPT_NAME}.XXXXXX")
    log_verbose "Created temporary directory: $TEMP_DIR"
}

# Get WHOIS pattern for TLD
get_whois_pattern() {
    local tld=$1
    echo "${WHOIS_PATTERNS[$tld]:-${WHOIS_PATTERNS[default]}}"
}

# Check DNS resolution
check_dns() {
    local domain=$1
    local timeout_cmd=""

    # Use timeout command if available
    if command -v timeout &> /dev/null; then
        timeout_cmd="timeout $TIMEOUT"
    fi

    if $timeout_cmd dig +short "$domain" @8.8.8.8 2>/dev/null | grep -q '^[0-9]'; then
        return 0  # Domain resolves (likely registered)
    fi
    return 1  # Domain doesn't resolve (might be available)
}

# Perform WHOIS query with retry logic
whois_query() {
    local domain=$1
    local attempt=1
    local output=""
    local timeout_cmd=""

    # Use timeout command if available
    if command -v timeout &> /dev/null; then
        timeout_cmd="timeout $TIMEOUT"
    fi

    while [[ $attempt -le $RETRY_COUNT ]]; do
        log_verbose "WHOIS query for $domain (attempt $attempt/$RETRY_COUNT)"

        output=$($timeout_cmd whois "$domain" 2>&1) && break

        log_verbose "WHOIS query failed for $domain, retrying..."
        ((attempt++))
        sleep 1
    done

    echo "$output"
}

# Check domain availability
check_domain() {
    local domain=$1
    local ext=$2
    local full_domain="${domain}.${ext}"
    local availability="Error"
    local whois_output=""

    # DNS pre-check if enabled
    if [[ "$DNS_CHECK" == "true" ]]; then
        if check_dns "$full_domain"; then
            log_verbose "DNS resolved for $full_domain - marking as taken"
            availability="No"
            echo -e "$domain\t$ext\t$availability" >> "$TEMP_DIR/results"
            return
        fi
    fi

    # Perform WHOIS query
    whois_output=$(whois_query "$full_domain")

    if [[ -z "$whois_output" ]]; then
        log_verbose "Empty WHOIS response for $full_domain"
        availability="Error"
    else
        # Get pattern for this TLD
        local pattern=$(get_whois_pattern "$ext")

        if echo "$whois_output" | grep -qiE "$pattern"; then
            availability="Yes"
            log_verbose "Domain $full_domain is available"
        else
            availability="No"
            log_verbose "Domain $full_domain is taken"
        fi
    fi

    echo -e "$domain\t$ext\t$availability" >> "$TEMP_DIR/results"
}

# Worker process
worker_process() {
    local worker_id=$1
    local queue_file="$TEMP_DIR/queue"

    log_verbose "Worker $worker_id started"

    while true; do
        # Get next job from queue
        local job=""
        {
            flock -x 200
            job=$(head -n 1 "$queue_file" 2>/dev/null)
            if [[ -n "$job" ]]; then
                tail -n +2 "$queue_file" > "$queue_file.tmp" && mv "$queue_file.tmp" "$queue_file"
            fi
        } 200>"$queue_file.lock"

        [[ -z "$job" ]] && break

        # Parse job
        IFS=$'\t' read -r domain ext <<< "$job"

        # Rate limiting
        sleep "$RATE_LIMIT"

        # Check domain
        check_domain "$domain" "$ext"

        # Update progress
        {
            flock -x 201
            ((COMPLETED_CHECKS++))
        } 201>"$TEMP_DIR/progress.lock"
    done

    log_verbose "Worker $worker_id finished"
}

# Show progress
show_progress() {
    local current_time elapsed_time rate eta

    while [[ $COMPLETED_CHECKS -lt $TOTAL_CHECKS ]]; do
        current_time=$(date +%s)
        elapsed_time=$((current_time - START_TIME))

        if [[ $elapsed_time -gt 0 && $COMPLETED_CHECKS -gt 0 ]]; then
            rate=$(echo "scale=2; $COMPLETED_CHECKS / $elapsed_time" | bc)
            eta=$(echo "scale=0; ($TOTAL_CHECKS - $COMPLETED_CHECKS) / $rate" | bc 2>/dev/null || echo "0")
        else
            rate="0"
            eta="calculating"
        fi

        printf "\r${COLOR_YELLOW}Progress: %d/%d (%.1f%%) | Rate: %.2f/s | ETA: %s${COLOR_RESET}" \
            "$COMPLETED_CHECKS" "$TOTAL_CHECKS" \
            "$(echo "scale=1; $COMPLETED_CHECKS * 100 / $TOTAL_CHECKS" | bc)" \
            "$rate" \
            "$(date -d "@$eta" +%M:%S 2>/dev/null || echo "$eta")"

        sleep 1
    done

    printf "\r%-80s\r" ""  # Clear progress line
}

# Load existing results
load_existing_results() {
    declare -gA checked
    checked=()

    if [[ -f "$LOGFILE" && "$OUTPUT_FORMAT" == "txt" ]]; then
        # Skip header line and load into temp file for compatibility
        local temp_checked=$(mktemp)
        tail -n +2 "$LOGFILE" 2>/dev/null | while IFS=$'\t' read -r domain ext avail; do
            [[ -n "$domain" && -n "$ext" ]] && echo "$domain.$ext" >> "$temp_checked"
        done
        # Read back into associative array
        while read -r combo; do
            [[ -n "$combo" ]] && checked["$combo"]=1
        done < "$temp_checked"
        rm -f "$temp_checked"
    fi
}

# Build job queue
build_queue() {
    local domains=()
    readarray -t domains < <(jq -r '.[]' "$DATA_FILE")

    TOTAL_CHECKS=0
    > "$TEMP_DIR/queue"

    for domain in "${domains[@]}"; do
        for ext in "${EXTENSIONS[@]}"; do
            local combo="$domain.$ext"
            if [[ -z "${checked[$combo]:-}" ]]; then
                echo -e "$domain\t$ext" >> "$TEMP_DIR/queue"
                ((TOTAL_CHECKS++))
            fi
        done
    done

    log_verbose "Total checks to perform: $TOTAL_CHECKS"
}

# Process results
process_results() {
    local domain ext availability

    # Read results and update counts
    while IFS=$'\t' read -r domain ext availability; do
        case "$availability" in
            "Yes") ((AVAILABLE_COUNT++)) ;;
            "No")  ((TAKEN_COUNT++)) ;;
            *)     ((ERROR_COUNT++)) ;;
        esac

        # Apply filter
        case "$FILTER_MODE" in
            "available")
                [[ "$availability" != "Yes" ]] && continue
                ;;
            "taken")
                [[ "$availability" != "No" ]] && continue
                ;;
        esac

        # Format output based on type
        case "$OUTPUT_FORMAT" in
            txt)
                printf "%-30s %-10s %-10s\n" "$domain" "$ext" "$availability"
                ;;
            csv)
                echo "$domain,$ext,$availability"
                ;;
            tsv)
                echo -e "$domain\t$ext\t$availability"
                ;;
            json)
                # Collect for JSON array
                echo "{\"domain\":\"$domain\",\"extension\":\"$ext\",\"available\":\"$availability\"}"
                ;;
        esac
    done < "$TEMP_DIR/results"
}

# Generate output
generate_output() {
    case "$OUTPUT_FORMAT" in
        txt)
            # Print header if new file
            if [[ ! -f "$LOGFILE" || ! -s "$LOGFILE" ]]; then
                printf "%-30s %-10s %-10s\n" "Domain" "Extension" "Available" > "$LOGFILE"
            fi
            process_results >> "$LOGFILE"
            ;;
        csv)
            # Print header if needed
            if [[ ! -f "$LOGFILE" || ! -s "$LOGFILE" ]]; then
                echo "Domain,Extension,Available" > "$LOGFILE"
            fi
            process_results >> "$LOGFILE"
            ;;
        tsv)
            # Print header if needed
            if [[ ! -f "$LOGFILE" || ! -s "$LOGFILE" ]]; then
                echo -e "Domain\tExtension\tAvailable" > "$LOGFILE"
            fi
            process_results >> "$LOGFILE"
            ;;
        json)
            # Generate JSON array
            {
                echo "["
                process_results | sed '$ ! s/$/,/'
                echo "]"
            } | jq '.' > "$LOGFILE"
            ;;
    esac
}

# Show summary
show_summary() {
    local elapsed_time=$(($(date +%s) - START_TIME))
    local minutes=$((elapsed_time / 60))
    local seconds=$((elapsed_time % 60))

    echo
    print_color "$COLOR_BLUE" "=== Domain Check Summary ==="
    print_color "$COLOR_GREEN" "Available: $AVAILABLE_COUNT"
    print_color "$COLOR_RED" "Taken: $TAKEN_COUNT"
    [[ $ERROR_COUNT -gt 0 ]] && print_color "$COLOR_YELLOW" "Errors: $ERROR_COUNT"
    print_color "$COLOR_BLUE" "Total: $TOTAL_CHECKS"
    print_color "$COLOR_BLUE" "Time: ${minutes}m ${seconds}s"
    echo
    print_color "$COLOR_GREEN" "Results saved to: $LOGFILE"
}

# Main function
main() {
    # Set up signal handlers
    trap cleanup EXIT INT TERM

    # Parse arguments
    parse_args "$@"

    # Check dependencies
    check_dependencies

    # Initialize
    init_temp_dir
    load_existing_results
    build_queue

    # Skip if no work to do
    if [[ $TOTAL_CHECKS -eq 0 ]]; then
        print_color "$COLOR_YELLOW" "No new domains to check. All combinations already processed."
        [[ -f "$LOGFILE" ]] && print_color "$COLOR_GREEN" "Results available in: $LOGFILE"
        exit 0
    fi

    # Start timer
    START_TIME=$(date +%s)

    # Create results file
    > "$TEMP_DIR/results"

    # Start workers
    print_color "$COLOR_BLUE" "Starting $PARALLEL_WORKERS parallel workers..."
    for ((i=1; i<=PARALLEL_WORKERS; i++)); do
        worker_process "$i" &
        WORKERS+=($!)
    done

    # Show progress if not quiet
    if [[ "$QUIET" == "false" ]]; then
        show_progress &
        local progress_pid=$!
    fi

    # Wait for workers to complete
    for worker in "${WORKERS[@]}"; do
        wait "$worker"
    done

    # Kill progress display
    [[ -n "${progress_pid:-}" ]] && kill "$progress_pid" 2>/dev/null || true

    # Generate output
    generate_output

    # Summary is shown by cleanup trap
}

# Run main function
main "$@"
