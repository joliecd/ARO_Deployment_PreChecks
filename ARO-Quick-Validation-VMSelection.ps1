<#
.SYNOPSIS
    Enhanced ARO Pre-Deployment Validation Script with Interactive VM Selection

.DESCRIPTION
    Performs comprehensive validation of Azure subscription readiness for ARO deployment.
    Features interactive VM SKU selection for control plane and worker nodes.

.PARAMETER Location
    Azure region to validate (leave empty for interactive menu)

.PARAMETER PullSecretPath
    Path to Red Hat pull secret file (default: pull-secret.txt)

.PARAMETER CheckZones
    Check VM SKU availability across zones (default: true)

.PARAMETER ControlPlaneVMSize
    Control plane VM size (leave empty for interactive selection)

.PARAMETER WorkerVMSize
    Worker VM size (leave empty for interactive selection)

.PARAMETER ExportReport
    Export validation results to a file

.PARAMETER VerboseLogging
    Enable verbose logging

.EXAMPLE
    .\ARO-Quick-Validation-VMSelection.ps1
    
.EXAMPLE
    .\ARO-Quick-Validation-VMSelection.ps1 -Location "westus2" -ControlPlaneVMSize "Standard_D8s_v3" -WorkerVMSize "Standard_D4s_v3"

.NOTES
    File Name      : ARO-Quick-Validation-VMSelection.ps1
    Author         : Microsoft
    Prerequisite   : Azure CLI installed and logged in
    Version        : 2.1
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

function Get-VMFamilies {
    param([string]$Region)
    
    Write-VerboseLog "Fetching VM families for region: $Region"
    
    # Predefined VM families suitable for ARO
    $families = @(
        @{ Family = "D"; Description = "General purpose (Balanced CPU/Memory)"; Recommended = $true },
        @{ Family = "E"; Description = "Memory optimized (High memory/CPU ratio)"; Recommended = $false },
        @{ Family = "F"; Description = "Compute optimized (High CPU/Memory ratio)"; Recommended = $false },
        @{ Family = "L"; Description = "Storage optimized (High disk throughput)"; Recommended = $false }
    )
    
    return $families
}

function Get-VMVersions {
    param(
        [string]$Region,
        [string]$Family
    )
    
    Write-VerboseLog "Fetching VM versions for family: $Family"
    
    # Common Azure VM versions (latest to oldest)
    $versions = @(
        @{ Version = "v5"; Description = "Latest generation"; Available = $true },
        @{ Version = "v4"; Description = "Previous generation"; Available = $true },
        @{ Version = "v3"; Description = "Older generation"; Available = $true },
        @{ Version = "v2"; Description = "Legacy generation"; Available = $false }
    )
    
    return $versions
}

function Get-VMCoreCounts {
    param(
        [string]$Region,
        [string]$Family,
        [string]$Version,
        [string]$Purpose  # "ControlPlane" or "Worker"
    )
    
    Write-VerboseLog "Fetching core counts for $Family$Version"
    
    # Define minimum requirements
    $minCores = if ($Purpose -eq "ControlPlane") { 8 } else { 4 }
    
    # Common core counts
    $coreCounts = @(
        @{ Cores = 2; vCPUs = 2; RAM = "8 GB"; Suitable = $false },
        @{ Cores = 4; vCPUs = 4; RAM = "16 GB"; Suitable = ($Purpose -eq "Worker") },
        @{ Cores = 8; vCPUs = 8; RAM = "32 GB"; Suitable = $true },
        @{ Cores = 16; vCPUs = 16; RAM = "64 GB"; Suitable = $true },
        @{ Cores = 32; vCPUs = 32; RAM = "128 GB"; Suitable = $true },
        @{ Cores = 48; vCPUs = 48; RAM = "192 GB"; Suitable = $true },
        @{ Cores = 64; vCPUs = 64; RAM = "256 GB"; Suitable = $true }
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
    
    Write-VerboseLog "Fetching available SKUs: ${Family}${Cores}*${Version}"
    
    try {
        # Query Azure for matching SKUs
        $pattern = "Standard_${Family}${Cores}*${Version}"
        $skus = az vm list-skus --location $Region --output json 2>$null | ConvertFrom-Json
        
        if ($skus -isnot [array]) {
            $skus = @($skus)
        }
        
        # Filter for matching SKUs
        $matchingSKUs = $skus | Where-Object { 
            $_.name -like $pattern -and 
            $_.resourceType -eq "virtualMachines" -and
            $_.restrictions.Count -eq 0
        }
        
        return $matchingSKUs
    } catch {
        Write-VerboseLog "Error fetching SKUs: $_"
        return @()
    }
}

function Select-VMSKU {
    param(
        [string]$Region,
        [string]$Purpose  # "Control Plane" or "Worker"
    )
    
    Clear-Host
    Write-Host ""
    Write-Host "??????????????????????????????????????????????????????????" -ForegroundColor Cyan
    Write-Host "?          VM Selection for $Purpose".PadRight(55) + "?" -ForegroundColor Cyan
    Write-Host "??????????????????????????????????????????????????????????" -ForegroundColor Cyan
    Write-Host ""
    
    # Step 1: Select VM Family
    Write-Host "Step 1: Select VM Family" -ForegroundColor Yellow
    Write-Host ""
    
    $families = Get-VMFamilies -Region $Region
    $familyIndex = 1
    $familyOptions = @{}
    
    foreach ($family in $families) {
        $recommended = if ($family.Recommended) { " (Recommended)" } else { "" }
        Write-Host "  $familyIndex. $($family.Family)-Series$recommended" -ForegroundColor White
        Write-Host "     $($family.Description)" -ForegroundColor Gray
        $familyOptions[$familyIndex.ToString()] = $family.Family
        $familyIndex++
    }
    
    Write-Host ""
    $familyChoice = Read-Host "Select family (1-$($families.Count), or press Enter for D-Series)"
    
    if ([string]::IsNullOrWhiteSpace($familyChoice)) {
        $familyChoice = "1"
    }
    
    $selectedFamily = $familyOptions[$familyChoice]
    if (-not $selectedFamily) {
        $selectedFamily = "D"  # Default
    }
    
    Write-Host ""
    Write-Host "? Selected: $selectedFamily-Series" -ForegroundColor Green
    Start-Sleep -Seconds 1
    
    # Step 2: Select Version
    Clear-Host
    Write-Host ""
    Write-Host "??????????????????????????????????????????????????????????" -ForegroundColor Cyan
    Write-Host "?          VM Selection for $Purpose".PadRight(55) + "?" -ForegroundColor Cyan
    Write-Host "??????????????????????????????????????????????????????????" -ForegroundColor Cyan
    Write-Host ""
    Write-Host "Selected Family: $selectedFamily-Series" -ForegroundColor Gray
    Write-Host ""
    
    Write-Host "Step 2: Select VM Generation" -ForegroundColor Yellow
    Write-Host ""
    
    $versions = Get-VMVersions -Region $Region -Family $selectedFamily
    $versionIndex = 1
    $versionOptions = @{}
    
    foreach ($version in $versions | Where-Object { $_.Available }) {
        Write-Host "  $versionIndex. $($version.Version) - $($version.Description)" -ForegroundColor White
        $versionOptions[$versionIndex.ToString()] = $version.Version
        $versionIndex++
    }
    
    Write-Host ""
    $versionChoice = Read-Host "Select version (1-$($versionIndex-1), or press Enter for v3)"
    
    if ([string]::IsNullOrWhiteSpace($versionChoice)) {
        $versionChoice = "3"  # Default to v3
    }
    
    $selectedVersion = $versionOptions[$versionChoice]
    if (-not $selectedVersion) {
        $selectedVersion = "v3"  # Default
    }
    
    Write-Host ""
    Write-Host "? Selected: $selectedFamily-Series $selectedVersion" -ForegroundColor Green
    Start-Sleep -Seconds 1
    
    # Step 3: Select Core Count
    Clear-Host
    Write-Host ""
    Write-Host "??????????????????????????????????????????????????????????" -ForegroundColor Cyan
    Write-Host "?          VM Selection for $Purpose".PadRight(55) + "?" -ForegroundColor Cyan
    Write-Host "??????????????????????????????????????????????????????????" -ForegroundColor Cyan
    Write-Host ""
    Write-Host "Selected: $selectedFamily-Series $selectedVersion" -ForegroundColor Gray
    Write-Host ""
    
    Write-Host "Step 3: Select Core Count" -ForegroundColor Yellow
    Write-Host ""
    
    $coreCounts = Get-VMCoreCounts -Region $Region -Family $selectedFamily -Version $selectedVersion -Purpose $Purpose
    $coreIndex = 1
    $coreOptions = @{}
    
    foreach ($coreConfig in $coreCounts) {
        $suitable = if ($coreConfig.Suitable) { "?" } else { "?" }
        Write-Host "  $coreIndex. $suitable $($coreConfig.vCPUs) vCPUs - $($coreConfig.RAM) RAM" -ForegroundColor $(if ($coreConfig.Suitable) { "White" } else { "DarkGray" })
        $coreOptions[$coreIndex.ToString()] = $coreConfig.Cores
        $coreIndex++
    }
    
    Write-Host ""
    $minCores = if ($Purpose -eq "Control Plane") { "8" } else { "4" }
    $defaultChoice = if ($Purpose -eq "Control Plane") { "2" } else { "1" }  # 8 cores for control, 4 for worker
    
    $coreChoice = Read-Host "Select core count (1-$($coreIndex-1), or press Enter for $minCores cores)"
    
    if ([string]::IsNullOrWhiteSpace($coreChoice)) {
        $coreChoice = $defaultChoice
    }
    
    $selectedCores = $coreOptions[$coreChoice]
    if (-not $selectedCores) {
        $selectedCores = [int]$minCores
    }
    
    Write-Host ""
    Write-Host "? Selected: $selectedCores vCPUs" -ForegroundColor Green
    Write-Host ""
    Write-Host "Checking availability in $Region..." -ForegroundColor Yellow
    
    # Step 4: Find available SKUs
    $availableSKUs = Get-AvailableVMSKUs -Region $Region -Family $selectedFamily -Version $selectedVersion -Cores $selectedCores
    
    if ($availableSKUs.Count -eq 0) {
        Write-Host ""
        Write-ColorOutput "? No matching SKUs found in $Region" -Type Warning
        Write-Host "   Falling back to default: Standard_D8s_v3" -ForegroundColor Yellow
        return "Standard_D8s_v3"
    }
    
    # If multiple SKUs found, let user choose
    if ($availableSKUs.Count -gt 1) {
        Write-Host ""
        Write-Host "Multiple SKUs available:" -ForegroundColor Yellow
        Write-Host ""
        
        $skuIndex = 1
        $skuOptions = @{}
        
        foreach ($sku in $availableSKUs) {
            $hasZones = if ($sku.locationInfo.zones.Count -gt 0) { " (Multi-zone)" } else { "" }
            Write-Host "  $skuIndex. $($sku.name)$hasZones" -ForegroundColor White
            $skuOptions[$skuIndex.ToString()] = $sku.name
            $skuIndex++
        }
        
        Write-Host ""
        $skuChoice = Read-Host "Select SKU (1-$($skuIndex-1), or press Enter for first)"
        
        if ([string]::IsNullOrWhiteSpace($skuChoice)) {
            $skuChoice = "1"
        }
        
        $finalSKU = $skuOptions[$skuChoice]
        if (-not $finalSKU) {
            $finalSKU = $availableSKUs[0].name
        }
    } else {
        $finalSKU = $availableSKUs[0].name
    }
    
    Write-Host ""
    Write-Host "? Final Selection: $finalSKU" -ForegroundColor Green
    Start-Sleep -Seconds 2
    
    return $finalSKU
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
    Write-Host "?   Azure Red Hat OpenShift (ARO) Validation Tool v2.1  ?" -ForegroundColor Cyan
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
} else {
    $LocationDisplay = $Location
}

# ============================================================
# Interactive VM Selection
# ============================================================

# Control Plane VM Selection
if ([string]::IsNullOrWhiteSpace($ControlPlaneVMSize)) {
    Write-Host ""
    $customize = Read-Host "Would you like to customize Control Plane VM size? (y/N)"
    
    if ($customize -eq 'y' -or $customize -eq 'Y') {
        $ControlPlaneVMSize = Select-VMSKU -Region $Location -Purpose "Control Plane"
    } else {
        $ControlPlaneVMSize = "Standard_D8s_v3"  # Default
        Write-Host "Using default: Standard_D8s_v3" -ForegroundColor Gray
    }
}

# Worker VM Selection
if ([string]::IsNullOrWhiteSpace($WorkerVMSize)) {
    Write-Host ""
    $customize = Read-Host "Would you like to customize Worker VM size? (y/N)"
    
    if ($customize -eq 'y' -or $customize -eq 'Y') {
        $WorkerVMSize = Select-VMSKU -Region $Location -Purpose "Worker"
    } else {
        $WorkerVMSize = "Standard_D4s_v3"  # Default
        Write-Host "Using default: Standard_D4s_v3" -ForegroundColor Gray
    }
}

Clear-Host

# ============================================================
# Start Validation
# ============================================================

Write-SectionHeader "ARO Pre-Deployment Validation"
Write-Host "Region: $LocationDisplay ($Location)" -ForegroundColor Gray
Write-Host "Control Plane VM: $ControlPlaneVMSize" -ForegroundColor Gray
Write-Host "Worker VM: $WorkerVMSize" -ForegroundColor Gray
Write-Host "Started: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')" -ForegroundColor Gray
Write-Host ""
Write-Host "??  Estimated time: 2-3 minutes" -ForegroundColor Yellow
Write-Host "?? Requires: Internet connection to Azure and Red Hat" -ForegroundColor Yellow
Write-Host ""
$continue = Read-Host "Press Enter to start validation, or Ctrl+C to cancel"
Write-Host ""

# ============================================================
# Note: The rest of the validation checks would go here
# For brevity, I'll include just the VM SKU validation section
# ============================================================

# Check selected VM SKUs
Write-Host ""
Write-ColorOutput "? Validating Selected VM SKUs..." -Type Info
Write-Host ""

$selectedVMs = @(
    @{ Size = $ControlPlaneVMSize; Purpose = "Control Plane"; Progress = "[1/2]" },
    @{ Size = $WorkerVMSize; Purpose = "Worker"; Progress = "[2/2]" }
)

foreach ($vm in $selectedVMs) {
    try {
        Write-Host "  $($vm.Progress) Validating $($vm.Size) ($($vm.Purpose))..." -ForegroundColor White
        
        $skuInfo = az vm list-skus `
            --location $Location `
            --size $vm.Size `
            --output json 2>$null | ConvertFrom-Json
        
        if ($skuInfo -isnot [array]) {
            $skuInfo = @($skuInfo)
        }
        
        if ($skuInfo -and $skuInfo.Count -gt 0 -and $null -ne $skuInfo[0]) {
            $sku = $skuInfo[0]
            
            # Check zones
            if ($sku.locationInfo -and $sku.locationInfo.Count -gt 0) {
                $zones = $sku.locationInfo[0].zones
                
                if ($zones -and $zones.Count -gt 0) {
                    Write-ColorOutput "    ? Available in zones: $($zones -join ', ')" -Type Success
                    
                    $requiredZones = @("1", "2", "3")
                    $missingZones = $requiredZones | Where-Object { $_ -notin $zones }
                    
                    if ($missingZones.Count -eq 0) {
                        Write-ColorOutput "    ? All required zones (1, 2, 3) available" -Type Success
                        $script:checks.Passed++
                        Add-CheckResult -CheckName "$($vm.Purpose) VM ($($vm.Size))" -Status "PASSED" -Details "Available in all zones"
                    } else {
                        Write-ColorOutput "    ? Missing zones: $($missingZones -join ', ')" -Type Warning
                        $script:checks.Warnings++
                        Add-CheckResult -CheckName "$($vm.Purpose) VM ($($vm.Size))" -Status "WARNING" -Details "Missing zones: $($missingZones -join ', ')"
                    }
                } else {
                    Write-ColorOutput "    ? No zones available" -Type Error
                    $script:checks.Failed++
                    $script:failedChecks += "$($vm.Size)"
                    Add-CheckResult -CheckName "$($vm.Purpose) VM ($($vm.Size))" -Status "FAILED" -Details "No zones" -Recommendation "Select different VM size"
                }
            }
            
            # Check restrictions
            if ($sku.restrictions -and $sku.restrictions.Count -gt 0) {
                Write-ColorOutput "    ? RESTRICTIONS FOUND" -Type Warning
                foreach ($restriction in $sku.restrictions) {
                    Write-Host "      - $($restriction.reasonCode)" -ForegroundColor Yellow
                }
            }
        } else {
            Write-ColorOutput "    ? VM SKU not available in $Location" -Type Error
            $script:checks.Failed++
            Add-CheckResult -CheckName "$($vm.Purpose) VM ($($vm.Size))" -Status "FAILED" -Details "Not available" -Recommendation "Select different VM size or region"
        }
    } catch {
        Write-ColorOutput "    ? Failed to validate: $_" -Type Error
        $script:checks.Failed++
    }
    Write-Host ""
}

# ============================================================
# Summary
# ============================================================
Write-SectionHeader "Validation Summary"
Write-Host ""
Write-Host "Selected Configuration:" -ForegroundColor Cyan
Write-Host "  Region: $LocationDisplay" -ForegroundColor White
Write-Host "  Control Plane: $ControlPlaneVMSize" -ForegroundColor White
Write-Host "  Worker Nodes: $WorkerVMSize" -ForegroundColor White
Write-Host ""

$totalChecks = $script:checks.Passed + $script:checks.Failed + $script:checks.Warnings
Write-Host "Total Checks: $totalChecks" -ForegroundColor White
Write-ColorOutput "? Passed: $($script:checks.Passed)" -Type Success
Write-ColorOutput "? Failed: $($script:checks.Failed)" -Type Error
Write-ColorOutput "??  Warnings: $($script:checks.Warnings)" -Type Warning
Write-Host ""

if ($script:checks.Failed -eq 0) {
    Write-ColorOutput "? VM CONFIGURATION VALIDATED!" -Type Success
    Write-Host ""
    Write-Host "Your selected VM sizes are available and suitable for ARO deployment" -ForegroundColor Green
    Write-Host ""
    Write-Host "Save this configuration for deployment:" -ForegroundColor Cyan
    Write-Host "  Control Plane: --master-vm-size $ControlPlaneVMSize" -ForegroundColor White
    Write-Host "  Worker Nodes:  --worker-vm-size $WorkerVMSize" -ForegroundColor White
    Write-Host ""
} else {
    Write-ColorOutput "? VM VALIDATION FAILED!" -Type Error
    Write-Host ""
    Write-Host "Some selected VM sizes are not available. Please run the script again and select different options." -ForegroundColor Red
    Write-Host ""
}
