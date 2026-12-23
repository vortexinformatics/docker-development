#Requires -Version 7.4
param([switch]$sites_only)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
Push-Location -LiteralPath $PSScriptRoot
try {
	if ($env:DOCKER_HOST -or (docker context inspect --format '{{.Endpoints.docker.Host}}') -ne 'npipe:////./pipe/dockerDesktopLinuxEngine') {
		throw 'Use the local Docker Desktop Linux engine.'
	}
	& .\certificates.ps1 -check_only
	docker compose --profile staticdata config --quiet
	$images = docker compose config --images
	$nginx = @($images -match '^nginx:.+@sha256:[0-9a-f]{64}$')
	if ($nginx.Count -ne 1) {
		throw 'Expected one pinned Nginx image.'
	}
	$folder = "$PSScriptRoot\phpdocker\nginx"
	$mounts = @(
		'-v', "$folder\verify.sh:/verify.sh:ro"
		'-v', "$folder\nginx.conf:/etc/nginx/nginx.conf:ro"
		'-v', "$folder\sites:/etc/nginx/conf.d:ro"
		'-v', "$folder\snippets:/etc/nginx/snippets:ro"
		'-v', "$folder\certs:/etc/nginx/certs:ro"
	)
	docker run --rm --pull=never --network=none --add-host php-fpm:127.0.0.1 --tmpfs /var/www @mounts --entrypoint /bin/sh $nginx[0] /verify.sh
	if ($sites_only) {
		return
	}
	& .\offline-test\offline-test.exe --verify
	& .\offline-test\offline-test.exe --database --verify
} finally {
	Pop-Location
}
