#!/opt/homebrew/bin/bash
# domain.sh - Elegant Domain Availability Checker
#
# A simplified, robust domain availability checker with parallel processing,
# retry logic, progressive logging, and elegant table output with emoji status indicators.
#
# Usage:
#   ./domain.sh data.json -d com,net,org,io,es,co.uk,info
#
# Features:
# - Parallel domain checking with configurable workers (default: 3)
# - Automatic retry logic for failed queries
# - Progressive logging - saves results as it goes for safe interruption
# - Table output with extensions as columns and emoji status
# - Resume capability - continues from where it left off
# - Colored terminal output with progress tracking
# - Single file solution with no external config needed
#
# Requirements:
# - bash 4.0+, jq, whois, timeout/gtimeout
#
# Output:
# - Terminal: Colored table with real-time progress
# - Log file: {input_filename}.log for resume capability
#
# Status Indicators:
# - ✅ Available for registration
# - ❌ Already taken/registered
# - ❓ Error or timeout
# - ⏳ Currently checking
#
# Author: Simplified Domain Checker
# Version: 2.1

set -euo pipefail

# Configuration
readonly SCRIPT_NAME=$(basename "$0")
readonly VERSION="2.1"
readonly DEFAULT_WORKERS=3
readonly DEFAULT_RATE_LIMIT=0.5
readonly DEFAULT_TIMEOUT=10
readonly DEFAULT_RETRIES=2

# Global variables
WORKERS=3
RATE_LIMIT=0.5
TIMEOUT=10
RETRIES=2
DATA_FILE=""
EXTENSIONS=()
LOGFILE=""
TEMP_DIR=""
QUIET=false
VERBOSE=false

# Counters
declare -i TOTAL_DOMAINS=0

# Colors and emojis
readonly GREEN='\033[0;32m'
readonly RED='\033[0;31m'
readonly BLUE='\033[0;34m'
readonly YELLOW='\033[0;33m'
readonly CYAN='\033[0;36m'
readonly BOLD='\033[1m'
readonly RESET='\033[0m'

readonly EMOJI_AVAILABLE="✅"
readonly EMOJI_TAKEN="⭕"
readonly EMOJI_ERROR="❓"
readonly EMOJI_CHECKING="⏳"

# WHOIS patterns for common TLDs
get_whois_pattern() {
    local tld=$1
    case ${tld,,} in
        com|net)
            echo "No match for|NOT FOUND|No Data Found|not found in database"
            ;;
        org)
            echo "NOT FOUND|No Data Found|not found in database"
            ;;
        io)
            echo "is available for purchase|NOT FOUND|Available"
            ;;
        co)
            echo "Not Found|Status: free|Domain Status: No Object Found"
            ;;
        "co.uk"|uk)
            echo "No match|not found|This domain name has not been registered"
            ;;
        me)
            echo "NOT FOUND|No Data Found|available"
            ;;
        info)
            echo "NOT FOUND|Status: AVAILABLE|Not found in database"
            ;;
        es)
            echo "libre|free|available|No entries found"
            ;;
        *)
            echo "No match|NOT FOUND|Status: free|No Data Found|No entries found|Not Registered|is free|domain name not known|Status: AVAILABLE|Not found|Domain not found|is available for registration|does not exist"
            ;;
    esac
}

# Print colored message
print_color() {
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
    echo -e "${RED}❌ Error: $1${RESET}" >&2
    exit 1
}

# Show help
show_help() {
    cat << EOF
${BOLD}${CYAN}$SCRIPT_NAME v$VERSION - Elegant Domain Availability Checker${RESET}

${BOLD}Usage:${RESET}
  $SCRIPT_NAME data.json -d ext1[,ext2,...]

${BOLD}Arguments:${RESET}
  data.json              JSON file containing array of domain names
  -d, --domains          Comma-separated list of extensions (required)

${BOLD}Options:${RESET}
  -w, --workers NUM      Number of parallel workers (default: $DEFAULT_WORKERS)
  -r, --rate-limit SEC   Delay between queries (default: $DEFAULT_RATE_LIMIT)
  -t, --timeout SEC      WHOIS timeout (default: $DEFAULT_TIMEOUT)
  --retries NUM          Retry attempts (default: $DEFAULT_RETRIES)
  -v, --verbose          Enable verbose output
  -q, --quiet            Suppress progress output
  -h, --help             Show this help

${BOLD}Examples:${RESET}
  $SCRIPT_NAME domains.json -d com,net,org
  $SCRIPT_NAME domains.json -d com,net,io,co.uk -w 5
  $SCRIPT_NAME domains.json -d com,es,info --verbose

${BOLD}Output:${RESET}
  Terminal: Colored table with real-time progress
  Log: {input_filename}.log for resume capability

${BOLD}Status Indicators:${RESET}
  $EMOJI_AVAILABLE Available    $EMOJI_TAKEN Taken    $EMOJI_ERROR Error/Timeout

EOF
    exit 0
}

# Parse command line arguments
parse_args() {
    while [[ $# -gt 0 ]]; do
        case $1 in
            -h|--help)
                show_help
                ;;
            -d|--domains)
                shift
                IFS=',' read -r -a EXTENSIONS <<< "$1"
                ;;
            -w|--workers)
                shift
                WORKERS=$1
                [[ ! "$WORKERS" =~ ^[0-9]+$ ]] && error_exit "Invalid worker count: $WORKERS"
                [[ $WORKERS -lt 1 || $WORKERS -gt 20 ]] && error_exit "Workers must be between 1-20"
                ;;
            -r|--rate-limit)
                shift
                RATE_LIMIT=$1
                [[ ! "$RATE_LIMIT" =~ ^[0-9]*\.?[0-9]+$ ]] && error_exit "Invalid rate limit: $RATE_LIMIT"
                ;;
            -t|--timeout)
                shift
                TIMEOUT=$1
                [[ ! "$TIMEOUT" =~ ^[0-9]+$ ]] && error_exit "Invalid timeout: $TIMEOUT"
                ;;
            --retries)
                shift
                RETRIES=$1
                [[ ! "$RETRIES" =~ ^[0-9]+$ ]] && error_exit "Invalid retry count: $RETRIES"
                ;;
            -v|--verbose)
                VERBOSE=true
                ;;
            -q|--quiet)
                QUIET=true
                ;;
            *.json)
                DATA_FILE="$1"
                ;;
            *)
                error_exit "Unknown parameter: $1"
                ;;
        esac
        shift
    done

    # Validate required arguments
    [[ -z "$DATA_FILE" ]] && error_exit "No JSON data file specified"
    [[ ! -f "$DATA_FILE" ]] && error_exit "Data file '$DATA_FILE' not found"
    [[ ${#EXTENSIONS[@]} -eq 0 ]] && error_exit "No domain extensions specified with -d"

    LOGFILE="${DATA_FILE%.json}.log"
}

# Check dependencies
check_dependencies() {
    local deps=("jq" "whois")

    for cmd in "${deps[@]}"; do
        if ! command -v "$cmd" &> /dev/null; then
            error_exit "$cmd is required but not installed"
        fi
    done

    # Check for timeout command (GNU coreutils or built-in)
    if ! command -v timeout &> /dev/null && ! command -v gtimeout &> /dev/null; then
        error_exit "timeout command is required. Install with: brew install coreutils"
    fi

    # Check bash version
    if [[ "${BASH_VERSION%%.*}" -lt 4 ]]; then
        error_exit "Bash 4.0+ required. Current: $BASH_VERSION"
    fi
}

# Get timeout command
get_timeout_cmd() {
    if command -v timeout &> /dev/null; then
        echo "timeout"
    elif command -v gtimeout &> /dev/null; then
        echo "gtimeout"
    else
        echo ""
    fi
}

# Check single domain availability
check_domain_availability() {
    local domain=$1
    local ext=$2
    local full_domain="${domain}.${ext}"
    local attempt=1
    local timeout_cmd=$(get_timeout_cmd)

    log_verbose "Checking $full_domain"

    while [[ $attempt -le $RETRIES ]]; do
        local whois_output
        local pattern=$(get_whois_pattern "$ext")

        # Perform WHOIS query with timeout
        if [[ -n "$timeout_cmd" ]]; then
            whois_output=$($timeout_cmd "$TIMEOUT" whois "$full_domain" 2>&1) || true
        else
            whois_output=$(whois "$full_domain" 2>&1) || true
        fi

        if [[ -n "$whois_output" ]]; then
            if echo "$whois_output" | grep -qiE "$pattern"; then
                echo "available"
                return 0
            else
                echo "taken"
                return 0
            fi
        fi

        log_verbose "WHOIS failed for $full_domain (attempt $attempt/$RETRIES)"
        ((attempt++))
        [[ $attempt -le $RETRIES ]] && sleep 1
    done

    echo "error"
    return 1
}

# Worker process for parallel checking
worker_process() {
    local worker_id=$1
    log_verbose "Worker $worker_id started"

    while true; do
        local job=""
        local lock_file="$TEMP_DIR/queue.lock"

        # Simple file-based queue with basic locking
        local timeout=0
        while [[ $timeout -lt 10 ]]; do
            if (set -C; echo $$ > "$lock_file") 2>/dev/null; then
                job=$(head -n 1 "$TEMP_DIR/queue" 2>/dev/null || true)
                if [[ -n "$job" ]]; then
                    tail -n +2 "$TEMP_DIR/queue" > "$TEMP_DIR/queue.tmp" 2>/dev/null || true
                    mv "$TEMP_DIR/queue.tmp" "$TEMP_DIR/queue" 2>/dev/null || true
                fi
                rm -f "$lock_file"
                break
            else
                sleep 0.1
                ((timeout++))
            fi
        done

        [[ -z "$job" ]] && break

        # Parse job: domain,extension
        IFS=',' read -r domain ext <<< "$job"

        # Rate limiting
        sleep "$RATE_LIMIT"

        # Check domain
        local status=$(check_domain_availability "$domain" "$ext")

        # Save result immediately to progress file for progressive logging
        echo "$domain,$ext,$status" >> "$LOGFILE.progress"

        # Update progress counter
        local completed_file="$TEMP_DIR/completed"
        local completed=$(cat "$completed_file" 2>/dev/null || echo 0)
        echo $((completed + 1)) > "$completed_file"

        log_verbose "Completed: $domain.$ext = $status"
    done

    log_verbose "Worker $worker_id finished"
}

# Load existing results from progress log file
load_existing_results() {
    declare -gA existing_results
    existing_results=()

    # Check for progress log file first (progressive logging)
    if [[ -f "$LOGFILE.progress" ]]; then
        log_verbose "Loading existing results from $LOGFILE.progress"

        while IFS=',' read -r domain ext status; do
            [[ -n "$domain" && -n "$ext" && -n "$status" ]] && existing_results["$domain.$ext"]=1
        done < "$LOGFILE.progress"

        local count=${#existing_results[@]}
        [[ $count -gt 0 ]] && print_color "$YELLOW" "📋 Loaded $count existing results from progress log"

    # Fallback to parsing final log file format
    elif [[ -f "$LOGFILE" ]]; then
        log_verbose "Loading existing results from $LOGFILE"

        # Parse existing log file (look for emoji indicators)
        while IFS= read -r line; do
            # Skip headers and separators
            [[ "$line" =~ ^Domain.*\| ]] && continue
            [[ "$line" =~ ^-+\|.*$ ]] && continue
            [[ "$line" =~ ^[[:space:]]*$ ]] && continue
            [[ "$line" =~ ^📊 ]] && continue

            # Parse data lines with domain and status emojis
            if [[ "$line" =~ \| ]]; then
                local domain=$(echo "$line" | awk -F'|' '{gsub(/^[ \t]+|[ \t]+$/, "", $1); print $1}')
                [[ -n "$domain" && "$domain" != "Domain" ]] || continue

                # Check each extension column for emoji status
                for ((i=0; i<${#EXTENSIONS[@]}; i++)); do
                    local ext="${EXTENSIONS[$i]}"
                    local col_num=$((i + 2))  # Start from column 2 (after domain name)
                    local status=$(echo "$line" | awk -F'|' -v col="$col_num" '{gsub(/^[ \t]+|[ \t]+$/, "", $col); print $col}')

                    if [[ "$status" =~ ($EMOJI_AVAILABLE|$EMOJI_TAKEN|$EMOJI_ERROR) ]]; then
                        existing_results["$domain.$ext"]=1
                    fi
                done
            fi
        done < "$LOGFILE"

        local count=${#existing_results[@]}
        [[ $count -gt 0 ]] && print_color "$YELLOW" "📋 Loaded $count existing results from final log"
    fi
}

# Build work queue excluding already checked combinations
build_work_queue() {
    local domains=()
    readarray -t domains < <(jq -r '.[]' "$DATA_FILE")

    TOTAL_DOMAINS=${#domains[@]}

    > "$TEMP_DIR/queue"
    echo "0" > "$TEMP_DIR/completed"

    local total_jobs=0
    for domain in "${domains[@]}"; do
        for ext in "${EXTENSIONS[@]}"; do
            if [[ -z "${existing_results[$domain.$ext]:-}" ]]; then
                echo "$domain,$ext" >> "$TEMP_DIR/queue"
                ((total_jobs++))
            fi
        done
    done

    log_verbose "Built queue with $total_jobs jobs"
    echo $total_jobs
}

# Display progress
show_progress() {
    local initial_jobs=$(wc -l < "$TEMP_DIR/queue" 2>/dev/null || echo 0)

    while true; do
        local completed=$(cat "$TEMP_DIR/completed" 2>/dev/null || echo 0)
        local current_jobs=$(wc -l < "$TEMP_DIR/queue" 2>/dev/null || echo 0)

        [[ $current_jobs -le 0 ]] && break

        local percentage=0
        if [[ $initial_jobs -gt 0 ]]; then
            percentage=$(( (initial_jobs - current_jobs) * 100 / initial_jobs ))
        fi

        printf "\r${CYAN}⏳ Progress: %d/%d (%d%%) - %d remaining${RESET}" \
               "$((initial_jobs - current_jobs))" "$initial_jobs" "$percentage" "$current_jobs"

        sleep 2
    done
    printf "\r%-80s\r" ""  # Clear progress line
}

# Calculate column widths for proper table alignment
calculate_column_widths() {
    local domains=()
    readarray -t domains < <(jq -r '.[]' "$DATA_FILE")

    # Calculate maximum domain name width
    local max_domain_width=6  # minimum width for "Domain"
    for domain in "${domains[@]}"; do
        if [[ ${#domain} -gt $max_domain_width ]]; then
            max_domain_width=${#domain}
        fi
    done

    # Calculate extension column width
    local ext_col_width=8  # enough for " .co.uk "
    for ext in "${EXTENSIONS[@]}"; do
        local needed_width=$((${#ext} + 4))  # " ." + ext + " "
        if [[ $needed_width -gt $ext_col_width ]]; then
            ext_col_width=$needed_width
        fi
    done

    echo "$max_domain_width $ext_col_width"
}

# Generate table output with proper column alignment
generate_table_output() {
    local domains=()
    readarray -t domains < <(jq -r '.[]' "$DATA_FILE")

    # Collect all results from progress log
    declare -A results
    results=()

    # Load from progress log first (most complete)
    if [[ -f "$LOGFILE.progress" ]]; then
        while IFS=',' read -r domain ext status; do
            [[ -n "$domain" && -n "$ext" && -n "$status" ]] && results["$domain.$ext"]="$status"
        done < "$LOGFILE.progress"
    fi

    # Calculate column widths
    local widths=($(calculate_column_widths))
    local max_domain_width=${widths[0]}
    local ext_col_width=${widths[1]}

    # Generate table header with proper spacing
    local header=$(printf "%-${max_domain_width}s" "Domain")
    local separator=$(printf "%-${max_domain_width}s" "-------" | tr ' ' '-')

    for ext in "${EXTENSIONS[@]}"; do
        local col_header=$(printf " .%s " "$ext")
        header+="|$(printf "%*s" "$ext_col_width" "$col_header")"
        separator+="|$(printf "%-${ext_col_width}s" "-------" | tr ' ' '-')"
    done

    # Output to both terminal and log file
    {
        echo
        echo "📊 Domain Availability Results"
        echo
        echo "$header"
        echo "$separator"

        for domain in "${domains[@]}"; do
            local row=$(printf "%-${max_domain_width}s" "$domain")

            for ext in "${EXTENSIONS[@]}"; do
                local key="$domain.$ext"
                local status="${results[$key]:-}"
                local cell_content=""

                case "$status" in
                    "available")
                        cell_content="$EMOJI_AVAILABLE"
                        ;;
                    "taken")
                        cell_content="$EMOJI_TAKEN"
                        ;;
                    "error")
                        cell_content="$EMOJI_ERROR"
                        ;;
                    *)
                        cell_content="$EMOJI_CHECKING"
                        ;;
                esac

                row+="|$(printf "%*s" "$ext_col_width" "$cell_content")"
            done

            echo "$row"
        done

        echo
    } > "$LOGFILE"

    # Display results to terminal
    cat "$LOGFILE"

    # Show summary
    local available_count=$(grep -o "$EMOJI_AVAILABLE" "$LOGFILE" 2>/dev/null | wc -l | tr -d ' \n' || echo 0)
    local taken_count=$(grep -o "$EMOJI_TAKEN" "$LOGFILE" 2>/dev/null | wc -l | tr -d ' \n' || echo 0)
    local error_count=$(grep -o "$EMOJI_ERROR" "$LOGFILE" 2>/dev/null | wc -l | tr -d ' \n' || echo 0)

    print_color "$GREEN" "✅ Available: $available_count"
    print_color "$RED" "❌ Taken: $taken_count"
    [[ $error_count -gt 0 ]] && print_color "$YELLOW" "❓ Errors: $error_count"
    print_color "$BLUE" "📄 Results saved to: $LOGFILE"
}

# Cleanup function
cleanup() {
    local exit_code=$?

    # Kill all background jobs
    jobs -p | xargs -r kill 2>/dev/null || true

    # Handle interruption gracefully
    if [[ $exit_code -eq 130 ]]; then
        echo  # New line after ^C
        print_color "$YELLOW" "⚠️  Process interrupted by user"
    fi

    # If we have progress data, show resume information
    if [[ -f "$LOGFILE.progress" && -n "$TEMP_DIR" ]]; then
        local progress_count=$(wc -l < "$LOGFILE.progress" 2>/dev/null || echo 0)

        # Generate final table from current progress
        generate_table_output >/dev/null 2>&1 || true

        if [[ $progress_count -gt 0 ]]; then
            echo
            print_color "$CYAN" "💾 Progress saved: $progress_count domain checks completed"
            print_color "$GREEN" "🔄 Resume with: $SCRIPT_NAME $DATA_FILE -d ${EXTENSIONS[*]// /,}"
            print_color "$BLUE" "📄 Partial results available in: $LOGFILE"
        fi
    fi

    # Remove temporary directory
    [[ -n "$TEMP_DIR" && -d "$TEMP_DIR" ]] && rm -rf "$TEMP_DIR"

    exit $exit_code
}

# Main execution
main() {
    # Set up signal handlers
    trap cleanup EXIT INT TERM

    # Parse arguments and validate
    parse_args "$@"
    check_dependencies

    # Initialize
    TEMP_DIR=$(mktemp -d)
    load_existing_results

    # Build work queue
    local jobs_to_process
    jobs_to_process=$(build_work_queue)

    if [[ $jobs_to_process -eq 0 ]]; then
        print_color "$YELLOW" "✨ All domain combinations already checked!"
        generate_table_output
        exit 0
    fi

    # Show startup info
    print_color "$BOLD$BLUE" "🚀 Starting Domain Availability Check"
    print_color "$CYAN" "📁 Input: $DATA_FILE ($TOTAL_DOMAINS domains)"
    print_color "$CYAN" "🌐 Extensions: ${EXTENSIONS[*]}"
    print_color "$CYAN" "👥 Workers: $WORKERS"
    print_color "$CYAN" "⚡ Jobs to process: $jobs_to_process"
    print_color "$CYAN" "💾 Progress saved to: $LOGFILE.progress"
    echo

    # Start worker processes
    for ((i=1; i<=WORKERS; i++)); do
        worker_process "$i" &
    done

    # Show progress unless quiet
    if [[ "$QUIET" != "true" ]]; then
        show_progress &
        local progress_pid=$!
    fi

    # Wait for all workers to complete
    wait

    # Stop progress display
    if [[ -n "${progress_pid:-}" ]]; then
        kill "$progress_pid" 2>/dev/null || true
        wait "$progress_pid" 2>/dev/null || true
    fi

    # Generate final output
    generate_table_output

    # Clean up progress file and temp directory now
    [[ -f "$LOGFILE.progress" ]] && rm -f "$LOGFILE.progress"
    [[ -n "$TEMP_DIR" && -d "$TEMP_DIR" ]] && rm -rf "$TEMP_DIR"

    print_color "$BOLD$GREEN" "🎉 Domain check completed successfully!"
}

# Run main function
main "$@"
