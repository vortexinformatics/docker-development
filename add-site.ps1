#Requires -Version 7.4
[CmdletBinding(SupportsShouldProcess)]
param(
	[Parameter(Mandatory)]
	[ValidatePattern('\A[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.st\.hu\z', Options = 'None')]
	[string]$hostname
)

$ErrorActionPreference = 'Stop'
$sites = "$PSScriptRoot\phpdocker\nginx\sites"
$target = Join-Path $sites "$hostname.vhost"
$pattern = '^\s*server_name\s+[^;]*(?<![\w.-])' + [regex]::Escape($hostname) + '(?=[\s;])'
$existing = Get-ChildItem $sites -Filter '*.vhost' -File | Select-String -Pattern $pattern
if ((Test-Path -LiteralPath $target) -or $existing) {
	throw "The site $hostname already exists. Review the existing configuration."
}
if ($hostname -in 'sql.st.hu', 'gatemainapi.st.hu') {
	throw 'This hostname requires its own document root.'
}
$template = Get-Content -Raw -LiteralPath "$sites\gatemain.st.hu.vhost"
if (!$template.Contains('root /var/www/vortexinformatics/web;') -or !$template.Contains('include snippets/web.conf;') -or !$template.Contains('server_name gatemain.st.hu;')) {
	throw 'Review the shared frontend template before adding another site.'
}
if ($PSCmdlet.ShouldProcess($target, 'Create shared frontend virtual host')) {
	$content = $template.Replace('gatemain.st.hu', $hostname)
	$stream = [IO.File]::Open($target, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write)
	try {
		$stream.Write([Text.Encoding]::UTF8.GetBytes($content))
	} finally {
		$stream.Dispose()
	}
	Write-Host "Created $hostname. Review the file, renew the local certificate and run .\verify.ps1 -sites_only."
}
