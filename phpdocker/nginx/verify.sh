#!/bin/sh
# Runs only in the verification container with an empty tmpfs at /var/www.
set -eu
grep -q ' /var/www tmpfs ' /proc/mounts
test -z "$(ls -A /var/www)"
mkdir -p /var/www/vortexinformatics/gatemainapi
echo api > /var/www/vortexinformatics/gatemainapi/probe.txt
mkdir -p /var/www/log/nginx /var/www/vortexinformatics/web /var/www/phpmyadmin
echo web > /var/www/vortexinformatics/web/probe.txt
echo sql > /var/www/phpmyadmin/probe.txt
nginx -t
nginx
for file in /etc/nginx/conf.d/*.st.hu.vhost; do
	site=$(basename "$file" .st.hu.vhost)
	expected=web
	if [ "$site" = sql ]; then
		expected=sql
	elif [ "$site" = gatemainapi ]; then
		expected=api
	fi
	for host in "$site.st.hu" "$site.localhost"; do
		for scheme in http https; do
			value=$(wget -q -T 5 -t 1 --no-check-certificate --header "Host: $host" -O - "$scheme://127.0.0.1/probe.txt")
			if [ "$value" != "$expected" ]; then
				echo "Unexpected root for $scheme://$host" >&2
				exit 1
			fi
		done
	done
	echo "PASS $site HTTP, HTTPS and localhost alias"
done
for host in disabled.st.hu disabled.localhost; do
	wget -S --header "Host: $host" -O - http://127.0.0.1/probe.txt 2>&1 | grep -q '404 Not Found'
done
echo 'PASS unconfigured hosts return 404'
