#!/usr/bin/env bash
# Inside a throwaway container of scripts/test-linux-tls.sh: a certification authority the container
# trusts, a local HTTPS server (nginx, HTTP/2) and the tests built on the host.
#   run-in-container.sh <test binary>
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq >/dev/null
apt-get install -y -qq --no-install-recommends ca-certificates openssl nginx libcurl4t64 libpcsclite1 \
  libxml2 >/dev/null 2>&1 \
  || apt-get install -y -qq --no-install-recommends ca-certificates openssl nginx libcurl4t64 libpcsclite1 >/dev/null
dpkg-query -W -f 'libcurl ${Version}\n' libcurl4t64

dir="$(mktemp -d)"
openssl req -x509 -newkey rsa:2048 -nodes -days 1 -subj "/CN=Distanto test CA" \
  -addext "basicConstraints=critical,CA:TRUE" -addext "keyUsage=critical,keyCertSign" \
  -keyout "$dir/ca.key" -out "$dir/ca.pem" 2>/dev/null
openssl req -newkey rsa:2048 -nodes -subj "/CN=localhost" -keyout "$dir/server.key" -out "$dir/server.csr" 2>/dev/null
printf 'subjectAltName=DNS:localhost\nextendedKeyUsage=serverAuth\n' >"$dir/server.ext"
openssl x509 -req -days 1 -in "$dir/server.csr" -CA "$dir/ca.pem" -CAkey "$dir/ca.key" -CAcreateserial \
  -extfile "$dir/server.ext" -out "$dir/server.pem" 2>/dev/null
cp "$dir/ca.pem" /usr/local/share/ca-certificates/distanto-test.crt
update-ca-certificates >/dev/null 2>&1

cat >"$dir/nginx.conf" <<CONF
pid $dir/nginx.pid;
events {}
http {
  log_format requests '\$request_method \$uri \$server_protocol connection=\$connection';
  server {
    listen 127.0.0.1:8443 ssl http2;
    ssl_certificate $dir/server.pem;
    ssl_certificate_key $dir/server.key;
    access_log $dir/access.log requests;
    location / { return 200 "1.2.3\n"; }
    # As GitHub redirects a release's file.
    location = /redirected { return 302 /linux-version.txt; }
  }
}
CONF
nginx -c "$dir/nginx.conf" 2>/dev/null
for _ in $(seq 50); do
  (exec 3<>/dev/tcp/127.0.0.1/8443) 2>/dev/null && break
  sleep 0.1
done

DISTANTO_TLS_TEST_URL=https://localhost:8443 "$1" --testing-library swift-testing \
  --filter HTTPSRequestsLinuxTests

# Every gateway check (HEAD /) over HTTP/2 on a connection of its own: it sees the certificate again.
checks="$(grep -c '^HEAD / HTTP/2.0' "$dir/access.log")"
connections="$(grep '^HEAD / HTTP/2.0' "$dir/access.log" | sort -u | wc -l)"
echo "gateway checks: $checks, their connections: $connections"
[[ $checks -gt 1 && $checks -eq $connections ]] || { echo "a gateway check reused a connection" >&2; exit 1; }
