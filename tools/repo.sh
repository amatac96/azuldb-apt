#!/bin/bash
# ============================================================================
#  AzulDB package repository (azuldb-apt)
#
#  Usage (in Debian/WSL, as root, from this repository):
#    sudo tools/repo.sh keygen          # create the signing key (once)
#    sudo tools/repo.sh init            # write an empty signed index
#    sudo tools/repo.sh publish <deb>   # add a package to this repository
#    sudo tools/repo.sh list            # packages published
#    sudo tools/repo.sh backup <dir>    # back up the PRIVATE key
#
#  The PRIVATE key lives only on the build machine: /var/lib/azuldb-signing
#  The PUBLIC key is azuldb-archive-keyring.gpg in this repository.
# ============================================================================
set -euo pipefail

APT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
SIGN_DIR=/var/lib/azuldb-signing
export GNUPGHOME="$SIGN_DIR/gnupg"
REPREPRO_BASE="$SIGN_DIR/reprepro"
KEY_NAME="AzulDB Archive Signing Key"
KEY_EMAIL="amatac96@users.noreply.github.com"
PUBKEY="$APT_DIR/azuldb-archive-keyring.gpg"
SUITE=trixie

log() { printf '\033[1;32m==>\033[0m %s\n' "$*"; }
die() { printf '\033[1;31merror:\033[0m %s\n' "$*" >&2; exit 1; }

[ "$(id -u)" -eq 0 ] || die "run with sudo"

fingerprint() {
    gpg --batch --with-colons --list-secret-keys "$KEY_NAME" 2>/dev/null \
        | awk -F: '/^fpr:/ { print $10; exit }'
}

need_key() { [ -n "$(fingerprint)" ] || die "there is no signing key yet (run: sudo tools/repo.sh keygen)"; }

export_public() { gpg --batch --yes --export "$(fingerprint)" > "$PUBKEY"; }

write_conf() {
    command -v reprepro >/dev/null || die "reprepro is not installed (apt install reprepro)"
    mkdir -p "$REPREPRO_BASE/conf"
    cat > "$REPREPRO_BASE/conf/distributions" <<CONF
Origin: AzulDB
Label: AzulDB
Codename: $SUITE
Architectures: amd64
Components: main
Description: AzulDB packages for Debian 13
SignWith: $(fingerprint)
CONF
}

cmd_keygen() {
    mkdir -p "$GNUPGHOME"
    chmod 700 "$SIGN_DIR" "$GNUPGHOME"
    if [ -n "$(fingerprint)" ]; then
        log "The signing key already exists: $(fingerprint)"
    else
        log "Creating the AzulDB signing key (RSA 4096)"
        gpg --batch --gen-key <<KEY
Key-Type: RSA
Key-Length: 4096
Key-Usage: sign
Name-Real: $KEY_NAME
Name-Email: $KEY_EMAIL
Expire-Date: 0
%no-protection
%commit
KEY
    fi
    export_public
    log "Public key: azuldb-archive-keyring.gpg"
    log "Fingerprint: $(fingerprint)"
    echo "  Back up the PRIVATE key now: sudo tools/repo.sh backup <dir>"
}

cmd_init() {
    need_key; write_conf
    reprepro -b "$REPREPRO_BASE" --outdir "$APT_DIR" export "$SUITE"
    export_public
    log "Signed index written to dists/$SUITE"
}

cmd_publish() {
    local deb="${1:?usage: repo.sh publish <package.deb>}"
    [ -f "$deb" ] || die "file not found: $deb"
    need_key; write_conf
    log "Publishing $(basename "$deb")"
    reprepro -b "$REPREPRO_BASE" --outdir "$APT_DIR" includedeb "$SUITE" "$deb"
    export_public
    reprepro -b "$REPREPRO_BASE" --outdir "$APT_DIR" list "$SUITE"
    echo
    log "Done. Now upload it to GitHub:"
    echo "      cd $APT_DIR && git add -A && git commit -m 'Publish $(basename "$deb")' && git push"
}

cmd_list() { need_key; write_conf; reprepro -b "$REPREPRO_BASE" --outdir "$APT_DIR" list "$SUITE"; }

cmd_backup() {
    local dest="${1:?usage: repo.sh backup <directory>}"
    need_key
    mkdir -p "$dest"
    gpg --batch --armor --export-secret-keys "$(fingerprint)" > "$dest/azuldb-signing-key-PRIVATE.asc"
    chmod 600 "$dest/azuldb-signing-key-PRIVATE.asc"
    log "Private key saved to $dest/azuldb-signing-key-PRIVATE.asc"
    echo "  Keep it somewhere safe. Never put it in GitHub."
}

case "${1:-}" in
    keygen)  cmd_keygen ;;
    init)    cmd_init ;;
    publish) shift; cmd_publish "$@" ;;
    list)    cmd_list ;;
    backup)  shift; cmd_backup "$@" ;;
    *)       die "usage: sudo tools/repo.sh keygen | init | publish <deb> | list | backup <dir>" ;;
esac
