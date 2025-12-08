<#
.SYNOPSIS
    Create Virtual Network and Subnets for ARO

.DESCRIPTION
    Creates a Virtual Network with master and worker subnets configured for ARO deployment.

.PARAMETER ResourceGroup
    Name of the resource group (default: aro-eastus-rg)

.PARAMETER Location
    Azure region (default: eastus)

.PARAMETER VNetName
    Virtual network name (default: aro-vnet)

.PARAMETER VNetCIDR
    VNet CIDR block (default: 10.0.0.0/16)

.PARAMETER MasterSubnet
    Master subnet name (default: master-subnet)

.PARAMETER MasterCIDR
    Master subnet CIDR (default: 10.0.0.0/24)

.PARAMETER WorkerSubnet
    Worker subnet name (default: worker-subnet)

.PARAMETER WorkerCIDR
    Worker subnet CIDR (default: 10.0.1.0/24)

.NOTES
    File Name      : 3-ARO-Create-Network.ps1
    Author         : Microsoft
    Prerequisite   : Azure CLI installed and logged in
    Version        : 1.0
#>

#Requires -Version 5.1

param(
    [Parameter(Mandatory=$false)]
    [string]$ResourceGroup = "aro-eastus-rg",
    
    [Parameter(Mandatory=$false)]
    [string]$Location = "eastus",
    
    [Parameter(Mandatory=$false)]
    [string]$VNetName = "aro-vnet",
    
    [Parameter(Mandatory=$false)]
    [string]$VNetCIDR = "10.0.0.0/16",
    
    [Parameter(Mandatory=$false)]
    [string]$MasterSubnet = "master-subnet",
    
    [Parameter(Mandatory=$false)]
    [string]$MasterCIDR = "10.0.0.0/24",
    
    [Parameter(Mandatory=$false)]
    [string]$WorkerSubnet = "worker-subnet",
    
    [Parameter(Mandatory=$false)]
    [string]$WorkerCIDR = "10.0.1.0/24"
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
Write-Host "Creating ARO Network Infrastructure" -ForegroundColor Cyan
Write-Host "=========================================" -ForegroundColor Cyan
Write-Host ""

# Display configuration
Write-ColorOutput "Configuration:" -Type Info
Write-Host "  Resource Group: $ResourceGroup" -ForegroundColor White
Write-Host "  Location: $Location" -ForegroundColor White
Write-Host "  VNet Name: $VNetName" -ForegroundColor White
Write-Host "  VNet CIDR: $VNetCIDR" -ForegroundColor White
Write-Host "  Master Subnet: $MasterSubnet ($MasterCIDR)" -ForegroundColor White
Write-Host "  Worker Subnet: $WorkerSubnet ($WorkerCIDR)" -ForegroundColor White
Write-Host ""

# Check if logged in
try {
    $subscription = az account show --output json 2>$null | ConvertFrom-Json
    if (-not $subscription) {
        Write-ColorOutput "? Not logged into Azure CLI. Run 'az login' first." -Type Error
        exit 1
    }
    Write-ColorOutput "? Using subscription: $($subscription.name)" -Type Success
    Write-Host ""
} catch {
    Write-ColorOutput "? Not logged into Azure CLI. Run 'az login' first." -Type Error
    exit 1
}

# Check if resource group exists
Write-ColorOutput "Step 1: Checking/Creating Resource Group..." -Type Info
$rgExists = az group exists --name $ResourceGroup 2>$null
if ($rgExists -eq "true") {
    Write-ColorOutput "? Resource group '$ResourceGroup' already exists" -Type Success
} else {
    Write-Host "Creating resource group '$ResourceGroup' in $Location..." -ForegroundColor White
    try {
        az group create --name $ResourceGroup --location $Location --output none 2>&1 | Out-Null
        Write-ColorOutput "? Resource group created successfully" -Type Success
    } catch {
        Write-ColorOutput "? Failed to create resource group: $_" -Type Error
        exit 1
    }
}
Write-Host ""

# Check if VNet exists
Write-ColorOutput "Step 2: Checking/Creating Virtual Network..." -Type Info
$vnetExists = az network vnet show --resource-group $ResourceGroup --name $VNetName 2>$null
if ($vnetExists) {
    Write-ColorOutput "? VNet '$VNetName' already exists" -Type Warning
    $existingVNet = $vnetExists | ConvertFrom-Json
    Write-Host "  Existing CIDR: $($existingVNet.addressSpace.addressPrefixes -join ', ')" -ForegroundColor Gray
    
    $response = Read-Host "Do you want to use the existing VNet? (Y/N)"
    if ($response -ne 'Y' -and $response -ne 'y') {
        Write-ColorOutput "Exiting. Please specify a different VNet name." -Type Warning
        exit 0
    }
} else {
    Write-Host "Creating virtual network '$VNetName'..." -ForegroundColor White
    try {
        az network vnet create `
            --resource-group $ResourceGroup `
            --name $VNetName `
            --address-prefixes $VNetCIDR `
            --location $Location `
            --output none 2>&1 | Out-Null
        Write-ColorOutput "? Virtual network created successfully" -Type Success
    } catch {
        Write-ColorOutput "? Failed to create virtual network: $_" -Type Error
        exit 1
    }
}
Write-Host ""

# Create master subnet
Write-ColorOutput "Step 3: Creating Master Subnet..." -Type Info
$masterExists = az network vnet subnet show --resource-group $ResourceGroup --vnet-name $VNetName --name $MasterSubnet 2>$null
if ($masterExists) {
    Write-ColorOutput "? Master subnet '$MasterSubnet' already exists" -Type Warning
} else {
    Write-Host "Creating master subnet '$MasterSubnet'..." -ForegroundColor White
    try {
        az network vnet subnet create `
            --resource-group $ResourceGroup `
            --vnet-name $VNetName `
            --name $MasterSubnet `
            --address-prefixes $MasterCIDR `
            --service-endpoints Microsoft.ContainerRegistry `
            --output none 2>&1 | Out-Null
        Write-ColorOutput "? Master subnet created successfully" -Type Success
    } catch {
        Write-ColorOutput "? Failed to create master subnet: $_" -Type Error
        exit 1
    }
}
Write-Host ""

# Create worker subnet
Write-ColorOutput "Step 4: Creating Worker Subnet..." -Type Info
$workerExists = az network vnet subnet show --resource-group $ResourceGroup --vnet-name $VNetName --name $WorkerSubnet 2>$null
if ($workerExists) {
    Write-ColorOutput "? Worker subnet '$WorkerSubnet' already exists" -Type Warning
} else {
    Write-Host "Creating worker subnet '$WorkerSubnet'..." -ForegroundColor White
    try {
        az network vnet subnet create `
            --resource-group $ResourceGroup `
            --vnet-name $VNetName `
            --name $WorkerSubnet `
            --address-prefixes $WorkerCIDR `
            --service-endpoints Microsoft.ContainerRegistry `
            --output none 2>&1 | Out-Null
        Write-ColorOutput "? Worker subnet created successfully" -Type Success
    } catch {
        Write-ColorOutput "? Failed to create worker subnet: $_" -Type Error
        exit 1
    }
}
Write-Host ""

# Disable private link policies on master subnet
Write-ColorOutput "Step 5: Configuring Private Link Policies..." -Type Info
Write-Host "Disabling private link service network policies on master subnet..." -ForegroundColor White
try {
    az network vnet subnet update `
        --name $MasterSubnet `
        --resource-group $ResourceGroup `
        --vnet-name $VNetName `
        --disable-private-link-service-network-policies true `
        --output none 2>&1 | Out-Null
    Write-ColorOutput "? Private link policies configured successfully" -Type Success
} catch {
    Write-ColorOutput "? Warning: Failed to update private link policies (may already be configured)" -Type Warning
}
Write-Host ""

# Verify configuration
Write-Host "=========================================" -ForegroundColor Cyan
Write-Host "Verification" -ForegroundColor Cyan
Write-Host "=========================================" -ForegroundColor Cyan
Write-Host ""

try {
    $vnet = az network vnet show --resource-group $ResourceGroup --name $VNetName --output json | ConvertFrom-Json
    $subnets = az network vnet subnet list --resource-group $ResourceGroup --vnet-name $VNetName --output json | ConvertFrom-Json
    
    Write-ColorOutput "? Virtual Network Configuration:" -Type Success
    Write-Host "  Name: $($vnet.name)" -ForegroundColor White
    Write-Host "  Location: $($vnet.location)" -ForegroundColor White
    Write-Host "  CIDR: $($vnet.addressSpace.addressPrefixes -join ', ')" -ForegroundColor White
    Write-Host ""
    
    Write-ColorOutput "? Subnets:" -Type Success
    foreach ($subnet in $subnets) {
        Write-Host "  - $($subnet.name)" -ForegroundColor White
        Write-Host "    CIDR: $($subnet.addressPrefix)" -ForegroundColor Gray
        Write-Host "    Service Endpoints: $($subnet.serviceEndpoints.service -join ', ')" -ForegroundColor Gray
        
        # Check if subnet is empty
        if ($subnet.ipConfigurations.Count -gt 0) {
            Write-ColorOutput "    ? WARNING: Subnet has $($subnet.ipConfigurations.Count) IP configuration(s)" -Type Warning
        }
    }
    Write-Host ""
    
    # Save configuration to file
    $configFile = "aro-network-config.json"
    $config = @{
        resourceGroup = $ResourceGroup
        location = $Location
        vnetName = $VNetName
        vnetCIDR = $VNetCIDR
        masterSubnet = $MasterSubnet
        masterCIDR = $MasterCIDR
        workerSubnet = $WorkerSubnet
        workerCIDR = $WorkerCIDR
        subscriptionId = $subscription.id
        createdDate = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    }
    
    $config | ConvertTo-Json -Depth 10 | Out-File -FilePath $configFile -Encoding UTF8
    Write-ColorOutput "? Configuration saved to: $configFile" -Type Success
    Write-Host ""
    
    Write-ColorOutput "? Network infrastructure created successfully!" -Type Success
    Write-Host ""
    Write-Host "Next steps:" -ForegroundColor Cyan
    Write-Host "  1. Download Red Hat pull secret from: https://console.redhat.com/openshift/install/azure/aro-provisioned" -ForegroundColor White
    Write-Host "  2. Save pull secret to: pull-secret.txt" -ForegroundColor White
    Write-Host "  3. Run: .\4-ARO-Create-ServicePrincipal.ps1" -ForegroundColor White
    Write-Host ""
    
} catch {
    Write-ColorOutput "? Failed to verify configuration: $_" -Type Error
    exit 1
}
