#!/bin/sh
# Build the auth file from the environment so no password is stored in the repository
set -eu
umask 077
printf '"app" "%s"\n' "$POSTGRES_PASSWORD" > /tmp/userlist.txt
exec pgbouncer /etc/pgbouncer/pgbouncer.ini
