# Case Study: Automated SSL Certificate Management for cPanel with GoDaddy DNS

## Overview

This case study documents the implementation of an automated SSL certificate management system for multiple domains hosted on a shared cPanel server, using Let's Encrypt certificates with GoDaddy DNS validation.

## The Challenge

**Client Situation:**
- 4 addon domains on a shared cPanel hosting account
- All domains had self-signed SSL certificates (causing browser warnings)
- No AutoSSL feature available on the hosting plan
- Manual certificate management was time-consuming and error-prone
- Certificates expire every 90 days, requiring frequent renewals

**Domains Managed:**
- aiwitsam.com
- chefboyrsam.com
- cuisinebyscratch.com
- wfhchef.com

## The Solution

### Architecture

```
┌─────────────────┐     ┌──────────────────┐     ┌─────────────────┐
│   acme.sh       │────▶│   GoDaddy DNS    │────▶│  Let's Encrypt  │
│  (Local Machine)│     │   (API)          │     │  (CA)           │
└────────┬────────┘     └──────────────────┘     └─────────────────┘
         │
         │ SSH
         ▼
┌─────────────────┐
│   cPanel Server │
│   (uapi SSL)    │
└─────────────────┘
```

### Components Used

1. **acme.sh** - Open-source ACME client for certificate generation
2. **GoDaddy DNS API** - Automated DNS TXT record management for domain validation
3. **cPanel UAPI** - SSL certificate installation via SSH
4. **Cron** - Scheduled automatic renewal

## Implementation Steps

### Step 1: Initial Assessment

Connected to cPanel via SSH to assess the current state:

```bash
uapi DomainInfo list_domains
uapi SSL installed_hosts
```

**Findings:**
- Main domain (worldclassdigital.com) had valid GoDaddy SSL
- 4 addon domains had self-signed certificates
- AutoSSL feature not available on hosting plan

### Step 2: Certificate Generation Setup

Installed acme.sh and configured GoDaddy DNS API:

```bash
# Install acme.sh
curl https://get.acme.sh | sh

# Configure GoDaddy API credentials
export GD_Key="your_api_key"
export GD_Secret="your_api_secret"

# Issue certificate with DNS validation
~/.acme.sh/acme.sh --issue -d example.com -d www.example.com --dns dns_gd
```

**Key Insight:** Using `--dns dns_gd` allows acme.sh to automatically:
- Add TXT records for domain validation
- Wait for DNS propagation
- Complete ACME challenge
- Remove TXT records after validation

### Step 3: Certificate Installation to cPanel

Developed a method to install certificates via cPanel's UAPI over SSH:

```bash
# Transfer certificate files
base64 -w0 cert.cer | ssh user@server "base64 -d > /tmp/cert.cer"

# Install via uapi with JSON input
uapi --input=json SSL install_ssl << EOF
{"domain": "example.com", "cert": "...", "key": "...", "cabundle": "..."}
EOF
```

**Challenge Overcome:** cPanel's UAPI had issues parsing multi-line certificate content from command-line arguments. Solution was to use JSON input format with Python for proper escaping.

### Step 4: Automation Script Development

Created a comprehensive management script with:
- Setup wizard for easy configuration
- Multi-domain support
- Multiple installation methods (SSH, cPanel API, manual)
- Automatic renewal via cron
- DNS cleanup functionality

### Step 5: Cron Job Setup

```bash
# Daily renewal check at 3:30 AM
30 3 * * * /path/to/ssl_manager.sh renew >> /path/to/ssl_manager.log 2>&1
```

## Results

### Before
| Domain | Certificate | Status |
|--------|-------------|--------|
| aiwitsam.com | Self-signed | ⚠️ Browser warnings |
| chefboyrsam.com | Self-signed | ⚠️ Browser warnings |
| cuisinebyscratch.com | Self-signed | ⚠️ Browser warnings |
| wfhchef.com | Self-signed | ⚠️ Browser warnings |

### After
| Domain | Certificate | Status | Valid Until |
|--------|-------------|--------|-------------|
| aiwitsam.com | Let's Encrypt | ✅ Trusted | Mar 29, 2026 |
| chefboyrsam.com | Let's Encrypt | ✅ Trusted | Mar 29, 2026 |
| cuisinebyscratch.com | Let's Encrypt | ✅ Trusted | Mar 29, 2026 |
| wfhchef.com | Let's Encrypt | ✅ Trusted | Mar 29, 2026 |

## Technical Challenges & Solutions

### Challenge 1: No Root Access
**Problem:** Shared hosting doesn't provide root/sudo access.
**Solution:** Used acme.sh which runs in user space, and cPanel's UAPI which is available to all cPanel users.

### Challenge 2: DNS Propagation Delays
**Problem:** Initial attempts failed because DNS TXT records hadn't propagated.
**Solution:** GoDaddy DNS API integration with acme.sh handles this automatically with built-in propagation checks.

### Challenge 3: Certificate Installation Parsing Errors
**Problem:** cPanel UAPI threw "Invalid base64" errors when passing certificates via command line.
**Solution:** Used JSON input format (`--input=json`) with Python for proper string escaping.

### Challenge 4: SSH Authentication in Scripts
**Problem:** Cron jobs can't use interactive password prompts.
**Solution:** Created SSH password helper script with `SSH_ASKPASS` environment variable.

## Cost Analysis

| Item | Cost |
|------|------|
| Let's Encrypt Certificates | Free |
| GoDaddy API Access | Free (included with domain) |
| acme.sh | Free (open source) |
| **Total** | **$0/year** |

**Savings:** Compared to purchasing SSL certificates (~$50-100/domain/year), this solution saves $200-400 annually for 4 domains.

## Maintenance Requirements

- **Automatic:** Certificates renew automatically via cron
- **Manual Intervention:** Only needed if:
  - GoDaddy API credentials change
  - cPanel SSH password changes
  - New domains are added

## Lessons Learned

1. **API-based DNS validation is superior** to manual TXT record entry for automation
2. **JSON input format** is more reliable than command-line arguments for complex data
3. **Testing the full renewal cycle** before relying on automation is essential
4. **Logging** is crucial for troubleshooting automated processes

## Conclusion

This implementation demonstrates that enterprise-grade SSL management is achievable on shared hosting without additional costs. The solution is:
- **Automated:** No manual intervention for renewals
- **Scalable:** Easy to add new domains
- **Portable:** Script can be used on any system with bash and curl
- **Cost-effective:** Zero ongoing costs

The complete solution is available as an open-source tool for anyone facing similar challenges.
