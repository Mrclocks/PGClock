#!/usr/bin/env bash
#
# PGClock Installer for Pasarguard
# https://github.com/Mrclocks/PGClock
#
# Installs PGClock Lite / PGClock / PGClock Plus / PGClock Pro either on the
# Pasarguard server, or builds a ready-to-upload package for shared hosting.
#
set -euo pipefail

readonly SCRIPT_VERSION="1.7.0"
readonly TARGET_DIR="/var/lib/pasarguard/templates/subscription"
readonly TARGET_FILE="${TARGET_DIR}/index.html"
readonly ENV_FILE="/opt/pasarguard/.env"
readonly RAW_BASE="https://raw.githubusercontent.com/Mrclocks"
readonly INSTALLER_RAW="${RAW_BASE}/PGClock/main/install.sh"

# When run via "curl | bash", stdin is the pipe — re-download and run from a real file.
if [[ ! -t 0 ]] && [[ -z "${PGCLOCK_INSTALL_REEXEC:-}" ]]; then
  tmpfile="$(mktemp /tmp/pgclock-install-XXXXXX.sh)"
  if command -v curl >/dev/null 2>&1; then
    curl -fsSL "${INSTALLER_RAW}?t=$(date +%s)" -o "$tmpfile" || { rm -f "$tmpfile"; echo "Download failed." >&2; exit 1; }
  else
    wget -qO "$tmpfile" "${INSTALLER_RAW}?t=$(date +%s)" || { rm -f "$tmpfile"; echo "Download failed." >&2; exit 1; }
  fi
  chmod 700 "$tmpfile"
  status=0
  PGCLOCK_INSTALL_REEXEC=1 bash "$tmpfile" "$@" || status=$?
  rm -f "$tmpfile"
  exit "$status"
fi

if [[ -t 1 ]]; then
  readonly C_RESET='\033[0m'
  readonly C_BOLD='\033[1m'
  readonly C_DIM='\033[2m'
  readonly C_RED='\033[31m'
  readonly C_GREEN='\033[32m'
  readonly C_YELLOW='\033[33m'
  readonly C_BLUE='\033[34m'
  readonly C_MAGENTA='\033[35m'
  readonly C_CYAN='\033[36m'
  readonly C_WHITE='\033[97m'
else
  readonly C_RESET='' C_BOLD='' C_DIM='' C_RED='' C_GREEN='' C_YELLOW='' C_BLUE='' C_MAGENTA='' C_CYAN='' C_WHITE=''
fi

CLEANUP_PATHS=()
cleanup() {
  local p
  for p in "${CLEANUP_PATHS[@]:-}"; do
    if [[ -n "$p" ]]; then rm -rf -- "$p"; fi
  done
}
trap cleanup EXIT

log_line() { printf '%b\n' "$1"; }
log_blank() { printf '\n'; }

hr() {
  log_line "${C_CYAN}${C_BOLD}================================================================${C_RESET}"
}

ok()   { log_line "${C_GREEN}[OK]${C_RESET}  $*"; }
info() { log_line "${C_BLUE}[>>]${C_RESET}  $*"; }
warn() { log_line "${C_YELLOW}[!!]${C_RESET}  $*"; }
fail() { log_line "${C_RED}[ERR]${C_RESET} $*"; exit 1; }

read_tty() {
  local prompt=$1
  local __var=$2
  local input=""
  if [[ -r /dev/tty ]] && { : </dev/tty; } 2>/dev/null; then
    IFS= read -r -p "$prompt" input </dev/tty || fail "No interactive input available."
  else
    IFS= read -r -p "$prompt" input || fail "No interactive input available. Run the installer in a terminal."
  fi
  printf -v "$__var" '%s' "$input"
}

print_banner() {
  log_blank
  hr
  log_line "${C_WHITE}${C_BOLD}  PGClock Installer for Pasarguard${C_RESET}"
  log_line "${C_DIM}  Version ${SCRIPT_VERSION}${C_RESET}"
  hr
  log_blank
}

need_cmd() {
  command -v "$1" >/dev/null 2>&1 || fail "Required command not found: $1. Install it with: apt update && apt install -y $1"
}

require_root() {
  if [[ "${EUID:-$(id -u)}" -ne 0 ]]; then
    fail "This script must run as root. Try again with sudo."
  fi
}

check_base() {
  info "Checking prerequisites..."
  if ! command -v curl >/dev/null 2>&1 && ! command -v wget >/dev/null 2>&1; then
    fail "curl or wget is required. Install it with: apt update && apt install -y curl"
  fi
  need_cmd grep
  need_cmd sed
  need_cmd mktemp
  ok "Prerequisites OK"
}

# ---------- editions ----------
edition_name() {
  case "$1" in
    lite) echo "PGClock Lite" ;;
    standard) echo "PGClock" ;;
    plus) echo "PGClock Plus" ;;
    pro) echo "PGClock Pro" ;;
  esac
}

edition_repo() {
  case "$1" in
    lite) echo "PGClockLite" ;;
    standard) echo "PGClock" ;;
    plus) echo "PGClockPlus" ;;
    pro) echo "PGClockPRO" ;;
  esac
}

edition_slug() {
  case "$1" in
    lite) echo "lite" ;;
    standard) echo "standard" ;;
    plus) echo "plus" ;;
    pro) echo "pro" ;;
  esac
}

# ---------- downloads ----------
fetch_file() {
  local url="$1"
  local dest="$2"
  local sep='?'
  [[ "$url" == *\?* ]] && sep='&'
  # Cache-buster: raw.githubusercontent.com may serve a stale copy for a few minutes.
  local full="${url}${sep}t=$(date +%s)"
  if command -v curl >/dev/null 2>&1; then
    curl -fsSL --retry 3 --retry-delay 2 --connect-timeout 15 --max-time 180 \
      -H 'Cache-Control: no-cache' -H 'Pragma: no-cache' "$full" -o "$dest"
  else
    wget -q --tries=3 --timeout=30 --no-cache -O "$dest" "$full"
  fi
}

validate_html() {
  local file="$1"
  [[ -s "$file" ]] || return 1
  [[ "$(wc -c <"$file")" -ge 1000 ]] || return 1
  grep -qi '</html>' "$file" || return 1
  grep -qi '<script' "$file" || return 1
}

# Downloads the edition's template into $1 (a temp path) and applies Pro branding.
prepare_template() {
  local edition="$1"
  local dest="$2"
  local url="${RAW_BASE}/$(edition_repo "$edition")/main/index.html"

  info "Downloading $(edition_name "$edition") template from GitHub..."
  fetch_file "$url" "$dest" || fail "Download failed. Check your internet connection."
  validate_html "$dest" || fail "Downloaded file does not look like a valid HTML template."
  ok "Template downloaded"

  if [[ "$edition" == "pro" ]]; then
    apply_brand_pro "$dest" || fail "Pro branding failed. Nothing was changed."
  fi
}

validate_logo_url() {
  local url="$1"
  [[ -n "$url" ]] || return 0
  # Subscription pages are served over HTTPS, where browsers block http:// images.
  [[ "$url" =~ ^https://[^[:space:]]+$ ]] || return 1
  command -v curl >/dev/null 2>&1 || return 0
  curl -fsSL -r 0-0 -o /dev/null --max-time 12 --retry 1 "$url" >/dev/null 2>&1 \
    || curl -fsSIL --max-time 12 "$url" >/dev/null 2>&1
}

apply_brand_pro() {
  local file="$1"

  info "Applying PGClock Pro brand settings..."
  export BRAND_NAME="${BRAND_NAME:-}"
  export BRAND_SUBTITLE="${BRAND_SUBTITLE:-}"
  export BRAND_LOGO="${BRAND_LOGO:-}"

  python3 - "$file" <<'PY' || return 1
import os
import re
import sys

path = sys.argv[1]
name = os.environ.get("BRAND_NAME", "").strip()
subtitle = os.environ.get("BRAND_SUBTITLE", "").strip()
logo = os.environ.get("BRAND_LOGO", "").strip()

with open(path, "r", encoding="utf-8") as f:
    html = f.read()

original_len = len(html)

if original_len < 1000 or "</html>" not in html.lower():
    sys.stderr.write("Downloaded file does not look like a complete HTML template.\n")
    sys.exit(1)

BRAND_OBJECT_KEYS = ("DEFAULT_BRAND", "MRCLOCK_DEFAULT_BRAND", "PANEL_DEFAULT_BRAND")
LOGO_KEYS = ("logoUrl", "logo", "logoURL", "logo_url")

def js_quote(value: str) -> str:
    return (
        value.replace("\\", "\\\\")
        .replace('"', '\\"')
        .replace("\r", "")
        .replace("\n", "\\n")
        .replace("<", "\\u003c")  # "</script>" would end the script block
        .replace("\u2028", "\\u2028")
        .replace("\u2029", "\\u2029")
    )

def html_text(value: str) -> str:
    return value.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")

def attr_quote(value: str) -> str:
    return value.replace("&", "&amp;").replace('"', "&quot;")

def extract_braced_object(text: str, open_index: int):
    depth = 0
    i = open_index
    in_str = None
    esc = False
    while i < len(text):
        ch = text[i]
        if in_str:
            if esc:
                esc = False
            elif ch == "\\":
                esc = True
            elif ch == in_str:
                in_str = None
        else:
            if ch in ('"', "'"):
                in_str = ch
            elif ch == "{":
                depth += 1
            elif ch == "}":
                depth -= 1
                if depth == 0:
                    end = i + 1
                    while end < len(text) and text[end] in " \t\r\n":
                        end += 1
                    if end < len(text) and text[end] == ";":
                        end += 1
                    return open_index, end
        i += 1
    return None

def find_brand_object(text: str):
    for key in BRAND_OBJECT_KEYS:
        match = re.search(
            rf"(?:var|const|let)\s+{re.escape(key)}\s*=\s*(\{{)",
            text,
        )
        if not match:
            continue
        bounds = extract_braced_object(text, match.start(1))
        if bounds:
            return key, bounds
    return None, None

def replace_quoted_field(block: str, field: str, value: str):
    pattern = rf'({re.escape(field)}\s*:\s*")(?:[^"\\]|\\.)*(")'
    return re.subn(
        pattern,
        lambda m: m.group(1) + js_quote(value) + m.group(2),
        block,
        count=1,
    )

def patch_brand_object(block: str):
    updated = block

    if name:
        updated, count = replace_quoted_field(updated, "name", name)
        if count != 1:
            sys.stderr.write('Could not find brand field "name" in the template.\n')
            sys.exit(1)

    if subtitle:
        if re.search(r"subtitle\s*:\s*\{", updated):
            updated, fa_count = replace_quoted_field(updated, "fa", subtitle)
            updated, en_count = replace_quoted_field(updated, "en", subtitle)
            if fa_count != 1 or en_count != 1:
                sys.stderr.write('Could not find subtitle.fa / subtitle.en in the template.\n')
                sys.exit(1)
        else:
            updated, count = replace_quoted_field(updated, "subtitle", subtitle)
            if count != 1:
                sys.stderr.write('Could not find a subtitle field in the template.\n')
                sys.exit(1)

    if logo:
        for key in LOGO_KEYS:
            updated, count = replace_quoted_field(updated, key, logo)
            if count == 1:
                break
        else:
            sys.stderr.write('Could not find a logo URL field (logoUrl / logo) in the template.\n')
            sys.exit(1)

    return updated

def patch_html_fallback(text: str):
    if name:
        text, n = re.subn(
            rf'(<[^>]*\bid=["\']brand-title["\'][^>]*>)([^<]*)(</[^>]+>)',
            lambda m: m.group(1) + html_text(name) + m.group(3),
            text,
            count=1,
        )
        if n == 0:
            text, _ = re.subn(
                r"(<title>)([^<]*)(</title>)",
                lambda m: m.group(1) + html_text(name) + m.group(3),
                text,
                count=1,
            )

    if subtitle:
        text, _ = re.subn(
            rf'(<[^>]*\bid=["\']brand-subtitle["\'][^>]*>)([^<]*)(</[^>]+>)',
            lambda m: m.group(1) + html_text(subtitle) + m.group(3),
            text,
            count=1,
        )

    if logo:
        text, n = re.subn(
            rf'(<[^>]*\bid=["\']brand-img["\'][^>]*\ssrc=["\'])([^"\']*)(["\'])',
            lambda m: m.group(1) + attr_quote(logo) + m.group(3),
            text,
            count=1,
        )
        if n == 0:
            text, _ = re.subn(
                rf'(<[^>]*\bid=["\']brand-img["\'][^>]*)(>)',
                lambda m: m.group(1) + ' src="' + attr_quote(logo) + '"' + m.group(2),
                text,
                count=1,
            )

    return text

brand_key, bounds = find_brand_object(html)
if not brand_key:
    sys.stderr.write(
        "Brand config object not found. Expected one of: "
        + ", ".join(BRAND_OBJECT_KEYS)
        + "\n"
    )
    sys.exit(1)

start, end = bounds
block = html[start:end]
html = html[:start] + patch_brand_object(block) + html[end:]
html = patch_html_fallback(html)

if find_brand_object(html)[0] is None:
    sys.stderr.write("Brand config object missing after patch.\n")
    sys.exit(1)

if re.search(r"\};RAND\s*=", html):
    sys.stderr.write("Template JavaScript was corrupted during branding.\n")
    sys.exit(1)

if len(html) < original_len * 0.90:
    sys.stderr.write("Refusing to write: output looks truncated.\n")
    sys.exit(1)

with open(path, "w", encoding="utf-8", newline="") as f:
    f.write(html)
PY

  ok "Brand settings applied to HTML"
}

# ---------- panel install ----------
# Copies $1 to <backup>. The first backup is the user's original file and is never
# overwritten; later runs save the file they replace as <backup>.prev instead.
backup_file() {
  local src="$1"
  local backup="$2"
  [[ -e "$backup" ]] && backup="${backup}.prev"
  cp -p "$src" "$backup"
  info "Previous $(basename "$src") saved as ${backup}"
}

configure_env() {
  info "Updating ${ENV_FILE}..."

  local tmp
  tmp="$(mktemp)"
  CLEANUP_PATHS+=("$tmp")

  if [[ -f "$ENV_FILE" ]]; then
    cp "$ENV_FILE" "$tmp"
    backup_file "$ENV_FILE" "${ENV_FILE}.pgclock.bak"
  else
    mkdir -p "$(dirname "$ENV_FILE")"
    : > "$tmp"
    warn ".env file not found — it will be created."
  fi

  set_env_value() {
    local key="$1"
    local value="$2"
    if grep -Eq "^[[:space:]]*(export[[:space:]]+)?${key}[[:space:]]*=" "$tmp"; then
      sed -E -i "s|^[[:space:]]*(export[[:space:]]+)?${key}[[:space:]]*=.*|${key}=${value}|" "$tmp"
    else
      printf '\n%s=%s\n' "$key" "$value" >> "$tmp"
    fi
  }

  set_env_value 'CUSTOM_TEMPLATES_DIRECTORY' '"/var/lib/pasarguard/templates/"'
  set_env_value 'SUBSCRIPTION_PAGE_TEMPLATE' '"subscription/index.html"'

  sed -i '/./,$!d' "$tmp"
  if [[ -f "$ENV_FILE" ]]; then
    cat "$tmp" > "$ENV_FILE"   # keeps the original owner and permissions
  else
    install -m 600 "$tmp" "$ENV_FILE"
  fi

  ok ".env updated"
}

restart_pasarguard() {
  local answer

  log_blank
  log_line "${C_BOLD}Restart Pasarguard?${C_RESET}"
  log_line "${C_DIM}If you previously used other templates, a restart is not required.${C_RESET}"
  log_line "${C_DIM}If this is your first install, you should restart.${C_RESET}"
  log_blank
  read_tty "$(printf '%b' "${C_BOLD}Restart now? [Y/n]: ${C_RESET}")" answer
  answer="${answer:-y}"

  case "${answer,,}" in
    y|yes)
      ;;
    *)
      info "Skipped Pasarguard restart. Run manually later if needed: pasarguard restart"
      return 0
      ;;
  esac

  info "Restarting Pasarguard..."
  if command -v pasarguard >/dev/null 2>&1; then
    if pasarguard restart; then
      ok "Pasarguard restarted successfully"
    else
      warn "Automatic restart failed. Run manually: pasarguard restart"
    fi
  else
    warn "pasarguard command not available. Restart the service manually after install."
  fi
}

# Asks before touching a server that shows no sign of a Pasarguard installation.
confirm_pasarguard_present() {
  local answer
  if [[ -f "$ENV_FILE" ]] || command -v pasarguard >/dev/null 2>&1; then
    return 0
  fi
  warn "Pasarguard was not found on this server (no ${ENV_FILE}, no pasarguard command)."
  read_tty "$(printf '%b' "${C_BOLD}Install the template here anyway? [y/N]: ${C_RESET}")" answer
  case "${answer,,}" in
    y|yes) ;;
    *) fail "Installation stopped. Nothing was changed." ;;
  esac
}

install_on_panel() {
  local edition="$1"
  local tmp

  confirm_pasarguard_present
  [[ -f "$ENV_FILE" ]] || warn "${ENV_FILE} not found. Continuing anyway."
  command -v pasarguard >/dev/null 2>&1 || warn "pasarguard command not found. You may need to restart the service manually."

  info "Creating template directory..."
  mkdir -p "$TARGET_DIR"
  ok "Directory ready: ${TARGET_DIR}"

  # Download next to the target so the final move is atomic; the live
  # template is only replaced after the new one is complete and valid.
  tmp="$(mktemp "${TARGET_DIR}/.index.html.XXXXXX")"
  CLEANUP_PATHS+=("$tmp")
  prepare_template "$edition" "$tmp"
  chmod 644 "$tmp"

  if [[ -f "$TARGET_FILE" ]]; then
    backup_file "$TARGET_FILE" "${TARGET_FILE}.bak"
  fi
  mv -f "$tmp" "$TARGET_FILE"
  ok "index.html installed"

  configure_env
  restart_pasarguard

  log_blank
  hr
  log_line "${C_GREEN}${C_BOLD}  Installation complete${C_RESET}"
  log_blank
  log_line "  ${C_BOLD}Template:${C_RESET} $(edition_name "$edition")"
  log_line "  ${C_BOLD}Path:${C_RESET}     ${TARGET_FILE}"
  log_line "  ${C_BOLD}Env:${C_RESET}      ${ENV_FILE}"
  log_blank
  log_line "  Your subscription page is ready."
  hr
  log_blank
}

# ---------- shared hosting package ----------
prompt_panel_url() {
  local __var=$1
  local url code
  PANEL_SSL_VALID=0
  while true; do
    read_tty "$(printf '%b' "${C_BOLD}Pasarguard panel address${C_RESET} (e.g. https://panel.domain.com:8443): ")" url
    url="${url//[[:space:]]/}"
    url="${url%/}"
    if [[ ! "$url" =~ ^https?://[^/[:space:]]+(/[^[:space:]]*)?$ ]]; then
      warn "Enter a full address starting with https:// or http://"
      continue
    fi
    if command -v curl >/dev/null 2>&1; then
      code="$(curl -sk -o /dev/null -w '%{http_code}' --max-time 10 "$url/" 2>/dev/null || true)"
      if [[ -z "$code" || "$code" == "000" ]]; then
        warn "Could not reach ${url} from this server (the host may still reach it)."
      elif [[ "$url" == https://* ]] && curl -s -o /dev/null --max-time 10 "$url/" 2>/dev/null; then
        PANEL_SSL_VALID=1
      fi
    fi
    break
  done
  printf -v "$__var" '%s' "$url"
}

build_host_package() {
  local edition="$1"
  local repo work pkg panel_url out_dir out_file
  repo="$(edition_repo "$edition")"

  need_cmd python3

  log_blank
  log_line "${C_BOLD}Shared hosting package${C_RESET}"
  log_line "${C_DIM}The host shows the subscription page and forwards requests to your panel.${C_RESET}"
  log_line "${C_DIM}Requirements on the host: PHP 7+ with cURL, Apache/LiteSpeed (.htaccess).${C_RESET}"
  log_blank
  prompt_panel_url panel_url

  work="$(mktemp -d)"
  CLEANUP_PATHS+=("$work")
  pkg="${work}/pgclock-host"
  mkdir -p "$pkg"

  prepare_template "$edition" "${pkg}/index.html"

  info "Downloading host proxy files..."
  if ! fetch_file "${RAW_BASE}/${repo}/main/Host%20Version/index.php" "${pkg}/index.php" \
     || ! fetch_file "${RAW_BASE}/${repo}/main/Host%20Version/.htaccess" "${pkg}/.htaccess"; then
    fetch_file "${RAW_BASE}/PGClock/main/Host%20Version/index.php" "${pkg}/index.php" \
      && fetch_file "${RAW_BASE}/PGClock/main/Host%20Version/.htaccess" "${pkg}/.htaccess" \
      || fail "Could not download the host proxy files."
  fi
  grep -q "const BASE_URL" "${pkg}/index.php" || fail "Downloaded index.php is not valid."
  ok "Host proxy files downloaded"

  out_dir="${HOME:-/root}"
  out_file="${out_dir}/pgclock-host-$(edition_slug "$edition")-$(date +%Y%m%d-%H%M%S).zip"

  PANEL_URL="$panel_url" PANEL_SSL_VALID="$PANEL_SSL_VALID" python3 - "$pkg" "$out_file" <<'PY' || fail "Could not build the host package."
import os
import re
import sys
import zipfile

pkg, out = sys.argv[1], sys.argv[2]
panel = os.environ["PANEL_URL"].replace("\\", "\\\\").replace("'", "\\'")
php_path = os.path.join(pkg, "index.php")
with open(php_path, "r", encoding="utf-8") as f:
    php = f.read()
php, n = re.subn(r"const\s+BASE_URL\s*=\s*'[^']*'\s*;",lambda m: "const BASE_URL = '" + panel + "';", php, count=1)
if n != 1:
    sys.exit("BASE_URL line not found in index.php")
if os.environ.get("PANEL_SSL_VALID") == "1":
    php = re.sub(r"const\s+VERIFY_SSL\s*=\s*false\s*;", "const VERIFY_SSL = true;", php, count=1)
with open(php_path, "w", encoding="utf-8", newline="") as f:
    f.write(php)
with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
    for name in ("index.html", "index.php", ".htaccess"):
        z.write(os.path.join(pkg, name), name)
PY
  chmod 600 "$out_file"

  log_blank
  hr
  log_line "${C_GREEN}${C_BOLD}  Host package ready${C_RESET}"
  log_blank
  log_line "  ${C_BOLD}Template:${C_RESET} $(edition_name "$edition")"
  log_line "  ${C_BOLD}Panel:${C_RESET}    ${panel_url}"
  log_line "  ${C_BOLD}File:${C_RESET}     ${out_file}"
  if [[ "$PANEL_SSL_VALID" == "1" ]]; then
    log_line "  ${C_BOLD}SSL:${C_RESET}      verified (if the host shows \"Panel is not reachable\", set VERIFY_SSL to false in index.php)"
  else
    log_line "  ${C_BOLD}SSL:${C_RESET}      not verified (VERIFY_SSL = false in index.php)"
  fi
  log_blank
  log_line "  1) Create a domain/subdomain on your host (e.g. sub.domain.com)."
  log_line "  2) Upload the zip to its root folder (public_html) and extract it."
  log_line "     (.htaccess is a hidden file — make sure it was extracted.)"
  log_line "  3) Open https://sub.domain.com/sub/<token> to test."
  log_line "  4) Optional: set the panel's subscription URL prefix to"
  log_line "     https://sub.domain.com so new subscription links point to the host."
  hr
  log_blank
}

# ---------- menus ----------
print_menu() {
  log_line "${C_BOLD}Select a template:${C_RESET}"
  log_blank
  log_line "  ${C_GREEN}1${C_RESET}) ${C_BOLD}PGClock Lite${C_RESET}   ${C_DIM}Lightweight and fast${C_RESET}"
  log_line "  ${C_CYAN}2${C_RESET}) ${C_BOLD}PGClock${C_RESET}        ${C_DIM}Standard edition (recommended)${C_RESET}"
  log_line "  ${C_MAGENTA}3${C_RESET}) ${C_BOLD}PGClock Plus${C_RESET}   ${C_DIM}Simple, clean, and beautiful${C_RESET}"
  log_line "  ${C_YELLOW}4${C_RESET}) ${C_BOLD}PGClock Pro${C_RESET}    ${C_DIM}Custom brand name, tagline, and logo${C_RESET}"
  log_line "  ${C_RED}0${C_RESET}) ${C_BOLD}Exit${C_RESET}"
  log_blank
}

choose_edition() {
  local __var=$1
  local choice
  while true; do
    print_menu
    read_tty "$(printf '%b' "${C_BOLD}Enter your choice [0-4]: ${C_RESET}")" choice
    case "$choice" in
      1) printf -v "$__var" '%s' lite; return ;;
      2) printf -v "$__var" '%s' standard; return ;;
      3) printf -v "$__var" '%s' plus; return ;;
      4) printf -v "$__var" '%s' pro; return ;;
      0) info "Installation cancelled."; exit 0 ;;
      *) warn "Invalid choice. Please enter a number from 0 to 4."; log_blank ;;
    esac
  done
}

choose_target() {
  local __var=$1
  local choice
  log_blank
  log_line "${C_BOLD}Where should it be installed?${C_RESET}"
  log_blank
  log_line "  ${C_GREEN}1${C_RESET}) ${C_BOLD}This Pasarguard server${C_RESET}  ${C_DIM}(default)${C_RESET}"
  log_line "  ${C_CYAN}2${C_RESET}) ${C_BOLD}Shared hosting${C_RESET}          ${C_DIM}Build a zip (PHP proxy) to upload to a host${C_RESET}"
  log_blank
  while true; do
    read_tty "$(printf '%b' "${C_BOLD}Enter your choice [1-2]: ${C_RESET}")" choice
    case "${choice:-1}" in
      1) printf -v "$__var" '%s' panel; return ;;
      2) printf -v "$__var" '%s' host; return ;;
      *) warn "Invalid choice. Please enter 1 or 2." ;;
    esac
  done
}

prompt_pro_branding() {
  local brand_name brand_subtitle brand_logo

  log_blank
  log_line "${C_YELLOW}${C_BOLD}--- PGClock Pro Brand Setup ---${C_RESET}"
  log_blank
  log_line "${C_DIM}Press Enter to skip any field and keep the default value${C_RESET}"
  log_blank

  read_tty "$(printf '%b' "${C_BOLD}Brand name${C_RESET} (e.g. MrClock): ")" brand_name
  read_tty "$(printf '%b' "${C_BOLD}Tagline / caption${C_RESET} (e.g. Subscription panel): ")" brand_subtitle

  while true; do
    read_tty "$(printf '%b' "${C_BOLD}Logo URL${C_RESET} (https://...): ")" brand_logo
    if [[ -z "$brand_logo" ]]; then
      break
    fi
    if validate_logo_url "$brand_logo"; then
      ok "Logo URL is valid"
      break
    fi
    warn "Invalid or unreachable logo URL. Enter a full https:// URL, or press Enter to skip."
  done

  export BRAND_NAME="$brand_name"
  export BRAND_SUBTITLE="$brand_subtitle"
  export BRAND_LOGO="$brand_logo"
}

main() {
  local edition target

  print_banner
  require_root
  check_base

  choose_edition edition
  choose_target target

  if [[ "$edition" == "pro" ]]; then
    need_cmd python3
    prompt_pro_branding
  fi

  if [[ "$target" == "host" ]]; then
    build_host_package "$edition"
  else
    install_on_panel "$edition"
  fi
}

main "$@"
