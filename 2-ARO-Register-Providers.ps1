<#
.SYNOPSIS
    Register Required Azure Resource Providers for ARO

.DESCRIPTION
    Registers all required Azure resource providers for ARO deployment.
    This includes Microsoft.RedHatOpenShift, Microsoft.Compute, Microsoft.Storage, and Microsoft.Network.

.NOTES
    File Name      : 2-ARO-Register-Providers.ps1
    Author         : Microsoft
    Prerequisite   : Azure CLI installed and logged in
    Version        : 1.0
#>

#Requires -Version 5.1

param(
    [Parameter(Mandatory=$false)]
    [switch]$NoWait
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

Write-Host ""
Write-Host "=========================================" -ForegroundColor Cyan
Write-Host "Registering Azure Resource Providers" -ForegroundColor Cyan
Write-Host "=========================================" -ForegroundColor Cyan
Write-Host ""

# Check if logged in
try {
    $subscription = az account show --output json 2>$null | ConvertFrom-Json
    if (-not $subscription) {
        Write-ColorOutput "? Not logged into Azure CLI. Run 'az login' first." -Type Error
        exit 1
    }
    Write-ColorOutput "? Logged into subscription: $($subscription.name)" -Type Success
    Write-Host ""
} catch {
    Write-ColorOutput "? Not logged into Azure CLI. Run 'az login' first." -Type Error
    exit 1
}

# Define required providers
$requiredProviders = @(
    @{ Name = "Microsoft.RedHatOpenShift"; Description = "Azure Red Hat OpenShift" },
    @{ Name = "Microsoft.Compute"; Description = "Virtual Machines" },
    @{ Name = "Microsoft.Storage"; Description = "Storage Accounts" },
    @{ Name = "Microsoft.Network"; Description = "Virtual Networks" }
)

$registrationNeeded = @()
$alreadyRegistered = @()

# Check current status
Write-ColorOutput "Checking current provider registration status..." -Type Info
Write-Host ""

foreach ($provider in $requiredProviders) {
    try {
        $providerInfo = az provider show -n $provider.Name --query "{namespace:namespace, registrationState:registrationState}" --output json 2>$null | ConvertFrom-Json
        
        if ($providerInfo.registrationState -eq "Registered") {
            Write-ColorOutput "? $($provider.Name) : Already Registered" -Type Success
            $alreadyRegistered += $provider
        } else {
            Write-ColorOutput "? $($provider.Name) : $($providerInfo.registrationState)" -Type Warning
            $registrationNeeded += $provider
        }
    } catch {
        Write-ColorOutput "? $($provider.Name) : Unknown status" -Type Warning
        $registrationNeeded += $provider
    }
}

Write-Host ""

if ($registrationNeeded.Count -eq 0) {
    Write-ColorOutput "? All providers are already registered!" -Type Success
    exit 0
}

# Register providers
Write-ColorOutput "Registering $($registrationNeeded.Count) provider(s)..." -Type Info
Write-Host ""

$waitFlag = if ($NoWait) { "" } else { "--wait" }

foreach ($provider in $registrationNeeded) {
    Write-Host "Registering $($provider.Name) ($($provider.Description))..." -ForegroundColor White
    
    try {
        if ($NoWait) {
            az provider register -n $provider.Name 2>&1 | Out-Null
            Write-ColorOutput "  ? Registration started (not waiting)" -Type Warning
        } else {
            Write-Host "  Please wait, this may take 2-10 minutes..." -ForegroundColor Gray
            az provider register -n $provider.Name --wait 2>&1 | Out-Null
            
            # Verify registration
            $verifyState = az provider show -n $provider.Name --query "registrationState" -o tsv 2>$null
            if ($verifyState -eq "Registered") {
                Write-ColorOutput "  ? Successfully registered" -Type Success
            } else {
                Write-ColorOutput "  ? Status: $verifyState" -Type Warning
            }
        }
    } catch {
        Write-ColorOutput "  ? Failed to register: $_" -Type Error
    }
    Write-Host ""
}

# Final verification
Write-Host ""
Write-Host "=========================================" -ForegroundColor Cyan
Write-Host "Final Verification" -ForegroundColor Cyan
Write-Host "=========================================" -ForegroundColor Cyan
Write-Host ""

$allRegistered = $true

foreach ($provider in $requiredProviders) {
    $state = az provider show -n $provider.Name --query "registrationState" -o tsv 2>$null
    
    if ($state -eq "Registered") {
        Write-ColorOutput "? $($provider.Name) : Registered" -Type Success
    } elseif ($state -eq "Registering") {
        Write-ColorOutput "? $($provider.Name) : Registering (check back in a few minutes)" -Type Warning
        $allRegistered = $false
    } else {
        Write-ColorOutput "? $($provider.Name) : $state" -Type Error
        $allRegistered = $false
    }
}

Write-Host ""

if ($allRegistered) {
    Write-ColorOutput "? All resource providers are registered!" -Type Success
    Write-Host ""
    Write-Host "Next steps:" -ForegroundColor Cyan
    Write-Host "  Run: .\3-ARO-Create-Network.ps1" -ForegroundColor White
    Write-Host ""
    exit 0
} else {
    Write-ColorOutput "? Some providers are still registering. Please wait a few minutes and verify." -Type Warning
    Write-Host ""
    Write-Host "To check status later, run:" -ForegroundColor Cyan
    Write-Host "  az provider list --query ""[?namespace=='Microsoft.RedHatOpenShift' || namespace=='Microsoft.Compute' || namespace=='Microsoft.Storage' || namespace=='Microsoft.Network'].{Namespace:namespace, State:registrationState}"" -o table" -ForegroundColor White
    Write-Host ""
    exit 1
}
