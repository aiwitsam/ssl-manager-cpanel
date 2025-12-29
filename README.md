# SSL Manager for cPanel with GoDaddy DNS

Automated SSL certificate management for cPanel hosting using Let's Encrypt and GoDaddy DNS API.

[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](https://opensource.org/licenses/MIT)

## Features

- **Free SSL Certificates** from Let's Encrypt
- **Automatic DNS Validation** via GoDaddy API (no manual TXT records)
- **Auto-Installation** to cPanel via SSH or cPanel API
- **Automatic Renewal** via cron job
- **Multi-Domain Support** - manage unlimited domains
- **No Root Required** - works on shared hosting

## Requirements

- Linux/macOS with Bash
- curl
- GoDaddy domain(s) with API access
- cPanel hosting account

## Quick Start

```bash
# Clone the repository
git clone https://github.com/aiwitsam/ssl-manager-cpanel.git
cd ssl-manager-cpanel

# Make executable
chmod +x ssl_manager.sh

# Run setup wizard
./ssl_manager.sh setup

# Add your first domain
./ssl_manager.sh add yourdomain.com

# Setup automatic renewal
./ssl_manager.sh cron
```

## Setup

### 1. Get GoDaddy API Credentials

1. Go to https://developer.godaddy.com/keys
2. Click "Create New API Key"
3. Select "Production" environment
4. Save both the **Key** and **Secret**

### 2. Choose Installation Method

| Method | Requirements | Best For |
|--------|--------------|----------|
| **SSH** | SSH username & password | Most reliable |
| **cPanel API** | API Token (cPanel > Security > Manage API Tokens) | No SSH needed |
| **Manual** | None | Restricted environments |

### 3. Run Setup Wizard

```bash
./ssl_manager.sh setup
```

The wizard will prompt for:
- GoDaddy API Key & Secret
- Email for Let's Encrypt notifications
- Installation method and credentials

## Usage

### Commands

```bash
./ssl_manager.sh setup              # Initial configuration
./ssl_manager.sh add domain.com     # Add and secure a domain
./ssl_manager.sh renew              # Renew all certificates
./ssl_manager.sh renew domain.com   # Renew specific domain
./ssl_manager.sh list               # List managed domains
./ssl_manager.sh remove domain.com  # Stop managing a domain
./ssl_manager.sh cron               # Setup auto-renewal cron job
./ssl_manager.sh cleanup-dns        # Remove leftover DNS TXT records
```

### Examples

```bash
# Add multiple domains
./ssl_manager.sh add example.com
./ssl_manager.sh add mysite.org
./ssl_manager.sh add store.com

# Check managed domains
./ssl_manager.sh list

# Force renewal of all
./ssl_manager.sh renew
```

## How It Works

```
┌─────────────────────────────────────────────────────────────────┐
│                         SSL Manager                              │
└─────────────────────────────────────────────────────────────────┘
                              │
                              ▼
┌─────────────────────────────────────────────────────────────────┐
│  1. Request Certificate from Let's Encrypt                       │
│     └── Uses ACME protocol                                       │
└─────────────────────────────────────────────────────────────────┘
                              │
                              ▼
┌─────────────────────────────────────────────────────────────────┐
│  2. DNS Validation via GoDaddy API                               │
│     ├── Automatically adds _acme-challenge TXT record            │
│     ├── Waits for DNS propagation                                │
│     └── Removes TXT record after validation                      │
└─────────────────────────────────────────────────────────────────┘
                              │
                              ▼
┌─────────────────────────────────────────────────────────────────┐
│  3. Install to cPanel                                            │
│     ├── SSH: Transfers files and runs uapi                       │
│     ├── API: HTTPS request to cPanel API                         │
│     └── Manual: Outputs file paths for manual install            │
└─────────────────────────────────────────────────────────────────┘
                              │
                              ▼
┌─────────────────────────────────────────────────────────────────┐
│  4. Auto-Renewal (Cron)                                          │
│     └── Checks daily, renews when < 30 days remaining            │
└─────────────────────────────────────────────────────────────────┘
```

## File Structure

```
ssl-manager-cpanel/
├── ssl_manager.sh      # Main script
├── README.md           # This file
├── CASE_STUDY.md       # Detailed implementation case study
├── LICENSE             # MIT License
│
# Generated after setup:
├── config.conf         # Your configuration (gitignored)
├── domains.txt         # List of managed domains
├── ssl_manager.log     # Activity log
└── .ssh_pass.sh        # SSH password helper (gitignored)
```

## Configuration

After running `setup`, your `config.conf` will contain:

```bash
# GoDaddy API Credentials
GD_KEY="your_key"
GD_SECRET="your_secret"

# Let's Encrypt Email
ACME_EMAIL="you@example.com"

# Installation Method: ssh, api, or manual
INSTALL_TYPE="ssh"

# cPanel Connection
CPANEL_HOST="your.server.com"
CPANEL_USER="username"
```

## Troubleshooting

### Check Logs
```bash
cat ssl_manager.log
```

### Test GoDaddy API Connection
```bash
curl -s "https://api.godaddy.com/v1/domains" \
  -H "Authorization: sso-key YOUR_KEY:YOUR_SECRET"
```

### Test SSH Connection
```bash
ssh your_user@your_server "echo 'Connected'"
```

### Force Certificate Renewal
```bash
./ssl_manager.sh renew domain.com
```

### Common Issues

| Issue | Solution |
|-------|----------|
| "DNS validation failed" | Wait 5 minutes for DNS propagation, retry |
| "SSH permission denied" | Check username/password in config.conf |
| "Certificate installation failed" | Verify domain exists in cPanel |
| "API token invalid" | Regenerate token in cPanel > Security |

## Security Notes

- `config.conf` contains sensitive credentials - never commit to git
- `.ssh_pass.sh` stores SSH password - restricted permissions (700)
- GoDaddy API credentials only allow DNS management, not billing
- cPanel API tokens can be scoped to SSL functions only

## Contributing

Contributions are welcome! Please:

1. Fork the repository
2. Create a feature branch
3. Submit a pull request

## License

MIT License - see [LICENSE](LICENSE) file.

## Credits

- [acme.sh](https://github.com/acmesh-official/acme.sh) - ACME client
- [Let's Encrypt](https://letsencrypt.org/) - Free SSL certificates
- [GoDaddy API](https://developer.godaddy.com/) - DNS management

## Case Study

See [CASE_STUDY.md](CASE_STUDY.md) for a detailed walkthrough of implementing this solution for a real-world scenario with 4 domains on shared cPanel hosting.
