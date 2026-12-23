set -eu
umask 022
cd /var/www
cat > /tmp/source.zip
php -r '
$zip = new ZipArchive();
if ($zip->open("/tmp/source.zip") !== true || !$zip->extractTo("/var/www")) exit(125);
$zip->close();
unlink("/tmp/source.zip");
'
php /var/www/.offline/prepare.php "$1"
chmod -R a-w /var/www
file=$1
shift
exec /usr/bin/setpriv --reuid=65534 --regid=65534 --clear-groups --no-new-privs /usr/bin/timeout -k 5 300 php -d memory_limit=512M -d sendmail_path=/bin/false -d display_errors=stderr -f "$file" -- "$@"
