# cPanel Change Account IP

Readme: [BR](README-ptbr.md)

![License](https://img.shields.io/github/license/sr00t3d/cpanel-chgacctip) ![Shell Script](https://img.shields.io/badge/language-Bash-green.svg)

<img width="700" src="cp-chgacctip-cover.webp" />

> **Bash rewrite of the original Perl chgacctip utility by HostGator**

A Bash script to change the dedicated IP address of a cPanel account, updating DNS zones, Apache configuration, and cPanel user data files.

## About

This project is a **Bash rewrite** of the original Perl script `chgacctip` created by **HostGator.com, LLC** in 2012. The script automates the complex process of changing a cPanel account's dedicated IP address across multiple system files.

### Why a Bash Rewrite?

- **No Perl dependencies** - Uses standard Unix tools
- **Easier debugging** - Simpler code flow
- **Better error handling** - Continues operation even if one component has nothing to change
- **Same functionality** - 100% compatible with original behavior

## Original Reference

```perl
#!/usr/bin/perl
# chgacctip
# changes an account to specified IP
# https://gatorwiki.hostgator.com/Admin/ChgAcctIP 
# http://git.toolbox.hostgator.com/chgacctip 
# Please submit all bug reports at bugs.hostgator.com
#
# (C) 2012 - HostGator.com, LLC
```

**Original Author**: HostGator.com, LLC  
**Original Date**: 2012  
**Original Purpose**: Change dedicated IP of cPanel accounts

## Features

| Feature | Description | Original | This Version |
|---------|-------------|----------|--------------|
| Change DNS zones | Update BIND zone files | ✅ | ✅ |
| Change Apache IP | Update httpd.conf VirtualHosts | ✅ | ✅ |
| Update cPanel user file | Change IP in /var/cpanel/users/ | ✅ | ✅ |
| Update userdata files | Change IP in /var/cpanel/userdata/ | ✅ | ✅ |
| Handle SSL domains | Update _SSL userdata files | ✅ | ✅ |
| Update DNS serial | Increment SOA serial | ✅ | ✅ |
| File locking | Prevent concurrent Apache edits | ✅ | ✅ |
| Rebuild services | Optional rndc reload + Apache restart | ✅ | ✅ |
| Continue on "failure" | Don't stop if DNS already correct | ❌ | ✅ |

## Requirements

- **Bash** 4.0+
- **cPanel/WHM** server
- Root access (modifies system files)
- Standard Unix tools: `grep`, `sed`, `date`, `cat`

## Installation

```bash
# Clone or download
curl -O https://raw.githubusercontent.com/sr00t3d/cpanel-chgacctip/refs/heads/main/chgacctip.sh

# Make executable
chmod +x chgacctip.sh

# Optional: move to PATH
sudo mv chgacctip.sh /usr/local/bin/chgacctip
```

## Usage

```bash
chgacctip.sh username NEW_IP [y|n]
```

### Arguments

| Argument | Description | Required | Default |
|----------|-------------|----------|---------|
| `username` | cPanel account username | Yes | - |
| `NEW_IP` | New dedicated IP address | Yes | - |
| `y` or `n` | Rebuild/restart services | No | `n` |

## Examples

### 1. Change IP (Without Rebuild)

Change IP in all configuration files without restarting services:

```bash
./chgacctip.sh dominio123 192.168.1.100
```

**Output:**
```bash
Changing account dominio123 from 51.79.52.232 to 192.168.1.100
Changing IP in named.
DNS: 2 domain(s) modified: dominio123.com.br dominio123.net
Changing IP in the apache config.
HTTPD: 2 domain(s) modified: dominio123.com.br dominio123.net
Changing IP in the cPanel user files.
IP updated in user file
Modified userdata for domain dominio123.com.br
Modified userdata for domain dominio123.net
Modified SSL userdata for domain dominio123.com.br
Done!
```

### 2. Change IP (With Rebuild)

Change IP and restart all services:

```bash
./chgacctip.sh dominio123 192.168.1.100 y
```

**Output:**
```bash
Changing account dominio123 from 51.79.52.232 to 192.168.1.100
Changing IP in named.
DNS: 2 domain(s) modified: dominio123.com.br dominio123.net
Changing IP in the apache config.
HTTPD: 2 domain(s) modified: dominio123.com.br dominio123.net
Changing IP in the cPanel user files.
IP updated in user file
Modified userdata for domain dominio123.com.br
Modified SSL userdata for domain dominio123.com.br
Starting rebuild process...
Reloading named configuration.
Updating user data cache.
Updating userdomains.
Rebuilding httpd.conf
Restarting apache.
Done!
```

### 3. IP Already Correct (Edge Case)

If the IP is already correct, DNS is skipped but Apache is still checked:

```bash
./chgacctip.sh dominio123 51.79.52.232
```

**Output:**
```bash
Changing account dominio123 from 51.79.52.232 to 51.79.52.232
Note: Old and new IP are the same. DNS will be skipped, but Apache/userdata will be checked.
Changing IP in named.
No domains contain 51.79.52.232.
Changing IP in the apache config.
HTTPD: 2 domain(s) modified: dominio123.com.br dominio123.net
Changing IP in the cPanel user files.
IP updated in user file
Modified userdata for domain dominio123.com.br
Done!
```

## What It Changes

### 1. DNS Zone Files (`/var/named/`)

Updates A records and increments SOA serial:

```bash
# Before
example.com.    14400   IN  A   192.168.1.100
2024010101      ; Serial

# After
example.com.    14400   IN  A   192.168.1.200
2024030312      ; Serial (timestamp updated)
```

Also checks `/var/named/chroot/var/named/` if exists.

### 2. Apache Configuration (`/usr/local/apache/conf/httpd.conf`)

Updates VirtualHost directives:

```apache
# Before
<VirtualHost 192.168.1.100:80>
    ServerName example.com
    suPHP_UserGroup dominio123 dominio123
    ...
</VirtualHost>

# After
<VirtualHost 192.168.1.200:80>
    ServerName example.com
    suPHP_UserGroup dominio123 dominio123
    ...
</VirtualHost>
```

### 3. cPanel User File (`/var/cpanel/users/username`)

Updates main IP:

```bash
# Before
IP=192.168.1.100

# After
IP=192.168.1.200
```

### 4. Userdata Files (`/var/cpanel/userdata/username/`)

Updates per-domain configuration:

```yaml
# /var/cpanel/userdata/username/example.com
# Before
ip: 192.168.1.100

# After
ip: 192.168.1.200
```

Also updates SSL versions (`example.com_SSL`).

## Comparison with Original

| Aspect | Perl Original | Bash Version |
|--------|---------------|--------------|
| File operations | `open`, `print`, `close` | `while read`, `echo`, redirection |
| String substitution | `s/old/new/g` | `${var//old/new}` |
| Arrays | `@array` | `array=()` |
| Regex matching | `=~ /regex/` | `[[ =~ ]]` |
| DNS serial update | Perl regex | Bash pattern substitution |
| File locking | Manual PID tracking | Similar with `$$` |
| Error handling | Stops on any error | Continues if component has no changes |
| Apache parsing | State machine | State machine with flags |

## Safety Features

### File Locking

Prevents concurrent edits to `httpd.conf`:

```bash
Lock file found, waiting...
  waiting for file to unlock (1/10)...
  waiting for file to unlock (2/10)...
```

### IP Validation

Validates both old and new IP addresses:

```bash
Error: Not a valid IP address. Exiting.
Error: Invalid IP octet: 256
```

### Backup Behavior

The script modifies files **in place**. It is recommended to backup before running:

```bash
# Backup DNS zones
cp -a /var/named/*.db /backup/named/

# Backup Apache config
cp /usr/local/apache/conf/httpd.conf /backup/httpd.conf.bak

# Backup cPanel files
cp -a /var/cpanel/users/username /backup/
cp -a /var/cpanel/userdata/username /backup/
```

## Troubleshooting

### "User does not exist"
```bash
Error: User dominio123 does not exist
```
Verify the username exists in `/var/cpanel/users/`.

### "Cannot determine old IP address"
The user file may be corrupted or missing the `IP=` line.

### "No domains contain X.X.X.X"
This is **not an error** - it means the DNS zones already have the correct IP or don't contain the old IP.

### Apache lock file stuck
If the lock file persists:
```bash
rm -f /usr/local/apache/conf/httpd.conf.lock
```

### Services fail to restart
Check individual services:
```bash
rndc reload                    # DNS
/scripts/rebuildhttpdconf      # Apache config
/etc/init.d/httpd graceful     # Apache
```

## Important Notes

1. **Always test first** on a non-production account
2. **Backup all files** before running
3. **Run as root** (required for file modifications)
4. **DNS propagation** takes time (TTL dependent)
5. **Apache graceful restart** keeps connections alive during switch

## Credits

- **Original Author**: HostGator.com, LLC
- **Original Date**: 2012
- **Bash Rewrite**: 2026
- **Purpose**: System administration tool for cPanel/WHM servers

## Links

- Original HostGator Wiki: `https://gatorwiki.hostgator.com/Admin/ChgAcctIP`
- Original Repository: `http://git.toolbox.hostgator.com/chgacctip`

## Legal Notice

> [!WARNING]
> This software is provided "as is." Always ensure you have explicit permission before executing it. The author is not responsible for any misuse, legal consequences, or data impact caused by this tool.

## Detailed Tutorial

For a complete, step-by-step guide, check out my full article:

👉 [**Change IP Account on cPanel**](https://perciocastelo.com.br/blog/change-ip-account-on-cpanel.html)

## License

This project is licensed under the **GNU General Public License v3.0**. See the [LICENSE](LICENSE) file for more details.

---

**Note**: This is an unofficial rewrite and not supported/sponsored by HostGator.