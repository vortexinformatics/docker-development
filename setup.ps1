#Requires -Version 7.4
param(
	[switch]$import_php8,
	[switch]$rebuild
)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true

function mongoVolume([string]$destination, [string]$fallback) {
	if ('php8-mongo' -notin $containers) {
		return $fallback
	}
	$mounts = docker inspect php8-mongo --format '{{json .Mounts}}' | ConvertFrom-Json
	$mount = $mounts | Where-Object Destination -eq $destination
	if ($mount.Type -ne 'volume' -or $mount.Name -notmatch '^[a-zA-Z0-9][a-zA-Z0-9_.-]+$') {
		throw "Inspect php8-mongo before adopting $destination."
	}
	return $mount.Name
}

function initializeSettings {
	if (Test-Path .env) {
		return
	}
	if ($import_php8) {
		$source = Get-Content -Raw -LiteralPath '..\php8\docker-compose.yml'
		if ($source -notmatch '(?m)^\s*-\s*MARIADB_ROOT_PASSWORD=([A-Za-z0-9._-]+)\s*$') {
			throw 'Configure the existing password in .env manually.'
		}
		$password = $Matches[1]
	} elseif ('php8_mariadb_data' -in $volumes) {
		throw 'Existing MariaDB volume found. Use -import_php8 or supply the current settings in .env.'
	} else {
		$password = [Convert]::ToHexString([Security.Cryptography.RandomNumberGenerator]::GetBytes(24))
	}
	@(
		"MARIADB_ROOT_PASSWORD=$password"
		"MONGO_DATA_VOLUME=$mongo_data"
		"MONGO_CONFIG_VOLUME=$mongo_config"
	) | Set-Content -LiteralPath .env -Encoding ascii
}

Push-Location -LiteralPath $PSScriptRoot
try {
	if (!$IsWindows -or $env:DOCKER_HOST -or (docker context inspect --format '{{.Endpoints.docker.Host}}') -ne 'npipe:////./pipe/dockerDesktopLinuxEngine') {
		throw 'Use Docker Desktop with the local desktop-linux context and no DOCKER_HOST override.'
	}
	docker version --format '{{.Server.Version}}'
	$containers = @(docker ps -a --format '{{.Names}}')
	$volumes = @(docker volume ls --format '{{.Name}}')
	$mongo_data = mongoVolume '/data/db' 'php8_mongo_data'
	$mongo_config = mongoVolume '/data/configdb' 'php8_mongo_config'
	initializeSettings
	docker compose --profile staticdata config --quiet
	$settings = docker compose config --format json | ConvertFrom-Json
	if ($settings.name -ne 'php8' -or $settings.volumes.mariadb_data_linux.name -ne 'php8_mariadb_data') {
		throw 'Unexpected Compose project or MariaDB volume.'
	}
	if ('php8-mongo' -in $containers -and ($settings.volumes.mongo_data.name -ne $mongo_data -or $settings.volumes.mongo_config.name -ne $mongo_config)) {
		throw 'MongoDB volume mismatch. Check .env before switching folders.'
	}
	if ('php8-mysql' -in $containers) {
		$mounts = docker inspect php8-mysql --format '{{json .Mounts}}' | ConvertFrom-Json
		if (($mounts | Where-Object Destination -eq '/var/lib/mysql').Name -ne 'php8_mariadb_data') {
			throw 'Existing MariaDB data uses a different mount.'
		}
	}

	foreach ($directory in '..\server\www\log\nginx', '..\server\sql') {
		[IO.Directory]::CreateDirectory((Join-Path $PSScriptRoot $directory)) | Out-Null
	}
	foreach ($app in 'vortexinformatics\web', 'vortexinformatics\gatemainapi', 'phpmyadmin') {
		if (!(Test-Path "..\server\www\$app\index.php")) {
			Write-Warning "Missing ..\server\www\$app\index.php. Restore the application separately."
		}
	}
	& .\certificates.ps1
	$images = @(docker image ls --format '{{.Repository}}:{{.Tag}}')
	if ($rebuild -or 'php8-php-fpm:latest' -notin $images) {
		docker compose build php-fpm
	}
	$digests = @(docker image ls --digests --no-trunc --format '{{.Digest}}')
	foreach ($service in 'mysql', 'mongo', 'memcached', 'webserver') {
		$image = $settings.services.$service.image
		if (($image -split '@')[-1] -notin $digests) {
			docker compose pull $service
		}
	}
	& .\offline-test\build.ps1
	& .\verify.ps1

	foreach ($volume in 'php8_mariadb_data', $settings.volumes.mongo_data.name, $settings.volumes.mongo_config.name) {
		if ($volume -notin $volumes) {
			if ($volume -notin 'php8_mariadb_data', 'php8_mongo_data', 'php8_mongo_config') {
				throw "Existing external volume missing ($volume). Check .env."
			}
			docker volume create $volume
		}
	}
	Write-Host 'Setup complete. Review .local\hosts.txt and certificate trust before starting Compose.'
} finally {
	Pop-Location
}
