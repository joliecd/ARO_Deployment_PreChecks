<#
.SYNOPSIS
    Enhanced ARO Pre-Deployment Validation Script with Interactive VM Selection

.DESCRIPTION
    Performs comprehensive validation of Azure subscription readiness for ARO deployment.
    Features:
    - Interactive region selection menu
    - Custom VM size selection (family, generation, cores)
    - Subscription and provider validation
    - Quota checking
    - Zone availability verification
    - Network resource validation
    - Pull secret verification
    - Detailed configuration summary

.PARAMETER Location
    Azure region to validate (leave empty for interactive menu)

.PARAMETER PullSecretPath
    Path to Red Hat pull secret file (default: pull-secret.txt)

.PARAMETER CheckZones
    Check VM SKU availability across zones (default: true)

.PARAMETER ControlPlaneVMSize
    Control plane VM size (leave empty for interactive selection, default: Standard_D8s_v3)

.PARAMETER WorkerVMSize
    Worker node VM size (leave empty for interactive selection, default: Standard_D4s_v3)

.PARAMETER ExportReport
    Export validation results to a timestamped file

.PARAMETER Verbose
    Enable verbose logging for troubleshooting

.EXAMPLE
    .\ARO-Quick-Validation.ps1
    Interactive mode: Prompts for region and optionally VM sizes
    
.EXAMPLE
    .\ARO-Quick-Validation.ps1 -Location "westus2"
    Quick validation with specific region, default VM sizes
    
.EXAMPLE
    .\ARO-Quick-Validation.ps1 -Location "eastus" -ControlPlaneVMSize "Standard_D16s_v3" -WorkerVMSize "Standard_D8s_v3"
    Automated validation with custom VM sizes

.EXAMPLE
    .\ARO-Quick-Validation.ps1 -ExportReport -Verbose
    Full validation with report export and detailed logging

.NOTES
    File Name      : ARO-Quick-Validation.ps1
    Author         : Microsoft
    Prerequisite   : Azure CLI installed and logged in
    Version        : 2.0
    Last Updated   : January 2025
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
    [string]$ControlPlaneVMSize = "",
    
    [Parameter(Mandatory=$false)]
    [string]$WorkerVMSize = "",
    
    [Parameter(Mandatory=$false)]
    [switch]$ExportReport,
    
    [Parameter(Mandatory=$false)]
    [switch]$Verbose
)

# Prompt for region if not provided with interactive menu
if ([string]::IsNullOrWhiteSpace($Location)) {
    Clear-Host
    Write-Host ""
    Write-Host "??????????????????????????????????????????????????????" -ForegroundColor Cyan
    Write-Host "?   Azure Red Hat OpenShift (ARO) Validation Tool   ?" -ForegroundColor Cyan
    Write-Host "??????????????????????????????????????????????????????" -ForegroundColor Cyan
    Write-Host ""
    Write-Host "Select Azure region for ARO deployment:" -ForegroundColor White
    Write-Host ""
    Write-Host "  1. East US          (default)" -ForegroundColor White
    Write-Host "  2. East US 2                 " -ForegroundColor White
    Write-Host "  3. West US 2                 " -ForegroundColor White
    Write-Host "  4. Central US                " -ForegroundColor White
    Write-Host "  5. North Europe              " -ForegroundColor White
    Write-Host "  6. West Europe               " -ForegroundColor White
    Write-Host "  7. Southeast Asia            " -ForegroundColor White
    Write-Host "  8. UK South                  " -ForegroundColor White
    Write-Host "  9. Custom region             " -ForegroundColor White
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
# Interactive VM Selection
# ============================================================

# Control Plane VM Selection
if ([string]::IsNullOrWhiteSpace($ControlPlaneVMSize)) {
    Clear-Host
    Write-Host ""
    Write-Host "??????????????????????????????????????????????????????????" -ForegroundColor Cyan
    Write-Host "?          VM Configuration for ARO Cluster             ?" -ForegroundColor Cyan
    Write-Host "??????????????????????????????????????????????????????????" -ForegroundColor Cyan
    Write-Host ""
    Write-Host "Region: $LocationDisplay" -ForegroundColor Gray
    Write-Host ""
    Write-Host "ARO requires VM sizes for:" -ForegroundColor White
    Write-Host "  • Control Plane nodes (minimum 8 vCPUs)" -ForegroundColor Gray
    Write-Host "  • Worker nodes (minimum 4 vCPUs)" -ForegroundColor Gray
    Write-Host ""
    Write-Host "Defaults:" -ForegroundColor White
    Write-Host "  • Control Plane: Standard_D8s_v3 (8 vCPUs, 32 GB RAM)" -ForegroundColor Gray
    Write-Host "  • Worker:        Standard_D4s_v3 (4 vCPUs, 16 GB RAM)" -ForegroundColor Gray
    Write-Host ""
    
    $customize = Read-Host "Customize VM sizes? (y/N)"
    
    if ($customize -eq 'y' -or $customize -eq 'Y') {
        $ControlPlaneVMSize = Select-VMSKU -Region $Location -Purpose "Control Plane"
        $WorkerVMSize = Select-VMSKU -Region $Location -Purpose "Worker"
    } else {
        $ControlPlaneVMSize = "Standard_D8s_v3"
        $WorkerVMSize = "Standard_D4s_v3"
        Write-Host ""
        Write-Host "? Using default VM sizes" -ForegroundColor Green
        Start-Sleep -Seconds 1
    }
    Clear-Host
} else {
    # If ControlPlaneVMSize is provided but WorkerVMSize is not
    if ([string]::IsNullOrWhiteSpace($WorkerVMSize)) {
        $WorkerVMSize = "Standard_D4s_v3"
    }
}

# Color output functions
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
    }
}

function Write-VerboseLog {
    param([string]$Message)
    if ($Verbose) {
        Write-Host "  [VERBOSE] $Message" -ForegroundColor DarkGray
    }
}

function Get-VMFamilies {
    return @(
        @{ Family = "D"; Description = "General purpose (Balanced CPU/Memory)"; Recommended = $true },
        @{ Family = "E"; Description = "Memory optimized (High memory/CPU ratio)"; Recommended = $false },
        @{ Family = "F"; Description = "Compute optimized (High CPU/Memory ratio)"; Recommended = $false }
    )
}

function Get-VMVersions {
    return @(
        @{ Version = "v5"; Description = "Latest generation" },
        @{ Version = "v4"; Description = "Previous generation" },
        @{ Version = "v3"; Description = "Stable generation (Recommended)" },
        @{ Version = "v2"; Description = "Older generation" }
    )
}

function Get-VMCoreCounts {
    param(
        [string]$Purpose
    )
    
    $minCores = if ($Purpose -eq "Control Plane") { 8 } else { 4 }
    
    $coreCounts = @(
        @{ Cores = 2; vCPUs = 2; RAM = "8 GB"; Suitable = $false },
        @{ Cores = 4; vCPUs = 4; RAM = "16 GB"; Suitable = ($Purpose -eq "Worker") },
        @{ Cores = 8; vCPUs = 8; RAM = "32 GB"; Suitable = $true },
        @{ Cores = 16; vCPUs = 16; RAM = "64 GB"; Suitable = $true },
        @{ Cores = 32; vCPUs = 32; RAM = "128 GB"; Suitable = $true }
    )
    
    return $coreCounts | Where-Object { $_.Cores -ge $minCores }
}

function Get-AvailableVMSKUs {
    param(
        [string]$Region,
        [string]$Family,
        [string]$Version,
        [int]$Cores
    )
    
    Write-VerboseLog "Querying SKUs: Standard_${Family}${Cores}*${Version} in $Region"
    
    try {
        $pattern = "Standard_${Family}${Cores}*${Version}"
        $allSKUs = az vm list-skus --location $Region --output json 2>$null | ConvertFrom-Json
        
        if ($allSKUs -isnot [array]) {
            $allSKUs = @($allSKUs)
        }
        
        $matchingSKUs = $allSKUs | Where-Object { 
            $_.name -like $pattern -and 
            $_.resourceType -eq "virtualMachines"
        } | Select-Object -First 5
        
        return $matchingSKUs
    } catch {
        Write-VerboseLog "Error querying SKUs: $_"
        return @()
    }
}

function Select-VMSKU {
    param(
        [string]$Region,
        [string]$Purpose
    )
    
    Clear-Host
    Write-Host ""
    Write-Host "??????????????????????????????????????????????????????????" -ForegroundColor Cyan
    Write-Host "?          VM Selection for $Purpose".PadRight(55) + "?" -ForegroundColor Cyan
    Write-Host "??????????????????????????????????????????????????????????" -ForegroundColor Cyan
    Write-Host ""
    
    # Step 1: Select VM Family
    Write-Host "Step 1 of 4: Select VM Family" -ForegroundColor Yellow
    Write-Host ""
    
    $families = Get-VMFamilies
    $familyIndex = 1
    foreach ($family in $families) {
        $rec = if ($family.Recommended) { " ?" } else { "" }
        Write-Host "  $familyIndex. $($family.Family)-Series$rec" -ForegroundColor White
        Write-Host "     $($family.Description)" -ForegroundColor Gray
        $familyIndex++
    }
    
    Write-Host ""
    $familyChoice = Read-Host "Select (1-$($families.Count), Enter=D-Series)"
    if ([string]::IsNullOrWhiteSpace($familyChoice)) { $familyChoice = "1" }
    $selectedFamily = $families[[int]$familyChoice - 1].Family
    if (-not $selectedFamily) { $selectedFamily = "D" }
    
    Write-Host "? Selected: $selectedFamily-Series" -ForegroundColor Green
    Start-Sleep -Milliseconds 500
    
    # Step 2: Select Version
    Clear-Host
    Write-Host ""
    Write-Host "??????????????????????????????????????????????????????????" -ForegroundColor Cyan
    Write-Host "?          VM Selection for $Purpose".PadRight(55) + "?" -ForegroundColor Cyan
    Write-Host "??????????????????????????????????????????????????????????" -ForegroundColor Cyan
    Write-Host ""
    Write-Host "Selected: $selectedFamily-Series" -ForegroundColor Gray
    Write-Host ""
    Write-Host "Step 2 of 4: Select Generation" -ForegroundColor Yellow
    Write-Host ""
    
    $versions = Get-VMVersions
    $versionIndex = 1
    foreach ($version in $versions) {
        Write-Host "  $versionIndex. $($version.Version) - $($version.Description)" -ForegroundColor White
        $versionIndex++
    }
    
    Write-Host ""
    $versionChoice = Read-Host "Select (1-$($versions.Count), Enter=v3)"
    if ([string]::IsNullOrWhiteSpace($versionChoice)) { $versionChoice = "3" }
    $selectedVersion = $versions[[int]$versionChoice - 1].Version
    if (-not $selectedVersion) { $selectedVersion = "v3" }
    
    Write-Host "? Selected: $selectedVersion" -ForegroundColor Green
    Start-Sleep -Milliseconds 500
    
    # Step 3: Select Core Count
    Clear-Host
    Write-Host ""
    Write-Host "??????????????????????????????????????????????????????????" -ForegroundColor Cyan
    Write-Host "?          VM Selection for $Purpose".PadRight(55) + "?" -ForegroundColor Cyan
    Write-Host "??????????????????????????????????????????????????????????" -ForegroundColor Cyan
    Write-Host ""
    Write-Host "Selected: $selectedFamily-Series $selectedVersion" -ForegroundColor Gray
    Write-Host ""
    Write-Host "Step 3 of 4: Select Core Count" -ForegroundColor Yellow
    Write-Host ""
    
    $coreCounts = Get-VMCoreCounts -Purpose $Purpose
    $coreIndex = 1
    foreach ($coreConfig in $coreCounts) {
        $indicator = if ($coreConfig.Suitable) { "?" } else { "?" }
        $color = if ($coreConfig.Suitable) { "White" } else { "DarkGray" }
        Write-Host "  $coreIndex. $indicator $($coreConfig.vCPUs) vCPUs - $($coreConfig.RAM)" -ForegroundColor $color
        $coreIndex++
    }
    
    Write-Host ""
    $defaultCore = if ($Purpose -eq "Control Plane") { "1" } else { "1" }
    $coreChoice = Read-Host "Select (1-$($coreCounts.Count), Enter=default)"
    if ([string]::IsNullOrWhiteSpace($coreChoice)) { $coreChoice = $defaultCore }
    $selectedCores = $coreCounts[[int]$coreChoice - 1].Cores
    if (-not $selectedCores) { $selectedCores = if ($Purpose -eq "Control Plane") { 8 } else { 4 } }
    
    Write-Host "? Selected: $selectedCores vCPUs" -ForegroundColor Green
    Write-Host ""
    Write-Host "Checking availability in $Region..." -ForegroundColor Yellow
    
    # Step 4: Find and Select SKU
    $availableSKUs = Get-AvailableVMSKUs -Region $Region -Family $selectedFamily -Version $selectedVersion -Cores $selectedCores
    
    if ($availableSKUs.Count -eq 0) {
        Write-Host ""
        Write-ColorOutput "? No matching SKUs found" -Type Warning
        $fallback = if ($Purpose -eq "Control Plane") { "Standard_D8s_v3" } else { "Standard_D4s_v3" }
        Write-Host "Using fallback: $fallback" -ForegroundColor Yellow
        Start-Sleep -Seconds 2
        return $fallback
    }
    
    if ($availableSKUs.Count -gt 1) {
        Write-Host ""
        Write-Host "Step 4 of 4: Select Specific SKU" -ForegroundColor Yellow
        Write-Host ""
        
        $skuIndex = 1
        foreach ($sku in $availableSKUs) {
            Write-Host "  $skuIndex. $($sku.name)" -ForegroundColor White
            $skuIndex++
        }
        
        Write-Host ""
        $skuChoice = Read-Host "Select (1-$($availableSKUs.Count), Enter=first)"
        if ([string]::IsNullOrWhiteSpace($skuChoice)) { $skuChoice = "1" }
        $finalSKU = $availableSKUs[[int]$skuChoice - 1].name
    } else {
        $finalSKU = $availableSKUs[0].name
    }
    
    if (-not $finalSKU) {
        $finalSKU = if ($Purpose -eq "Control Plane") { "Standard_D8s_v3" } else { "Standard_D4s_v3" }
    }
    
    Write-Host ""
    Write-Host "? Final Selection: $finalSKU" -ForegroundColor Green
    Start-Sleep -Seconds 1
    
    return $finalSKU
}

# Initialize results tracking
$script:checks = @{
    Passed = 0
    Failed = 0
    Warnings = 0
}

# Track individual check results for detailed report
$script:checkResults = @()

# Track start time
$script:startTime = Get-Date

# Start validation
Write-SectionHeader "ARO Pre-Deployment Validation"
Write-Host "Region: $LocationDisplay ($Location)" -ForegroundColor Gray
Write-Host "Control Plane VM: $ControlPlaneVMSize" -ForegroundColor Gray
Write-Host "Worker VM: $WorkerVMSize" -ForegroundColor Gray
Write-Host "Started: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')" -ForegroundColor Gray
Write-Host ""
Write-Host "??  Estimated time: 2-3 minutes" -ForegroundColor Yellow
Write-Host "?? Requires: Internet connection to Azure and Red Hat" -ForegroundColor Yellow
Write-Host ""

# ============================================================
# 1. Check Subscription
# ============================================================
Write-ColorOutput "? Checking Subscription..." -Type Info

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
        } else {
            Write-ColorOutput "  ? Subscription is not enabled: $($subscription.state)" -Type Error
            $script:checks.Failed++
        }
    } else {
        Write-ColorOutput "  ? Not logged into Azure CLI" -Type Error
        Write-ColorOutput "  Run: az login" -Type Info
        $script:checks.Failed++
        exit 1
    }
} catch {
    Write-ColorOutput "  ? Failed to get subscription info: $_" -Type Error
    $script:checks.Failed++
}

# ============================================================
# 2. Check Resource Providers
# ============================================================
Write-Host ""
Write-ColorOutput "? Checking Resource Providers..." -Type Info
Write-Host ""

$requiredProviders = @(
    "Microsoft.RedHatOpenShift",
    "Microsoft.Compute",
    "Microsoft.Storage",
    "Microsoft.Network"
)

foreach ($provider in $requiredProviders) {
    try {
        $status = az provider show -n $provider --query "registrationState" -o tsv 2>$null
        
        if (-not $status) {
            $status = "ERROR"
        }
        
        if ($status -eq "Registered") {
            Write-ColorOutput "  ? $provider : $status" -Type Success
            $script:checks.Passed++
        } elseif ($status -eq "Registering") {
            Write-ColorOutput "  ? $provider : $status" -Type Warning
            $script:checks.Warnings++
        } else {
            Write-ColorOutput "  ? $provider : $status" -Type Error
            $script:checks.Failed++
        }
    } catch {
        Write-ColorOutput "  ? $provider : ERROR" -Type Error
        $script:checks.Failed++
    }
}

# ============================================================
# 3. Check DSv3 Quota
# ============================================================
Write-Host ""
Write-ColorOutput "? Checking DSv3 Quota in $Location..." -Type Info

try {
    $quotaResult = az vm list-usage --location $Location --output json 2>$null | ConvertFrom-Json
    $dsvQuota = $quotaResult | Where-Object { $_.name.value -like "*standardDSv3Family*" }
    
    if ($dsvQuota) {
        $available = $dsvQuota.limit - $dsvQuota.currentValue
        Write-Host ""
        Write-Host "  DSv3 Family vCPUs:" -ForegroundColor White
        Write-Host "    Current: $($dsvQuota.currentValue)" -ForegroundColor Gray
        Write-Host "    Limit: $($dsvQuota.limit)" -ForegroundColor Gray
        Write-Host "    Available: $available" -ForegroundColor Gray
        Write-Host "    Required: 40 vCPUs (minimum)" -ForegroundColor Gray
        
        if ($available -ge 40) {
            Write-ColorOutput "  ? Sufficient quota ($available vCPUs available)" -Type Success
            $script:checks.Passed++
        } else {
            Write-ColorOutput "  ? Insufficient quota! Need 40, have $available" -Type Error
            Write-ColorOutput "  ACTION: Request quota increase in Azure Portal" -Type Warning
            $script:checks.Failed++
        }
    } else {
        Write-ColorOutput "  ? Could not determine DSv3 quota" -Type Warning
        $script:checks.Warnings++
    }
} catch {
    Write-ColorOutput "  ? Failed to check quota: $_" -Type Error
    $script:checks.Failed++
}

# ============================================================
# 4. Check VM SKU Zone Availability
# ============================================================
if ($CheckZones) {
Write-Host ""
Write-ColorOutput "? Validating Selected VM SKUs in $Location..." -Type Info
Write-Host ""
    
$requiredVMs = @(
    @{ Size = $ControlPlaneVMSize; Purpose = "Control Plane"; Progress = "[1/2]" },
    @{ Size = $WorkerVMSize; Purpose = "Worker"; Progress = "[2/2]" }
)
    
    foreach ($vm in $requiredVMs) {
        try {
            Write-Host "  $($vm.Progress) Validating $($vm.Size) ($($vm.Purpose))..." -ForegroundColor White
            
            $skuInfo = az vm list-skus `
                --location $Location `
                --size $vm.Size `
                --output json 2>$null | ConvertFrom-Json
            
            # Ensure $skuInfo is an array
            if ($skuInfo -isnot [array]) {
                $skuInfo = @($skuInfo)
            }
            
            if ($skuInfo -and $skuInfo.Count -gt 0 -and $null -ne $skuInfo[0]) {
                $sku = $skuInfo[0]
                
                # Check if zones are available
                if ($sku.locationInfo -and $sku.locationInfo.Count -gt 0) {
                    $zones = $sku.locationInfo[0].zones
                    
                    if ($zones -and $zones.Count -gt 0) {
                        Write-ColorOutput "    ? Available in zones: $($zones -join ', ')" -Type Success
                        
                        # Check if all 3 zones are available (ARO requirement)
                        $requiredZones = @("1", "2", "3")
                        $missingZones = $requiredZones | Where-Object { $_ -notin $zones }
                        
                        if ($missingZones.Count -eq 0) {
                            Write-ColorOutput "    ? All required zones (1, 2, 3) available" -Type Success
                            $script:checks.Passed++
                        } else {
                            Write-ColorOutput "    ? Missing zones: $($missingZones -join ', ')" -Type Warning
                            Write-ColorOutput "    ARO requires zones 1, 2, and 3" -Type Warning
                            $script:checks.Warnings++
                        }
                    } else {
                        Write-ColorOutput "    ? No zones available (single-zone only)" -Type Error
                        $script:checks.Failed++
                    }
                } else {
                    Write-ColorOutput "    ? Could not determine zone availability" -Type Warning
                    $script:checks.Warnings++
                }
                
                # Check for restrictions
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
            }
        } catch {
            Write-ColorOutput "    ? Failed to check VM SKU: $_" -Type Error
            $script:checks.Failed++
        }
        Write-Host ""
    }
}

# ============================================================
# 5. Check Network Resources
# ============================================================
Write-ColorOutput "? Checking Network Resources in $Location..." -Type Info

try {
    $vnets = az network vnet list --query "[?location=='$Location']" --output json 2>$null | ConvertFrom-Json
    
    # Ensure $vnets is an array
    if ($vnets -and $vnets -isnot [array]) {
        $vnets = @($vnets)
    }
    
    if ($vnets -and $vnets.Count -gt 0) {
        $vnetCount = $vnets.Count
    } else {
        $vnetCount = 0
    }
    
    Write-Host ""
    Write-Host "  VNets in $Location : $vnetCount" -ForegroundColor White
    
    if ($vnetCount -gt 0) {
        Write-ColorOutput "  ? VNets found" -Type Success
        foreach ($vnet in $vnets) {
            Write-Host "    - $($vnet.name) ($($vnet.addressSpace.addressPrefixes -join ', '))" -ForegroundColor Gray
        }
        $script:checks.Passed++
    } else {
        Write-ColorOutput "  ? No VNets found (will need to create)" -Type Warning
        $script:checks.Warnings++
    }
} catch {
    Write-ColorOutput "  ? Could not check network resources: $_" -Type Warning
    $script:checks.Warnings++
}

# ============================================================
# 6. Check Pull Secret
# ============================================================
Write-Host ""
Write-ColorOutput "? Checking Pull Secret..." -Type Info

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
            
            # Check for required registries
            $requiredRegistries = @("cloud.openshift.com", "quay.io", "registry.redhat.io")
            $missingRegistries = $requiredRegistries | Where-Object { $_ -notin $registries }
            
            if ($missingRegistries.Count -eq 0) {
                Write-ColorOutput "  ? All required registries present" -Type Success
                $script:checks.Passed++
            } else {
                Write-ColorOutput "  ? Missing registries: $($missingRegistries -join ', ')" -Type Warning
                $script:checks.Warnings++
            }
        } else {
            Write-ColorOutput "  ? Invalid pull secret format" -Type Error
            $script:checks.Failed++
        }
    } catch {
        Write-ColorOutput "  ? Invalid JSON in pull secret file" -Type Error
        $script:checks.Failed++
    }
} else {
    Write-Host ""
    Write-ColorOutput "  ? Pull secret file not found: $PullSecretPath" -Type Error
    Write-ColorOutput "  Download from: https://console.redhat.com/openshift/install/azure/aro-provisioned" -Type Info
    $script:checks.Failed++
}

## ============================================================
## 7. Check ARO Extension
## ============================================================
#Write-Host ""
#Write-ColorOutput "? Checking Azure CLI ARO Extension..." -Type Info
#
#try {
#    $extensions = az extension list --output json 2>$null | ConvertFrom-Json
#    $aroExtension = $extensions | Where-Object { $_.name -eq "aro" }
#    
#    Write-Host ""
#    if ($aroExtension) {
#        Write-ColorOutput "  ? ARO extension installed (version: $($aroExtension.version))" -Type Success
#        $script:checks.Passed++
#    } else {
#        Write-ColorOutput "  ? ARO extension not installed" -Type Error
#        Write-ColorOutput "  Run: az extension add -n aro --index https://az.aroapp.io/stable" -Type Info
#        $script:checks.Failed++
#    }
#} catch {
#    Write-ColorOutput "  ? Could not check ARO extension" -Type Warning
#    $script:checks.Warnings++
#}

# ============================================================
# Summary
# ============================================================
Write-SectionHeader "Validation Summary"
Write-Host ""

# Display configuration
Write-Host "??????????????????????????????????????????????????????????" -ForegroundColor Cyan
Write-Host "?           ARO Deployment Configuration                 ?" -ForegroundColor Cyan
Write-Host "??????????????????????????????????????????????????????????" -ForegroundColor Cyan
Write-Host ""
Write-Host "  Region:         $LocationDisplay" -ForegroundColor White
Write-Host "  Control Plane:  $ControlPlaneVMSize" -ForegroundColor White
Write-Host "  Worker Nodes:   $WorkerVMSize" -ForegroundColor White
Write-Host ""

# Display statistics
$totalChecks = $script:checks.Passed + $script:checks.Failed + $script:checks.Warnings
Write-Host "Validation Results:" -ForegroundColor White
Write-Host "  Total Checks: $totalChecks" -ForegroundColor Gray
Write-ColorOutput "  ? Passed: $($script:checks.Passed)" -Type Success
Write-ColorOutput "  ? Failed: $($script:checks.Failed)" -Type Error
Write-ColorOutput "  ??  Warnings: $($script:checks.Warnings)" -Type Warning
Write-Host ""

# Final verdict
if ($script:checks.Failed -eq 0) {
    Write-ColorOutput "? ALL CRITICAL CHECKS PASSED!" -Type Success
    Write-Host ""
    
    if ($script:checks.Warnings -gt 0) {
        Write-ColorOutput "??  Note: $($script:checks.Warnings) warning(s) found - review above" -Type Warning
        Write-Host ""
    }
    
    Write-Host "Your subscription is ready to deploy ARO!" -ForegroundColor Green
    Write-Host ""
    Write-Host "??????????????????????????????????????????????????????????" -ForegroundColor Green
    Write-Host "?             Next Steps: ARO Deployment                 ?" -ForegroundColor Green
    Write-Host "??????????????????????????????????????????????????????????" -ForegroundColor Green
    Write-Host ""
    Write-Host "1. Register providers (if needed):" -ForegroundColor Cyan
    Write-Host "   .\2-ARO-Register-Providers.ps1" -ForegroundColor White
    Write-Host ""
    Write-Host "2. Create network infrastructure:" -ForegroundColor Cyan
    Write-Host "   .\3-ARO-Create-Network.ps1 -Location $Location" -ForegroundColor White
    Write-Host ""
    Write-Host "3. Create service principal:" -ForegroundColor Cyan
    Write-Host "   .\4-ARO-Create-ServicePrincipal.ps1" -ForegroundColor White
    Write-Host ""
    Write-Host "4. Deploy ARO cluster with your selected VMs:" -ForegroundColor Cyan
    Write-Host "   .\5-ARO-Deploy-Cluster.ps1 \" -ForegroundColor White
    Write-Host "     -ClusterName `"my-aro-cluster`" \" -ForegroundColor White
    Write-Host "     -Location $Location \" -ForegroundColor White
    Write-Host "     -MasterVMSize $ControlPlaneVMSize \" -ForegroundColor White
    Write-Host "     -WorkerVMSize $WorkerVMSize" -ForegroundColor White
    Write-Host ""
    Write-Host "?? Save this configuration for deployment!" -ForegroundColor Yellow
    Write-Host ""
    exit 0
} else {
    Write-ColorOutput "? VALIDATION FAILED!" -Type Error
    Write-Host ""
    Write-Host "Please resolve the $($script:checks.Failed) failed check(s) above before deploying ARO" -ForegroundColor Red
    Write-Host ""
    
    # Provide specific guidance based on failures
    Write-Host "Quick fixes:" -ForegroundColor Cyan
    Write-Host "  - Insufficient quota? Request increase in Azure Portal (Quotas section)" -ForegroundColor White
    Write-Host "  - Providers not registered? Run: .\2-ARO-Register-Providers.ps1" -ForegroundColor White
    Write-Host "  - Pull secret missing? Download from: https://console.redhat.com/openshift/install/azure/aro-provisioned" -ForegroundColor White
    #Write-Host "  - ARO extension missing? Run: az extension add -n aro" -ForegroundColor White
    Write-Host ""
    exit 1
}
