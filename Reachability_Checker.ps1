param(
    [switch]$NoPause,
    [switch]$AutoAgree   # If set, skip the disclaimer prompt (useful for automation)
)

# ===================== DISCLAIMER =====================
if (-not $AutoAgree) {
    Clear-Host
    $border = ('#' * 70)
    Write-Host $border -ForegroundColor Green
    Write-Host ""
    Write-Host ("# {0,-66} #" -f "Unified Script for IP and Domain/URL verification") -ForegroundColor Green
    Write-Host ("# {0,-66} #" -f "Allows users to verify IP reachability or connectivity to domains") -ForegroundColor Green
    Write-Host ""
    Write-Host $border -ForegroundColor Green

    # Disclaimer text (kept exactly as provided)
    Write-Host ""
    Write-Host "DISCLAIMER: This script is provided for informational purposes only. Usage is at your own risk." -ForegroundColor Blue
    Write-Host "The user assumes all responsibility for compliance with applicable laws and regulations regarding network testing and analysis." -ForegroundColor Blue
    Write-Host ""

    # Prompt loop
    do {
        $agree = Read-Host "Do you agree to the terms and conditions (yes/no)?"
    } while ($agree -notin @('yes','no','y','n'))

    if ($agree -in @('no','n')) {
        Write-Host "Exiting. You did not accept the terms." -ForegroundColor Red
        exit 1
    }
}
# ======================================================

# ---------------------------------------------
# Helper: Test a TCP port with timeout
# ---------------------------------------------
function Test-Port {
    param (
        [string]$IPAddress,
        [int]$Port,
        [int]$Timeout = 2000
    )
    $tcpClient = $null
    try {
        $tcpClient = New-Object System.Net.Sockets.TcpClient
        $asyncResult = $tcpClient.BeginConnect($IPAddress, $Port, $null, $null)
        $waitHandle = $asyncResult.AsyncWaitHandle
        if ($waitHandle.WaitOne($Timeout, $false)) {
            $tcpClient.EndConnect($asyncResult)
            return $true
        } else {
            return $false
        }
    } catch {
        return $false
    } finally {
        if ($tcpClient) { $tcpClient.Close() }
    }
}

# ---------------------------------------------
# Helper: HTTP HEAD for Domain probing
# ---------------------------------------------
function Test-HttpHead {
    param ([string]$DomainOrUrl)
    if ($DomainOrUrl -notmatch "^https?://") { $url = "http://$DomainOrUrl" } else { $url = $DomainOrUrl }
    try {
        $request = [System.Net.WebRequest]::Create($url)
        $request.Method = "HEAD"
        $request.Timeout = 2000  # 2 seconds
        $response = $request.GetResponse()
        $response.Close()
        return $true
    } catch {
        return $false
    }
}

# ---------------------------------------------
# Script Start
# ---------------------------------------------
Clear-Host
    Write-Host $border -ForegroundColor Green
    Write-Host ""
    Write-Host ("# {0,-66} #" -f "Unified Script for IP and Domain/URL verification") -ForegroundColor Green
    Write-Host ("# {0,-66} #" -f "Allows users to verify IP reachability or connectivity to domains") -ForegroundColor Green
    Write-Host ""
    Write-Host $border -ForegroundColor Green

# --- User Input ---
Write-Host ""
Write-Host "Select input type:" -ForegroundColor Cyan
Write-Host "1. IP Addresses"
Write-Host "2. Domain Names"
$typeChoice = Read-Host "Enter your choice (1 for IPs, 2 for Domains)"

if ($typeChoice -ne "1" -and $typeChoice -ne "2") {
    Write-Host "Invalid choice. Exiting..." -ForegroundColor Red
    Pause
    exit 1
}

$inputFile = Read-Host "Enter the full path to the input file"
if (-not (Test-Path $inputFile)) {
    Write-Host "File not found. Exiting..." -ForegroundColor Red
    Pause
    exit 1
}

$inputs = Get-Content $inputFile | Where-Object { $_.Trim() -ne "" }
if ($inputs.Count -eq 0) {
    Write-Host "File is empty. Exiting..." -ForegroundColor Red
    Pause
    exit 1
}

# --- Define Ports to Test ---
$portsToTest = @(80, 443, 3389, 22, 8080, 135, 139)

# --- Initialize Counters and Results ---
$results = @()
$categoryCounters = @{
    "Unblocked"   = 0
    "Unreachable" = 0
}
$total = $inputs.Count

# --- Processing Loop ---
$i = 0
foreach ($entry in $inputs) {
    $i++
    Write-Progress -Activity "Testing Targets" -Status "Progress: $i / $total" -PercentComplete (($i / $total) * 100)

    if ($typeChoice -eq "1") {
        # =========================
        # IP Testing Logic
        # =========================
        $pingResult = Test-Connection -ComputerName $entry -Count 1 -Quiet -ErrorAction SilentlyContinue
        $portReachable = $false
        $httpReachable = "N/A"

        if (-not $pingResult) {
            foreach ($port in $portsToTest) {
                if (Test-Port -IPAddress $entry -Port $port) {
                    $portReachable = $true
                    break
                }
            }
        }

        if ($pingResult -or $portReachable) {
            $category = "Unblocked"
            $categoryCounters["Unblocked"]++
        }
        else {
            $category = "Unreachable"
            $categoryCounters["Unreachable"]++
        }

        $results += [PSCustomObject]@{
            Target        = $entry
            PingResult    = $pingResult
            PortReachable = $portReachable
            TCP80         = "N/A"
            TCP443        = "N/A"
            HttpReachable = $httpReachable
            Category      = $category
        }
    }
    elseif ($typeChoice -eq "2") {
        # =========================
        # Domain Testing Logic
        # =========================
        $pingResult = Test-Connection -ComputerName $entry -Count 1 -Quiet -ErrorAction SilentlyContinue

        # Check TCP 80 and 443 explicitly
        $tcp80 = Test-Port -IPAddress $entry -Port 80
        $tcp443 = Test-Port -IPAddress $entry -Port 443

        # HTTP HEAD test
        $httpReachable = Test-HttpHead -DomainOrUrl $entry

        if ($tcp80 -or $tcp443 -or $httpReachable) {
            $category = "Unblocked"
            $categoryCounters["Unblocked"]++
        }
        else {
            $category = "Unreachable"
            $categoryCounters["Unreachable"]++
        }

        $results += [PSCustomObject]@{
            Target        = $entry
            PingResult    = $pingResult
            PortReachable = "N/A"
            TCP80         = $tcp80
            TCP443        = $tcp443
            HttpReachable = $httpReachable
            Category      = $category
        }
    }
}

# --- Output Summary ---
Write-Host ""
Write-Host ""
Write-Host "`n================= SUMMARY =================" -ForegroundColor Cyan
foreach ($category in $categoryCounters.Keys) {
    $color = "White"
    if ($category -eq "Unblocked") { $color = "Green" }
    elseif ($category -eq "Unreachable") { $color = "Red" }

    Write-Host ("{0,-20} : {1}" -f $category, $categoryCounters[$category]) -ForegroundColor $color
}

# Save Results to CSV (detailed)
$csvPath = Join-Path (Split-Path $inputFile) "TestResults.csv"
$results | Export-Csv -Path $csvPath -NoTypeInformation -Force
Write-Host "Detailed results saved to: $csvPath" -ForegroundColor Green

if (-not $NoPause) { Pause }
