<#
.SYNOPSIS
    Enhanced ARO Pre-Deployment Validation Script

.DESCRIPTION
    Performs comprehensive validation of Azure subscription readiness for ARO deployment.
    Includes checks for subscription, providers, quota, network, pull secret, and VM zone availability.
    Features: Interactive region selection, detailed reports, auto-fix suggestions, and export capabilities.

.PARAMETER Location
    Azure region to validate (leave empty for interactive menu)

.PARAMETER PullSecretPath
    Path to Red Hat pull secret file (default: pull-secret.txt)

.PARAMETER CheckZones
    Check VM SKU availability across zones (default: true)

.PARAMETER ExportReport
    Export validation results to a file

.PARAMETER Verbose
    Enable verbose logging

.EXAMPLE
    .\ARO-Quick-Validation-Enhanced.ps1
    
.EXAMPLE
    .\ARO-Quick-Validation-Enhanced.ps1 -Location "westus2" -ExportReport

.NOTES
    File Name      : ARO-Quick-Validation-Enhanced.ps1
    Author         : Microsoft
    Prerequisite   : Azure CLI installed and logged in
    Version        : 2.0
#>

#Requires -Version 5.1

param(
    [Parameter(Mandatory=$false)]
    [string]$Location = "",
    
    [Parameter(Mandatory=$false)]
    [string]$PullSecretPath = "pull-secret.txt",
    
    [Parameter(Mandatory=$false)]
    [bool]$CheckZones = $true,
    
    [Parameter(Mandatory=$false)]
    [switch]$ExportReport,
    
    [Parameter(Mandatory=$false)]
    [switch]$VerboseLogging
)

# ============================================================
# Helper Functions
# ============================================================

function Write-ColorOutput {
    param(
        [Parameter(Mandatory=$true)]
        [string]$Message,
        
        [Parameter(Mandatory=$false)]
        [ValidateSet('Success','Warning','Error','Info','Header')]
        [string]$Type = 'Info'
    )
    
    $color = switch ($Type) {
        'Success' { 'Green' }
        'Warning' { 'Yellow' }
        'Error'   { 'Red' }
        'Info'    { 'Cyan' }
        'Header'  { 'Magenta' }
    }
    
    Write-Host $Message -ForegroundColor $color
}

function Write-SectionHeader {
    param([string]$Title)
    Write-Host ""
    Write-ColorOutput "=========================================" -Type Header
    Write-ColorOutput $Title -Type Header
    Write-ColorOutput "=========================================" -Type Header
}

function Add-CheckResult {
    param(
        [string]$CheckName,
        [string]$Status,
        [string]$Details = "",
        [string]$Recommendation = ""
    )
    
    $script:checkResults += [PSCustomObject]@{
        Check = $CheckName
        Status = $Status
        Details = $Details
        Recommendation = $Recommendation
        Timestamp = Get-Date
    }
}

function Write-VerboseLog {
    param([string]$Message)
    if ($VerboseLogging) {
        Write-Host "  [VERBOSE] $Message" -ForegroundColor DarkGray
    }
}

function Show-SummaryTable {
    Write-Host ""
    Write-Host "????????????????????????????????????????????????????????" -ForegroundColor Cyan
    Write-Host "?         Validation Results Summary Table             ?" -ForegroundColor Cyan
    Write-Host "????????????????????????????????????????????????????????" -ForegroundColor Cyan
    Write-Host ""
    
    $width = 70
    Write-Host ("?" + "?" * ($width-2) + "?") -ForegroundColor Gray
    Write-Host ("? " + "Check Name".PadRight(25) + "? Status  ? Details".PadRight(35) + "?") -ForegroundColor Gray
    Write-Host ("?" + "?" * 26 + "?" + "?" * 9 + "?" + "?" * ($width-37) + "?") -ForegroundColor Gray
    
    foreach ($result in $script:checkResults) {
        $statusColor = switch ($result.Status) {
            "PASSED" { "Green" }
            "FAILED" { "Red" }
            "WARNING" { "Yellow" }
            default { "White" }
        }
        
        $statusSymbol = switch ($result.Status) {
            "PASSED" { "?" }
            "FAILED" { "?" }
            "WARNING" { "?? " }
            default { "?? " }
        }
        
        $checkNamePadded = $result.Check.PadRight(23).Substring(0,23)
        $statusPadded = ($statusSymbol + $result.Status).PadRight(7).Substring(0,7)
        $detailsPadded = $result.Details.PadRight(33).Substring(0,33)
        
        Write-Host ("? " + $checkNamePadded + "? ") -NoNewline -ForegroundColor White
        Write-Host $statusPadded -NoNewline -ForegroundColor $statusColor
        Write-Host (" ? " + $detailsPadded + "?") -ForegroundColor White
    }
    
    Write-Host ("?" + "?" * ($width-2) + "?") -ForegroundColor Gray
}

# ============================================================
# Initialize
# ============================================================

$script:checks = @{
    Passed = 0
    Failed = 0
    Warnings = 0
}

$script:checkResults = @()
$script:startTime = Get-Date
$script:failedChecks = @()

# ============================================================
# Interactive Region Selection
# ============================================================

if ([string]::IsNullOrWhiteSpace($Location)) {
    Clear-Host
    Write-Host ""
    Write-Host "??????????????????????????????????????????????????????????" -ForegroundColor Cyan
    Write-Host "?   Azure Red Hat OpenShift (ARO) Validation Tool v2.0  ?" -ForegroundColor Cyan
    Write-Host "??????????????????????????????????????????????????????????" -ForegroundColor Cyan
    Write-Host ""
    Write-Host "Select Azure region for ARO deployment:" -ForegroundColor White
    Write-Host ""
    Write-Host "  1. ?? East US          (default)" -ForegroundColor White
    Write-Host "  2. ?? East US 2                 " -ForegroundColor White
    Write-Host "  3. ?? West US 2                 " -ForegroundColor White
    Write-Host "  4. ?? Central US                " -ForegroundColor White
    Write-Host "  5. ?? North Europe              " -ForegroundColor White
    Write-Host "  6. ?? West Europe               " -ForegroundColor White
    Write-Host "  7. ?? Southeast Asia            " -ForegroundColor White
    Write-Host "  8. ???? UK South                  " -ForegroundColor White
    Write-Host "  9. ??  Custom region             " -ForegroundColor White
    Write-Host ""
    
    $choice = Read-Host "Enter choice (1-9, or press Enter for default)"
    
    if ([string]::IsNullOrWhiteSpace($choice)) {
        $choice = "1"
    }
    
    switch ($choice) {
        "1" { $Location = "eastus"; $LocationDisplay = "East US" }
        "2" { $Location = "eastus2"; $LocationDisplay = "East US 2" }
        "3" { $Location = "westus2"; $LocationDisplay = "West US 2" }
        "4" { $Location = "centralus"; $LocationDisplay = "Central US" }
        "5" { $Location = "northeurope"; $LocationDisplay = "North Europe" }
        "6" { $Location = "westeurope"; $LocationDisplay = "West Europe" }
        "7" { $Location = "southeastasia"; $LocationDisplay = "Southeast Asia" }
        "8" { $Location = "uksouth"; $LocationDisplay = "UK South" }
        "9" { 
            $Location = Read-Host "Enter custom region (e.g., australiaeast)"
            $Location = $Location.Trim().ToLower()
            $LocationDisplay = $Location
        }
        default { $Location = "eastus"; $LocationDisplay = "East US" }
    }
    
    Write-Host ""
    Write-Host "? Selected region: $LocationDisplay ($Location)" -ForegroundColor Green
    Start-Sleep -Seconds 1
    Clear-Host
} else {
    $LocationDisplay = $Location
}

# ============================================================
# Start Validation
# ============================================================

Write-SectionHeader "ARO Pre-Deployment Validation"
Write-Host "Region: $LocationDisplay ($Location)" -ForegroundColor Gray
Write-Host "Started: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')" -ForegroundColor Gray
Write-Host ""
Write-Host "??  Estimated time: 2-3 minutes" -ForegroundColor Yellow
Write-Host "?? Requires: Internet connection to Azure and Red Hat" -ForegroundColor Yellow
Write-Host ""
$continue = Read-Host "Press Enter to start validation, or Ctrl+C to cancel"
Write-Host ""

# ============================================================
# 1. Check Subscription (?? ~2 seconds)
# ============================================================
Write-ColorOutput "? Checking Subscription... (?? ~2 seconds)" -Type Info
Write-VerboseLog "Executing: az account show"

try {
    $subscription = az account show --output json 2>$null | ConvertFrom-Json
    
    if ($subscription) {
        Write-Host ""
        Write-Host "  Name: $($subscription.name)" -ForegroundColor White
        Write-Host "  ID: $($subscription.id)" -ForegroundColor White
        Write-Host "  State: $($subscription.state)" -ForegroundColor White
        
        if ($subscription.state -eq "Enabled") {
            Write-ColorOutput "  ? Subscription is enabled" -Type Success
            $script:checks.Passed++
            Add-CheckResult -CheckName "Subscription" -Status "PASSED" -Details "Active and enabled"
        } else {
            Write-ColorOutput "  ? Subscription is not enabled: $($subscription.state)" -Type Error
            $script:checks.Failed++
            $script:failedChecks += "Subscription"
            Add-CheckResult -CheckName "Subscription" -Status "FAILED" -Details $subscription.state -Recommendation "Contact Azure support"
        }
    } else {
        Write-ColorOutput "  ? Not logged into Azure CLI" -Type Error
        Write-ColorOutput "  Run: az login" -Type Info
        $script:checks.Failed++
        $script:failedChecks += "Subscription"
        Add-CheckResult -CheckName "Subscription" -Status "FAILED" -Details "Not logged in" -Recommendation "Run: az login"
        exit 1
    }
} catch {
    Write-ColorOutput "  ? Failed to get subscription info: $_" -Type Error
    $script:checks.Failed++
    $script:failedChecks += "Subscription"
    Add-CheckResult -CheckName "Subscription" -Status "FAILED" -Details "Error: $_"
}

# ============================================================
# 2. Check Resource Providers (?? ~5 seconds)
# ============================================================
Write-Host ""
Write-ColorOutput "? Checking Resource Providers... (?? ~5 seconds)" -Type Info
Write-Host ""

$requiredProviders = @(
    @{ Name = "Microsoft.RedHatOpenShift"; Display = "ARO Service" },
    @{ Name = "Microsoft.Compute"; Display = "Virtual Machines" },
    @{ Name = "Microsoft.Storage"; Display = "Storage" },
    @{ Name = "Microsoft.Network"; Display = "Networking" }
)

$providersRegistered = 0
$providersTotal = $requiredProviders.Count

foreach ($provider in $requiredProviders) {
    try {
        Write-VerboseLog "Checking $($provider.Name)"
        $status = az provider show -n $provider.Name --query "registrationState" -o tsv 2>$null
        
        if (-not $status) {
            $status = "ERROR"
        }
        
        if ($status -eq "Registered") {
            Write-ColorOutput "  ? $($provider.Name) : $status" -Type Success
            $script:checks.Passed++
            $providersRegistered++
            Add-CheckResult -CheckName $provider.Display -Status "PASSED" -Details "Registered"
        } elseif ($status -eq "Registering") {
            Write-ColorOutput "  ? $($provider.Name) : $status" -Type Warning
            $script:checks.Warnings++
            Add-CheckResult -CheckName $provider.Display -Status "WARNING" -Details "Registering" -Recommendation "Wait 5-10 minutes"
        } else {
            Write-ColorOutput "  ? $($provider.Name) : $status" -Type Error
            $script:checks.Failed++
            $script:failedChecks += $provider.Name
            Add-CheckResult -CheckName $provider.Display -Status "FAILED" -Details $status -Recommendation "Run: .\2-ARO-Register-Providers.ps1"
        }
    } catch {
        Write-ColorOutput "  ? $($provider.Name) : ERROR" -Type Error
        $script:checks.Failed++
        $script:failedChecks += $provider.Name
        Add-CheckResult -CheckName $provider.Display -Status "FAILED" -Details "Error checking status"
    }
}

Write-Host ""
Write-Host "  Providers registered: $providersRegistered/$providersTotal" -ForegroundColor $(if ($providersRegistered -eq $providersTotal) { "Green" } else { "Yellow" })

# ============================================================
# 3. Check DSv3 Quota (?? ~10 seconds)
# ============================================================
Write-Host ""
Write-ColorOutput "? Checking DSv3 Quota in $Location... (?? ~10 seconds)" -Type Info
Write-VerboseLog "Executing: az vm list-usage --location $Location"

try {
    $quotaResult = az vm list-usage --location $Location --output json 2>$null | ConvertFrom-Json
    $dsvQuota = $quotaResult | Where-Object { $_.name.value -like "*standardDSv3Family*" }
    
    if ($dsvQuota) {
        $available = $dsvQuota.limit - $dsvQuota.currentValue
        Write-Host ""
        Write-Host "  DSv3 Family vCPUs:" -ForegroundColor White
        Write-Host "    Current Usage: $($dsvQuota.currentValue) vCPUs" -ForegroundColor Gray
        Write-Host "    Limit:         $($dsvQuota.limit) vCPUs" -ForegroundColor Gray
        Write-Host "    Available:     $available vCPUs" -ForegroundColor Gray
        Write-Host "    Required:      40 vCPUs (minimum)" -ForegroundColor Gray
        Write-Host ""
        
        if ($available -ge 40) {
            Write-ColorOutput "  ? Sufficient quota ($available vCPUs available)" -Type Success
            $script:checks.Passed++
            Add-CheckResult -CheckName "DSv3 Quota" -Status "PASSED" -Details "$available vCPUs available"
        } else {
            Write-ColorOutput "  ? Insufficient quota! Need 40 vCPUs, only $available available" -Type Error
            Write-Host ""
            Write-Host "  ?? Quick Fix Steps:" -ForegroundColor Cyan
            Write-Host "     1. Open: https://portal.azure.com/#view/Microsoft_Azure_Capacity/QuotaMenuBlade" -ForegroundColor White
            Write-Host "     2. Click: Request increase" -ForegroundColor White
            Write-Host "     3. Select: Compute" -ForegroundColor White
            Write-Host "     4. Search: Standard DSv3 Family vCPUs" -ForegroundColor White
            Write-Host "     5. Region: $Location" -ForegroundColor White
            Write-Host "     6. New Limit: 80 vCPUs (recommended)" -ForegroundColor White
            Write-Host "     7. Wait: 2-24 hours for approval" -ForegroundColor White
            Write-Host ""
            $script:checks.Failed++
            $script:failedChecks += "Quota"
            Add-CheckResult -CheckName "DSv3 Quota" -Status "FAILED" -Details "Need 40, have $available" -Recommendation "Request quota increase to 80 vCPUs in Azure Portal"
        }
    } else {
        Write-ColorOutput "  ? Could not determine DSv3 quota" -Type Warning
        $script:checks.Warnings++
        Add-CheckResult -CheckName "DSv3 Quota" -Status "WARNING" -Details "Unable to check" -Recommendation "Verify manually in Azure Portal"
    }
} catch {
    Write-ColorOutput "  ? Failed to check quota: $_" -Type Error
    $script:checks.Failed++
    $script:failedChecks += "Quota"
    Add-CheckResult -CheckName "DSv3 Quota" -Status "FAILED" -Details "Error: $_"
}

# ============================================================
# 4. Check VM SKU Zone Availability (?? ~30 seconds)
# ============================================================
if ($CheckZones) {
    Write-Host ""
    Write-ColorOutput "? Checking VM SKU Zone Availability in $Location... (?? ~30 seconds)" -Type Info
    Write-Host ""
    
    $requiredVMs = @(
        @{ Size = "Standard_D8s_v3"; Purpose = "Control Plane (Masters)"; Progress = "[1/2]" },
        @{ Size = "Standard_D4s_v3"; Purpose = "Workers"; Progress = "[2/2]" }
    )
    
    foreach ($vm in $requiredVMs) {
        try {
            Write-Host "  $($vm.Progress) Checking $($vm.Size) ($($vm.Purpose))..." -ForegroundColor White
            Write-VerboseLog "Executing: az vm list-skus --location $Location --size $($vm.Size)"
            
            $skuInfo = az vm list-skus `
                --location $Location `
                --size $vm.Size `
                --output json 2>$null | ConvertFrom-Json
            
            if ($skuInfo -isnot [array]) {
                $skuInfo = @($skuInfo)
            }
            
            if ($skuInfo -and $skuInfo.Count -gt 0 -and $null -ne $skuInfo[0]) {
                $sku = $skuInfo[0]
                
                if ($sku.locationInfo -and $sku.locationInfo.Count -gt 0) {
                    $zones = $sku.locationInfo[0].zones
                    
                    if ($zones -and $zones.Count -gt 0) {
                        Write-ColorOutput "    ? Available in zones: $($zones -join ', ')" -Type Success
                        
                        $requiredZones = @("1", "2", "3")
                        $missingZones = $requiredZones | Where-Object { $_ -notin $zones }
                        
                        if ($missingZones.Count -eq 0) {
                            Write-ColorOutput "    ? All required zones (1, 2, 3) available" -Type Success
                            $script:checks.Passed++
                            Add-CheckResult -CheckName "$($vm.Purpose) VMs" -Status "PASSED" -Details "Zones: $($zones -join ', ')"
                        } else {
                            Write-ColorOutput "    ? Missing zones: $($missingZones -join ', ')" -Type Warning
                            Write-ColorOutput "    ARO requires zones 1, 2, and 3" -Type Warning
                            $script:checks.Warnings++
                            Add-CheckResult -CheckName "$($vm.Purpose) VMs" -Status "WARNING" -Details "Missing zones: $($missingZones -join ', ')" -Recommendation "Choose different region"
                        }
                    } else {
                        Write-ColorOutput "    ? No zones available (single-zone only)" -Type Error
                        $script:checks.Failed++
                        $script:failedChecks += "$($vm.Size) zones"
                        Add-CheckResult -CheckName "$($vm.Purpose) VMs" -Status "FAILED" -Details "No zones available" -Recommendation "Choose different region"
                    }
                } else {
                    Write-ColorOutput "    ? Could not determine zone availability" -Type Warning
                    $script:checks.Warnings++
                    Add-CheckResult -CheckName "$($vm.Purpose) VMs" -Status "WARNING" -Details "Cannot determine zones"
                }
                
                $restrictions = $sku.restrictions
                if ($restrictions -and $restrictions.Count -gt 0) {
                    Write-ColorOutput "    ? RESTRICTIONS FOUND:" -Type Warning
                    foreach ($restriction in $restrictions) {
                        Write-Host "      - Type: $($restriction.type)" -ForegroundColor Yellow
                        Write-Host "        Reason: $($restriction.reasonCode)" -ForegroundColor Yellow
                        if ($restriction.restrictionInfo.zones) {
                            Write-Host "        Restricted Zones: $($restriction.restrictionInfo.zones -join ', ')" -ForegroundColor Yellow
                        }
                    }
                    $script:checks.Warnings++
                }
            } else {
                Write-ColorOutput "    ? VM SKU not available in $Location" -Type Error
                $script:checks.Failed++
                $script:failedChecks += "$($vm.Size) availability"
                Add-CheckResult -CheckName "$($vm.Purpose) VMs" -Status "FAILED" -Details "SKU not available" -Recommendation "Choose different region"
            }
        } catch {
            Write-ColorOutput "    ? Failed to check VM SKU: $_" -Type Error
            $script:checks.Failed++
            $script:failedChecks += "$($vm.Size) check"
            Add-CheckResult -CheckName "$($vm.Purpose) VMs" -Status "FAILED" -Details "Error: $_"
        }
        Write-Host ""
    }
}

# ============================================================
# 5. Check Network Resources (?? ~5 seconds)
# ============================================================
Write-ColorOutput "? Checking Network Resources in $Location... (?? ~5 seconds)" -Type Info
Write-VerboseLog "Executing: az network vnet list"

try {
    $vnets = az network vnet list --query "[?location=='$Location']" --output json 2>$null | ConvertFrom-Json
    
    if ($vnets -and $vnets -isnot [array]) {
        $vnets = @($vnets)
    }
    
    $vnetCount = if ($vnets -and $vnets.Count -gt 0) { $vnets.Count } else { 0 }
    
    Write-Host ""
    Write-Host "  VNets in $Location : $vnetCount" -ForegroundColor White
    
    if ($vnetCount -gt 0) {
        Write-ColorOutput "  ? VNets found" -Type Success
        foreach ($vnet in $vnets) {
            Write-Host "    - $($vnet.name) ($($vnet.addressSpace.addressPrefixes -join ', '))" -ForegroundColor Gray
        }
        $script:checks.Passed++
        Add-CheckResult -CheckName "Virtual Networks" -Status "PASSED" -Details "$vnetCount VNet(s) found"
    } else {
        Write-ColorOutput "  ? No VNets found (will need to create)" -Type Warning
        Write-Host "    ?? Run: .\3-ARO-Create-Network.ps1" -ForegroundColor Cyan
        $script:checks.Warnings++
        Add-CheckResult -CheckName "Virtual Networks" -Status "WARNING" -Details "No VNets" -Recommendation "Run: .\3-ARO-Create-Network.ps1"
    }
} catch {
    Write-ColorOutput "  ? Could not check network resources: $_" -Type Warning
    $script:checks.Warnings++
    Add-CheckResult -CheckName "Virtual Networks" -Status "WARNING" -Details "Error checking"
}

# ============================================================
# 6. Check Pull Secret (?? ~1 second)
# ============================================================
Write-Host ""
Write-ColorOutput "? Checking Pull Secret... (?? ~1 second)" -Type Info
Write-VerboseLog "Checking for file: $PullSecretPath"

if (Test-Path $PullSecretPath) {
    Write-Host ""
    Write-ColorOutput "  ? Pull secret file found: $PullSecretPath" -Type Success
    
    try {
        $pullSecretContent = Get-Content $PullSecretPath -Raw
        $pullSecretJson = $pullSecretContent | ConvertFrom-Json
        
        if ($pullSecretJson.auths) {
            Write-ColorOutput "  ? Valid JSON format" -Type Success
            
            $registries = $pullSecretJson.auths.PSObject.Properties.Name
            Write-Host "  Contains $($registries.Count) registry authentication(s):" -ForegroundColor Gray
            
            foreach ($registry in $registries) {
                Write-Host "    - $registry" -ForegroundColor Gray
            }
            
            $requiredRegistries = @("cloud.openshift.com", "quay.io", "registry.redhat.io")
            $missingRegistries = $requiredRegistries | Where-Object { $_ -notin $registries }
            
            if ($missingRegistries.Count -eq 0) {
                Write-ColorOutput "  ? All required registries present" -Type Success
                $script:checks.Passed++
                Add-CheckResult -CheckName "Pull Secret" -Status "PASSED" -Details "$($registries.Count) registries"
            } else {
                Write-ColorOutput "  ? Missing registries: $($missingRegistries -join ', ')" -Type Warning
                $script:checks.Warnings++
                Add-CheckResult -CheckName "Pull Secret" -Status "WARNING" -Details "Missing: $($missingRegistries -join ', ')" -Recommendation "Download new pull secret"
            }
        } else {
            Write-ColorOutput "  ? Invalid pull secret format" -Type Error
            $script:checks.Failed++
            $script:failedChecks += "Pull Secret"
            Add-CheckResult -CheckName "Pull Secret" -Status "FAILED" -Details "Invalid format" -Recommendation "Re-download from Red Hat"
        }
    } catch {
        Write-ColorOutput "  ? Invalid JSON in pull secret file" -Type Error
        $script:checks.Failed++
        $script:failedChecks += "Pull Secret"
        Add-CheckResult -CheckName "Pull Secret" -Status "FAILED" -Details "Invalid JSON" -Recommendation "Re-download from Red Hat"
    }
} else {
    Write-Host ""
    Write-ColorOutput "  ? Pull secret file not found: $PullSecretPath" -Type Error
    Write-Host ""
    Write-Host "  ?? Quick Fix Steps:" -ForegroundColor Cyan
    Write-Host "     1. Go to: https://console.redhat.com/openshift/install/azure/aro-provisioned" -ForegroundColor White
    Write-Host "     2. Sign in with Red Hat account (create free account if needed)" -ForegroundColor White
    Write-Host "     3. Navigate to: Downloads ? Tokens ? Pull Secret" -ForegroundColor White
    Write-Host "     4. Download and save as: $PullSecretPath" -ForegroundColor White
    Write-Host ""
    $script:checks.Failed++
    $script:failedChecks += "Pull Secret"
    Add-CheckResult -CheckName "Pull Secret" -Status "FAILED" -Details "File not found" -Recommendation "Download from Red Hat console"
}

# ============================================================
# Calculate Duration
# ============================================================
$script:endTime = Get-Date
$duration = $script:endTime - $script:startTime

# ============================================================
# Summary Section
# ============================================================
Write-SectionHeader "Validation Summary"
Write-Host ""

# Show summary table
Show-SummaryTable

Write-Host ""
Write-Host "Validation completed in $($duration.Minutes)m $($duration.Seconds)s" -ForegroundColor Gray
Write-Host ""

# Display statistics
$totalChecks = $script:checks.Passed + $script:checks.Failed + $script:checks.Warnings
Write-Host "Total Checks: $totalChecks" -ForegroundColor White
Write-ColorOutput "? Passed: $($script:checks.Passed)" -Type Success
Write-ColorOutput "? Failed: $($script:checks.Failed)" -Type Error
Write-ColorOutput "??  Warnings: $($script:checks.Warnings)" -Type Warning
Write-Host ""

# ============================================================
# Export Report
# ============================================================
if ($ExportReport) {
    $reportPath = "ARO-Validation-Report-$(Get-Date -Format 'yyyyMMdd-HHmmss').txt"
    
    $reportContent = @"
???????????????????????????????????????????????????????????????
   Azure Red Hat OpenShift (ARO) Pre-Deployment Validation Report
???????????????????????????????????????????????????????????????

Date: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')
Region: $LocationDisplay ($Location)
Duration: $($duration.Minutes)m $($duration.Seconds)s

SUMMARY
???????????????????????????????????????????????????????????????
Total Checks: $totalChecks
Passed:       $($script:checks.Passed)
Failed:       $($script:checks.Failed)
Warnings:     $($script:checks.Warnings)

DETAILED RESULTS
???????????????????????????????????????????????????????????????
"@

    foreach ($result in $script:checkResults) {
        $reportContent += "`n`n[$($result.Status)] $($result.Check)"
        $reportContent += "`n  Details: $($result.Details)"
        if ($result.Recommendation) {
            $reportContent += "`n  Recommendation: $($result.Recommendation)"
        }
    }

    $reportContent | Out-File -FilePath $reportPath -Encoding UTF8
    Write-Host ""
    Write-ColorOutput "?? Report exported to: $reportPath" -Type Success
}

# ============================================================
# Final Verdict and Auto-Fix Suggestions
# ============================================================
Write-Host ""

if ($script:checks.Failed -eq 0) {
    Write-ColorOutput "? ALL CRITICAL CHECKS PASSED!" -Type Success
    Write-Host ""
    
    if ($script:checks.Warnings -gt 0) {
        Write-ColorOutput "??  Note: $($script:checks.Warnings) warning(s) found - review above" -Type Warning
        Write-Host ""
    }
    
    Write-Host "Your subscription is ready to deploy ARO in $LocationDisplay" -ForegroundColor Green
    Write-Host ""
    Write-Host "Next steps:" -ForegroundColor Cyan
    Write-Host "  1. Run: .\2-ARO-Register-Providers.ps1 (if providers not registered)" -ForegroundColor White
    Write-Host "  2. Run: .\3-ARO-Create-Network.ps1 (if network not created)" -ForegroundColor White
    Write-Host "  3. Run: .\4-ARO-Create-ServicePrincipal.ps1" -ForegroundColor White
    Write-Host "  4. Run: .\5-ARO-Deploy-Cluster.ps1" -ForegroundColor White
    Write-Host ""
    exit 0
} else {
    Write-ColorOutput "? VALIDATION FAILED!" -Type Error
    Write-Host ""
    Write-Host "Please resolve the $($script:checks.Failed) failed check(s) above before deploying ARO" -ForegroundColor Red
    Write-Host ""
    
    # Auto-fix suggestions
    Write-Host "??????????????????????????????????????????????????????????" -ForegroundColor Yellow
    Write-Host "?            Would you like help fixing issues?         ?" -ForegroundColor Yellow
    Write-Host "??????????????????????????????????????????????????????????" -ForegroundColor Yellow
    Write-Host ""
    Write-Host "Available options:" -ForegroundColor Cyan
    Write-Host "  1. ?? Auto-register providers" -ForegroundColor White
    Write-Host "  2. ?? Open quota request page" -ForegroundColor White
    Write-Host "  3. ?? Open pull secret download page" -ForegroundColor White
    Write-Host "  4. ?? Show detailed recommendations" -ForegroundColor White
    Write-Host "  5. ? Exit (I'll fix manually)" -ForegroundColor White
    Write-Host ""
    
    $fix = Read-Host "Select option (1-5)"
    
    switch ($fix) {
        "1" {
            Write-Host ""
            Write-ColorOutput "?? Running provider registration..." -Type Info
            if (Test-Path ".\2-ARO-Register-Providers.ps1") {
                .\2-ARO-Register-Providers.ps1
            } else {
                Write-ColorOutput "  Script not found. Run manually: az provider register -n Microsoft.RedHatOpenShift --wait" -Type Warning
            }
        }
        "2" {
            Write-ColorOutput "?? Opening Azure Quotas page..." -Type Info
            Start-Process "https://portal.azure.com/#view/Microsoft_Azure_Capacity/QuotaMenuBlade/~/myQuotas"
            Write-Host "  Follow the steps shown earlier to request quota increase" -ForegroundColor Gray
        }
        "3" {
            Write-ColorOutput "?? Opening Red Hat pull secret page..." -Type Info
            Start-Process "https://console.redhat.com/openshift/install/azure/aro-provisioned"
            Write-Host "  Download the pull secret and save as: $PullSecretPath" -ForegroundColor Gray
        }
        "4" {
            Write-Host ""
            Write-ColorOutput "?? Detailed Recommendations:" -Type Info
            Write-Host ""
            foreach ($result in $script:checkResults | Where-Object { $_.Status -eq "FAILED" }) {
                Write-Host "? $($result.Check)" -ForegroundColor Red
                Write-Host "   Details: $($result.Details)" -ForegroundColor Gray
                if ($result.Recommendation) {
                    Write-Host "   Fix: $($result.Recommendation)" -ForegroundColor Yellow
                }
                Write-Host ""
            }
        }
        default {
            Write-ColorOutput "Exiting. Please fix issues manually and run validation again." -Type Info
        }
    }
    
    Write-Host ""
    exit 1
}
