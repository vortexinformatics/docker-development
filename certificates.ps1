#Requires -Version 7.4
using namespace System.Security.Cryptography
using namespace System.Security.Cryptography.X509Certificates

param([switch]$renew, [switch]$check_only)

$ErrorActionPreference = 'Stop'
$nginx = "$PSScriptRoot\phpdocker\nginx"
$sites = @(Get-ChildItem "$nginx\sites" -Filter '*.st.hu.vhost' -File | Sort-Object Name | Select-Object -ExpandProperty BaseName)
if (!$sites.Count) {
	throw 'Missing local sites.'
}
$aliases = $sites -replace '\.st\.hu$', '.localhost'
$names = $sites + $aliases
$folder = "$nginx\certs"
if (!$check_only) {
	[IO.Directory]::CreateDirectory($folder) | Out-Null
	[IO.Directory]::CreateDirectory("$PSScriptRoot\.local") | Out-Null
	$sites | ForEach-Object { "127.0.0.1 $_" } | Set-Content "$PSScriptRoot\.local\hosts.txt" -Encoding ascii
}

$crt = "$folder\sites.crt"
$key = "$folder\sites.key"
if ($check_only -or (!$renew -and ((Test-Path $crt) -or (Test-Path $key)))) {
	$current = [X509Certificate2]::CreateFromPemFile($crt, $key)
	try {
		if ($current.NotAfter -lt (Get-Date).AddDays(14) -or ($names | Where-Object { !$current.MatchesHostname($_) })) {
			throw 'Certificate renewal required. Run .\certificates.ps1 -Renew and trust the new certificate.'
		}
	} finally {
		$current.Dispose()
	}
	return
}

$rsa = [RSA]::Create(3072)
try {
	$request = [CertificateRequest]::new("CN=$($sites[0])", $rsa, [HashAlgorithmName]::SHA256, [RSASignaturePadding]::Pkcs1)
	$san = [SubjectAlternativeNameBuilder]::new()
	foreach ($name in $names) {
		$san.AddDnsName($name)
	}
	$request.CertificateExtensions.Add($san.Build())
	$request.CertificateExtensions.Add([X509BasicConstraintsExtension]::new($false, $false, 0, $true))
	$usage = [OidCollection]::new()
	$usage.Add([Oid]::new('1.3.6.1.5.5.7.3.1')) | Out-Null
	$request.CertificateExtensions.Add([X509EnhancedKeyUsageExtension]::new($usage, $false))
	$now = [DateTimeOffset]::UtcNow
	$certificate = $request.CreateSelfSigned($now.AddMinutes(-10), $now.AddDays(365))
	[IO.File]::WriteAllText($key, $rsa.ExportPkcs8PrivateKeyPem())
	[IO.File]::WriteAllText($crt, $certificate.ExportCertificatePem())
	Write-Host "Generated a local HTTPS certificate. Review and trust it on this machine as described in readme.md."
	$certificate.Dispose()
} finally {
	$rsa.Dispose()
}
