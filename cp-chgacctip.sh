#!/usr/bin/env bash
# ╔═══════════════════════════════════════════════════════════════════════════╗
# ║                                                                           ║
# ║   cPanel Change Account IP (cp-chgacctip) v2.0.0                          ║
# ║                                                                           ║
# ╠═══════════════════════════════════════════════════════════════════════════╣
# ║   Autor:   Percio Castelo                                                 ║
# ║   Contato: percio@evolya.com.br | contato@perciocastelo.com.br            ║
# ║   Web:     https://perciocastelo.com.br                                   ║
# ║                                                                           ║
# ║   Função:  Safely migrates a cPanel account IP across BIND9/Named zones   ║
# ║            (with safe SOA increment), EasyApache 4/3 httpd.conf,          ║
# ║            /var/cpanel/users & userdata (+ SSL), with automatic backups,  ║
# ║            rollback, dry-run, and optional whmapi1 integration.           ║
# ╚═══════════════════════════════════════════════════════════════════════════╝

set -uo pipefail
export LC_ALL=C

readonly VERSION="2.0.0"
readonly SCRIPT_NAME="$(basename "$0")"
readonly BACKUP_ROOT="${CP_CHGACCTIP_BACKUP_DIR:-/var/backups/cp-chgacctip}"
readonly LOCK_WAIT_SEC=10

# =============================================================================
# Defaults
# =============================================================================
ACTION="change"          # change | status | rollback
TARGET_USER=""
NEW_IP=""
ROLLBACK_DIR=""
MODE="direct"            # direct | whmapi
REBUILD=false
DRY_RUN=false
NO_BACKUP=false
OUTPUT_FORMAT="table"    # table | json
NO_COLOR=false
QUIET=false

ACTIVE_LOCKFILE=""
cleanup() {
    if [[ -n "$ACTIVE_LOCKFILE" && -f "$ACTIVE_LOCKFILE" ]]; then
        local owner_pid
        owner_pid=$(cat "$ACTIVE_LOCKFILE" 2>/dev/null || true)
        if [[ "$owner_pid" == "$$" ]]; then
            rm -f "$ACTIVE_LOCKFILE"
        fi
    fi
}
trap cleanup EXIT INT TERM

# =============================================================================
# Colors
# =============================================================================
C_RESET=""
C_BOLD=""
C_RED=""
C_GREEN=""
C_YELLOW=""
C_CYAN=""
C_DIM=""

init_colors() {
    if [[ "$NO_COLOR" == false && "$OUTPUT_FORMAT" == "table" && -t 1 ]]; then
        C_RESET=$'\033[0m'
        C_BOLD=$'\033[1m'
        C_DIM=$'\033[2m'
        C_RED=$'\033[0;31m'
        C_GREEN=$'\033[0;32m'
        C_YELLOW=$'\033[0;33m'
        C_CYAN=$'\033[0;36m'
    fi
}

log_info() { [[ "$QUIET" == false && "$OUTPUT_FORMAT" == "table" ]] && echo -e "${C_CYAN}[→]${C_RESET} $*" >&2; }
log_ok()   { [[ "$QUIET" == false && "$OUTPUT_FORMAT" == "table" ]] && echo -e "${C_GREEN}[+]${C_RESET} $*" >&2; }
log_warn() { [[ "$QUIET" == false ]] && echo -e "${C_YELLOW}[!]${C_RESET} $*" >&2; }
log_err()  { echo -e "${C_RED}[✗] Error:${C_RESET} $*" >&2; }

# =============================================================================
# Help
# =============================================================================
show_help() {
    cat <<EOF
cPanel Change Account IP (cp-chgacctip) v${VERSION}
Safely switches a cPanel account IP across DNS zones, EasyApache 4/3, and cPanel userdata.

Usage:
  ${SCRIPT_NAME} [OPTIONS] <username> <new_ip>
  ${SCRIPT_NAME} <username> <new_ip> [y|n]     (legacy positional syntax)
  ${SCRIPT_NAME} --status <username>
  ${SCRIPT_NAME} --rollback <backup_dir>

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
  -V, --version             Show version and exit
  -h, --help                Show this help message and exit

Examples:
  ${SCRIPT_NAME} --dry-run myuser 198.51.100.42
  ${SCRIPT_NAME} myuser 198.51.100.42 --rebuild
  ${SCRIPT_NAME} myuser 198.51.100.42 y
  ${SCRIPT_NAME} --status myuser
  ${SCRIPT_NAME} --rollback /var/backups/cp-chgacctip/myuser_20261119_225000
EOF
}

# =============================================================================
# Argument Parser
# =============================================================================
parse_args() {
    local pos=()
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -r|--rebuild)      REBUILD=true; shift ;;
            -n|--dry-run)      DRY_RUN=true; shift ;;
            --mode)            [[ $# -lt 2 ]] && { log_err "$1 requires a value"; exit 1; }; MODE="$2"; shift 2 ;;
            --no-backup)       NO_BACKUP=true; shift ;;
            --status)          [[ $# -lt 2 ]] && { log_err "$1 requires a username"; exit 1; }; ACTION="status"; TARGET_USER="$2"; shift 2 ;;
            --rollback)        [[ $# -lt 2 ]] && { log_err "$1 requires a backup dir"; exit 1; }; ACTION="rollback"; ROLLBACK_DIR="$2"; shift 2 ;;
            -o|--output)       [[ $# -lt 2 ]] && { log_err "$1 requires a value"; exit 1; }; OUTPUT_FORMAT="$2"; shift 2 ;;
            -q|--quiet)        QUIET=true; shift ;;
            --no-color)        NO_COLOR=true; shift ;;
            -V|--version)      echo "cp-chgacctip v${VERSION}"; exit 0 ;;
            -h|-H|--help)      show_help; exit 0 ;;
            -*)                log_err "Unknown option: $1 (use --help)"; exit 1 ;;
            *)                 pos+=("$1"); shift ;;
        esac
    done

    case "$OUTPUT_FORMAT" in
        table|json) ;;
        *) log_err "--output must be table or json (got: $OUTPUT_FORMAT)"; exit 1 ;;
    esac
    case "$MODE" in
        direct|whmapi) ;;
        *) log_err "--mode must be direct or whmapi (got: $MODE)"; exit 1 ;;
    esac

    if [[ "$ACTION" == "change" ]]; then
        if [[ ${#pos[@]} -lt 2 ]]; then
            show_help
            exit 1
        fi
        TARGET_USER="${pos[0]}"
        NEW_IP="${pos[1]}"
        if [[ ${#pos[@]} -ge 3 ]]; then
            case "${pos[2]}" in
                y|Y|yes|YES|1) REBUILD=true ;;
                n|N|no|NO|0)   REBUILD=false ;;
                *) log_err "Invalid 3rd positional argument '${pos[2]}' (expected y or n)"; exit 1 ;;
            esac
        fi
    fi
}

# =============================================================================
# Validation & Detection Helpers
# =============================================================================
validate_ip() {
    local ip="$1"
    if [[ ! "$ip" =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]]; then
        log_err "Invalid IPv4 address: '${ip}'"
        exit 1
    fi
    local o
    IFS='.' read -r -a octets <<< "$ip"
    for o in "${octets[@]}"; do
        if (( 10#$o > 255 )); then
            log_err "Invalid IPv4 octet '${o}' in '${ip}'"
            exit 1
        fi
    done
}

detect_httpd_conf() {
    if [[ -f "/etc/apache2/conf/httpd.conf" ]]; then
        echo "/etc/apache2/conf/httpd.conf"
    elif [[ -f "/usr/local/apache/conf/httpd.conf" ]]; then
        echo "/usr/local/apache/conf/httpd.conf"
    else
        echo ""
    fi
}

get_user_ip() {
    local user="$1"
    local uf="/var/cpanel/users/${user}"
    [[ -f "$uf" ]] || { log_err "cPanel user file not found: ${uf}"; exit 1; }
    awk -F= '/^IP=/{gsub(/\r/,"",$2); print $2; exit}' "$uf"
}

get_user_domains() {
    local user="$1"
    local uf="/var/cpanel/users/${user}"
    [[ -f "$uf" ]] || { log_err "cPanel user file not found: ${uf}"; exit 1; }
    awk -F= '/^X?DNS[0-9]*=/{gsub(/\r/,"",$2); if ($2 != "") print $2}' "$uf" | sort -u
}

next_soa_serial() {
    local current="$1"
    local today_base
    today_base="$(date +%Y%m%d)01"
    if [[ "$current" =~ ^[0-9]{10}$ ]] && (( 10#$current >= 10#$today_base )); then
        echo $(( 10#$current + 1 ))
    else
        echo "$today_base"
    fi
}

backup_file() {
    local src="$1"
    local bdir="$2"
    [[ "$DRY_RUN" == true || "$NO_BACKUP" == true || ! -f "$src" ]] && return 0
    local rel="${src#/}"
    mkdir -p "${bdir}/$(dirname "$rel")"
    cp -a "$src" "${bdir}/${rel}"
}

# =============================================================================
# Status Command
# =============================================================================
cmd_status() {
    local user="$1"
    local uf="/var/cpanel/users/${user}"
    [[ -f "$uf" ]] || { log_err "cPanel user '${user}' not found (${uf})"; exit 1; }

    local cur_ip httpd_conf
    cur_ip=$(get_user_ip "$user")
    httpd_conf=$(detect_httpd_conf)
    local domains=()
    while IFS= read -r d; do [[ -n "$d" ]] && domains+=("$d"); done < <(get_user_domains "$user")

    echo "================================================================================"
    echo " CP-CHGACCTIP v${VERSION} - ACCOUNT STATUS: ${user}"
    echo "================================================================================"
    echo " cPanel User : ${user}"
    echo " Current IP  : ${cur_ip:-unknown}"
    echo " Apache Conf : ${httpd_conf:-not found}"
    echo " Domains (${#domains[@]}) : ${domains[*]:-(none)}"
    echo "--------------------------------------------------------------------------------"
    local d zf ud
    for d in "${domains[@]}"; do
        zf="/var/named/${d}.db"
        ud="/var/cpanel/userdata/${user}/${d}"
        local z_st="missing" u_st="missing"
        [[ -f "$zf" ]] && z_st="present"
        [[ -f "$ud" ]] && u_st=$(awk '/^ip:/{print $2; exit}' "$ud" 2>/dev/null || echo "present")
        printf "  %-32s | DNS: %-8s | Userdata IP: %s\n" "$d" "$z_st" "$u_st"
    done
    echo "================================================================================"
}

# =============================================================================
# Rollback Command
# =============================================================================
cmd_rollback() {
    local bdir="$1"
    if [[ ! -d "$bdir" ]]; then
        log_err "Backup directory not found: ${bdir}"
        exit 1
    fi
    if [[ $EUID -ne 0 ]]; then
        log_err "--rollback requires root privileges."
        exit 1
    fi

    local restored=0 f rel dst
    while IFS= read -r -d '' f; do
        rel="${f#${bdir}/}"
        [[ "$rel" == "manifest.txt" ]] && continue
        dst="/${rel}"
        if [[ "$DRY_RUN" == true ]]; then
            log_info "[DRY-RUN] Would restore: ${dst}"
        else
            mkdir -p "$(dirname "$dst")"
            cp -a "$f" "$dst"
            log_ok "Restored: ${dst}"
        fi
        ((restored++))
    done < <(find "$bdir" -type f -print0)

    log_ok "Rollback complete (${restored} file(s) processed from ${bdir})."
    if [[ "$REBUILD" == true && "$DRY_RUN" == false ]]; then
        rebuild_services ""
    fi
}

# =============================================================================
# Core IP Update Steps
# =============================================================================
DNS_MODIFIED=0
HTTPD_MODIFIED=0
USERDATA_MODIFIED=0
BACKUP_DIR=""

update_dns_zones() {
    local user="$1" oldip="$2" newip="$3"
    shift 3
    local domains=("$@")

    if [[ "$oldip" == "$newip" ]]; then
        log_warn "Old IP (${oldip}) equals new IP (${newip}); skipping DNS zone edits."
        return 0
    fi

    local base_dir d zf
    for base_dir in /var/named /var/named/chroot/var/named; do
        [[ -d "$base_dir" ]] || continue
        for d in "${domains[@]}"; do
            zf="${base_dir}/${d}.db"
            [[ -f "$zf" ]] || continue

            if ! grep -qF "$oldip" "$zf"; then
                continue
            fi

            if [[ "$DRY_RUN" == true ]]; then
                log_info "[DRY-RUN] Would update DNS zone: ${zf} (${oldip} -> ${newip} + SOA bump)"
                ((DNS_MODIFIED++))
                continue
            fi

            backup_file "$zf" "$BACKUP_DIR"

            local cur_serial new_serial
            cur_serial=$(grep -oE '[[:space:]][0-9]{10}[[:space:]]' "$zf" | head -n 1 | tr -d '[:space:]' || true)
            new_serial=$(next_soa_serial "$cur_serial")

            awk -v oldip="$oldip" -v newip="$newip" -v cser="$cur_serial" -v nser="$new_serial" '
            {
                if (cser != "" && index($0, cser) > 0 && !ser_done) {
                    sub(cser, nser, $0)
                    ser_done = 1
                } else if (index($0, oldip) > 0 && index($0, "127.0.0.1") == 0) {
                    gsub(oldip, newip, $0)
                }
                print
            }' "$zf" > "${zf}.tmp.$$" && mv "${zf}.tmp.$$" "$zf"

            if command -v named-checkzone >/dev/null 2>&1; then
                if ! named-checkzone "$d" "$zf" >/dev/null 2>&1; then
                    log_warn "named-checkzone reported a warning on ${zf}; check zone syntax."
                fi
            fi

            log_ok "Updated DNS zone: ${zf} (SOA: ${cur_serial:-n/a} -> ${new_serial})"
            ((DNS_MODIFIED++))
        done
    done
}

update_httpd_conf() {
    local user="$1" oldip="$2" newip="$3"
    local httpd_conf
    httpd_conf=$(detect_httpd_conf)

    if [[ -z "$httpd_conf" ]]; then
        log_warn "Apache httpd.conf not found (checked EA4 and EA3 paths); skipping Apache edit."
        return 0
    fi

    local lockfile="${httpd_conf}.lock"
    if [[ "$DRY_RUN" == false ]]; then
        local waited=0
        while [[ -e "$lockfile" && $waited -lt $LOCK_WAIT_SEC ]]; do
            local lpid
            lpid=$(cat "$lockfile" 2>/dev/null || true)
            [[ -n "$lpid" && -d "/proc/${lpid}" ]] || break
            ((waited++))
            sleep 1
        done
        echo "$$" > "$lockfile"
        ACTIVE_LOCKFILE="$lockfile"
    fi

    local tmp_out
    tmp_out=$(mktemp "${TMPDIR:-/tmp}/cp-httpd.XXXXXX")

    local count
    count=$(awk -v user="$user" -v oldip="$oldip" -v newip="$newip" -v out="$tmp_out" '
    BEGIN { in_vh = 0; is_u = 0; nbuf = 0; mods = 0 }
    {
        if (in_vh == 0) {
            if ($0 ~ /^[[:space:]]*<VirtualHost[[:space:]]/) {
                in_vh = 1; is_u = 0; nbuf = 1; buf[1] = $0
            } else {
                print $0 > out
            }
        } else {
            nbuf++; buf[nbuf] = $0
            if ($0 ~ ("^[[:space:]]*(suPHP_UserGroup|SuexecUserGroup|AssignUserID)[[:space:]]+" user "[[:space:]]+" user) ||
                $0 ~ ("^[[:space:]]*DocumentRoot[[:space:]]+/home[0-9]*/" user "/")) {
                is_u = 1
            }
            if ($0 ~ /^[[:space:]]*<\/VirtualHost>/) {
                if (is_u == 1 && index(buf[1], oldip) > 0) {
                    gsub(oldip, newip, buf[1])
                    mods++
                }
                for (i = 1; i <= nbuf; i++) print buf[i] > out
                in_vh = 0; is_u = 0; nbuf = 0
            }
        }
    }
    END {
        for (i = 1; i <= nbuf; i++) print buf[i] > out
        close(out)
        print mods
    }' "$httpd_conf")

    if (( count > 0 )); then
        if [[ "$DRY_RUN" == true ]]; then
            log_info "[DRY-RUN] Would update ${count} VirtualHost(s) in ${httpd_conf}"
        else
            backup_file "$httpd_conf" "$BACKUP_DIR"
            cp "$tmp_out" "$httpd_conf"
            log_ok "Updated ${count} VirtualHost(s) in ${httpd_conf}"
        fi
        HTTPD_MODIFIED="$count"
    else
        log_info "No matching VirtualHosts for '${user}' (${oldip}) in ${httpd_conf}."
    fi

    rm -f "$tmp_out"
    if [[ -n "$ACTIVE_LOCKFILE" ]]; then
        rm -f "$ACTIVE_LOCKFILE"
        ACTIVE_LOCKFILE=""
    fi
}

update_cpanel_user_files() {
    local user="$1" oldip="$2" newip="$3"
    shift 3
    local domains=("$@")
    local uf="/var/cpanel/users/${user}"

    if [[ "$DRY_RUN" == true ]]; then
        log_info "[DRY-RUN] Would update IP=${newip} in ${uf}"
        ((USERDATA_MODIFIED++))
    else
        backup_file "$uf" "$BACKUP_DIR"
        awk -v newip="$newip" '
            /^IP=/ { print "IP=" newip; found=1; next }
            { print }
            END { if (!found) print "IP=" newip }
        ' "$uf" > "${uf}.tmp.$$" && mv "${uf}.tmp.$$" "$uf"
        log_ok "Updated ${uf} (IP=${newip})"
        ((USERDATA_MODIFIED++))
    fi

    local d ud
    for d in "${domains[@]}"; do
        for ud in "/var/cpanel/userdata/${user}/${d}" "/var/cpanel/userdata/${user}/${d}_SSL"; do
            [[ -f "$ud" ]] || continue
            if [[ "$DRY_RUN" == true ]]; then
                log_info "[DRY-RUN] Would update ip: ${newip} in ${ud}"
                ((USERDATA_MODIFIED++))
            else
                backup_file "$ud" "$BACKUP_DIR"
                awk -v newip="$newip" '
                    /^ip:[[:space:]]/ { print "ip: " newip; next }
                    { print }
                ' "$ud" > "${ud}.tmp.$$" && mv "${ud}.tmp.$$" "$ud"
                log_ok "Updated userdata: ${ud}"
                ((USERDATA_MODIFIED++))
            fi
        done
    done
}

rebuild_services() {
    local user="$1"
    if [[ "$DRY_RUN" == true ]]; then
        log_info "[DRY-RUN] Would reload named, update userdata cache, rebuild httpd.conf, and restart Apache."
        return 0
    fi

    log_info "Reloading BIND9/Named..."
    rndc reload >/dev/null 2>&1 || systemctl reload named >/dev/null 2>&1 || service named reload >/dev/null 2>&1 || log_warn "named reload skipped (service inactive)"

    if [[ -x /scripts/updateuserdatacache && -n "$user" ]]; then
        log_info "Updating userdata cache for ${user}..."
        /scripts/updateuserdatacache --force "$user" >/dev/null 2>&1 || log_warn "updateuserdatacache returned non-zero"
    fi
    if [[ -x /scripts/updateuserdomains ]]; then
        log_info "Updating /etc/userdomains..."
        /scripts/updateuserdomains >/dev/null 2>&1 || log_warn "updateuserdomains returned non-zero"
    fi
    if [[ -x /scripts/rebuildhttpdconf ]]; then
        log_info "Rebuilding httpd.conf..."
        /scripts/rebuildhttpdconf >/dev/null 2>&1 || log_warn "rebuildhttpdconf returned non-zero"
    fi

    log_info "Gracefully restarting Apache..."
    /scripts/restartsrv_httpd --graceful >/dev/null 2>&1 || apachectl graceful >/dev/null 2>&1 || systemctl reload httpd >/dev/null 2>&1 || log_warn "Apache reload skipped (service inactive)"
}

# =============================================================================
# Main
# =============================================================================
main() {
    parse_args "$@"
    init_colors

    case "$ACTION" in
        status)
            cmd_status "$TARGET_USER"
            exit 0 ;;
        rollback)
            cmd_rollback "$ROLLBACK_DIR"
            exit 0 ;;
    esac

    if [[ $EUID -ne 0 && "$DRY_RUN" == false ]]; then
        log_err "Root privileges are required to modify cPanel account IPs (use sudo or --dry-run)."
        exit 1
    fi

    validate_ip "$NEW_IP"

    local old_ip
    old_ip=$(get_user_ip "$TARGET_USER")
    [[ -n "$old_ip" ]] || { log_err "Could not determine current IP for '${TARGET_USER}'."; exit 1; }
    validate_ip "$old_ip"

    local domains=()
    while IFS= read -r d; do [[ -n "$d" ]] && domains+=("$d"); done < <(get_user_domains "$TARGET_USER")

    if [[ "$MODE" == "whmapi" ]]; then
        if ! command -v whmapi1 >/dev/null 2>&1; then
            log_err "whmapi1 binary not found; use --mode direct."
            exit 1
        fi
        if [[ "$DRY_RUN" == true ]]; then
            log_info "[DRY-RUN] Would run: whmapi1 setsiteip ip=${NEW_IP} user=${TARGET_USER}"
            exit 0
        fi
        log_info "Delegating IP change to official whmapi1 setsiteip..."
        whmapi1 setsiteip "ip=${NEW_IP}" "user=${TARGET_USER}"
        exit $?
    fi

    if [[ "$DRY_RUN" == false && "$NO_BACKUP" == false ]]; then
        BACKUP_DIR="${BACKUP_ROOT}/${TARGET_USER}_$(date +%Y%m%d_%H%M%S)"
        mkdir -p "$BACKUP_DIR"
        printf "user=%s\nold_ip=%s\nnew_ip=%s\ndate=%s\n" "$TARGET_USER" "$old_ip" "$NEW_IP" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" > "${BACKUP_DIR}/manifest.txt"
    fi

    local dry_tag=""
    [[ "$DRY_RUN" == true ]] && dry_tag=" [DRY-RUN]"
    log_info "cPanel Change Account IP v${VERSION} - ${TARGET_USER}: ${old_ip} -> ${NEW_IP}${dry_tag}"

    update_dns_zones "$TARGET_USER" "$old_ip" "$NEW_IP" "${domains[@]}"
    update_httpd_conf "$TARGET_USER" "$old_ip" "$NEW_IP"
    update_cpanel_user_files "$TARGET_USER" "$old_ip" "$NEW_IP" "${domains[@]}"

    if [[ "$REBUILD" == true ]]; then
        rebuild_services "$TARGET_USER"
    fi

    if [[ "$OUTPUT_FORMAT" == "json" ]]; then
        cat <<EOF
{
  "version": "${VERSION}",
  "user": "${TARGET_USER}",
  "old_ip": "${old_ip}",
  "new_ip": "${NEW_IP}",
  "dry_run": ${DRY_RUN},
  "rebuild": ${REBUILD},
  "domains_count": ${#domains[@]},
  "dns_zones_modified": ${DNS_MODIFIED},
  "httpd_vhosts_modified": ${HTTPD_MODIFIED},
  "userdata_files_modified": ${USERDATA_MODIFIED},
  "backup_dir": "${BACKUP_DIR}"
}
EOF
    else
        local dry_hdr=""
        [[ "$DRY_RUN" == true ]] && dry_hdr=" (DRY-RUN)"
        echo "================================================================================"
        echo " CP-CHGACCTIP v${VERSION} SUMMARY${dry_hdr}"
        echo "================================================================================"
        echo " Account           : ${TARGET_USER}"
        echo " IP Transition     : ${old_ip} -> ${NEW_IP}"
        echo " Domains Detected  : ${#domains[@]} (${domains[*]:-none})"
        echo " DNS Zones Updated : ${DNS_MODIFIED}"
        echo " Apache VHosts     : ${HTTPD_MODIFIED}"
        echo " User/Userdata     : ${USERDATA_MODIFIED}"
        echo " Services Rebuilt  : ${REBUILD}"
        [[ -n "$BACKUP_DIR" ]] && echo " Backup / Rollback : ${BACKUP_DIR}"
        echo "================================================================================"
    fi
}

main "$@"
