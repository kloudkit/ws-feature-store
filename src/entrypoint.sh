#!/bin/sh
if [ -f /etc/zot/tls/tls.crt ] && [ -f /etc/zot/tls/tls.key ]; then
  sed 's|"port": "80"|"port": "443", "tls": {"cert": "/etc/zot/tls/tls.crt", "key": "/etc/zot/tls/tls.key"}|' \
    /etc/zot/config.json > /tmp/zot.json
  exec zot serve /tmp/zot.json
fi
exec zot serve /etc/zot/config.json
