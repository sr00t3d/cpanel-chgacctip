# cPanel Change Account IP (`cp-chgacctip`)

Readme: [PT-BR](README-ptbr.md)

![License](https://img.shields.io/github/license/sr00t3d/cpanel-chgacctip) ![Shell Script](https://img.shields.io/badge/language-Bash-green.svg)

<img width="700" alt="cPanel Change Account IP" src="cp-chgacctip-cover.webp" />

A modern, defensive Bash utility to migrate a cPanel/WHM account to a new dedicated or shared IPv4 address cleanly across BIND9/Named zones, EasyApache 4/3 `httpd.conf`, `/var/cpanel/users/<user>`, and `/var/cpanel/userdata/<user>/*` (including `_SSL`), with automatic timestamped backups, one-command rollback, safe SOA serial increments, dry-run previews, and optional `whmapi1 setsiteip` delegation.

## Features (v2.0.0)

* **EasyApache 4 & 3 Support:** Auto-detects `/etc/apache2/conf/httpd.conf` (EA4) and `/usr/local/apache/conf/httpd.conf` (EA3), matching `SuexecUserGroup`, `AssignUserID`, `suPHP_UserGroup`, and `DocumentRoot /home*/<user>/`.
* **Safe SOA Serial Increment + `named-checkzone`:** Guarantees monotonic SOA serial updates (`max(YYYYMMDD01, current + 1)`), skips `127.0.0.1`, and validates modified zones with `named-checkzone`.
* **Automatic Backup & One-Command Rollback:** Backs up every touched file into `/var/backups/cp-chgacctip/<user>_<timestamp>/` before editing and restores everything cleanly with `--rollback <dir>`.
* **Preview & Inspection Modes:** Simulate every edit without modifying disk via `--dry-run`, inspect an account's current IP/zones/userdata via `--status <user>`, and emit structured JSON (`-o json`).
* **Optional Official WHM API Mode:** Pass `--mode whmapi` to delegate directly to `whmapi1 setsiteip`, or keep `--mode direct` (default) for low-level migrations even when `cpsrvd` is unavailable.
* **Lock Safety & Backward Compatibility:** Releases `httpd.conf.lock` via `trap` on exit/interrupt and retains legacy positional syntax `./cp-chgacctip.sh <user> <new_ip> [y|n]`.

## Prerequisites

* `bash` 4.0+
* Linux server with cPanel/WHM (`root` privileges)
* Standard coreutils (`awk`, `grep`, `sort`), optional `named-checkzone`, `rndc`, `whmapi1`

## Usage & Options

```text
cPanel Change Account IP (cp-chgacctip) v2.0.0
Safely switches a cPanel account IP across DNS zones, EasyApache 4/3, and cPanel userdata.

Usage:
  cp-chgacctip.sh [OPTIONS] <username> <new_ip>
  cp-chgacctip.sh <username> <new_ip> [y|n]     (legacy positional syntax)
  cp-chgacctip.sh --status <username>
  cp-chgacctip.sh --rollback <backup_dir>

Options:
  -r, --rebuild             Reload BIND9, rebuild userdata/httpd.conf, and restart Apache
  -n, --dry-run             Simulate all changes without modifying files or services
      --mode <direct|whmapi>
                            direct (default): edits DNS/Apache/userdata with backup & rollback
                            whmapi: delegates to official 'whmapi1 setsiteip'
      --no-backup           Skip automatic pre-change backup (not recommended)
      --status <user>       Inspect current IP, domains, zones, and userdata for an account
      --rollback <dir>      Restore all files from a previous backup directory
  -o, --output <table|json> Output summary format (default: table)
  -q, --quiet               Suppress progress messages
      --no-color            Disable ANSI colors
```

## Practical Examples

**Inspect current account IP, DNS zones, and userdata:**
```bash
sudo ./cp-chgacctip.sh --status labacct
```

**Simulate IP transition safely without touching files:**
```bash
sudo ./cp-chgacctip.sh --dry-run labacct 198.51.100.42
```

**Apply IP change with automatic backup and service rebuild:**
```bash
sudo ./cp-chgacctip.sh labacct 198.51.100.42 --rebuild
```

**Rollback to previous state from backup directory:**
```bash
sudo ./cp-chgacctip.sh --rollback /var/backups/cp-chgacctip/labacct_20261119_235138 --rebuild
```

## Real Output Example

```text
[->] cPanel Change Account IP v2.0.0 - labacct: 192.0.2.1 -> 198.51.100.42
[+] Updated DNS zone: /var/named/labtest.example.com.db (SOA: 2026111901 -> 2026111902)
[+] Updated /var/cpanel/users/labacct (IP=198.51.100.42)
[+] Updated userdata: /var/cpanel/userdata/labacct/labtest.example.com
[+] Updated userdata: /var/cpanel/userdata/labacct/labtest.example.com_SSL
================================================================================
 CP-CHGACCTIP v2.0.0 SUMMARY
================================================================================
 Account           : labacct
 IP Transition     : 192.0.2.1 -> 198.51.100.42
 Domains Detected  : 2 (labtest.example.com shop.labtest.example.com)
 DNS Zones Updated : 1
 Apache VHosts     : 0
 User/Userdata     : 3
 Services Rebuilt  : false
 Backup / Rollback : /var/backups/cp-chgacctip/labacct_20261119_235138
================================================================================
```

## Detailed Tutorial

Read the full walkthrough: [**Change Account IP on cPanel**](https://perciocastelo.com.br/blog/change-ip-account-on-cpanel.html)

## License

This project is licensed under the [Apache License 2.0](LICENSE).

---
Author: **Percio Castelo**  
Contact: [contato@perciocastelo.com.br](mailto:contato@perciocastelo.com.br)  
Website: [https://perciocastelo.com.br](https://perciocastelo.com.br)
