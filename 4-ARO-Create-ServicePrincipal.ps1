<#
.SYNOPSIS
    Create Service Principal for ARO Deployment

.DESCRIPTION
    Creates a service principal with required permissions for ARO cluster deployment.

.PARAMETER ServicePrincipalName
    Name for the service principal (default: aro-sp-eastus-{timestamp})

.PARAMETER CredentialsFile
    Output file for credentials (default: aro-sp-credentials.json)

.NOTES
    File Name      : 4-ARO-Create-ServicePrincipal.ps1
    Author         : Microsoft
    Prerequisite   : Azure CLI installed and logged in
    Version        : 1.0
#>

#Requires -Version 5.1

param(
    [Parameter(Mandatory=$false)]
    [string]$ServicePrincipalName = "aro-sp-eastus-$([DateTimeOffset]::UtcNow.ToUnixTimeSeconds())",
    
    [Parameter(Mandatory=$false)]
    [string]$CredentialsFile = "aro-sp-credentials.json"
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
Write-Host "Creating Service Principal for ARO" -ForegroundColor Cyan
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
    Write-ColorOutput "? Subscription ID: $($subscription.id)" -Type Info
    Write-Host ""
} catch {
    Write-ColorOutput "? Not logged into Azure CLI. Run 'az login' first." -Type Error
    exit 1
}

# Check if service principal already exists
Write-ColorOutput "Step 1: Checking for existing service principal..." -Type Info
$existingSP = az ad sp list --display-name $ServicePrincipalName --output json 2>$null | ConvertFrom-Json
if ($existingSP -and $existingSP.Count -gt 0) {
    Write-ColorOutput "? Service principal '$ServicePrincipalName' already exists" -Type Warning
    Write-Host "  App ID: $($existingSP[0].appId)" -ForegroundColor Gray
    
    $response = Read-Host "Do you want to create a new one anyway? (Y/N)"
    if ($response -ne 'Y' -and $response -ne 'y') {
        Write-ColorOutput "Using existing service principal. Note: You'll need the password from original creation." -Type Warning
        $appId = $existingSP[0].appId
        $password = Read-Host "Enter the service principal password (client secret)" -AsSecureString
        $passwordText = [System.Runtime.InteropServices.Marshal]::PtrToStringAuto([System.Runtime.InteropServices.Marshal]::SecureStringToBSTR($password))
        
        # Save credentials
        $credentials = @{
            appId = $appId
            password = $passwordText
            tenant = $subscription.tenantId
            subscriptionId = $subscription.id
            displayName = $ServicePrincipalName
            createdDate = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
            note = "Using existing service principal"
        }
        
        $credentials | ConvertTo-Json -Depth 10 | Out-File -FilePath $CredentialsFile -Encoding UTF8
        Write-ColorOutput "? Credentials saved to: $CredentialsFile" -Type Success
        
        Write-Host ""
        Write-Host "? IMPORTANT: Verify the service principal has required roles:" -ForegroundColor Yellow
        Write-Host "  - Contributor" -ForegroundColor White
        Write-Host "  - User Access Administrator" -ForegroundColor White
        Write-Host ""
        exit 0
    }
    
    # Generate unique name
    $ServicePrincipalName = "aro-sp-eastus-$([DateTimeOffset]::UtcNow.ToUnixTimeSeconds())"
    Write-ColorOutput "Using new name: $ServicePrincipalName" -Type Info
}
Write-Host ""

# Create service principal
Write-ColorOutput "Step 2: Creating service principal..." -Type Info
Write-Host "Service Principal Name: $ServicePrincipalName" -ForegroundColor White
Write-Host "This will grant Contributor role at subscription scope..." -ForegroundColor White
Write-Host ""

try {
    $spOutput = az ad sp create-for-rbac `
        --name $ServicePrincipalName `
        --role Contributor `
        --scopes "/subscriptions/$($subscription.id)" `
        --output json 2>&1
    
    if ($LASTEXITCODE -ne 0) {
        Write-ColorOutput "? Failed to create service principal" -Type Error
        Write-Host $spOutput -ForegroundColor Red
        exit 1
    }
    
    $sp = $spOutput | ConvertFrom-Json
    
    Write-ColorOutput "? Service principal created successfully" -Type Success
    Write-Host "  App ID: $($sp.appId)" -ForegroundColor Gray
    Write-Host "  Tenant ID: $($sp.tenant)" -ForegroundColor Gray
    Write-Host ""
} catch {
    Write-ColorOutput "? Failed to create service principal: $_" -Type Error
    exit 1
}

# Wait for service principal to propagate
Write-ColorOutput "? Waiting for service principal to propagate (15 seconds)..." -Type Info
Start-Sleep -Seconds 15

# Grant User Access Administrator role
Write-ColorOutput "Step 3: Granting User Access Administrator role..." -Type Info
Write-Host "This role is required for ARO to manage cluster access..." -ForegroundColor White

try {
    az role assignment create `
        --role "User Access Administrator" `
        --assignee $sp.appId `
        --scope "/subscriptions/$($subscription.id)" `
        --output none 2>&1 | Out-Null
    
    Write-ColorOutput "? User Access Administrator role granted" -Type Success
} catch {
    Write-ColorOutput "? Warning: Failed to grant User Access Administrator role" -Type Warning
    Write-ColorOutput "  You may need to grant this role manually in Azure Portal" -Type Warning
}
Write-Host ""

# Verify roles
Write-ColorOutput "Step 4: Verifying role assignments..." -Type Info
Start-Sleep -Seconds 5

try {
    $roleAssignments = az role assignment list --assignee $sp.appId --output json 2>$null | ConvertFrom-Json
    
    if ($roleAssignments) {
        Write-ColorOutput "? Role assignments verified:" -Type Success
        foreach ($role in $roleAssignments) {
            Write-Host "  - $($role.roleDefinitionName) on $($role.scope)" -ForegroundColor Gray
        }
    } else {
        Write-ColorOutput "? Could not verify role assignments" -Type Warning
    }
} catch {
    Write-ColorOutput "? Could not verify role assignments" -Type Warning
}
Write-Host ""

# Save credentials to file
Write-Host "=========================================" -ForegroundColor Cyan
Write-Host "Saving Credentials" -ForegroundColor Cyan
Write-Host "=========================================" -ForegroundColor Cyan
Write-Host ""

$credentials = @{
    appId = $sp.appId
    password = $sp.password
    tenant = $sp.tenant
    subscriptionId = $subscription.id
    displayName = $ServicePrincipalName
    createdDate = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
}

try {
    $credentials | ConvertTo-Json -Depth 10 | Out-File -FilePath $CredentialsFile -Encoding UTF8
    Write-ColorOutput "? Credentials saved to: $CredentialsFile" -Type Success
} catch {
    Write-ColorOutput "? Failed to save credentials to file" -Type Warning
}

Write-Host ""
Write-Host "=========================================" -ForegroundColor Cyan
Write-Host "IMPORTANT INFORMATION" -ForegroundColor Yellow
Write-Host "=========================================" -ForegroundColor Cyan
Write-Host ""
Write-ColorOutput "? SAVE THESE CREDENTIALS - YOU CANNOT RETRIEVE THE PASSWORD LATER!" -Type Warning
Write-Host ""
Write-Host "App ID (Client ID):" -ForegroundColor Cyan
Write-Host "  $($sp.appId)" -ForegroundColor White
Write-Host ""
Write-Host "Password (Client Secret):" -ForegroundColor Cyan
Write-Host "  $($sp.password)" -ForegroundColor White
Write-Host ""
Write-Host "Tenant ID:" -ForegroundColor Cyan
Write-Host "  $($sp.tenant)" -ForegroundColor White
Write-Host ""
Write-Host "Subscription ID:" -ForegroundColor Cyan
Write-Host "  $($subscription.id)" -ForegroundColor White
Write-Host ""
Write-ColorOutput "?? Credentials also saved to: $CredentialsFile" -Type Info
Write-Host ""
Write-ColorOutput "?? SECURITY REMINDER:" -Type Warning
Write-Host "  - Store credentials securely (e.g., Azure Key Vault, password manager)" -ForegroundColor Yellow
Write-Host "  - Do NOT commit $CredentialsFile to source control" -ForegroundColor Yellow
Write-Host "  - Add $CredentialsFile to .gitignore" -ForegroundColor Yellow
Write-Host ""

Write-ColorOutput "? Service principal created successfully!" -Type Success
Write-Host ""
Write-Host "Next steps:" -ForegroundColor Cyan
Write-Host "  1. Ensure you have pull-secret.txt downloaded" -ForegroundColor White
Write-Host "  2. Run: .\5-ARO-Deploy-Cluster.ps1" -ForegroundColor White
Write-Host ""
