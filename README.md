# Domain Availability Checker

An elegant, single-file domain availability checker with parallel processing, retry logic, and beautiful table output with emoji status indicators.

## 🚀 Features

- **Parallel Processing**: Configurable workers for faster checking (default: 3)
- **Intelligent Retry**: Automatic retry logic for failed WHOIS queries
- **Resume Capability**: Interrupt-safe - continues from where it left off
- **Table Output**: Clean table format with extensions as columns
- **Emoji Status**: Visual indicators for domain availability
- **Colored Output**: Enhanced terminal experience with colors
- **Rate Limiting**: Configurable delays to respect WHOIS servers
- **Single File**: No external configuration files needed
- **Cross-Platform**: Works on macOS, Linux, and other Unix systems

## 📋 Requirements

- **Bash 4.0+** (for associative arrays)
- **jq** - JSON processor
- **whois** - Domain lookup tool
- **timeout/gtimeout** - Query timeout handling

### macOS Installation

```bash
# Install dependencies
brew install bash jq whois coreutils

# Make sure you're using modern bash (the script uses #!/opt/homebrew/bin/bash)
```

### Linux Installation

```bash
# Ubuntu/Debian
sudo apt-get install jq whois

# CentOS/RHEL/Fedora
sudo yum install jq whois
# or
sudo dnf install jq whois
```

## 🎯 Usage

### Basic Syntax
```bash
./domain.sh data.json -d ext1[,ext2,...]
```

### Examples

```bash
# Check .com availability
./domain.sh data.json -d com

# Check multiple extensions
./domain.sh data.json -d com,net,org,io

# International domains
./domain.sh data.json -d com,net,org,co.uk,es,info

# High performance mode with 5 workers
./domain.sh data.json -d com,net,io -w 5

# Verbose mode for debugging
./domain.sh data.json -d com --verbose

# Quiet mode (no progress display)
./domain.sh data.json -d com --quiet
```

### Command Line Options

| Option | Description | Default |
|--------|-------------|---------|
| `-d, --domains` | Comma-separated TLD list (required) | - |
| `-w, --workers` | Number of parallel workers | 3 |
| `-r, --rate-limit` | Delay between queries (seconds) | 0.5 |
| `-t, --timeout` | WHOIS timeout (seconds) | 10 |
| `--retries` | Number of retry attempts | 2 |
| `-v, --verbose` | Enable verbose output | false |
| `-q, --quiet` | Suppress progress output | false |
| `-h, --help` | Show help message | - |

## 📊 Output Format

The script outputs a clean table with domains as rows and extensions as columns:

```
📊 Domain Availability Results

Domain          |  .com  |  .net  |  .org
----------------|--------|--------|--------
google          |   ❌   |   ❌   |   ❌
uniquedomain123 |   ✅   |   ✅   |   ✅
facebook        |   ❌   |   ❌   |   ✅
availabletest   |   ✅   |   ✅   |   ✅

✅ Available: 6
❌ Taken: 6
📄 Results saved to: data.log
```

### Status Indicators

- ✅ **Available** - Domain is available for registration
- ❌ **Taken** - Domain is already registered
- ❓ **Error** - WHOIS query failed or timed out
- ⏳ **Checking** - Domain check in progress

## 🔄 Resume Functionality

The script automatically saves progress to `{input_filename}.log`. If interrupted, simply run the same command again - it will:

1. Load existing results from the log file
2. Skip already checked combinations
3. Continue checking remaining domains
4. Update the results table

Example:
```bash
# Initial run (interrupted)
./domain.sh domains.json -d com,net,org
^C

# Resume from where it left off
./domain.sh domains.json -d com,net,org
# Only unchecked combinations will be processed
```

## 📁 Input Format

The script expects a JSON file containing an array of domain names (without extensions):

```json
[
  "google",
  "uniquedomain123",
  "facebook",
  "availabletest",
  "mycompany",
  "newstartup"
]
```

## ⚡ Performance Tips

### Optimal Worker Count
- **Fast connection**: 5-10 workers
- **Standard connection**: 3-5 workers
- **Slow/limited connection**: 1-2 workers

### Rate Limiting Guidelines
- **Generic TLDs** (.com, .net, .org): 0.3-0.5s
- **Country TLDs** (.co.uk, .es): 0.8-1.0s
- **Specialty TLDs** (.io, .me): 0.5-1.0s

### Large Datasets
```bash
# For 100+ domains, use moderate settings
./domain.sh large_list.json -d com,net,org -w 3 -r 0.8

# For 1000+ domains, be conservative
./domain.sh huge_list.json -d com -w 2 -r 1.0
```

## 🛠️ Troubleshooting

### Common Issues

**"timeout command not found" (macOS)**
```bash
brew install coreutils
```

**"Bash 4.0+ required"**
```bash
# Install modern bash
brew install bash

# Or use system bash if available
#!/bin/bash
```

**Rate limiting errors**
```bash
# Reduce workers and increase rate limit
./domain.sh data.json -d com -w 1 -r 2.0
```

**WHOIS timeouts**
```bash
# Increase timeout and retries
./domain.sh data.json -d com -t 20 --retries 3
```

### Debug Mode

Enable verbose output to see detailed information:
```bash
./domain.sh data.json -d com --verbose
```

This shows:
- Worker start/stop messages
- Individual domain check progress
- WHOIS query details
- Result processing information

## 🎨 Customization

### Adding New TLDs

The script includes built-in WHOIS patterns for common TLDs. For custom TLDs, patterns are automatically generated, but you can modify the `get_whois_pattern()` function in the script for better accuracy.

### Modifying Output

The table format can be customized by modifying the `generate_table_output()` function. The current format uses:
- Emoji indicators for visual appeal
- Fixed-width columns for alignment
- Clear separation between domains and extensions

## 📝 Log File Format

Results are saved in a human-readable table format in `{input_filename}.log`:

```
📊 Domain Availability Results

Domain|  .com  |  .net  |  .org
-------|-------|-------|-------
google|   ❌   |   ❌   |   ❌
test123|   ✅   |   ✅   |   ✅
```

This format allows for:
- Easy resume functionality
- Human-readable results
- Simple parsing if needed

## 🤝 Best Practices

1. **Start Small**: Test with a few domains first
2. **Respect Limits**: Don't overwhelm WHOIS servers
3. **Monitor Progress**: Use verbose mode for large batches
4. **Save Regularly**: The auto-save feature prevents data loss
5. **Batch Processing**: Split very large lists into smaller chunks

## 📄 License

This script is provided as-is for domain availability checking. Please respect WHOIS server terms of service and rate limits.

## 🆘 Support

For issues or questions:
1. Run with `--verbose` to see detailed output
2. Check WHOIS server connectivity
3. Verify JSON file format
4. Test with a single domain first

---

**Version**: 2.0  
**Compatibility**: Bash 4.0+, macOS, Linux  
**Dependencies**: jq, whois, timeout/gtimeout