#Requires -Version 7.4
param([string]$php_image = 'php8-php-fpm')

$ErrorActionPreference = 'Stop'
$repository = Split-Path $PSScriptRoot
$www = [IO.Path]::GetFullPath("$repository\..\server\www")
$compiler = "$env:SystemRoot\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
$local = "$repository\.local"
$client = 'C:\Program Files\Docker\Docker\resources\bin\docker.exe'

function imageId([string]$image) {
	$id = & $client --host npipe:////./pipe/dockerDesktopLinuxEngine image inspect --format '{{.Id}}' $image
	if ($LASTEXITCODE -ne 0 -or $id -cnotmatch '^sha256:[0-9a-f]{64}$') {
		throw "Missing local image $image. Run setup.ps1 first."
	}
	return $id
}

Push-Location -LiteralPath $PSScriptRoot
try {
	$images = & $client compose --project-directory $repository config --images
	if ($LASTEXITCODE -ne 0) {
		throw 'Cannot read Compose image settings.'
	}
	$db_image = @($images -match '^mariadb:.+@sha256:[0-9a-f]{64}$')
	if ($db_image.Count -ne 1) {
		throw 'Expected one pinned MariaDB image.'
	}
	$php_id = imageId $php_image
	$db_id = imageId $db_image[0]
	[IO.Directory]::CreateDirectory($local) | Out-Null
	[IO.Directory]::CreateDirectory("$PSScriptRoot\client") | Out-Null
	# Bake trusted values into the binary. Never load a project config at runtime.
	@"
internal static partial class OfflineTest {
	const string root = @"$www";
	const string php_image = "$php_id";
	const string db_image = "$db_id";
}
"@ | Set-Content -LiteralPath "$local\machine.cs" -Encoding utf8BOM
	& $compiler /nologo /noconfig /optimize+ /target:exe /out:offline-test.exe /r:System.dll /r:System.Core.dll /r:System.IO.Compression.dll /resource:start.sh,start.sh /resource:prepare.php,prepare.php /resource:verify.php,verify.php launcher.cs "$local\machine.cs"
	if ($LASTEXITCODE -ne 0) {
		throw 'Failed to build offline-test.exe'
	}
} finally {
	Pop-Location
}
