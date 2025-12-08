<#
.SYNOPSIS
    Deploy Azure Red Hat OpenShift (ARO) Cluster

.DESCRIPTION
    Deploys an ARO cluster using configuration from previous scripts or manual parameters.

.PARAMETER ClusterName
    Name for the ARO cluster (default: aro-cluster)

.PARAMETER ResourceGroup
    Resource group name (default: aro-eastus-rg)

.PARAMETER Location
    Azure region (default: eastus)

.PARAMETER VNetName
    Virtual network name (default: aro-vnet)

.PARAMETER MasterSubnet
    Master subnet name (default: master-subnet)

.PARAMETER WorkerSubnet
    Worker subnet name (default: worker-subnet)

.PARAMETER WorkerCount
    Number of worker nodes (default: 3)

.PARAMETER MasterVMSize
    Master node VM size (default: Standard_D8s_v3)

.PARAMETER WorkerVMSize
    Worker node VM size (default: Standard_D4s_v3)

.PARAMETER PullSecretPath
    Path to Red Hat pull secret file (default: pull-secret.txt)

.PARAMETER ClientId
    Service principal App ID (if not using config file)

.PARAMETER ClientSecret
    Service principal password (if not using config file)

.PARAMETER UseConfigFiles
    Use configuration from previous scripts (default: true)

.NOTES
    File Name      : 5-ARO-Deploy-Cluster.ps1
    Author         : Microsoft
    Prerequisite   : Azure CLI installed, logged in, network and SP created
    Version        : 1.0
#>

#Requires -Version 5.1

param(
    [Parameter(Mandatory=$false)]
    [string]$ClusterName = "aro-cluster",
    
    [Parameter(Mandatory=$false)]
    [string]$ResourceGroup = "aro-eastus-rg",
    
    [Parameter(Mandatory=$false)]
    [string]$Location = "eastus",
    
    [Parameter(Mandatory=$false)]
    [string]$VNetName = "aro-vnet",
    
    [Parameter(Mandatory=$false)]
    [string]$MasterSubnet = "master-subnet",
    
    [Parameter(Mandatory=$false)]
    [string]$WorkerSubnet = "worker-subnet",
    
    [Parameter(Mandatory=$false)]
    [int]$WorkerCount = 3,
    
    [Parameter(Mandatory=$false)]
    [string]$MasterVMSize = "Standard_D8s_v3",
    
    [Parameter(Mandatory=$false)]
    [string]$WorkerVMSize = "Standard_D4s_v3",
    
    [Parameter(Mandatory=$false)]
    [string]$PullSecretPath = "pull-secret.txt",
    
    [Parameter(Mandatory=$false)]
    [string]$ClientId,
    
    [Parameter(Mandatory=$false)]
    [string]$ClientSecret,
    
    [Parameter(Mandatory=$false)]
    [switch]$UseConfigFiles = $true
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
Write-Host "Deploying Azure Red Hat OpenShift Cluster" -ForegroundColor Cyan
Write-Host "=========================================" -ForegroundColor Cyan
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

# Load configuration files if requested
if ($UseConfigFiles) {
    Write-ColorOutput "Loading configuration from previous scripts..." -Type Info
    
    # Load network config
    if (Test-Path "aro-network-config.json") {
        try {
            $networkConfig = Get-Content "aro-network-config.json" -Raw | ConvertFrom-Json
            $ResourceGroup = $networkConfig.resourceGroup
            $Location = $networkConfig.location
            $VNetName = $networkConfig.vnetName
            $MasterSubnet = $networkConfig.masterSubnet
            $WorkerSubnet = $networkConfig.workerSubnet
            Write-ColorOutput "? Network configuration loaded" -Type Success
        } catch {
            Write-ColorOutput "? Could not load network config, using parameters" -Type Warning
        }
    }
    
    # Load service principal credentials
    if (Test-Path "aro-sp-credentials.json") {
        try {
            $spConfig = Get-Content "aro-sp-credentials.json" -Raw | ConvertFrom-Json
            $ClientId = $spConfig.appId
            $ClientSecret = $spConfig.password
            Write-ColorOutput "? Service principal credentials loaded" -Type Success
        } catch {
            Write-ColorOutput "? Could not load SP credentials, will prompt" -Type Warning
        }
    }
    Write-Host ""
}

# Validate required parameters
Write-ColorOutput "Validating prerequisites..." -Type Info
Write-Host ""

# Check pull secret
if (-not (Test-Path $PullSecretPath)) {
    Write-ColorOutput "? Pull secret not found: $PullSecretPath" -Type Error
    Write-ColorOutput "  Download from: https://console.redhat.com/openshift/install/azure/aro-provisioned" -Type Info
    exit 1
}
Write-ColorOutput "? Pull secret found: $PullSecretPath" -Type Success

# Validate pull secret format
try {
    $pullSecretContent = Get-Content $PullSecretPath -Raw
    $pullSecretJson = $pullSecretContent | ConvertFrom-Json
    if (-not $pullSecretJson.auths) {
        Write-ColorOutput "? Invalid pull secret format" -Type Error
        exit 1
    }
    Write-ColorOutput "? Pull secret format valid" -Type Success
} catch {
    Write-ColorOutput "? Pull secret is not valid JSON" -Type Error
    exit 1
}

# Get service principal credentials if not provided
if (-not $ClientId -or -not $ClientSecret) {
    Write-Host ""
    Write-ColorOutput "Service principal credentials required" -Type Info
    $ClientId = Read-Host "Enter Service Principal App ID (Client ID)"
    $securePassword = Read-Host "Enter Service Principal Password (Client Secret)" -AsSecureString
    $ClientSecret = [System.Runtime.InteropServices.Marshal]::PtrToStringAuto([System.Runtime.InteropServices.Marshal]::SecureStringToBSTR($securePassword))
}

# Verify resource group exists
$rgExists = az group exists --name $ResourceGroup 2>$null
if ($rgExists -ne "true") {
    Write-ColorOutput "? Resource group '$ResourceGroup' does not exist" -Type Error
    Write-ColorOutput "  Run: .\3-ARO-Create-Network.ps1" -Type Info
    exit 1
}
Write-ColorOutput "? Resource group exists" -Type Success

# Verify VNet and subnets exist
try {
    $vnet = az network vnet show --resource-group $ResourceGroup --name $VNetName --output json 2>$null | ConvertFrom-Json
    if (-not $vnet) {
        Write-ColorOutput "? VNet '$VNetName' not found in resource group '$ResourceGroup'" -Type Error
        exit 1
    }
    Write-ColorOutput "? VNet exists" -Type Success
    
    $masterSubnetObj = az network vnet subnet show --resource-group $ResourceGroup --vnet-name $VNetName --name $MasterSubnet --output json 2>$null | ConvertFrom-Json
    if (-not $masterSubnetObj) {
        Write-ColorOutput "? Master subnet '$MasterSubnet' not found" -Type Error
        exit 1
    }
    Write-ColorOutput "? Master subnet exists" -Type Success
    
    $workerSubnetObj = az network vnet subnet show --resource-group $ResourceGroup --vnet-name $VNetName --name $WorkerSubnet --output json 2>$null | ConvertFrom-Json
    if (-not $workerSubnetObj) {
        Write-ColorOutput "? Worker subnet '$WorkerSubnet' not found" -Type Error
        exit 1
    }
    Write-ColorOutput "? Worker subnet exists" -Type Success
} catch {
    Write-ColorOutput "? Failed to verify network resources: $_" -Type Error
    exit 1
}

Write-Host ""

# Display deployment configuration
Write-Host "=========================================" -ForegroundColor Cyan
Write-Host "Deployment Configuration" -ForegroundColor Cyan
Write-Host "=========================================" -ForegroundColor Cyan
Write-Host ""
Write-Host "Cluster Configuration:" -ForegroundColor White
Write-Host "  Cluster Name: $ClusterName" -ForegroundColor Gray
Write-Host "  Resource Group: $ResourceGroup" -ForegroundColor Gray
Write-Host "  Location: $Location" -ForegroundColor Gray
Write-Host ""
Write-Host "Network Configuration:" -ForegroundColor White
Write-Host "  VNet: $VNetName" -ForegroundColor Gray
Write-Host "  Master Subnet: $MasterSubnet" -ForegroundColor Gray
Write-Host "  Worker Subnet: $WorkerSubnet" -ForegroundColor Gray
Write-Host ""
Write-Host "VM Configuration:" -ForegroundColor White
Write-Host "  Master VM Size: $MasterVMSize" -ForegroundColor Gray
Write-Host "  Worker VM Size: $WorkerVMSize" -ForegroundColor Gray
Write-Host "  Worker Count: $WorkerCount" -ForegroundColor Gray
Write-Host ""
Write-Host "Estimated Cost: ~`$3,800-5,000/month" -ForegroundColor Yellow
Write-Host "Deployment Time: 30-45 minutes" -ForegroundColor Yellow
Write-Host ""

# Confirm deployment
$confirm = Read-Host "Do you want to proceed with ARO cluster deployment? (yes/no)"
if ($confirm -ne 'yes') {
    Write-ColorOutput "Deployment cancelled by user" -Type Warning
    exit 0
}

Write-Host ""
Write-Host "=========================================" -ForegroundColor Cyan
Write-Host "Starting ARO Cluster Deployment" -ForegroundColor Cyan
Write-Host "=========================================" -ForegroundColor Cyan
Write-Host ""

Write-ColorOutput "? Deploying ARO cluster '$ClusterName'..." -Type Info
Write-Host "This will take approximately 30-45 minutes..." -ForegroundColor Gray
Write-Host "You can monitor progress in Azure Portal or wait here..." -ForegroundColor Gray
Write-Host ""

$deploymentStartTime = Get-Date

# Build deployment command
$deployCmd = @"
az aro create ``
  --resource-group $ResourceGroup ``
  --name $ClusterName ``
  --location $Location ``
  --vnet $VNetName ``
  --master-subnet $MasterSubnet ``
  --worker-subnet $WorkerSubnet ``
  --client-id $ClientId ``
  --client-secret '$ClientSecret' ``
  --pull-secret '@$PullSecretPath' ``
  --worker-count $WorkerCount ``
  --master-vm-size $MasterVMSize ``
  --worker-vm-size $WorkerVMSize
"@

Write-ColorOutput "Executing deployment command..." -Type Info
Write-Host "Command: az aro create --resource-group $ResourceGroup --name $ClusterName ..." -ForegroundColor Gray
Write-Host ""

try {
    # Execute deployment
    az aro create `
        --resource-group $ResourceGroup `
        --name $ClusterName `
        --location $Location `
        --vnet $VNetName `
        --master-subnet $MasterSubnet `
        --worker-subnet $WorkerSubnet `
        --client-id $ClientId `
        --client-secret $ClientSecret `
        --pull-secret "@$PullSecretPath" `
        --worker-count $WorkerCount `
        --master-vm-size $MasterVMSize `
        --worker-vm-size $WorkerVMSize
    
    if ($LASTEXITCODE -ne 0) {
        Write-ColorOutput "? Deployment failed!" -Type Error
        exit 1
    }
    
    $deploymentEndTime = Get-Date
    $deploymentDuration = $deploymentEndTime - $deploymentStartTime
    
    Write-Host ""
    Write-ColorOutput "? ARO cluster deployed successfully!" -Type Success
    Write-Host "Deployment time: $($deploymentDuration.ToString('mm\:ss'))" -ForegroundColor Gray
    Write-Host ""
    
} catch {
    Write-ColorOutput "? Deployment failed: $_" -Type Error
    exit 1
}

# Get cluster information
Write-Host "=========================================" -ForegroundColor Cyan
Write-Host "Cluster Information" -ForegroundColor Cyan
Write-Host "=========================================" -ForegroundColor Cyan
Write-Host ""

try {
    Write-ColorOutput "Retrieving cluster credentials..." -Type Info
    $credentials = az aro list-credentials --name $ClusterName --resource-group $ResourceGroup --output json | ConvertFrom-Json
    
    Write-ColorOutput "Retrieving cluster URLs..." -Type Info
    $cluster = az aro show --name $ClusterName --resource-group $ResourceGroup --output json | ConvertFrom-Json
    
    Write-Host ""
    Write-Host "OpenShift Console:" -ForegroundColor Cyan
    Write-Host "  URL: $($cluster.consoleProfile.url)" -ForegroundColor White
    Write-Host ""
    Write-Host "API Server:" -ForegroundColor Cyan
    Write-Host "  URL: $($cluster.apiserverProfile.url)" -ForegroundColor White
    Write-Host ""
    Write-Host "Admin Credentials:" -ForegroundColor Cyan
    Write-Host "  Username: kubeadmin" -ForegroundColor White
    Write-Host "  Password: $($credentials.kubeadminPassword)" -ForegroundColor White
    Write-Host ""
    
    # Save cluster info
    $clusterInfo = @{
        clusterName = $ClusterName
        resourceGroup = $ResourceGroup
        location = $Location
        consoleUrl = $cluster.consoleProfile.url
        apiServerUrl = $cluster.apiserverProfile.url
        kubeadminUsername = "kubeadmin"
        kubeadminPassword = $credentials.kubeadminPassword
        deploymentDate = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
        deploymentDuration = $deploymentDuration.ToString()
    }
    
    $clusterInfo | ConvertTo-Json -Depth 10 | Out-File -FilePath "aro-cluster-info.json" -Encoding UTF8
    Write-ColorOutput "? Cluster information saved to: aro-cluster-info.json" -Type Success
    
} catch {
    Write-ColorOutput "? Could not retrieve cluster information" -Type Warning
}

Write-Host ""
Write-Host "=========================================" -ForegroundColor Cyan
Write-Host "Next Steps" -ForegroundColor Cyan
Write-Host "=========================================" -ForegroundColor Cyan
Write-Host ""
Write-Host "1. Access the OpenShift Console:" -ForegroundColor White
Write-Host "   Open: $($cluster.consoleProfile.url)" -ForegroundColor Gray
Write-Host "   Login with: kubeadmin / $($credentials.kubeadminPassword)" -ForegroundColor Gray
Write-Host ""
Write-Host "2. Install OpenShift CLI (oc):" -ForegroundColor White
Write-Host "   Download from: https://mirror.openshift.com/pub/openshift-v4/clients/ocp/latest/" -ForegroundColor Gray
Write-Host ""
Write-Host "3. Login via CLI:" -ForegroundColor White
Write-Host "   oc login $($cluster.apiserverProfile.url) -u kubeadmin -p $($credentials.kubeadminPassword)" -ForegroundColor Gray
Write-Host ""
Write-Host "4. Verify cluster:" -ForegroundColor White
Write-Host "   oc get nodes" -ForegroundColor Gray
Write-Host "   oc get clusteroperators" -ForegroundColor Gray
Write-Host ""
Write-ColorOutput "? Deployment complete! Your ARO cluster is ready to use." -Type Success
Write-Host ""
