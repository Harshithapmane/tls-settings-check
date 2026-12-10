# tls-settings-check

Read-only PowerShell script that collects SCHANNEL TLS 1.0 / 1.1 / 1.2 (Server and Client) settings
from a list of Windows servers over WinRM and writes the results to a CSV.

## Usage
```powershell
.\Get-TlsSettings.ps1 -HostFile .\hosts.txt -Credential (Get-Credential)
```
`hosts.txt` is one server name per line (not included in this repo).

The script only reads registry values and writes a CSV locally. It changes nothing on the servers.
