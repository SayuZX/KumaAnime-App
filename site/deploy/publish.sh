#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
base=/var/www/nova.axiomcreative.xyz
ssh_opts=(-o StrictHostKeyChecking=yes -o BatchMode=yes -o ConnectTimeout=10)
if [[ -n ${SITE_SSH:-} ]]; then ssh_opts+=(-S "$SITE_SSH"); fi
remote() { ssh "${ssh_opts[@]}" "${NOVA_SSH_TARGET:?set the authorized user@host}" "$@"; }
if [[ ${1:-} == rollback ]]; then
    remote "sudo -n bash $base/current/deploy/activate.sh rollback"
    exit
fi
[[ -s site/dist/img/share.jpg && -s site/dist/source.zip && -s site/dist/index.html ]]
tag=$(date -u +%Y%m%dT%H%M%SZ)-$(openssl rand -hex 4)
target=$base/releases/$tag
stage=$(mktemp -d)
trap 'rm -r "$stage"' EXIT
mkdir -p "$stage"/{site/public/assets,dist,server}
cp server/updates-manifest.cjs "$stage/server/"
cp site/package.json "$stage/site/"
cp site/public/assets/update-files.js "$stage/site/public/assets/"
cp -R site/releases "$stage/site/"
cp -R site/deploy "$stage/"
cp -R site/dist/{assets,img,licenses,id,download,updates,policies,policy-offline.js,index.html,404.html,site.webmanifest,sitemap.xml,robots.txt,source.zip,verify-email,reset-password,.well-known} "$stage/dist/"
for page in $(node -p "Object.keys(require('./site/dist/policies/en.json').documents).join(' ')"); do
    [[ $page =~ ^[a-z][a-z0-9-]*$ ]]
    cp -R "site/dist/$page" "$stage/dist/"
done
node site/components/links.mjs "$stage/dist"
# A private checkout may use umask 077. nginx and nova-site need read-only access.
chmod -R a+rX,go-w "$stage"/{dist,site,server}
COPYFILE_DISABLE=1 tar -C "$stage" --exclude=.DS_Store -czf - dist site deploy server | remote "set -eu; sudo -n mkdir -p $base/releases; sudo -n mkdir -m755 $target; sudo -n tar --no-same-owner -xzf - -C $target; sudo -n bash $target/deploy/activate.sh releases/$tag"
