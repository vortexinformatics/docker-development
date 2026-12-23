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
$root_crt = "$PSScriptRoot\.local\sites-root.crt"

function testLocalCertificate([X509Certificate2]$certificate, [X509Certificate2]$authority) {
	if ($certificate.NotAfter -lt (Get-Date).AddDays(14) -or ($names | Where-Object { !$certificate.MatchesHostname($_) })) {
		throw 'Certificate renewal required. Run .\certificates.ps1 -renew and trust the new sites-root.crt.'
	}
	$chain = [X509Chain]::new()
	try {
		$chain.ChainPolicy.TrustMode = [X509ChainTrustMode]::CustomRootTrust
		$chain.ChainPolicy.CustomTrustStore.Add($authority) | Out-Null
		$chain.ChainPolicy.RevocationMode = [X509RevocationMode]::NoCheck
		$chain.ChainPolicy.DisableCertificateDownloads = $true
		$chain.ChainPolicy.ApplicationPolicy.Add([Oid]::new('1.3.6.1.5.5.7.3.1')) | Out-Null
		if (!$chain.Build($certificate) -or $chain.ChainElements.Count -ne 2) {
			throw 'The Nginx server certificate must chain to the local sites-root.crt.'
		}
	} finally {
		$chain.Dispose()
	}
}

if ($check_only -or (!$renew -and ((Test-Path $crt) -or (Test-Path $key) -or (Test-Path $root_crt)))) {
	if (!(Test-Path $root_crt)) {
		throw 'Legacy certificate. Run .\certificates.ps1 -renew and follow the trust and reload steps in readme.md.'
	}
	$current = [X509Certificate2]::CreateFromPemFile($crt, $key)
	try {
		$authority = [X509Certificate2]::CreateFromPem([IO.File]::ReadAllText($root_crt))
		try {
			testLocalCertificate $current $authority
		} finally {
			$authority.Dispose()
		}
	} finally {
		$current.Dispose()
	}
	return
}

# One local signing key per issuance. Only the server key is exported.
$issuer_key = [RSA]::Create(3072)
$rsa = [RSA]::Create(3072)
$authority = $null
$certificate = $null
try {
	$now = [DateTimeOffset]::UtcNow
	$usage = [OidCollection]::new()
	$usage.Add([Oid]::new('1.3.6.1.5.5.7.3.1')) | Out-Null
	$id = [Guid]::NewGuid().ToString('N').Substring(0, 12)
	$issuer = [CertificateRequest]::new("CN=Local Docker Sites $id", $issuer_key, [HashAlgorithmName]::SHA256, [RSASignaturePadding]::Pkcs1)
	$issuer.CertificateExtensions.Add([X509BasicConstraintsExtension]::new($true, $true, 0, $true))
	$issuer.CertificateExtensions.Add([X509KeyUsageExtension]::new([X509KeyUsageFlags]::KeyCertSign -bor [X509KeyUsageFlags]::CrlSign, $true))
	$issuer.CertificateExtensions.Add([X509EnhancedKeyUsageExtension]::new($usage, $false))
	$issuer.CertificateExtensions.Add([X509SubjectKeyIdentifierExtension]::new($issuer.PublicKey, $false))
	$authority = $issuer.CreateSelfSigned($now.AddMinutes(-15), $now.AddDays(366))

	$request = [CertificateRequest]::new("CN=$($sites[0])", $rsa, [HashAlgorithmName]::SHA256, [RSASignaturePadding]::Pkcs1)
	$san = [SubjectAlternativeNameBuilder]::new()
	foreach ($name in $names) {
		$san.AddDnsName($name)
	}
	$request.CertificateExtensions.Add($san.Build())
	$request.CertificateExtensions.Add([X509BasicConstraintsExtension]::new($false, $false, 0, $true))
	$request.CertificateExtensions.Add([X509KeyUsageExtension]::new([X509KeyUsageFlags]::DigitalSignature -bor [X509KeyUsageFlags]::KeyEncipherment, $true))
	$request.CertificateExtensions.Add([X509EnhancedKeyUsageExtension]::new($usage, $false))
	$request.CertificateExtensions.Add([X509SubjectKeyIdentifierExtension]::new($request.PublicKey, $false))
	$request.CertificateExtensions.Add([X509AuthorityKeyIdentifierExtension]::CreateFromCertificate($authority, $true, $false))
	$certificate = $request.Create($authority, $now.AddMinutes(-10), $now.AddDays(365), [RandomNumberGenerator]::GetBytes(16))
	testLocalCertificate $certificate $authority
	[IO.File]::WriteAllText($key, $rsa.ExportPkcs8PrivateKeyPem())
	[IO.File]::WriteAllText($crt, $certificate.ExportCertificatePem())
	[IO.File]::WriteAllText($root_crt, $authority.ExportCertificatePem())
	Write-Host "Review and trust .local\sites-root.crt for this user. Thumbprint $($authority.Thumbprint)"
} finally {
	${certificate}?.Dispose()
	${authority}?.Dispose()
	$issuer_key.Dispose()
	$rsa.Dispose()
}
