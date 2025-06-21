#!/bin/bash
# domain.sh - Resilient Domain Availability Checker
#
# This script checks domain name availability for a given list of domain names and one or more domain extensions.
# It reads domain names from a JSON file (array of strings).
# It accepts domain extensions as a comma-separated list passed as a parameter.
#
# Usage:
#   ./domain.sh data.json -d com,net,io
#
# Features:
# - Reads domain names from the specified JSON file.
# - Checks availability for each domain + extension combo using WHOIS.
# - Detects availability by searching WHOIS output for keywords indicating unregistered domains.
# - Saves results incrementally to a log file named by appending '_log.txt' to the input JSON filename.
# - Supports resuming after interruption by reading the log file and skipping already checked combos.
# - Prints a message when all checks are complete with the path to the log file.
#
# Requirements:
# - bash shell
# - 'jq' installed for JSON parsing.
# - 'whois' command-line tool installed.
#
# Notes:
# - WHOIS output varies by registrar and TLD; the script looks for common availability phrases.
# - The script avoids re-checking domains already logged in the corresponding log file.
# - Interrupt and resume safely without losing progress.
#
# Limitations:
# - WHOIS rate limits or network issues might affect accuracy or performance.
# - Domain availability indicators may vary; adjust grep patterns as needed.
#
# Date: 2025-06-20

print_help() {
  echo "Usage: $0 data.json -d ext1[,ext2,...]"
  echo "Example: $0 data.json -d com,net,io"
  echo "-h, --help for help."
  exit 0
}

if [[ $# -lt 3 ]]; then
  print_help
fi

DATA_FILE=""
EXTENSIONS=()

while [[ $# -gt 0 ]]; do
  case $1 in
    -h|--help)
      print_help
      ;;
    -d)
      shift
      IFS=',' read -r -a EXTENSIONS <<< "$1"
      ;;
    *.json)
      DATA_FILE="$1"
      ;;
    *)
      echo "Unknown parameter: $1"
      print_help
      ;;
  esac
  shift
done

if [[ ! -f "$DATA_FILE" ]]; then
  echo "Data file '$DATA_FILE' not found!"
  exit 1
fi

if [[ ${#EXTENSIONS[@]} -eq 0 ]]; then
  echo "No domain extensions specified with -d"
  exit 1
fi

LOGFILE="${DATA_FILE%.json}_log.txt"

# Load checked combos into a simple list (compatible with older bash)
CHECKED_FILE=$(mktemp)
if [[ -f "$LOGFILE" ]]; then
  # Skip header line and extract domain.ext combinations
  tail -n +2 "$LOGFILE" 2>/dev/null | while IFS=$'\t' read -r domain ext avail; do
    echo "$domain.$ext" >> "$CHECKED_FILE"
  done
fi

# Print header if logfile missing or empty
if [[ ! -s "$LOGFILE" ]]; then
  printf "%-30s %-10s %-10s\n" "Domain" "Extension" "Available" > "$LOGFILE"
fi

DOMAINS=($(jq -r '.[]' "$DATA_FILE"))

# Process domains
for domain in "${DOMAINS[@]}"; do
  for ext in "${EXTENSIONS[@]}"; do
    key="$domain.$ext"
    # Check if already processed (compatible with older bash)
    if [[ -f "$CHECKED_FILE" ]] && grep -q "^$key$" "$CHECKED_FILE" 2>/dev/null; then
      # Already processed
      continue
    fi

    full_domain="${domain}.${ext}"
    if whois "$full_domain" 2>&1 | grep -qiE 'No match|NOT FOUND|Status: free|No Data Found|No entries found'; then
      availability="Yes"
    else
      availability="No"
    fi

    printf "%-30s %-10s %-10s\n" "$domain" "$ext" "$availability" >> "$LOGFILE"
    echo "$key" >> "$CHECKED_FILE"
  done
done

# Clean up temporary file
rm -f "$CHECKED_FILE"

echo "Check complete. Results saved in $LOGFILE"
