#!/bin/sh
set -eu
# A host reboot can leave a --rm container exited but still registered. Never
# replace a running database or a container with an unrecognized data mount.
name=axiom-merchant-db
if /usr/bin/podman container exists "$name"; then
  id=$(/usr/bin/podman inspect --format '{{.Id}}' "$name")
  test "$(/usr/bin/podman inspect --format '{{.State.Status}}' "$id")" = exited
  test "$(/usr/bin/podman inspect --format '{{range .Mounts}}{{if eq .Destination "/var/lib/mysql"}}{{.Source}}{{end}}{{end}}' "$id")" = /var/lib/axiom-merchant-db
  /usr/bin/podman rename "$id" "$name-held-$id"
fi
