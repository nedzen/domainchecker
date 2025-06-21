#!/bin/bash
# compare_performance.sh - Compare performance between original and improved domain checker
#
# This script runs both versions of the domain checker and compares:
# - Execution time
# - Success rate
# - Features available
#
# Usage: ./compare_performance.sh

set -euo pipefail

# Colors for output
readonly GREEN='\033[0;32m'
readonly BLUE='\033[0;34m'
readonly YELLOW='\033[0;33m'
readonly RED='\033[0;31m'
readonly CYAN='\033[0;36m'
readonly RESET='\033[0m'

# Script settings
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ORIGINAL_SCRIPT="$SCRIPT_DIR/domain.sh"
IMPROVED_SCRIPT="$SCRIPT_DIR/domain_improved.sh"
TEST_DATA_FILE="$SCRIPT_DIR/test_domains.json"
TEST_EXTENSIONS="com,net"
RESULTS_DIR="$SCRIPT_DIR/performance_results"

# Function to print colored messages
print_message() {
    local color=$1
    local message=$2
    echo -e "${color}${message}${RESET}"
}

# Function to create test data
create_test_data() {
    print_message "$BLUE" "Creating test data file..."

    # Create a smaller test dataset (10 domains)
    cat > "$TEST_DATA_FILE" << 'EOF'
[
  "testdomain1",
  "google",
  "uniquetest123",
  "facebook",
  "myspecialdomain",
  "amazon",
  "veryrandomname",
  "microsoft",
  "unusualtest999",
  "github"
]
EOF

    print_message "$GREEN" "✓ Created test data with 10 domains"
}

# Function to clean up previous results
cleanup_results() {
    print_message "$YELLOW" "Cleaning up previous results..."
    rm -f "$SCRIPT_DIR"/*_log.txt "$SCRIPT_DIR"/*_log.csv "$SCRIPT_DIR"/*_log.json
    rm -rf "$RESULTS_DIR"
    mkdir -p "$RESULTS_DIR"
}

# Function to measure execution time
measure_time() {
    local start_time=$1
    local end_time=$2
    local elapsed=$((end_time - start_time))
    echo "$elapsed"
}

# Function to run original script
test_original() {
    print_message "$CYAN" "\n=== Testing Original Script ==="

    local start_time=$(date +%s)

    # Run original script
    if "$ORIGINAL_SCRIPT" "$TEST_DATA_FILE" -d "$TEST_EXTENSIONS" > "$RESULTS_DIR/original_output.txt" 2>&1; then
        local end_time=$(date +%s)
        local elapsed=$(measure_time "$start_time" "$end_time")

        print_message "$GREEN" "✓ Original script completed in ${elapsed}s"

        # Count results
        local total_checks=$(grep -c "^[a-zA-Z]" "${TEST_DATA_FILE%.json}_log.txt" | tail -n +2)
        local available=$(grep -c "Yes" "${TEST_DATA_FILE%.json}_log.txt" || true)
        local taken=$(grep -c "No" "${TEST_DATA_FILE%.json}_log.txt" || true)

        # Save results
        cat > "$RESULTS_DIR/original_stats.txt" << EOF
Execution Time: ${elapsed}s
Total Checks: ${total_checks}
Available: ${available}
Taken: ${taken}
Parallel Workers: 1 (sequential)
Rate Limiting: None
Output Formats: txt only
DNS Pre-check: No
Retry Logic: No
Progress Display: No
EOF

        # Move log file
        mv "${TEST_DATA_FILE%.json}_log.txt" "$RESULTS_DIR/original_log.txt"

        return 0
    else
        print_message "$RED" "✗ Original script failed"
        return 1
    fi
}

# Function to run improved script
test_improved() {
    print_message "$CYAN" "\n=== Testing Improved Script ==="

    # Test 1: Basic run
    print_message "$BLUE" "\n1. Basic parallel processing (5 workers):"
    local start_time=$(date +%s)

    if "$IMPROVED_SCRIPT" "$TEST_DATA_FILE" -d "$TEST_EXTENSIONS" -p 5 > "$RESULTS_DIR/improved_output_basic.txt" 2>&1; then
        local end_time=$(date +%s)
        local elapsed_basic=$(measure_time "$start_time" "$end_time")
        print_message "$GREEN" "✓ Completed in ${elapsed_basic}s"
        mv "${TEST_DATA_FILE%.json}_log.txt" "$RESULTS_DIR/improved_log_basic.txt"
    fi

    # Test 2: DNS pre-check
    print_message "$BLUE" "\n2. With DNS pre-check enabled:"
    start_time=$(date +%s)

    if "$IMPROVED_SCRIPT" "$TEST_DATA_FILE" -d "$TEST_EXTENSIONS" --dns-check -p 5 > "$RESULTS_DIR/improved_output_dns.txt" 2>&1; then
        end_time=$(date +%s)
        local elapsed_dns=$(measure_time "$start_time" "$end_time")
        print_message "$GREEN" "✓ Completed in ${elapsed_dns}s"
        mv "${TEST_DATA_FILE%.json}_log.txt" "$RESULTS_DIR/improved_log_dns.txt"
    fi

    # Test 3: Different output formats
    print_message "$BLUE" "\n3. Testing output formats:"

    # CSV
    if "$IMPROVED_SCRIPT" "$TEST_DATA_FILE" -d com -o csv -q > /dev/null 2>&1; then
        print_message "$GREEN" "  ✓ CSV format works"
        mv "${TEST_DATA_FILE%.json}_log.csv" "$RESULTS_DIR/improved_log.csv"
    fi

    # JSON
    if "$IMPROVED_SCRIPT" "$TEST_DATA_FILE" -d com -o json -q > /dev/null 2>&1; then
        print_message "$GREEN" "  ✓ JSON format works"
        mv "${TEST_DATA_FILE%.json}_log.json" "$RESULTS_DIR/improved_log.json"
    fi

    # Test 4: Filtering
    print_message "$BLUE" "\n4. Testing filtering (available only):"
    if "$IMPROVED_SCRIPT" "$TEST_DATA_FILE" -d com -f available -q > "$RESULTS_DIR/available_only.txt" 2>&1; then
        local available_count=$(wc -l < "$RESULTS_DIR/available_only.txt")
        print_message "$GREEN" "  ✓ Found $available_count available domains"
    fi

    # Save improved stats
    cat > "$RESULTS_DIR/improved_stats.txt" << EOF
Basic Run Time: ${elapsed_basic}s
DNS Pre-check Time: ${elapsed_dns}s
Parallel Workers: 5 (configurable)
Rate Limiting: Yes (configurable)
Output Formats: txt, csv, json, tsv
DNS Pre-check: Yes (optional)
Retry Logic: Yes (2 retries)
Progress Display: Yes
Filtering: Yes (all/available/taken)
Resume Support: Yes
Verbose Mode: Yes
EOF
}

# Function to compare results
compare_results() {
    print_message "$CYAN" "\n=== Performance Comparison ==="

    # Read stats
    if [[ -f "$RESULTS_DIR/original_stats.txt" && -f "$RESULTS_DIR/improved_stats.txt" ]]; then
        # Extract execution times
        local original_time=$(grep "Execution Time:" "$RESULTS_DIR/original_stats.txt" | awk '{print $3}' | sed 's/s//')
        local improved_time=$(grep "Basic Run Time:" "$RESULTS_DIR/improved_stats.txt" | awk '{print $4}' | sed 's/s//')
        local dns_time=$(grep "DNS Pre-check Time:" "$RESULTS_DIR/improved_stats.txt" | awk '{print $4}' | sed 's/s//')

        # Calculate improvements
        if [[ -n "$original_time" && -n "$improved_time" ]]; then
            local speedup=$(awk "BEGIN {printf \"%.1f\", $original_time / $improved_time}")
            local dns_speedup=$(awk "BEGIN {printf \"%.1f\", $original_time / $dns_time}")

            print_message "$GREEN" "\n📊 Performance Results:"
            echo -e "${YELLOW}Original Script:${RESET} ${original_time}s"
            echo -e "${GREEN}Improved Script:${RESET} ${improved_time}s (${speedup}x faster)"
            echo -e "${GREEN}With DNS Pre-check:${RESET} ${dns_time}s (${dns_speedup}x faster)"
        fi
    fi

    # Feature comparison
    print_message "$BLUE" "\n🚀 Feature Comparison:"

    cat << EOF

${YELLOW}Original Script:${RESET}
  ✓ Basic WHOIS checking
  ✓ Resume support
  ✓ Simple text output
  ✗ No parallel processing
  ✗ No rate limiting control
  ✗ Limited error handling
  ✗ No progress display
  ✗ Single output format

${GREEN}Improved Script:${RESET}
  ✓ Parallel processing (configurable workers)
  ✓ Smart rate limiting
  ✓ DNS pre-filtering
  ✓ Multiple output formats (TXT, CSV, JSON, TSV)
  ✓ Advanced filtering options
  ✓ Retry logic with timeout
  ✓ Real-time progress with ETA
  ✓ Verbose debugging mode
  ✓ TLD-specific WHOIS patterns
  ✓ Comprehensive error handling
  ✓ Configuration file support
  ✓ Resume support (enhanced)
EOF

    # Show sample outputs
    print_message "$BLUE" "\n📄 Output Format Examples:"

    if [[ -f "$RESULTS_DIR/improved_log.csv" ]]; then
        echo -e "\n${YELLOW}CSV Format:${RESET}"
        head -n 3 "$RESULTS_DIR/improved_log.csv"
    fi

    if [[ -f "$RESULTS_DIR/improved_log.json" ]]; then
        echo -e "\n${YELLOW}JSON Format:${RESET}"
        head -n 5 "$RESULTS_DIR/improved_log.json"
    fi
}

# Function to show recommendations
show_recommendations() {
    print_message "$CYAN" "\n=== Recommendations ==="

    cat << EOF

${GREEN}For Best Performance:${RESET}
  • Use DNS pre-check for common TLDs: --dns-check
  • Adjust workers based on your connection: -p 10
  • Use appropriate rate limiting: -r 0.5
  • Filter results as needed: -f available

${YELLOW}For Large Datasets:${RESET}
  • Start with 5-10 workers
  • Monitor for rate limiting errors
  • Use resume feature for interruptions
  • Consider splitting into batches

${BLUE}For Production Use:${RESET}
  • Configure domain_checker.conf
  • Set up proper logging
  • Monitor error rates
  • Respect registrar limits

EOF
}

# Main function
main() {
    print_message "$CYAN" "=== Domain Checker Performance Comparison ==="

    # Check if scripts exist
    if [[ ! -f "$ORIGINAL_SCRIPT" ]]; then
        print_message "$RED" "Error: Original script not found at $ORIGINAL_SCRIPT"
        exit 1
    fi

    if [[ ! -f "$IMPROVED_SCRIPT" ]]; then
        print_message "$RED" "Error: Improved script not found at $IMPROVED_SCRIPT"
        exit 1
    fi

    # Make scripts executable
    chmod +x "$ORIGINAL_SCRIPT" "$IMPROVED_SCRIPT" 2>/dev/null || true

    # Setup
    cleanup_results
    create_test_data

    # Run tests
    test_original
    test_improved

    # Compare and report
    compare_results
    show_recommendations

    # Cleanup test data
    rm -f "$TEST_DATA_FILE"

    print_message "$GREEN" "\n✓ Comparison complete! Results saved in: $RESULTS_DIR"
}

# Run main function
main "$@"
