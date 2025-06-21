#!/bin/bash
# check_domains.sh - Simple wrapper for domain availability checking
#
# This script demonstrates various usage patterns for the domain checker
# and provides an easy interface for common use cases.

set -euo pipefail

# Colors for output
readonly GREEN='\033[0;32m'
readonly BLUE='\033[0;34m'
readonly YELLOW='\033[0;33m'
readonly RED='\033[0;31m'
readonly RESET='\033[0m'

# Default settings
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DOMAIN_CHECKER="$SCRIPT_DIR/domain_improved.sh"
CONFIG_FILE="$SCRIPT_DIR/domain_checker.conf"
DEFAULT_EXTENSIONS="com,net,org,io"
DEFAULT_DATA_FILE="$SCRIPT_DIR/data.json"

# Function to print colored messages
print_message() {
    local color=$1
    local message=$2
    echo -e "${color}${message}${RESET}"
}

# Function to check if required files exist
check_requirements() {
    if [[ ! -f "$DOMAIN_CHECKER" ]]; then
        print_message "$RED" "Error: Domain checker script not found at $DOMAIN_CHECKER"
        exit 1
    fi

    if [[ ! -x "$DOMAIN_CHECKER" ]]; then
        chmod +x "$DOMAIN_CHECKER"
        print_message "$YELLOW" "Made $DOMAIN_CHECKER executable"
    fi
}

# Function to display usage
show_usage() {
    cat << EOF
${GREEN}Domain Availability Checker - Quick Start${RESET}

${BLUE}Usage:${RESET}
  $(basename "$0") [OPTION]

${BLUE}Options:${RESET}
  1) Quick check (default domains, common TLDs)
  2) Check only .com domains
  3) Check with DNS pre-filtering (faster)
  4) Export available domains to CSV
  5) Check with custom domain list
  6) High-performance mode (10 workers)
  7) Safe mode (1 worker, slow rate)
  8) Resume previous check
  9) Show only available domains
  0) Exit

${BLUE}Examples:${RESET}
  # Quick check with default settings
  $(basename "$0")

  # Check specific file with specific TLDs
  $DOMAIN_CHECKER custom_domains.json -d com,io,ai

  # Fast mode with DNS pre-check
  $DOMAIN_CHECKER data.json -d com,net --dns-check -p 10

EOF
}

# Function to run domain check with options
run_check() {
    local options="$1"
    local description="$2"

    print_message "$BLUE" "\n=== $description ==="
    print_message "$YELLOW" "Command: $DOMAIN_CHECKER $options"

    # Execute the command
    if $DOMAIN_CHECKER $options; then
        print_message "$GREEN" "\n✓ Check completed successfully!"
    else
        print_message "$RED" "\n✗ Check failed with error code $?"
    fi
}

# Main menu function
main_menu() {
    while true; do
        show_usage

        read -p "$(echo -e "${BLUE}Select an option (0-9): ${RESET}")" choice

        case $choice in
            1)
                run_check "$DEFAULT_DATA_FILE -d $DEFAULT_EXTENSIONS" \
                    "Quick check with default settings"
                ;;
            2)
                run_check "$DEFAULT_DATA_FILE -d com" \
                    "Checking only .com domains"
                ;;
            3)
                run_check "$DEFAULT_DATA_FILE -d com,net,org --dns-check -p 8" \
                    "Fast mode with DNS pre-filtering"
                ;;
            4)
                run_check "$DEFAULT_DATA_FILE -d $DEFAULT_EXTENSIONS -o csv -f available" \
                    "Exporting available domains to CSV"
                print_message "$GREEN" "Check the generated CSV file for available domains"
                ;;
            5)
                read -p "Enter path to domain list JSON file: " custom_file
                if [[ -f "$custom_file" ]]; then
                    read -p "Enter TLD extensions (comma-separated): " custom_tlds
                    run_check "$custom_file -d $custom_tlds" \
                        "Checking custom domain list"
                else
                    print_message "$RED" "File not found: $custom_file"
                fi
                ;;
            6)
                run_check "$DEFAULT_DATA_FILE -d $DEFAULT_EXTENSIONS -p 10 -r 0.3" \
                    "High-performance mode (10 parallel workers)"
                ;;
            7)
                run_check "$DEFAULT_DATA_FILE -d com,net -p 1 -r 2.0" \
                    "Safe mode (1 worker, 2s delay between queries)"
                ;;
            8)
                # Find existing log files
                log_files=($(find . -name "*_log.txt" -o -name "*_log.csv" 2>/dev/null))
                if [[ ${#log_files[@]} -eq 0 ]]; then
                    print_message "$YELLOW" "No previous check logs found"
                else
                    print_message "$BLUE" "Found log files:"
                    for i in "${!log_files[@]}"; do
                        echo "  $((i+1))) ${log_files[$i]}"
                    done
                    read -p "Select log file to resume from (number): " log_choice
                    if [[ $log_choice -ge 1 && $log_choice -le ${#log_files[@]} ]]; then
                        selected_log="${log_files[$((log_choice-1))]}"
                        # Extract base filename
                        base_name=$(basename "$selected_log" | sed 's/_log\..*//')
                        json_file="${base_name}.json"
                        if [[ -f "$json_file" ]]; then
                            print_message "$GREEN" "Resuming check for $json_file"
                            read -p "Enter TLD extensions to check: " resume_tlds
                            run_check "$json_file -d $resume_tlds" \
                                "Resuming previous check"
                        else
                            print_message "$RED" "Cannot find JSON file: $json_file"
                        fi
                    fi
                fi
                ;;
            9)
                run_check "$DEFAULT_DATA_FILE -d $DEFAULT_EXTENSIONS -f available -v" \
                    "Showing only available domains (verbose mode)"
                ;;
            0)
                print_message "$GREEN" "Goodbye!"
                exit 0
                ;;
            *)
                print_message "$RED" "Invalid option. Please select 0-9."
                ;;
        esac

        echo
        read -p "$(echo -e "${BLUE}Press Enter to continue...${RESET}")"
        clear
    done
}

# Quick mode function (when called with arguments)
quick_mode() {
    local mode="$1"

    case $mode in
        --available)
            run_check "$DEFAULT_DATA_FILE -d $DEFAULT_EXTENSIONS -f available -o csv" \
                "Quick export of available domains"
            ;;
        --fast)
            run_check "$DEFAULT_DATA_FILE -d com,net --dns-check -p 10 -r 0.2" \
                "Fast mode check"
            ;;
        --comprehensive)
            run_check "$DEFAULT_DATA_FILE -d com,net,org,io,co,me,info,biz -p 5" \
                "Comprehensive TLD check"
            ;;
        *)
            show_usage
            ;;
    esac
}

# Main execution
main() {
    check_requirements

    # If called with arguments, run in quick mode
    if [[ $# -gt 0 ]]; then
        quick_mode "$1"
    else
        # Otherwise, show interactive menu
        clear
        main_menu
    fi
}

# Run main function
main "$@"
