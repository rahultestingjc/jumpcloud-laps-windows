# ================================
# Windows LAPS + JumpCloud Device Attribute Sync (LEAN + 1 RETRY)
# - Fail fast if JumpCloud API fetch fails
# - Rotate local password once
# - Sync to JumpCloud device attribute (Create/Update) with ONE retry (transient-safe)
# - If sync fails -> rollback (if previous password exists) else print recovery password
# ================================

$ErrorActionPreference = "Stop"
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

# -------- CONFIG --------
# {{Apikey}} and {{device.id}} are JumpCloud Command template variables,
# substituted at dispatch time. {{Apikey}} should be a JumpCloud Automation
# Variable (admin-created); {{device.id}} is a built-in command variable.
# Never hardcode a real API key here.
$JC_ApiKey      = {{Apikey}}
$JC_SystemId    = {{device.id}}
# EU-region tenants: change this to https://console.eu.jumpcloud.com/api
$BaseUrl        = "https://console.jumpcloud.com/api"

$LocalAdmin     = "admin"
$PasswordLength = 12
$MaxRetries     = 15

# -------- HELPERS --------
function New-StrongPassword {
    param([int]$Length = 12)
    $lower = "abcdefghjkmnpqrstuvwxyz".ToCharArray()
    $upper = "ABCDEFGHJKMNPQRSTUVWXYZ".ToCharArray()
    $digit = "23456789".ToCharArray()
    $spec  = "!@#$%^&*()-_=+".ToCharArray()

    $chars  = @()
    $chars += ($lower | Get-Random -Count 1)
    $chars += ($upper | Get-Random -Count 1)
    $chars += ($digit | Get-Random -Count 1)
    $chars += ($spec  | Get-Random -Count 1)

    $all    = $lower + $upper + $digit + $spec
    $chars += ($all | Get-Random -Count ($Length - $chars.Count))

    return (-join ($chars | Get-Random -Count $chars.Count))
}

function Invoke-OnceRetry {
    param([Parameter(Mandatory=$true)][scriptblock]$Action)
    try { return & $Action }
    catch {
        Start-Sleep -Seconds 1
        return & $Action
    }
}

# -------- ENSURE LOCAL ADMIN EXISTS --------
if (-not (Get-LocalUser -Name $LocalAdmin -ErrorAction SilentlyContinue)) {
    New-LocalUser -Name $LocalAdmin -FullName $LocalAdmin -NoPassword
    Write-Host "[INFO] Created local user: $LocalAdmin"
} else {
    Write-Host "[INFO] Local user exists: $LocalAdmin"
}

$alreadyMember = Get-LocalGroupMember -Group "Administrators" -ErrorAction SilentlyContinue |
    Where-Object { $_.Name -eq "$env:COMPUTERNAME\$LocalAdmin" -or $_.Name -eq $LocalAdmin }

if (-not $alreadyMember) {
    Add-LocalGroupMember -Group "Administrators" -Member $LocalAdmin -ErrorAction Stop
    Write-Host "[INFO] Added $LocalAdmin to Administrators group"
}

# -------- JUMPCLOUD API HEADERS --------
$Headers = @{
    "x-api-key"    = $JC_ApiKey
    "Content-Type" = "application/json"
    "Accept"       = "application/json"
}

# -------- FETCH DEVICE FROM JUMPCLOUD --------
Write-Host "[INFO] Fetching JumpCloud device: $JC_SystemId"

$System = Invoke-RestMethod -Uri "$BaseUrl/systems/$JC_SystemId" -Headers $Headers -Method GET

if (-not $System) { throw "JumpCloud device not found for ID: $JC_SystemId" }

# -------- CAPTURE PREVIOUS PASSWORD (for rollback) --------
$PrevPassword = $null
$ExistingAttr = $System.attributes | Where-Object { $_.name -eq $LocalAdmin } | Select-Object -First 1
if ($ExistingAttr) {
    $PrevPassword = $ExistingAttr.value
    Write-Host "[INFO] Existing attribute '$LocalAdmin' found — rollback available"
} else {
    Write-Host "[INFO] No existing attribute '$LocalAdmin' — will create"
}

# -------- ROTATE LOCAL PASSWORD --------
$NewPassword = $null
$setOk = $false

for ($attempt = 1; $attempt -le $MaxRetries; $attempt++) {
    $NewPassword = New-StrongPassword -Length $PasswordLength
    try {
        Set-LocalUser -Name $LocalAdmin -Password (ConvertTo-SecureString $NewPassword -AsPlainText -Force) -ErrorAction Stop
        Enable-LocalUser -Name $LocalAdmin -ErrorAction SilentlyContinue | Out-Null
        $setOk = $true
        Write-Host "[OK] Local password rotated (attempt $attempt)"
        break
    } catch {
        Write-Warning "[WARN] Password set attempt $attempt failed: $($_.Exception.Message)"
        Start-Sleep -Milliseconds 150
    }
}

if (-not $setOk) {
    Write-Error "Failed to set local password after $MaxRetries attempts"
    exit 1
}

# -------- BUILD UPDATED ATTRIBUTES ARRAY --------
# Preserve any other existing attributes; update/add the LAPS entry
$Attributes = [System.Collections.Generic.List[object]]::new()

foreach ($attr in $System.attributes) {
    if ($attr.name -ne $LocalAdmin) {
        $Attributes.Add([PSCustomObject]@{ name = $attr.name; value = $attr.value })
    }
}
$Attributes.Add([PSCustomObject]@{ name = $LocalAdmin; value = $NewPassword })

# -------- SYNC TO JUMPCLOUD (ONE RETRY) --------
$PutBody = @{ attributes = $Attributes.ToArray() } | ConvertTo-Json -Depth 5

try {
    $Resp = Invoke-OnceRetry {
        Invoke-RestMethod `
            -Uri "$BaseUrl/systems/$JC_SystemId" `
            -Headers $Headers `
            -Method PUT `
            -Body $PutBody `
            -ContentType "application/json"
    }

    # Verify attribute was written
    $Written = $Resp.attributes | Where-Object { $_.name -eq $LocalAdmin }
    if (-not $Written) { throw "Attribute not found in JumpCloud response after PUT" }
}
catch {
    Write-Host "[ERROR] JumpCloud sync failed: $($_.Exception.Message)"

    if ($PrevPassword) {
        Set-LocalUser -Name $LocalAdmin -Password (ConvertTo-SecureString $PrevPassword -AsPlainText -Force)
        Write-Host "[ROLLBACK] Local password restored to previous value: $PrevPassword"
    } else {
        Write-Host "[RECOVERY PASSWORD] $NewPassword"
    }
    exit 1
}

Write-Host "[SUCCESS] Password rotated and stored in JumpCloud device attribute (name: $LocalAdmin)"
