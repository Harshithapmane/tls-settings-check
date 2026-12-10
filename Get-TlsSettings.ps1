<#
.SYNOPSIS
  Reads SCHANNEL TLS 1.0/1.1/1.2 Server+Client settings from remote Windows servers
  and writes a CSV matching the NNT TLS spreadsheet columns.

.USAGE
  .\Get-TlsSettings.ps1 -HostFile .\hosts.txt
  .\Get-TlsSettings.ps1 -HostFile .\hosts.txt -Credential (Get-Credential) -OutFile .\tls_results.csv

  Requires PowerShell remoting (WinRM) to the targets and admin rights on them.
  Read-only: nothing is changed on the servers.
#>
param(
    [Parameter(Mandatory)] [string]$HostFile,
    [string]$OutFile = ".\TLS_Results_$(Get-Date -Format yyyyMMdd_HHmm).csv",
    [pscredential]$Credential,
    [int]$ThrottleLimit = 32
)

$hosts = Get-Content $HostFile | ForEach-Object { $_.Trim() } | Where-Object { $_ }

$sb = {
    $base = 'HKLM:\SYSTEM\CurrentControlSet\Control\SecurityProviders\SCHANNEL\Protocols'
    $os   = Get-CimInstance Win32_OperatingSystem
    $row  = [ordered]@{
        Host      = $env:COMPUTERNAME
        OS        = $os.Caption
        Build     = [int]$os.BuildNumber
        Reachable = 'Yes'
        Error     = ''
    }

    foreach ($p in 'TLS 1.0', 'TLS 1.1', 'TLS 1.2') {
        foreach ($r in 'Server', 'Client') {
            $path = Join-Path $base "$p\$r"
            $en = $null; $dbd = $null
            if (Test-Path $path) {
                $k   = Get-ItemProperty -Path $path -ErrorAction SilentlyContinue
                $en  = $k.Enabled
                $dbd = $k.DisabledByDefault
            }
            # Registry DWORD 0xFFFFFFFF reads as -1 and means ENABLED; 0 = disabled; missing = OS default
            if     ($null -eq $en) { $status = 'Not configured (OS default)' }
            elseif ($en -eq 0)     { $status = 'Disabled' }
            else                   { $status = 'Enabled' }
            if ($status -eq 'Enabled' -and $dbd -eq 1) { $status = 'Enabled (but DisabledByDefault=1)' }

            $row["$p $r"]     = $status
            $row["$p $r raw"] = "Enabled=$(if($null -eq $en){'<missing>'}else{$en}); DisabledByDefault=$(if($null -eq $dbd){'<missing>'}else{$dbd})"
        }
    }

    # .NET strong crypto (affects whether .NET apps use TLS 1.2 by default)
    foreach ($n in @(
        @('DotNet64 SchUseStrongCrypto', 'HKLM:\SOFTWARE\Microsoft\.NETFramework\v4.0.30319'),
        @('DotNet32 SchUseStrongCrypto', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\.NETFramework\v4.0.30319'))) {
        $v = (Get-ItemProperty -Path $n[1] -Name SchUseStrongCrypto -ErrorAction SilentlyContinue).SchUseStrongCrypto
        $row[$n[0]] = if ($null -eq $v) { '<missing>' } else { $v }
    }

    [pscustomobject]$row
}

$params = @{
    ComputerName  = $hosts
    ScriptBlock   = $sb
    ThrottleLimit = $ThrottleLimit
    ErrorAction   = 'SilentlyContinue'
    ErrorVariable = 'remoteErrors'
}
if ($Credential) { $params.Credential = $Credential }

$results = Invoke-Command @params | Select-Object * -ExcludeProperty PSComputerName, RunspaceId, PSShowComputerName

# Hosts that failed or could not be reached
$ok = $results.Host
$failed = foreach ($e in $remoteErrors) {
    [pscustomobject]@{
        Host      = "$($e.TargetObject)"
        Reachable = 'No'
        Error     = ($e.Exception.Message -replace '\s+', ' ')
    }
}
# Also flag any requested host that returned nothing and has no error row
$seen = @($ok) + @($failed.Host)
$silent = foreach ($h in $hosts) {
    if (-not ($seen | Where-Object { $_ -and ($h -like "$_*" -or $_ -like "$($h.Split('.')[0])*") })) {
        [pscustomobject]@{ Host = $h; Reachable = 'No'; Error = 'No response' }
    }
}

$all = @($results) + @($failed) + @($silent)
$all | Export-Csv -Path $OutFile -NoTypeInformation -Encoding UTF8

Write-Host "`nDone. $(@($results).Count) of $($hosts.Count) hosts read. Output: $OutFile" -ForegroundColor Green
if (@($failed).Count + @($silent).Count) {
    Write-Host "Unreachable / failed hosts:" -ForegroundColor Yellow
    @($failed) + @($silent) | Format-Table Host, Error -AutoSize
}
$results | Format-Table Host, OS, 'TLS 1.0 Server', 'TLS 1.0 Client', 'TLS 1.1 Server', 'TLS 1.1 Client', 'TLS 1.2 Server', 'TLS 1.2 Client' -AutoSize
