#!/usr/bin/env bash
# Decode a base64 Android keystore from CI secrets into a private temp file and
# write an env file with the paths and passwords Gradle expects.
#
#   keystore-from-env.sh --prefix ANDROID --out DIR --env-file FILE [--format shell|github]
#                        [--extra-prefix GLINT] [--default-alias NAME]
#                        [--file-var NAME] [--store-password-var NAME]
#                        [--alias-var NAME] [--key-password-var NAME]
#
# Reads (from the environment):
#   <PREFIX>_KEYSTORE_BASE64    required, base64 of the keystore (JKS/PKCS12)
#   <PREFIX>_KEYSTORE_PASSWORD  required
#   <PREFIX>_KEY_ALIAS          optional, defaults to <prefix lowercase> or --default-alias
#   <PREFIX>_KEY_PASSWORD       optional, defaults to the store password
#
# Writes the keystore with mode 600 (umask 077) and an env file with mode 600
# containing:
#   <PREFIX>_KEYSTORE_FILE, <PREFIX>_KEYSTORE_PASSWORD, <PREFIX>_KEY_ALIAS,
#   <PREFIX>_KEY_PASSWORD
# --file-var and friends rename those four variables for apps with different
# Gradle env names. Each --extra-prefix X also gets X_KEYSTORE_FILE and the
# other three variables, pointing at the same keystore. --format github writes
# plain NAME=value lines for $GITHUB_ENV; --format shell quotes values for
# sourcing in bash.
#
# Secrets are never printed. stdout only names the created files and variables.
set -euo pipefail

PREFIX=""
OUT=""
ENV_FILE=""
FORMAT=shell
DEFAULT_ALIAS=""
EXTRA_PREFIXES=()
FILE_VAR=""
STORE_PASSWORD_VAR=""
ALIAS_VAR=""
KEY_PASSWORD_VAR=""

usage() {
    sed -n '2,30p' "$0" | sed -E 's/^# ?//'
}
show_help() {
    usage
    exit 0
}

while [ $# -gt 0 ]; do
    case "$1" in
        --prefix) PREFIX=${2:?}; shift 2 ;;
        --out) OUT=${2:?}; shift 2 ;;
        --env-file) ENV_FILE=${2:?}; shift 2 ;;
        --format) FORMAT=${2:?}; shift 2 ;;
        --default-alias) DEFAULT_ALIAS=${2:?}; shift 2 ;;
        --extra-prefix) EXTRA_PREFIXES+=("${2:?}"); shift 2 ;;
        --file-var) FILE_VAR=${2:?}; shift 2 ;;
        --store-password-var) STORE_PASSWORD_VAR=${2:?}; shift 2 ;;
        --alias-var) ALIAS_VAR=${2:?}; shift 2 ;;
        --key-password-var) KEY_PASSWORD_VAR=${2:?}; shift 2 ;;
        -h|--help) show_help ;;
        *) echo "unknown arg: $1" >&2; exit 2 ;;
    esac
done
[ -n "$PREFIX" ] || { usage >&2; echo "need --prefix NAME (for example GLINT or ANDROID)" >&2; exit 2; }
case "$FORMAT" in shell|github) ;; *) echo "--format must be shell or github" >&2; exit 2 ;; esac

b64_var="${PREFIX}_KEYSTORE_BASE64"
store_pass_var="${PREFIX}_KEYSTORE_PASSWORD"
alias_var="${PREFIX}_KEY_ALIAS"
key_pass_var="${PREFIX}_KEY_PASSWORD"

[ -n "${!b64_var:-}" ] || { echo "$b64_var is not set" >&2; exit 1; }
[ -n "${!store_pass_var:-}" ] || { echo "$store_pass_var is not set" >&2; exit 1; }
store_password=${!store_pass_var}
alias_name=${!alias_var:-${DEFAULT_ALIAS:-$(printf '%s' "$PREFIX" | tr '[:upper:]' '[:lower:]')}}
key_password=${!key_pass_var:-$store_password}

case "$store_password$key_password$alias_name" in
    *$'\n'*|*$'\r'*) echo "passwords and alias must be single-line values" >&2; exit 1 ;;
esac
passwords_ok=1
for p in "$store_password" "$key_password" "$alias_name"; do
    [ -n "$p" ] || passwords_ok=0
done
[ "$passwords_ok" -eq 1 ] || { echo "store password, key password and alias must not be empty" >&2; exit 1; }

if [ -z "$OUT" ]; then
    OUT="${RUNNER_TEMP:-${TMPDIR:-/tmp}}/${PREFIX,,}-keystore"
fi
if [ -z "$ENV_FILE" ]; then
    ENV_FILE="$OUT/keystore.env"
fi
umask 077
mkdir -p "$OUT"
chmod 700 "$OUT" 2>/dev/null || true
mkdir -p "$(dirname "$ENV_FILE")"
KEY_FILE="$OUT/${PREFIX,,}-release.keystore"
TMP_KEY=$(mktemp "$OUT/.keystore.XXXXXX")
TMP_ENV=$(mktemp "$(dirname "$ENV_FILE")/.keystore-env.XXXXXX")
cleanup() {
    rm -f "$TMP_KEY" "$TMP_ENV"
}
trap cleanup EXIT

b64_clean=$(printf '%s' "${!b64_var}" | tr -d '[:space:]')
[ -n "$b64_clean" ] || { echo "$b64_var is empty" >&2; exit 1; }
if ! printf '%s' "$b64_clean" | base64 -d > "$TMP_KEY" 2>/dev/null; then
    echo "$b64_var is not valid base64" >&2
    exit 1
fi
[ -s "$TMP_KEY" ] || { echo "$b64_var decoded to an empty keystore" >&2; exit 1; }
chmod 600 "$TMP_KEY"

emit_pair() {
    local name=$1 value=$2 escaped
    if [ "$FORMAT" = github ]; then
        printf '%s=%s\n' "$name" "$value"
    else
        escaped=${value//\'/\'\\\'\'}
        printf "%s='%s'\n" "$name" "$escaped"
    fi
}

primary_file_var=${FILE_VAR:-${PREFIX}_KEYSTORE_FILE}
primary_store_var=${STORE_PASSWORD_VAR:-${PREFIX}_KEYSTORE_PASSWORD}
primary_alias_var=${ALIAS_VAR:-${PREFIX}_KEY_ALIAS}
primary_key_var=${KEY_PASSWORD_VAR:-${PREFIX}_KEY_PASSWORD}

{
    emit_pair "$primary_file_var" "$KEY_FILE"
    emit_pair "$primary_store_var" "$store_password"
    emit_pair "$primary_alias_var" "$alias_name"
    emit_pair "$primary_key_var" "$key_password"
    for extra in "${EXTRA_PREFIXES[@]:-}"; do
        [ -n "$extra" ] || continue
        emit_pair "${extra}_KEYSTORE_FILE" "$KEY_FILE"
        emit_pair "${extra}_KEYSTORE_PASSWORD" "$store_password"
        emit_pair "${extra}_KEY_ALIAS" "$alias_name"
        emit_pair "${extra}_KEY_PASSWORD" "$key_password"
    done
} > "$TMP_ENV"
chmod 600 "$TMP_ENV"

mv "$TMP_KEY" "$KEY_FILE"
mv "$TMP_ENV" "$ENV_FILE"
chmod 600 "$KEY_FILE" "$ENV_FILE"
trap - EXIT
echo "keystore: $KEY_FILE"
echo "env file: $ENV_FILE"
echo "variables: $primary_file_var $primary_store_var $primary_alias_var $primary_key_var$(for extra in "${EXTRA_PREFIXES[@]:-}"; do [ -n "$extra" ] && printf ' %s_KEYSTORE_FILE %s_KEYSTORE_PASSWORD %s_KEY_ALIAS %s_KEY_PASSWORD' "$extra" "$extra" "$extra" "$extra"; done)"
