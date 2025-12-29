#!/bin/bash

#===============================================================================
# SSL Manager for cPanel with GoDaddy DNS
#
# Generates Let's Encrypt SSL certificates using GoDaddy DNS API
# and installs them to cPanel via SSH or cPanel API
#
# Requirements:
#   - acme.sh (auto-installed if missing)
#   - GoDaddy API Key & Secret
#   - Either: SSH access to cPanel OR cPanel API Token
#
# Usage:
#   ./ssl_manager.sh setup              # Initial setup wizard
#   ./ssl_manager.sh add domain.com     # Add a new domain
#   ./ssl_manager.sh renew              # Renew all certificates
#   ./ssl_manager.sh renew domain.com   # Renew specific domain
#   ./ssl_manager.sh list               # List managed domains
#   ./ssl_manager.sh remove domain.com  # Remove a domain
#===============================================================================

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG_FILE="$SCRIPT_DIR/config.conf"
DOMAINS_FILE="$SCRIPT_DIR/domains.txt"
LOG_FILE="$SCRIPT_DIR/ssl_manager.log"
ACME_HOME="$HOME/.acme.sh"

#-------------------------------------------------------------------------------
# Logging
#-------------------------------------------------------------------------------
log() {
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] $1" | tee -a "$LOG_FILE"
}

#-------------------------------------------------------------------------------
# Load configuration
#-------------------------------------------------------------------------------
load_config() {
    if [[ -f "$CONFIG_FILE" ]]; then
        source "$CONFIG_FILE"
    else
        echo "Configuration not found. Run './ssl_manager.sh setup' first."
        exit 1
    fi
}

#-------------------------------------------------------------------------------
# Install acme.sh if not present
#-------------------------------------------------------------------------------
install_acme() {
    if [[ ! -d "$ACME_HOME" ]]; then
        log "Installing acme.sh..."
        curl -s https://get.acme.sh | sh -s email="$ACME_EMAIL" 2>/dev/null
        "$ACME_HOME/acme.sh" --set-default-ca --server letsencrypt
    fi
}

#-------------------------------------------------------------------------------
# Setup wizard
#-------------------------------------------------------------------------------
setup() {
    echo "=============================================="
    echo "  SSL Manager Setup Wizard"
    echo "=============================================="
    echo ""

    # GoDaddy API
    read -p "GoDaddy API Key: " GD_KEY
    read -p "GoDaddy API Secret: " GD_SECRET

    # Email for Let's Encrypt
    read -p "Email for Let's Encrypt notifications: " ACME_EMAIL

    # Installation method
    echo ""
    echo "How do you want to install certificates to cPanel?"
    echo "  1) SSH Access (recommended)"
    echo "  2) cPanel API Token"
    echo "  3) Generate only (manual installation)"
    read -p "Choose [1-3]: " INSTALL_METHOD

    case $INSTALL_METHOD in
        1)
            INSTALL_TYPE="ssh"
            read -p "cPanel Server IP/Hostname: " CPANEL_HOST
            read -p "cPanel SSH Username: " CPANEL_USER
            read -s -p "cPanel SSH Password: " CPANEL_PASS
            echo ""
            ;;
        2)
            INSTALL_TYPE="api"
            read -p "cPanel Server Hostname (e.g., server.example.com): " CPANEL_HOST
            read -p "cPanel Username: " CPANEL_USER
            read -p "cPanel API Token: " CPANEL_TOKEN
            ;;
        3)
            INSTALL_TYPE="manual"
            ;;
    esac

    # Save configuration
    mkdir -p "$SCRIPT_DIR"
    cat > "$CONFIG_FILE" << EOF
# SSL Manager Configuration
# Generated: $(date)

# GoDaddy API Credentials
GD_KEY="$GD_KEY"
GD_SECRET="$GD_SECRET"

# Let's Encrypt Email
ACME_EMAIL="$ACME_EMAIL"

# Installation Method: ssh, api, or manual
INSTALL_TYPE="$INSTALL_TYPE"

# cPanel Connection Details
CPANEL_HOST="$CPANEL_HOST"
CPANEL_USER="$CPANEL_USER"
EOF

    if [[ "$INSTALL_TYPE" == "ssh" ]]; then
        echo "CPANEL_PASS=\"$CPANEL_PASS\"" >> "$CONFIG_FILE"

        # Create SSH password helper
        cat > "$SCRIPT_DIR/.ssh_pass.sh" << PASSEOF
#!/bin/bash
echo "$CPANEL_PASS"
PASSEOF
        chmod 700 "$SCRIPT_DIR/.ssh_pass.sh"
    elif [[ "$INSTALL_TYPE" == "api" ]]; then
        echo "CPANEL_TOKEN=\"$CPANEL_TOKEN\"" >> "$CONFIG_FILE"
    fi

    chmod 600 "$CONFIG_FILE"
    touch "$DOMAINS_FILE"

    # Install acme.sh
    install_acme

    # Save GoDaddy credentials to acme.sh
    echo "export GD_Key=\"$GD_KEY\"" >> "$ACME_HOME/account.conf"
    echo "export GD_Secret=\"$GD_SECRET\"" >> "$ACME_HOME/account.conf"

    echo ""
    echo "=============================================="
    echo "  Setup Complete!"
    echo "=============================================="
    echo ""
    echo "Next steps:"
    echo "  ./ssl_manager.sh add yourdomain.com"
    echo ""
}

#-------------------------------------------------------------------------------
# SSH command runner
#-------------------------------------------------------------------------------
run_ssh() {
    export SSH_ASKPASS="$SCRIPT_DIR/.ssh_pass.sh"
    export SSH_ASKPASS_REQUIRE=force
    export DISPLAY=:0
    ssh -o StrictHostKeyChecking=no -o BatchMode=no "$CPANEL_USER@$CPANEL_HOST" "$1" 2>&1 | grep -v "^tput:"
}

#-------------------------------------------------------------------------------
# Install certificate via SSH
#-------------------------------------------------------------------------------
install_via_ssh() {
    local domain="$1"
    local cert_dir="$ACME_HOME/${domain}_ecc"

    log "Installing $domain via SSH..."

    # Transfer files via base64
    local CERT_B64=$(base64 -w0 "$cert_dir/$domain.cer")
    local KEY_B64=$(base64 -w0 "$cert_dir/$domain.key")
    local CA_B64=$(base64 -w0 "$cert_dir/ca.cer")

    run_ssh "echo '$CERT_B64' | base64 -d > /tmp/${domain}_cert.cer"
    run_ssh "echo '$KEY_B64' | base64 -d > /tmp/${domain}_key.key"
    run_ssh "echo '$CA_B64' | base64 -d > /tmp/${domain}_ca.cer"

    # Install via uapi
    local result=$(run_ssh "
        CERT=\$(python3 -c \"import json; print(json.dumps(open('/tmp/${domain}_cert.cer').read()))\")
        KEY=\$(python3 -c \"import json; print(json.dumps(open('/tmp/${domain}_key.key').read()))\")
        CABUNDLE=\$(python3 -c \"import json; print(json.dumps(open('/tmp/${domain}_ca.cer').read()))\")
        echo '{\"domain\": \"$domain\", \"cert\": '\"\$CERT\"', \"key\": '\"\$KEY\"', \"cabundle\": '\"\$CABUNDLE\"'}' | uapi --input=json SSL install_ssl
    ")

    if echo "$result" | grep -q "status: 1"; then
        log "SUCCESS: $domain certificate installed"
        return 0
    else
        log "ERROR: $domain installation failed"
        echo "$result" >> "$LOG_FILE"
        return 1
    fi
}

#-------------------------------------------------------------------------------
# Install certificate via cPanel API
#-------------------------------------------------------------------------------
install_via_api() {
    local domain="$1"
    local cert_dir="$ACME_HOME/${domain}_ecc"

    log "Installing $domain via cPanel API..."

    local cert=$(cat "$cert_dir/$domain.cer" | python3 -c "import sys,urllib.parse; print(urllib.parse.quote(sys.stdin.read()))")
    local key=$(cat "$cert_dir/$domain.key" | python3 -c "import sys,urllib.parse; print(urllib.parse.quote(sys.stdin.read()))")
    local cabundle=$(cat "$cert_dir/ca.cer" | python3 -c "import sys,urllib.parse; print(urllib.parse.quote(sys.stdin.read()))")

    local result=$(curl -s -X POST "https://$CPANEL_HOST:2083/execute/SSL/install_ssl" \
        -H "Authorization: cpanel $CPANEL_USER:$CPANEL_TOKEN" \
        -d "domain=$domain" \
        -d "cert=$cert" \
        -d "key=$key" \
        -d "cabundle=$cabundle")

    if echo "$result" | grep -q '"status":1'; then
        log "SUCCESS: $domain certificate installed"
        return 0
    else
        log "ERROR: $domain installation failed"
        echo "$result" >> "$LOG_FILE"
        return 1
    fi
}

#-------------------------------------------------------------------------------
# Generate/renew certificate for a domain
#-------------------------------------------------------------------------------
generate_cert() {
    local domain="$1"
    local www_domain="www.$domain"

    log "Generating certificate for $domain..."

    export GD_Key="$GD_KEY"
    export GD_Secret="$GD_SECRET"

    "$ACME_HOME/acme.sh" --issue -d "$domain" -d "$www_domain" --dns dns_gd --force 2>&1 | tee -a "$LOG_FILE"

    if [[ ${PIPESTATUS[0]} -eq 0 ]]; then
        log "Certificate generated for $domain"
        return 0
    else
        log "ERROR: Certificate generation failed for $domain"
        return 1
    fi
}

#-------------------------------------------------------------------------------
# Add a new domain
#-------------------------------------------------------------------------------
add_domain() {
    local domain="$1"

    if [[ -z "$domain" ]]; then
        echo "Usage: $0 add domain.com"
        exit 1
    fi

    load_config

    # Check if already exists
    if grep -q "^$domain$" "$DOMAINS_FILE" 2>/dev/null; then
        echo "Domain $domain already managed"
        exit 1
    fi

    log "Adding domain: $domain"

    # Generate certificate
    if generate_cert "$domain"; then
        # Install if not manual mode
        if [[ "$INSTALL_TYPE" == "ssh" ]]; then
            install_via_ssh "$domain"
        elif [[ "$INSTALL_TYPE" == "api" ]]; then
            install_via_api "$domain"
        else
            echo ""
            echo "Certificate generated! Files location:"
            echo "  Cert: $ACME_HOME/${domain}_ecc/$domain.cer"
            echo "  Key:  $ACME_HOME/${domain}_ecc/$domain.key"
            echo "  CA:   $ACME_HOME/${domain}_ecc/ca.cer"
            echo ""
            echo "Install manually via cPanel > SSL/TLS > Manage SSL Sites"
        fi

        # Add to managed domains
        echo "$domain" >> "$DOMAINS_FILE"
        log "Domain $domain added successfully"
    fi
}

#-------------------------------------------------------------------------------
# Renew certificates
#-------------------------------------------------------------------------------
renew() {
    local specific_domain="$1"

    load_config

    if [[ -n "$specific_domain" ]]; then
        log "Renewing certificate for $specific_domain..."
        generate_cert "$specific_domain"

        if [[ "$INSTALL_TYPE" == "ssh" ]]; then
            install_via_ssh "$specific_domain"
        elif [[ "$INSTALL_TYPE" == "api" ]]; then
            install_via_api "$specific_domain"
        fi
    else
        log "Renewing all certificates..."

        while IFS= read -r domain; do
            [[ -z "$domain" ]] && continue

            generate_cert "$domain"

            if [[ "$INSTALL_TYPE" == "ssh" ]]; then
                install_via_ssh "$domain"
            elif [[ "$INSTALL_TYPE" == "api" ]]; then
                install_via_api "$domain"
            fi
        done < "$DOMAINS_FILE"
    fi

    log "Renewal complete"
}

#-------------------------------------------------------------------------------
# List managed domains
#-------------------------------------------------------------------------------
list_domains() {
    echo "Managed domains:"
    echo "================"
    if [[ -f "$DOMAINS_FILE" ]]; then
        cat "$DOMAINS_FILE"
    else
        echo "(none)"
    fi
}

#-------------------------------------------------------------------------------
# Remove a domain
#-------------------------------------------------------------------------------
remove_domain() {
    local domain="$1"

    if [[ -z "$domain" ]]; then
        echo "Usage: $0 remove domain.com"
        exit 1
    fi

    if [[ -f "$DOMAINS_FILE" ]]; then
        grep -v "^$domain$" "$DOMAINS_FILE" > "$DOMAINS_FILE.tmp"
        mv "$DOMAINS_FILE.tmp" "$DOMAINS_FILE"
        log "Domain $domain removed from management"
    fi
}

#-------------------------------------------------------------------------------
# Setup cron job
#-------------------------------------------------------------------------------
setup_cron() {
    load_config

    # Add cron job for daily renewal check at 3:30 AM
    (crontab -l 2>/dev/null | grep -v "$SCRIPT_DIR/ssl_manager.sh"; \
     echo "30 3 * * * $SCRIPT_DIR/ssl_manager.sh renew >> $LOG_FILE 2>&1") | crontab -

    echo "Cron job installed. Certificates will auto-renew daily at 3:30 AM."
    echo "Current crontab:"
    crontab -l | grep ssl_manager
}

#-------------------------------------------------------------------------------
# Clean up GoDaddy TXT records
#-------------------------------------------------------------------------------
cleanup_dns() {
    load_config

    echo "Removing _acme-challenge TXT records..."

    while IFS= read -r domain; do
        [[ -z "$domain" ]] && continue

        curl -s -X DELETE "https://api.godaddy.com/v1/domains/$domain/records/TXT/_acme-challenge" \
            -H "Authorization: sso-key $GD_KEY:$GD_SECRET"
        curl -s -X DELETE "https://api.godaddy.com/v1/domains/$domain/records/TXT/_acme-challenge.www" \
            -H "Authorization: sso-key $GD_KEY:$GD_SECRET"

        echo "Cleaned: $domain"
    done < "$DOMAINS_FILE"

    echo "DNS cleanup complete"
}

#-------------------------------------------------------------------------------
# Main
#-------------------------------------------------------------------------------
case "${1:-}" in
    setup)
        setup
        ;;
    add)
        add_domain "$2"
        ;;
    renew)
        renew "$2"
        ;;
    list)
        list_domains
        ;;
    remove)
        remove_domain "$2"
        ;;
    cron)
        setup_cron
        ;;
    cleanup-dns)
        cleanup_dns
        ;;
    *)
        echo "SSL Manager for cPanel with GoDaddy DNS"
        echo ""
        echo "Usage: $0 <command> [options]"
        echo ""
        echo "Commands:"
        echo "  setup              Initial configuration wizard"
        echo "  add <domain>       Add and generate SSL for a domain"
        echo "  renew [domain]     Renew all or specific domain"
        echo "  list               List managed domains"
        echo "  remove <domain>    Remove domain from management"
        echo "  cron               Setup automatic renewal cron job"
        echo "  cleanup-dns        Remove _acme-challenge TXT records"
        echo ""
        ;;
esac
