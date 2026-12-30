#!/usr/bin/env bash
set -euo pipefail
umask 022
base=/var/www/nova.axiomcreative.xyz
host=nova.axiomcreative.xyz
service=nova-site-releases
acme=/var/www/axiom-acme
cert=/etc/letsencrypt/live/$host
exec 8>/run/lock/nova-site.lock
flock -n 8
[[ $EUID == 0 ]]
[[ -x /opt/node-v24.24.0-linux-x64/bin/node ]]
[[ -d $acme && -d $base/releases ]]
[[ ! -e $base/current || -L $base/current ]]
previous=$(readlink "$base/current" || true)
if [[ ${1:-} == rollback ]]; then
    target=$(readlink "$base/previous")
else
    target=${1:?release directory required}
fi
[[ $target =~ ^releases/[0-9]{8}T[0-9]{6}Z-[a-f0-9]{8}$ ]]
cd "$base/$target"
test -s dist/index.html && test -s dist/img/share.jpg && test -s dist/id/index.html || exit 1
[[ $(stat -c %U .) == root && ! -L dist ]]
nginx -t
systemctl is-enabled --quiet certbot.timer
[[ -x /etc/letsencrypt/renewal-hooks/deploy/axiom ]]
if ! getent passwd nova-site >/dev/null; then
    useradd --system --user-group --no-create-home --home-dir /var/lib/nova-site --shell /usr/sbin/nologin nova-site
fi
[[ $(getent passwd nova-site | cut -d: -f6) == /var/lib/nova-site ]]
work=$(mktemp -d "$base/.activate.XXXXXXXX")
files=(/etc/nginx/conf.d/nova-site-acme.conf /etc/nginx/conf.d/nova-site.conf /etc/systemd/system/$service.service /etc/systemd/system/$service.timer)
for file in "${files[@]}"; do
    if [[ -e $file ]]; then
        [[ -n $previous && -f $file && ! -L $file ]]
        cp -p "$file" "$work/"
    fi
done
switch_link() {
    ln -s "$1" "$work/link"
    mv -Tf "$work/link" "$base/$2"
}
restore() {
    local status=$?
    trap - EXIT
    set +e
    if (( status != 0 )); then
        if [[ -n $previous ]]; then switch_link "$previous" current; else
            systemctl disable --now "$service.timer"
            unlink "$base/current" 2>/dev/null
        fi
        for file in "${files[@]}"; do
            if [[ -f $work/${file##*/} ]]; then cp -p "$work/${file##*/}" "$file"; else rm -f "$file"; fi
        done
        systemctl daemon-reload
        nginx -t && systemctl reload nginx
    fi
    rm -r "$work"
    exit "$status"
}
trap restore EXIT
install -m644 deploy/nova-site-acme.conf "${files[0]}"
if [[ ! -s $cert/fullchain.pem ]]; then
    nginx -t && systemctl reload nginx
    certbot certonly --webroot -w "$acme" -d "$host" --non-interactive --keep-until-expiring
fi
openssl x509 -in "$cert/fullchain.pem" -checkend 86400 -noout
switch_link "$target" current
for file in "${files[@]:1}"; do install -m644 "deploy/${file##*/}" "$file"; done
nginx -t
systemctl daemon-reload
systemctl reload nginx
systemctl start "$service.service"
test -s /var/lib/nova-site/releases.json
systemctl enable --now "$service.timer"
paths=(/ /id/ /releases.json /img/share.jpg)
if [[ ${1:-} != rollback ]]; then
    paths+=(/download /updates /id/download /id/updates /verify-email /reset-password /.well-known/assetlinks.json /.well-known/apple-app-site-association)
fi
for path in "${paths[@]}"; do
    curl --resolve "$host:443:127.0.0.1" --max-time 12 --silent --show-error --fail --head "https://$host$path" >/dev/null
done
if [[ -n $previous && $previous != "$target" ]]; then switch_link "$previous" previous; fi
printf 'Active: %s\nPrevious: %s\n' "$target" "${previous:-none}"
