# Domain Availability Checker - Enhanced Version

A robust, high-performance domain availability checker with parallel processing, intelligent rate limiting, and comprehensive TLD support.

## 🚀 Key Improvements Over Original

### Performance Enhancements
- **Parallel Processing**: Check multiple domains simultaneously with configurable workers (default: 5)
- **DNS Pre-filtering**: Optional DNS resolution check to skip WHOIS for registered domains
- **Smart Rate Limiting**: Per-TLD rate limiting to respect registrar limits
- **Progress Tracking**: Real-time progress with ETA calculation

### Reliability Features
- **Retry Logic**: Automatic retry for failed queries with exponential backoff
- **Resume Capability**: Interrupt-safe with automatic resume from last checked domain
- **Error Handling**: Comprehensive error handling with timeout protection
- **Dependency Validation**: Automatic checking for required tools

### Enhanced Detection
- **TLD-Specific Patterns**: Custom WHOIS patterns for 100+ TLDs
- **Comprehensive Matching**: More accurate availability detection
- **Configuration Support**: External configuration file for patterns and settings

### Output Options
- **Multiple Formats**: TXT, CSV, JSON, TSV output formats
- **Filtering**: Show all, only available, or only taken domains
- **Verbose Mode**: Detailed logging for debugging
- **Quiet Mode**: Minimal output for automation

## 📋 Requirements

- **Bash 4.0+** (for associative arrays)
- **jq** - JSON processor
- **whois** - Domain lookup tool
- **bc** - Calculator for progress tracking
- **dig** (optional) - For DNS pre-checking
- **timeout** (optional) - For query timeouts

### Installation

```bash
# macOS
brew install jq whois bc

# Ubuntu/Debian
sudo apt-get install jq whois bc dnsutils

# CentOS/RHEL
sudo yum install jq whois bc bind-utils
```

## 🎯 Quick Start

### Basic Usage

```bash
# Check domains from data.json for .com availability
./domain_improved.sh data.json -d com

# Check multiple TLDs
./domain_improved.sh data.json -d com,net,org,io

# Use the interactive wrapper
./check_domains.sh
```

### Advanced Examples

```bash
# Fast mode with DNS pre-check and 10 parallel workers
./domain_improved.sh data.json -d com,net --dns-check -p 10

# Export only available domains to CSV
./domain_improved.sh data.json -d com,io -o csv -f available > available.csv

# Safe mode with slow rate limiting
./domain_improved.sh data.json -d com -p 1 -r 2.0

# Verbose mode for debugging
./domain_improved.sh data.json -d com -v

# JSON output with all domains
./domain_improved.sh data.json -d com,net -o json
```

## 🛠️ Configuration

### Command Line Options

| Option | Description | Default |
|--------|-------------|---------|
| `-d, --domains` | Comma-separated TLD list (required) | - |
| `-p, --parallel` | Number of parallel workers | 5 |
| `-r, --rate-limit` | Delay between queries (seconds) | 0.5 |
| `-o, --output` | Output format (txt/csv/json/tsv) | txt |
| `-f, --filter` | Filter mode (all/available/taken) | all |
| `-v, --verbose` | Enable verbose logging | false |
| `-q, --quiet` | Suppress progress output | false |
| `--dns-check` | Pre-check DNS resolution | false |
| `--retry` | Number of retry attempts | 2 |
| `--timeout` | WHOIS query timeout (seconds) | 10 |

### Configuration File

The `domain_checker.conf` file contains:
- TLD-specific WHOIS patterns
- Rate limiting settings per TLD
- Output formatting options
- Performance tuning parameters

Copy and customize the configuration:
```bash
cp domain_checker.conf ~/.domain_checker.conf
```

## 📊 Output Formats

### Text Format (Default)
```
Domain                         Extension  Available 
novalyth                      com        Yes       
veylora                       com        No        
lumora                        com        Yes       
```

### CSV Format
```csv
Domain,Extension,Available
novalyth,com,Yes
veylora,com,No
lumora,com,Yes
```

### JSON Format
```json
[
  {"domain":"novalyth","extension":"com","available":"Yes"},
  {"domain":"veylora","extension":"com","available":"No"},
  {"domain":"lumora","extension":"com","available":"Yes"}
]
```

## 🚄 Performance Optimization

### Parallel Workers
- **Default**: 5 workers
- **Fast**: 10-20 workers (check registrar limits)
- **Safe**: 1-2 workers (avoid rate limiting)

### Rate Limiting Guidelines
- **Generic TLDs** (.com, .net, .org): 0.3-0.5s
- **Country TLDs** (.io, .co, .me): 0.8-1.0s
- **New gTLDs** (.app, .dev): 0.5-1.0s

### DNS Pre-check Benefits
- Skips WHOIS for domains that resolve
- Reduces queries by 60-80% for common TLDs
- Best for .com, .net, .org domains

## 🔍 Troubleshooting

### Common Issues

1. **"whois: command not found"**
   - Install whois package for your OS

2. **Rate limiting errors**
   - Reduce parallel workers: `-p 2`
   - Increase rate limit: `-r 2.0`

3. **Timeout errors**
   - Increase timeout: `--timeout 20`
   - Check network connectivity

4. **False positives/negatives**
   - Update WHOIS patterns in config
   - Use verbose mode to debug: `-v`

### Debug Mode

```bash
# Enable verbose logging
./domain_improved.sh data.json -d com -v

# Check raw WHOIS output
whois example.com

# Test specific domain
echo '["testdomain"]' > test.json
./domain_improved.sh test.json -d com -v
```

## 📈 Statistics

The enhanced script tracks:
- Total domains checked
- Available vs taken counts
- Error rates
- Processing time
- Queries per second

## 🔐 Best Practices

1. **Respect Rate Limits**: Don't overwhelm WHOIS servers
2. **Use DNS Pre-check**: Faster and reduces WHOIS load
3. **Monitor Errors**: High error rates indicate issues
4. **Rotate Queries**: Spread checks across time
5. **Cache Results**: Reuse data when possible

## 📝 Log Files

Log files are created based on input filename and format:
- `data_log.txt` - Text format results
- `data_log.csv` - CSV format results
- `data_log.json` - JSON format results

Resume interrupted checks by running the same command - already checked domains are automatically skipped.

## 🤝 Contributing

Improvements welcome! Key areas:
- Additional TLD patterns
- WHOIS server optimizations
- Output format plugins
- Notification integrations

## 📄 License

This enhanced version maintains compatibility with the original script while adding production-ready features for reliable domain availability checking.

## 🆘 Support

For issues or questions:
1. Check verbose output: `-v`
2. Review configuration file
3. Test with a single domain
4. Check network connectivity

---

**Note**: WHOIS data varies by registrar. Patterns may need adjustment for specific TLDs or registrars.