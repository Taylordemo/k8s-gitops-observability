# Sends traffic to the demo app so the Grafana dashboard has data.
#
# Usage (from the project folder):
#   powershell -ExecutionPolicy Bypass -File .\scripts\generate-traffic.ps1
#   powershell -ExecutionPolicy Bypass -File .\scripts\generate-traffic.ps1 -Errors
#
# -Errors  also sends failing requests, which makes the error-rate alert fire
# -Count   number of rounds to send (0 = keep going until you press Ctrl+C)
param(
    [string]$Url = "http://localhost:8080",
    [switch]$Errors,
    [int]$Count = 0
)

function Send-Request($Path) {
    try {
        Invoke-WebRequest -Uri "$Url$Path" -UseBasicParsing -TimeoutSec 5 | Out-Null
    }
    catch {
        # A 500 response raises an error in PowerShell. That is expected for /error.
    }
}

Write-Host "Sending traffic to $Url (press Ctrl+C to stop)"
$round = 0
while ($Count -eq 0 -or $round -lt $Count) {
    Send-Request "/"
    Send-Request "/health"
    if ((Get-Random -Maximum 4) -eq 0) { Send-Request "/slow" }
    if ($Errors) {
        Send-Request "/error"
        Send-Request "/error"
    }
    Start-Sleep -Milliseconds 300
    $round++
}
