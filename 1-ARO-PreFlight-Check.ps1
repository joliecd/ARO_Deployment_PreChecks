<#
.SYNOPSIS
    ARO Pre-Deployment Validation Script for East US Region

.DESCRIPTION
    This script validates your Azure subscription is ready to deploy Azure Red Hat OpenShift (ARO).
    It checks subscription, resource providers, quota, networking, and pull secret.

.NOTES
    File Name      : 1-ARO-PreFlight-Check.ps1
    Author         : Microsoft
    Prerequisite   : Azure CLI installed and logged in
    Version        : 1.0
#>

#Requires -Version 5.1

param(
    [Parameter(Mandatory=$false)]
    [string]$Location = "eastus",
    
    [Parameter(Mandatory=$false)]
    [string]$PullSecretPath = "pull-secret.txt"
)

# Color output functions
function Write-ColorOutput {
    param(
        [Parameter(Mandatory=$true)]
        [string]$Message,
        
        [Parameter(Mandatory=$false)]
        [ValidateSet('Success','Warning','Error','Info')]
        [string]$Type = 'Info'
    )
    
    $color = switch ($Type) {
        'Success' { 'Green' }
        'Warning' { 'Yellow' }
        'Error'   { 'Red' }
        'Info'    { 'Cyan' }
    }
    
    Write-Host $Message -ForegroundColor $color
}

function Write-SectionHeader {
    param([string]$Title)
    Write-Host ""
    Write-Host "=========================================" -ForegroundColor Cyan
    Write-Host $Title -ForegroundColor Cyan
    Write-Host "=========================================" -ForegroundColor Cyan
}

# Initialize results
$script:issuesFound = @()
$script:warnings = @()

# Check if Azure CLI is installed
Write-SectionHeader "Checking Prerequisites"
try {
    $azVersion = az version --output json 2>$null | ConvertFrom-Json
    if ($azVersion) {
        Write-ColorOutput "? Azure CLI installed: $($azVersion.'azure-cli')" -Type Success
    }
} catch {
    Write-ColorOutput "? Azure CLI not found. Please install Azure CLI first." -Type Error
    $script:issuesFound += "Azure CLI not installed"
    exit 1
}

# Check subscription
Write-SectionHeader "Step 1: Checking Azure Subscription"
try {
    $subscription = az account show --output json 2>$null | ConvertFrom-Json
    if ($subscription) {
        Write-ColorOutput "? Subscription Name: $($subscription.name)" -Type Success
        Write-ColorOutput "? Subscription ID: $($subscription.id)" -Type Success
        Write-ColorOutput "? State: $($subscription.state)" -Type Success
        
        if ($subscription.state -ne "Enabled") {
            Write-ColorOutput "? Subscription is not enabled!" -Type Error
            $script:issuesFound += "Subscription not enabled"
        }
    } else {
        Write-ColorOutput "? Not logged into Azure CLI. Run 'az login' first." -Type Error
        $script:issuesFound += "Not logged into Azure"
        exit 1
    }
} catch {
    Write-ColorOutput "? Failed to get subscription info: $_" -Type Error
    $script:issuesFound += "Cannot get subscription info"
    exit 1
}

# Check Resource Providers
Write-SectionHeader "Step 2: Checking Resource Provider Registration"
$requiredProviders = @(
    "Microsoft.RedHatOpenShift",
    "Microsoft.Compute",
    "Microsoft.Storage",
    "Microsoft.Network"
)

foreach ($provider in $requiredProviders) {
    try {
        $providerInfo = az provider show -n $provider --query "{namespace:namespace, registrationState:registrationState}" --output json 2>$null | ConvertFrom-Json
        
        if ($providerInfo.registrationState -eq "Registered") {
            Write-ColorOutput "? $provider : Registered" -Type Success
        } elseif ($providerInfo.registrationState -eq "Registering") {
            Write-ColorOutput "? $provider : Registering (wait a few minutes)" -Type Warning
            $script:warnings += "$provider is still registering"
        } else {
            Write-ColorOutput "? $provider : Not Registered (run registration script)" -Type Error
            $script:issuesFound += "$provider not registered"
        }
    } catch {
        Write-ColorOutput "? Failed to check $provider : $_" -Type Error
        $script:issuesFound += "Cannot check $provider"
    }
}

# Check Quota
Write-SectionHeader "Step 3: Checking VM Quota in $Location"
try {
    # Check DSv3 Family quota
    $quotaResult = az vm list-usage --location $Location --output json 2>$null | ConvertFrom-Json
    $dsvQuota = $quotaResult | Where-Object { $_.name.value -like "*standardDSv3Family*" }
    
    if ($dsvQuota) {
        $available = $dsvQuota.limit - $dsvQuota.currentValue
        Write-Host ""
        Write-Host "DSv3 Family vCPUs:" -ForegroundColor White
        Write-Host "  Current Usage: $($dsvQuota.currentValue)" -ForegroundColor White
        Write-Host "  Limit: $($dsvQuota.limit)" -ForegroundColor White
        Write-Host "  Available: $available" -ForegroundColor White
        Write-Host "  Required for ARO: 40 vCPUs (minimum)" -ForegroundColor White
        
        if ($available -ge 40) {
            Write-ColorOutput "? Sufficient quota available ($available vCPUs)" -Type Success
        } else {
            Write-ColorOutput "? Insufficient quota! Need 40 vCPUs, only $available available" -Type Error
            Write-ColorOutput "  ACTION REQUIRED: Request quota increase in Azure Portal" -Type Warning
            $script:issuesFound += "Insufficient DSv3 quota"
        }
    } else {
        Write-ColorOutput "? Could not determine DSv3 quota" -Type Warning
        $script:warnings += "Unable to check DSv3 quota"
    }
    
    # Check total regional quota
    $coresQuota = $quotaResult | Where-Object { $_.name.value -eq "cores" }
    if ($coresQuota) {
        $totalAvailable = $coresQuota.limit - $coresQuota.currentValue
        Write-Host ""
        Write-Host "Total Regional vCPUs:" -ForegroundColor White
        Write-Host "  Current Usage: $($coresQuota.currentValue)" -ForegroundColor White
        Write-Host "  Limit: $($coresQuota.limit)" -ForegroundColor White
        Write-Host "  Available: $totalAvailable" -ForegroundColor White
        
        if ($totalAvailable -ge 40) {
            Write-ColorOutput "? Sufficient total regional quota" -Type Success
        } else {
            Write-ColorOutput "? Insufficient total regional quota!" -Type Error
            $script:issuesFound += "Insufficient total vCPU quota"
        }
    }
} catch {
    Write-ColorOutput "? Failed to check quota: $_" -Type Error
    $script:warnings += "Cannot check quota"
}

# Check ARO availability in region
Write-SectionHeader "Step 4: Checking ARO Availability in $Location"
try {
    $aroProvider = az provider show -n Microsoft.RedHatOpenShift --output json 2>$null | ConvertFrom-Json
    $aroLocations = $aroProvider.resourceTypes | Where-Object { $_.resourceType -eq "OpenShiftClusters" } | Select-Object -ExpandProperty locations
    
    $locationMatch = $aroLocations | Where-Object { $_ -replace '\s','' -eq $Location -or $_.ToLower() -replace '\s','' -eq $Location.ToLower() }
    
    if ($locationMatch) {
        Write-ColorOutput "? ARO is available in $Location" -Type Success
    } else {
        Write-ColorOutput "? ARO is NOT available in $Location" -Type Error
        Write-ColorOutput "  Available locations: $($aroLocations -join ', ')" -Type Info
        $script:issuesFound += "ARO not available in $Location"
    }
} catch {
    Write-ColorOutput "? Could not verify ARO availability: $_" -Type Warning
    $script:warnings += "Cannot verify ARO availability"
}

# Check for existing VNets
Write-SectionHeader "Step 5: Checking Network Resources in $Location"
try {
    $vnets = az network vnet list --query "[?location=='$Location']" --output json 2>$null | ConvertFrom-Json
    
    if ($vnets -and $vnets.Count -gt 0) {
        Write-ColorOutput "? Found $($vnets.Count) VNet(s) in $Location" -Type Success
        foreach ($vnet in $vnets) {
            Write-Host "  - $($vnet.name) ($($vnet.addressSpace.addressPrefixes -join ', '))" -ForegroundColor Gray
        }
    } else {
        Write-ColorOutput "? No VNets found in $Location (you'll need to create one)" -Type Warning
        $script:warnings += "No VNet configured yet"
    }
} catch {
    Write-ColorOutput "? Could not check network resources: $_" -Type Warning
    $script:warnings += "Cannot check network resources"
}

# Check pull secret
Write-SectionHeader "Step 6: Checking Pull Secret"
if (Test-Path $PullSecretPath) {
    Write-ColorOutput "? Pull secret file found: $PullSecretPath" -Type Success
    
    try {
        $pullSecretContent = Get-Content $PullSecretPath -Raw
        $pullSecretJson = $pullSecretContent | ConvertFrom-Json
        
        if ($pullSecretJson.auths) {
            $registries = $pullSecretJson.auths.PSObject.Properties.Name
            Write-ColorOutput "? Valid JSON format" -Type Success
            Write-Host "  Contains $($registries.Count) registry authentication(s):" -ForegroundColor Gray
            foreach ($registry in $registries) {
                Write-Host "    - $registry" -ForegroundColor Gray
            }
            
            $requiredRegistries = @("cloud.openshift.com", "quay.io", "registry.redhat.io")
            $missingRegistries = $requiredRegistries | Where-Object { $_ -notin $registries }
            
            if ($missingRegistries.Count -eq 0) {
                Write-ColorOutput "? All required registries present" -Type Success
            } else {
                Write-ColorOutput "? Missing registries: $($missingRegistries -join ', ')" -Type Warning
                $script:warnings += "Some registries missing from pull secret"
            }
        } else {
            Write-ColorOutput "? Invalid pull secret format (no 'auths' section)" -Type Error
            $script:issuesFound += "Invalid pull secret format"
        }
    } catch {
        Write-ColorOutput "? Invalid JSON in pull secret file" -Type Error
        $script:issuesFound += "Invalid pull secret JSON"
    }
} else {
    Write-ColorOutput "? Pull secret file not found: $PullSecretPath" -Type Error
    Write-ColorOutput "  Download from: https://console.redhat.com/openshift/install/azure/aro-provisioned" -Type Info
    $script:issuesFound += "Pull secret not found"
}

# Check ARO extension
Write-SectionHeader "Step 7: Checking Azure CLI ARO Extension"
try {
    $extensions = az extension list --output json 2>$null | ConvertFrom-Json
    $aroExtension = $extensions | Where-Object { $_.name -eq "aro" }
    
    if ($aroExtension) {
        Write-ColorOutput "? ARO extension installed (version: $($aroExtension.version))" -Type Success
    } else {
        Write-ColorOutput "? ARO extension not installed" -Type Error
        Write-ColorOutput "  Run: az extension add -n aro --index https://az.aroapp.io/stable" -Type Info
        $script:issuesFound += "ARO extension not installed"
    }
} catch {
    Write-ColorOutput "? Could not check ARO extension: $_" -Type Warning
    $script:warnings += "Cannot verify ARO extension"
}

# Summary
Write-SectionHeader "Validation Summary"

if ($script:warnings.Count -gt 0) {
    Write-Host ""
    Write-Host "? WARNINGS ($($script:warnings.Count)):" -ForegroundColor Yellow
    foreach ($warning in $script:warnings) {
        Write-Host "  - $warning" -ForegroundColor Yellow
    }
}

if ($script:issuesFound.Count -eq 0) {
    Write-Host ""
    Write-ColorOutput "? ALL CHECKS PASSED!" -Type Success
    Write-ColorOutput "Your subscription is ready to deploy ARO in $Location" -Type Success
    Write-Host ""
    Write-Host "Next steps:" -ForegroundColor Cyan
    Write-Host "  1. Run: .\2-ARO-Register-Providers.ps1 (if any providers not registered)" -ForegroundColor White
    Write-Host "  2. Run: .\3-ARO-Create-Network.ps1 (if network not created)" -ForegroundColor White
    Write-Host "  3. Run: .\4-ARO-Create-ServicePrincipal.ps1" -ForegroundColor White
    Write-Host "  4. Run: .\5-ARO-Deploy-Cluster.ps1" -ForegroundColor White
    Write-Host ""
    exit 0
} else {
    Write-Host ""
    Write-ColorOutput "? ISSUES FOUND ($($script:issuesFound.Count)):" -Type Error
    foreach ($issue in $script:issuesFound) {
        Write-Host "  - $issue" -ForegroundColor Red
    }
    Write-Host ""
    Write-ColorOutput "Please resolve the issues above before deploying ARO" -Type Warning
    Write-Host ""
    exit 1
}
