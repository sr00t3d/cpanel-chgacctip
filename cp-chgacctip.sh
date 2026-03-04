#!/usr/bin/env bash
# ╔═══════════════════════════════════════════════════════════════════════════╗
# ║                                                                           ║
# ║   CheckServer v1.0.0                                                      ║
# ║                                                                           ║
# ╠═══════════════════════════════════════════════════════════════════════════╣
# ║   Author:   Percio Castelo                                                ║
# ║   Contact:  percio@evolya.com.br | contato@perciocastelo.com.br           ║
# ║   Web:      https://perciocastelo.com.br                                  ║
# ║                                                                           ║
# ║   Function: Changes an account to the specified IP                        ║
# ║                                                                           ║
# ╚═══════════════════════════════════════════════════════════════════════════╝

# We do NOT use set -e because some "failures" are expected (e.g.: IP already correct)
# set -e

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

# Global variables
RH_VERBOSE=1
RH_WAITFORUNLOCK=10

# Error function
error_exit() {
    echo -e "${RED}Error: $1${NC}" >&2
    exit 1
}

# Validate IP
validate_ip() {
    local ip="$1"
    if [[ ! "$ip" =~ ^[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}$ ]]; then
        error_exit "Not a valid IP address. Exiting."
    fi
    # Check valid octets
    IFS='.' read -r -a octets <<< "$ip"
    for octet in "${octets[@]}"; do
        if [[ "$octet" -gt 255 || "$octet" -lt 0 ]]; then
            error_exit "Invalid IP octet: $octet"
        fi
    done
}

# Get current user IP
resuserip() {
    local user="$1"
    local userfile="/var/cpanel/users/$user"
    
    [[ ! -f "$userfile" ]] && error_exit "Could not open file $userfile"
    
    local ip=$(grep "^IP=" "$userfile" | cut -d'=' -f2 | tr -d '\n')
    echo "$ip"
}

# Get user domains
getuserdomains() {
    local user="$1"
    local userfile="/var/cpanel/users/$user"
    local domains=()
    
    [[ ! -f "$userfile" ]] && error_exit "Couldn't open /var/cpanel/users/$user"
    
    # Main domain and addons (X?DNS\d*=)
    while IFS= read -r line; do
        if [[ "$line" =~ ^X?DNS[0-9]*=(.+) ]]; then
            domains+=("${BASH_REMATCH[1]}")
        fi
    done < "$userfile"
    
    echo "${domains[@]}"
}

# Generate timestamp for DNS serial
generate_timestamp() {
    date +%Y%m%d%H
}

# Change IP in DNS zone files (named)
changeuseripnamed() {
    local user="$1"
    local newip="$2"
    local oldip="$3"
    local domains=($(getuserdomains "$user"))
    local timestamp=$(generate_timestamp)
    local count=0
    local modified_list=()
    
    echo -e "${BLUE}Changing IP in named.${NC}"
    
    # If IPs are equal, warn but not a fatal error
    if [[ "$oldip" == "$newip" ]]; then
        echo -e "${YELLOW}Warning: Old IP ($oldip) equals new IP ($newip). No DNS changes needed.${NC}"
    fi
    
    # Process /var/named/
    for domain in "${domains[@]}"; do
        local zonefile="/var/named/${domain}.db"
        local changed=0
        local output=""
        
        [[ ! -f "$zonefile" ]] && continue
        
        while IFS= read -r line || [[ -n "$line" ]]; do
            # Update serial (10 digits)
            if [[ "$line" =~ [[:space:]][0-9]{10}[[:space:]] ]]; then
                local serial=$(echo "$line" | grep -oP '[0-9]{10}')
                if [[ ${#serial} -eq 10 ]]; then
                    line="${line/$serial/$timestamp}"
                fi
            # Replace old IP with new one (except 127.0.0.1)
            elif [[ "$line" =~ [0-9]+\.[0-9]+\.[0-9]+\.[0-9]+ ]]; then
                if [[ ! "$line" =~ 127\.0\.0\.1 ]]; then
                    if [[ "$line" == *"$oldip"* ]]; then
                        line="${line//$oldip/$newip}"
                        changed=1
                    fi
                fi
            fi
            output+="$line"$'\n'
        done < "$zonefile"
        
        if [[ $changed -eq 1 ]]; then
            echo "Modifying $zonefile" >&2
            modified_list+=("$domain")
            echo -n "$output" > "$zonefile"
            ((count++))
        fi
    done
    
    # Process /var/named/chroot/var/named/ (if it exists)
    for domain in "${domains[@]}"; do
        local zonefile="/var/named/chroot/var/named/${domain}.db"
        local changed=0
        local output=""
        
        [[ ! -f "$zonefile" ]] && continue
        
        while IFS= read -r line || [[ -n "$line" ]]; do
            if [[ "$line" =~ [[:space:]][0-9]{10}[[:space:]] ]]; then
                local serial=$(echo "$line" | grep -oP '[0-9]{10}')
                if [[ ${#serial} -eq 10 ]]; then
                    line="${line/$serial/$timestamp}"
                fi
            elif [[ "$line" =~ [0-9]+\.[0-9]+\.[0-9]+\.[0-9]+ ]]; then
                if [[ ! "$line" =~ 127\.0\.0\.1 ]]; then
                    if [[ "$line" == *"$oldip"* ]]; then
                        line="${line//$oldip/$newip}"
                        changed=1
                    fi
                fi
            fi
            output+="$line"$'\n'
        done < "$zonefile"
        
        if [[ $changed -eq 1 ]]; then
            echo "Modifying $zonefile" >&2
            modified_list+=("$domain")
            echo -n "$output" > "$zonefile"
            ((count++))
        fi
    done
    
    if [[ $count -gt 0 ]]; then
        echo -e "${GREEN}DNS: $count domain(s) modified: ${modified_list[*]}${NC}"
        return 0
    else
        echo -e "${YELLOW}No domains contain $oldip.${NC}"
        return 0  # Does NOT return an error, just informs
    fi
}

# Change IP in httpd.conf
changeuseriphttp() {
    local user="$1"
    local newip="$2"
    local oldip="$3"
    local httpdconf="/usr/local/apache/conf/httpd.conf"
    local lockfile="/usr/local/apache/conf/httpd.conf.lock"
    
    echo -e "${BLUE}Changing IP in the apache config.${NC}"
    
    # Check lock file
    if [[ -e "$lockfile" ]]; then
        local lockpid=$(cat "$lockfile" 2>/dev/null || echo "")
        local loop=0
        
        echo "Lock file found, waiting..." >&2
        
        while [[ $loop -lt $RH_WAITFORUNLOCK && -e "/proc/$lockpid/exe" ]]; do
            ((loop++))
            echo "  waiting for file to unlock ($loop/$RH_WAITFORUNLOCK)..." >&2
            sleep 1
        done
        
        if [[ $loop -eq $RH_WAITFORUNLOCK && -e "/proc/$lockpid/exe" ]]; then
            local procinfo=$(cat "/proc/$lockpid/cmdline" 2>/dev/null | tr '\0' ' ')
            echo -e "${YELLOW}Warning: Lock held by PID $lockpid ($procinfo)${NC}" >&2
        fi
    fi
    
    # Create lock
    echo $$ > "$lockfile"
    
    # Process httpd.conf
    local in_vhost=0
    local is_user=0
    local vhost_buffer=()
    local output=()
    local servername=""
    local count=0
    local modified_list=()
    local line_num=0
    
    while IFS= read -r line || [[ -n "$line" ]]; do
        ((line_num++))
        
        if [[ $in_vhost -eq 1 ]]; then
            vhost_buffer+=("$line")
            
            if [[ "$line" =~ ^[[:space:]]*suPHP_UserGroup[[:space:]]+$user[[:space:]]+$user ]]; then
                is_user=1
            elif [[ "$line" =~ ^[[:space:]]*ServerName[[:space:]]+ ]]; then
                servername=$(echo "$line" | sed 's/^[[:space:]]*ServerName[[:space:]]\+//i; s/[[:space:]]*$//')
            elif [[ "$line" =~ ^[[:space:]]*\</VirtualHost ]]; then
                if [[ $is_user -eq 1 ]]; then
                    for vline in "${vhost_buffer[@]}"; do
                        # Replace IP in VirtualHost
                        if [[ "$vline" =~ ^[[:space:]]*\<VirtualHost[[:space:]]+[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+ ]]; then
                            # Extract IP and port
                            if [[ "$vline" =~ \<VirtualHost[[:space:]]+([0-9]+\.[0-9]+\.[0-9]+\.[0-9]+)(:[0-9]+)?\> ]]; then
                                local vhost_ip="${BASH_REMATCH[1]}"
                                local vhost_port="${BASH_REMATCH[2]}"
                                if [[ "$vhost_ip" == "$oldip" ]]; then
                                    vline="${vline//$vhost_ip/$newip}"
                                    modified_list+=("$servername")
                                    ((count++))
                                fi
                            fi
                        fi
                        output+=("$vline")
                    done
                else
                    output+=("${vhost_buffer[@]}")
                fi
                
                # Reset state
                vhost_buffer=()
                in_vhost=0
                is_user=0
                servername=""
            fi
        else
            if [[ "$line" =~ ^[[:space:]]*\<VirtualHost ]]; then
                vhost_buffer=("$line")
                in_vhost=1
            else
                output+=("$line")
            fi
        fi
    done < "$httpdconf"
    
    if [[ $count -gt 0 ]]; then
        echo "Writing to $httpdconf" >&2
        
        # Write new file
        printf "%s\n" "${output[@]}" > "$httpdconf"
        
        # Remove lock
        rm -f "$lockfile"
        
        echo -e "${GREEN}HTTPD: $count domain(s) modified: ${modified_list[*]}${NC}"
        return 0
    else
        rm -f "$lockfile"
        echo -e "${YELLOW}No VirtualHosts modified for user $user${NC}"
        return 0  # Does NOT return error
    fi
}

# Change IP in cPanel user files
changeuserfileip() {
    local user="$1"
    local newip="$2"
    local oldip="$3"
    local userfile="/var/cpanel/users/$user"
    local domains=($(getuserdomains "$user"))
    
    echo -e "${BLUE}Changing IP in the cPanel user files.${NC}"
    
    # Modify /var/cpanel/users/$user
    local output=""
    local ip_found=0
    while IFS= read -r line || [[ -n "$line" ]]; do
        if [[ "$line" =~ ^IP=[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
            output+="IP=$newip"$'\n'
            ip_found=1
            echo "IP updated in user file"
        else
            output+="$line"$'\n'
        fi
    done < "$userfile"
    
    if [[ $ip_found -eq 0 ]]; then
        echo -e "${YELLOW}Warning: IP= line not found in $userfile${NC}"
    fi
    
    echo -n "$output" > "$userfile"
    
    # Modify userdata files for each domain
    for domain in "${domains[@]}"; do
        local userdata="/var/cpanel/userdata/$user/$domain"
        
        [[ ! -f "$userdata" ]] && continue
        
        output=""
        local modified=0
        while IFS= read -r line || [[ -n "$line" ]]; do
            if [[ "$line" =~ ^ip:[[:space:]] ]]; then
                output+="ip: $newip"$'\n'
                modified=1
            else
                output+="$line"$'\n'
            fi
        done < "$userdata"
        
        if [[ $modified -eq 1 ]]; then
            echo -n "$output" > "$userdata"
            echo "Modified userdata for domain $domain"
        fi
    done
    
    # Modify SSL files (_SSL)
    for domain in "${domains[@]}"; do
        local ssl_userdata="/var/cpanel/userdata/$user/${domain}_SSL"
        
        [[ ! -f "$ssl_userdata" ]] && continue
        
        output=""
        local modified=0
        while IFS= read -r line || [[ -n "$line" ]]; do
            if [[ "$line" =~ ^ip:[[:space:]] ]]; then
                output+="ip: $newip"$'\n'
                modified=1
            else
                output+="$line"$'\n'
            fi
        done < "$ssl_userdata"
        
        if [[ $modified -eq 1 ]]; then
            echo -n "$output" > "$ssl_userdata"
            echo "Modified SSL userdata for domain $domain"
        fi
    done
}

# Change IP in /etc/userdatadomains (disabled in original)
changeuserdatafileip() {
    # In the original this function is empty (immediate return)
    # Kept for compatibility
    return 0
}

# Rebuild and restart services
rebuild() {
    local user="$1"
    
    echo -e "${BLUE}Reloading named configuration.${NC}"
    rndc reload 2>/dev/null || { echo "rndc failed, trying service reload..."; service named reload 2>/dev/null || true; }
    
    echo -e "${BLUE}Updating user data cache.${NC}"
    /scripts/updateuserdatacache --force "$user" 2>/dev/null || echo "updateuserdatacache failed (non-critical)"
    
    echo -e "${BLUE}Updating userdomains.${NC}"
    /scripts/updateuserdomains 2>/dev/null || echo "updateuserdomains failed (non-critical)"
    
    echo -e "${BLUE}Rebuilding httpd.conf${NC}"
    /scripts/rebuildhttpdconf 2>/dev/null || echo "rebuildhttpdconf failed (non-critical)"
    
    echo -e "${BLUE}Restarting apache.${NC}"
    /etc/init.d/httpd graceful 2>/dev/null || apachectl graceful 2>/dev/null || { echo "Apache graceful failed, trying restart..."; service httpd restart 2>/dev/null || true; }
}

# Help
show_help() {
    cat << 'EOF'
Usage: cp-chgacctip.sh username IP [y|n to reload/rebuild/restart]

Examples:
    ./cp-chgacctip.sh username 192.168.1.100
    ./cp-chgacctip.sh username 192.168.1.100 y    # With rebuild/restart

This script changes:
    1. DNS zone files (/var/named/*.db)
    2. Apache configuration (httpd.conf)
    3. cPanel user files (/var/cpanel/users/username)
    4. cPanel userdata files

Options:
    username    cPanel username
    IP          New dedicated IP address
    y           Optional: rebuild configs and restart services
    
EOF
}

# Main
main() {
    # Validate arguments
    if [[ $# -lt 2 ]]; then
        show_help
        exit 1
    fi
    
    local user="$1"
    local newip="$2"
    local rebuild_flag="${3:-n}"
    
    # Validate IP
    validate_ip "$newip"
    
    # Check if user exists
    [[ ! -f "/var/cpanel/users/$user" ]] && error_exit "User $user does not exist"
    
    # Get old IP
    local oldip=$(resuserip "$user")
    [[ -z "$oldip" ]] && error_exit "Cannot determine old IP address. Exiting."
    
    # Validate old IP
    validate_ip "$oldip"
    
    echo -e "${YELLOW}Changing account $user from $oldip to $newip${NC}"
    
    # If IPs are equal, warn but continue (Apache may still need adjustments)
    if [[ "$oldip" == "$newip" ]]; then
        echo -e "${YELLOW}Note: Old and new IP are the same. DNS will be skipped, but Apache/userdata will be checked.${NC}"
    fi
    
    # Execute changes (continue even if one "fails" because there is nothing to change)
    changeuseripnamed "$user" "$newip" "$oldip"
    changeuseriphttp "$user" "$newip" "$oldip"
    changeuserfileip "$user" "$newip" "$oldip"
    changeuserdatafileip "$user" "$newip" "$oldip"
    
    # Rebuild if requested
    if [[ "$rebuild_flag" == "y" || "$rebuild_flag" == "Y" ]]; then
        echo -e "${GREEN}Starting rebuild process...${NC}"
        rebuild "$user"
    fi
    
    echo -e "${GREEN}Done!${NC}"
}

# Execute
main "$@"