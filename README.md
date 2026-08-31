# Domain Checker

A domain availability checker with two implementations: a **Node.js CLI** and a **Bash script** with parallel processing.

## 🚀 Quick Start

### Node.js CLI (recommended)

```bash
# Check a single domain
npx domainchecker example

# Check multiple domains from a JSON array
npx domainchecker '["example", "myproject", "test"]'

# Output as JSON
npx domainchecker example --json
```

### Bash Script

```bash
# Check domains from a JSON file against multiple TLDs
./domain_v2.sh domains.json -d com,net,org,io

# With custom workers and rate limiting
./domain_v2.sh domains.json -d com,net -w 5 -r 0.5
```

**Input format** (`domains.json`):
```json
["example", "myproject", "test"]
```

## Features

- **Parallel processing** — Bash script supports configurable workers (default: 3)
- **Intelligent WHOIS parsing** — Detects available vs. registered across .com, .net, .org, and many more TLDs
- **RDAP fallback** — Bash script falls back to RDAP when WHOIS times out
- **Resume capability** — Bash script saves progress and resumes from where it left off
- **Creation date extraction** — Node.js CLI extracts registration dates for registered domains
- **Edge-case hardened** — Handles ambiguous WHOIS responses, TLD registry dates, and partial matches

## Tests

```bash
npm test
```

43 tests covering normalization, registration detection, creation date extraction, and edge cases.

## Requirements

**Node.js CLI:** Node.js 18+

**Bash script:** Bash 4.0+, `jq`, `whois`, `timeout`/`gtimeout`

### macOS
```bash
brew install bash jq whois coreutils
```

### Linux
```bash
# Ubuntu/Debian
sudo apt-get install jq whois

# CentOS/RHEL/Fedora
sudo dnf install jq whois
```

## License

MIT