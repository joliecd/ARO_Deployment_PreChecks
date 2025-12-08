# ARO Deployment PowerShell Scripts - Enhanced Edition v2.0

Comprehensive PowerShell automation for Azure Red Hat OpenShift (ARO) cluster deployment with **interactive VM selection**, **multi-region support**, and **enhanced validation**. This script will check your Azure subscription readiness, allow you to customize VM sizes, and guide you through deploying a production-ready ARO cluster.

## **Version 2.0**

-  **Interactive VM Selection** - Choose VM families (D/E/F), generations (v5/v4/v3/v2), and core counts
-  **Multi-Region Support** - Deploy to any Azure region with real-time availability checking
-  **Smart Validation** - Zone availability verification and SKU restriction detection
-  **Enhanced Reporting** - Detailed summaries with deployment-ready commands
-  **Verbose Logging** - Troubleshooting mode with Azure CLI command visibility
-  **Export Reports** - Generate timestamped validation reports
-  **Streamlined UX** - Beautiful CLI interface with progress indicators and emojis
-  **CI/CD Ready** - Full parameter support for automation

---

## Prerequisites

- **PowerShell 5.1+** (Windows PowerShell or PowerShell Core)
- **Azure CLI 2.30.0+** ([Download](https://docs.microsoft.com/en-us/cli/azure/install-azure-cli))
- **Azure Subscription** with Owner or Contributor + User Access Administrator roles
- **Red Hat Account** ([Free signup](https://console.redhat.com))
- **40+ vCPU quota** for DSv3 family (or your selected VM family)
- **Internet connectivity** to Azure and Red Hat services

---

## Scripts Overview

| Script | Purpose | Time | New Features |
|--------|---------|------|--------------|
| **`ARO-Quick-Validation.ps1`** ? | **Enhanced validation with VM selection** | 2-3 min | Interactive menus, real-time checks, export |
| `1-ARO-PreFlight-Check.ps1` | Basic subscription readiness check | 2-5 min | Quick validation (legacy) |
| `2-ARO-Register-Providers.ps1` | Registers Azure resource providers | 5-10 min | Auto-registration with wait |
| `3-ARO-Create-Network.ps1` | Creates VNet and subnets | 3-5 min | Customizable CIDR ranges |
| `4-ARO-Create-ServicePrincipal.ps1` | Creates service principal | 2-3 min | Secure credential storage |
| `5-ARO-Deploy-Cluster.ps1` | Deploys ARO cluster | 30-45 min | Custom VM sizes support |

**Total Time**: ~45-75 minutes (including deployment)

---

## Quick Start - Enhanced Workflow

### **Option 1: Fully Interactive** (Recommended for first-time users)

```powershell
# Step 1: Enhanced Validation with VM Selection
.\ARO-Quick-Validation.ps1

# You'll be prompted to:
# 1. Select Azure region (or use East US default)
# 2. Customize VM sizes (or use defaults)
#    - Control Plane: Family ? Generation ? Cores ? SKU
#    - Worker Nodes: Family ? Generation ? Cores ? SKU
# 3. Run comprehensive validation
# 4. Get deployment-ready commands

# Step 2-4: Run deployment scripts (if validation passed)
.\2-ARO-Register-Providers.ps1
.\3-ARO-Create-Network.ps1
.\4-ARO-Create-ServicePrincipal.ps1

# Step 5: Download pull secret
# Go to: https://console.redhat.com/openshift/install/azure/aro-provisioned
# Save as: pull-secret.txt

# Step 6: Deploy with your validated configuration
.\5-ARO-Deploy-Cluster.ps1 `
    -ClusterName "my-aro-cluster" `
    -Location eastus `
    -MasterVMSize Standard_D16s_v3 `
    -WorkerVMSize Standard_D8s_v3
```

### **Option 2: Quick with Defaults** (Fast deployment)

```powershell
# Validate with defaults
.\ARO-Quick-Validation.ps1 -Location "eastus"

# Deploy standard configuration
.\2-ARO-Register-Providers.ps1
.\3-ARO-Create-Network.ps1
.\4-ARO-Create-ServicePrincipal.ps1
# Download pull-secret.txt
.\5-ARO-Deploy-Cluster.ps1
```

### **Option 3: Fully Automated** (CI/CD pipelines)

```powershell
# Non-interactive validation
.\ARO-Quick-Validation.ps1 `
    -Location "eastus" `
    -ControlPlaneVMSize "Standard_D16s_v3" `
    -WorkerVMSize "Standard_D8s_v3" `
    -ExportReport `
    -Verbose

# Automated deployment
.\2-ARO-Register-Providers.ps1
.\3-ARO-Create-Network.ps1
.\4-ARO-Create-ServicePrincipal.ps1
.\5-ARO-Deploy-Cluster.ps1 `
    -ClusterName $env:CLUSTER_NAME `
    -Location $env:AZURE_REGION `
    -MasterVMSize $env:CONTROL_PLANE_VM `
    -WorkerVMSize $env:WORKER_VM
```

---

## Enhanced Validation Script - Deep Dive

### **ARO-Quick-Validation.ps1** - The Star of v2.0

#### **Interactive VM Selection Process**

When you choose to customize VMs, you'll go through 4 simple steps for each node type:

```
??????????????????????????????????????????????????????????
?          VM Selection for Control Plane                ?
??????????????????????????????????????????????????????????

Step 1 of 4: Select VM Family

  1. D-Series 
     General purpose (Balanced CPU/Memory)
  2. E-Series
     Memory optimized (High memory/CPU ratio)
  3. F-Series
     Compute optimized (High CPU/Memory ratio)

Select (1-3, Enter=D-Series): _
```

```
Step 2 of 4: Select Generation

  1. v5 - Latest generation
  2. v4 - Previous generation
  3. v3 - Stable generation (Recommended)
  4. v2 - Older generation

Select (1-4, Enter=v3): _
```

```
Step 3 of 4: Select Core Count

  1. 8 vCPUs - 32 GB RAM
  2. 16 vCPUs - 64 GB RAM
  3. 32 vCPUs - 128 GB RAM

Select (1-3, Enter=default): _
```

```
Step 4 of 4: Select Specific SKU

  1. Standard_D16s_v3
  2. Standard_D16as_v3
  3. Standard_D16ds_v3

Select (1-3, Enter=first): _
```

#### **Comprehensive Validation Checks**

The script validates:

1. **Subscription Status** - Active and enabled
2. **Resource Providers** - ARO, Compute, Storage, Network (registration status)
3. **Quota Availability** - DSv3 family vCPUs (40+ required)
4. **Selected VM Availability** - Custom VMs available in region
5. **Zone Support** - VMs available in zones 1, 2, and 3 (ARO requirement)
6. **SKU Restrictions** - No deployment restrictions on SKUs
7. **Network Resources** - Existing VNets (informational)
8. **Pull Secret** - Valid Red Hat authentication file

#### **Usage Examples**

**Interactive Mode:**
```powershell
.\ARO-Quick-Validation.ps1
# Prompts for region and VM customization
```

**Quick Validation:**
```powershell
.\ARO-Quick-Validation.ps1 -Location "westus2"
# Uses default VMs: D8s_v3 (control), D4s_v3 (worker)
```

**Custom VMs:**
```powershell
.\ARO-Quick-Validation.ps1 `
    -Location "eastus" `
    -ControlPlaneVMSize "Standard_E16s_v3" `
    -WorkerVMSize "Standard_E8s_v3"
# For memory-intensive workloads
```

**With Export & Verbose:**
```powershell
.\ARO-Quick-Validation.ps1 `
    -Location "eastus" `
    -ExportReport `
    -Verbose
# Creates timestamped report file
# Shows Azure CLI commands being executed
```

#### **Sample Output**

```
??????????????????????????????????????????????????????????
?           ARO Deployment Configuration                 ?
??????????????????????????????????????????????????????????

  Region:         East US
  Control Plane:  Standard_D16s_v3
  Worker Nodes:   Standard_D8s_v3

Validation Results:
  Total Checks: 10
  ? Passed: 10
  ? Failed: 0
  ??  Warnings: 0

ALL CRITICAL CHECKS PASSED!

Your subscription is ready to deploy ARO!

??????????????????????????????????????????????????????????
?             Next Steps: ARO Deployment                 ?
??????????????????????????????????????????????????????????

4. Deploy ARO cluster with your selected VMs:
   .\5-ARO-Deploy-Cluster.ps1 \
     -ClusterName "my-aro-cluster" \
     -Location eastus \
     -MasterVMSize Standard_D16s_v3 \
     -WorkerVMSize Standard_D8s_v3

Save this configuration for deployment!
```

---

## Detailed Script Documentation

### **1. ARO-Quick-Validation.ps1** ? NEW!

Enhanced validation with interactive VM selection.

**Parameters:**
- `-Location` - Azure region (empty = interactive menu)
- `-ControlPlaneVMSize` - Control plane VM SKU (empty = interactive)
- `-WorkerVMSize` - Worker node VM SKU (empty = interactive)
- `-PullSecretPath` - Path to pull secret (default: pull-secret.txt)
- `-CheckZones` - Verify zone availability (default: true)
- `-ExportReport` - Generate validation report file
- `-Verbose` - Enable detailed logging

**Examples:**
```powershell
# Interactive
.\ARO-Quick-Validation.ps1

# Automated
.\ARO-Quick-Validation.ps1 -Location "eastus" -ControlPlaneVMSize "Standard_D8s_v3" -WorkerVMSize "Standard_D4s_v3"
```

---

### **2. ARO-Register-Providers.ps1**

Registers required Azure resource providers.

**What it registers:**
- Microsoft.RedHatOpenShift
- Microsoft.Compute
- Microsoft.Storage
- Microsoft.Network

```powershell
.\2-ARO-Register-Providers.ps1
# Waits for registration to complete (~5-10 minutes)
```

---

### **3. ARO-Create-Network.ps1**

Creates Virtual Network with ARO-compatible subnets.

**Default Configuration:**
- Resource Group: `aro-eastus-rg`
- VNet: `aro-vnet` (10.0.0.0/16)
- Master Subnet: `master-subnet` (10.0.0.0/24)
- Worker Subnet: `worker-subnet` (10.0.1.0/24)

**Custom Example:**
```powershell
.\3-ARO-Create-Network.ps1 `
    -ResourceGroup "production-aro" `
    -Location "westus2" `
    -VNetName "prod-aro-vnet" `
    -VNetCIDR "172.16.0.0/16" `
    -MasterCIDR "172.16.0.0/24" `
    -WorkerCIDR "172.16.1.0/24"
```

---

### **4. ARO-Create-ServicePrincipal.ps1**

Creates service principal with required permissions.

**Grants:**
- Contributor role (subscription scope)
- User Access Administrator role (subscription scope)

**Saves to:** `aro-sp-credentials.json`

```powershell
.\4-ARO-Create-ServicePrincipal.ps1

# IMPORTANT: Save the displayed credentials!
# App ID (Client ID): xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx
# Password (Secret): xxxxxxxxxxxxxxxxxxxxxxxxxxxxxx
# Tenant ID: xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx
```

---

### **5. ARO-Deploy-Cluster.ps1**

Deploys the ARO cluster (30-45 minutes).

**Features:**
- Auto-loads configuration from previous scripts
- Supports custom VM sizes
- Validates prerequisites before deployment
- Retrieves and saves cluster credentials

**Basic Deployment:**
```powershell
.\5-ARO-Deploy-Cluster.ps1
```

**Custom Deployment:**
```powershell
.\5-ARO-Deploy-Cluster.ps1 `
    -ClusterName "prod-aro-cluster" `
    -ResourceGroup "production-aro" `
    -Location "westus2" `
    -VNetName "prod-aro-vnet" `
    -MasterSubnet "master-subnet" `
    -WorkerSubnet "worker-subnet" `
    -MasterVMSize "Standard_D16s_v3" `
    -WorkerVMSize "Standard_D8s_v3" `
    -WorkerCount 5
```

---

## VM Selection Recommendations

### **Development/Testing**
```powershell
-ControlPlaneVMSize "Standard_D8s_v3"   # 8 vCPUs, 32 GB
-WorkerVMSize "Standard_D4s_v3"         # 4 vCPUs, 16 GB
# Cost: ~$3,800/month
```

### **Production (Balanced)**
```powershell
-ControlPlaneVMSize "Standard_D16s_v3"  # 16 vCPUs, 64 GB
-WorkerVMSize "Standard_D8s_v3"         # 8 vCPUs, 32 GB
# Cost: ~$6,500/month
```

### **High-Performance**
```powershell
-ControlPlaneVMSize "Standard_D32s_v3"  # 32 vCPUs, 128 GB
-WorkerVMSize "Standard_D16s_v3"        # 16 vCPUs, 64 GB
# Cost: ~$12,000/month
```

### **Memory-Intensive Workloads**
```powershell
-ControlPlaneVMSize "Standard_E16s_v3"  # 16 vCPUs, 128 GB
-WorkerVMSize "Standard_E8s_v3"         # 8 vCPUs, 64 GB
# Cost: ~$8,000/month
```

---

## Configuration Files

| File | Purpose | Contains | Security |
|------|---------|----------|----------|
| `aro-network-config.json` | Network configuration | VNet, subnet details | Low risk |
| `aro-sp-credentials.json` | Service principal | App ID, secret, tenant | **HIGH RISK** |
| `aro-cluster-info.json` | Cluster access | URLs, credentials | **HIGH RISK** |
| `pull-secret.txt` | Red Hat auth | Registry credentials | **HIGH RISK** |

** Security Warning:**
```powershell
# Add to .gitignore
echo "aro-sp-credentials.json" >> .gitignore
echo "pull-secret.txt" >> .gitignore
echo "aro-cluster-info.json" >> .gitignore

# Never commit sensitive files to source control!
```

---

## Troubleshooting

### **Issue: Insufficient Quota**
```
Error: Operation could not be completed as it results in exceeding approved quota
```

**Solution:**
1. Azure Portal ? Quotas ? Compute
2. Search: "Standard DSv3 Family vCPUs"
3. Select region ? Request increase
4. New limit: 80 vCPUs
5. Wait 2-24 hours for approval

**Or use Azure CLI:**
```powershell
az vm list-usage --location eastus --query "[?contains(name.value,'DSv3')]" -o table
```

---

### **Issue: Resource Provider Not Registered**
```
Error: The subscription is not registered to use namespace 'Microsoft.RedHatOpenShift'
```

**Solution:**
```powershell
.\2-ARO-Register-Providers.ps1

# Verify:
az provider show -n Microsoft.RedHatOpenShift --query "registrationState" -o tsv
# Should show: Registered
```

---

### **Issue: VM Not Available in Selected Zones**
```
Warning: Missing zones: 1, 2
ARO requires zones 1, 2, and 3
```

**Solution:**
- Choose different VM family/generation
- Select different Azure region
- Use enhanced validation to test alternatives:
  ```powershell
  .\ARO-Quick-Validation.ps1 -Location "westus2" -Verbose
  ```

---

### **Issue: Pull Secret Not Found**
```
Error: Pull secret file not found: pull-secret.txt
```

**Solution:**
1. Go to: https://console.redhat.com/openshift/install/azure/aro-provisioned
2. Sign in with Red Hat account
3. Navigate: Downloads ? Tokens ? Pull Secret
4. Download and save as `pull-secret.txt`
5. Place in scripts directory

---

## Cost Estimation

### **Monthly Costs by Configuration**

| Configuration | Control Plane | Worker | ARO Fee | Total/Month |
|---------------|---------------|--------|---------|-------------|
| **Dev/Test** | D8s_v3 (×3) | D4s_v3 (×3) | $2,160 | **~$3,800** |
| **Production** | D16s_v3 (×3) | D8s_v3 (×3) | $2,160 | **~$6,500** |
| **High-Perf** | D32s_v3 (×3) | D16s_v3 (×3) | $2,160 | **~$12,000** |
| **Memory-Optimized** | E16s_v3 (×3) | E8s_v3 (×3) | $2,160 | **~$8,000** |

**Additional Costs:**
- Storage: ~$120/month (600 GB Premium SSD)
- Load Balancers: ~$60/month (2× Standard)
- Networking: ~$80/month (bandwidth)

** Cost Optimization:**
- Use Azure Reserved Instances (40-60% savings)
- Enable cluster autoscaling
- Delete dev/test clusters when not in use
- Use spot instances for non-production workers

---

## Security Best Practices

### **1. Credential Management**
```powershell
# Store in Azure Key Vault
az keyvault secret set --vault-name myKeyVault --name aro-sp-secret --value "$(cat aro-sp-credentials.json)"

# Retrieve when needed
az keyvault secret show --vault-name myKeyVault --name aro-sp-secret --query value -o tsv
```

### **2. Network Security**
- Use private ARO clusters for production
- Implement Azure Firewall for egress
- Enable Private Link
- Configure NSG rules (ARO manages most)

### **3. Access Control**
- Integrate with Azure AD
- Implement RBAC within OpenShift
- Use managed identities
- Enable audit logging

### **4. Regular Maintenance**
- Rotate service principal secrets every 90 days
- Update OpenShift regularly
- Monitor security advisories
- Review access logs

---

## Monitoring Deployment

### **Check Cluster Status**
```powershell
# Quick status
az aro show --name aro-cluster --resource-group aro-eastus-rg --query "provisioningState" -o tsv

# Detailed status
az aro show --name aro-cluster --resource-group aro-eastus-rg --query "{Status:provisioningState, Console:consoleProfile.url, API:apiserverProfile.url}" -o table
```

### **Watch Deployment Progress**
```powershell
# Auto-refresh every 30 seconds
while ($true) {
    $status = az aro show --name aro-cluster --resource-group aro-eastus-rg --query "provisioningState" -o tsv
    Write-Host "$(Get-Date -Format 'HH:mm:ss') - Status: $status"
    if ($status -in @("Succeeded", "Failed")) { break }
    Start-Sleep -Seconds 30
}
```

---

## Additional Resources

### **Documentation**
- [ARO Official Docs](https://docs.microsoft.com/en-us/azure/openshift/)
- [OpenShift Documentation](https://docs.openshift.com/)
- [Azure CLI Reference](https://docs.microsoft.com/en-us/cli/azure/)
- [Red Hat Console](https://console.redhat.com/)

### **Pricing & Planning**
- [ARO Pricing Calculator](https://azure.microsoft.com/en-us/pricing/details/openshift/)
- [Azure Pricing Calculator](https://azure.microsoft.com/en-us/pricing/calculator/)
- [VM Pricing](https://azure.microsoft.com/en-us/pricing/details/virtual-machines/)

### **Community & Support**
- [Azure Support Portal](https://portal.azure.com/#blade/Microsoft_Azure_Support/HelpAndSupportBlade)
- [Red Hat Support](https://access.redhat.com/support)
- [OpenShift Commons](https://commons.openshift.org/)
- [Stack Overflow - ARO Tag](https://stackoverflow.com/questions/tagged/azure-red-hat-openshift)

---

## Quick Reference Commands

### **Validation & Deployment**
```powershell
# Enhanced validation (interactive)
.\ARO-Quick-Validation.ps1

# Full automated deployment
.\2-ARO-Register-Providers.ps1
.\3-ARO-Create-Network.ps1
.\4-ARO-Create-ServicePrincipal.ps1
.\5-ARO-Deploy-Cluster.ps1 -ClusterName "my-cluster" -MasterVMSize "Standard_D16s_v3" -WorkerVMSize "Standard_D8s_v3"
```

### **Cluster Management**
```powershell
# Get cluster info
az aro show --name aro-cluster --resource-group aro-eastus-rg --output table

# Get credentials
az aro list-credentials --name aro-cluster --resource-group aro-eastus-rg

# Get console URL
az aro show --name aro-cluster --resource-group aro-eastus-rg --query "consoleProfile.url" -o tsv
```

### **Cleanup**
```powershell
# Delete cluster only
az aro delete --name aro-cluster --resource-group aro-eastus-rg --yes --no-wait

# Delete everything
az group delete --name aro-eastus-rg --yes --no-wait
```

---

## Version History

### **v2.0** (December 2025)
- Added interactive VM selection
- Multi-region support with availability checking
- Enhanced validation with zone verification
- Export report functionality
- Verbose logging mode
- Professional CLI interface
- Comprehensive documentation

### **v1.0** (November 202)
- Initial release
- Basic validation scripts
- Automated deployment workflow
- Configuration file management

---

## Contributing

Contributions welcome! Please:
1. Fork the repository
2. Create a feature branch
3. Test thoroughly
4. Submit a pull request

---

## License

These scripts are provided as-is for educational and deployment purposes. Use at your own risk.

---

## Star This Repository

If these scripts helped you deploy ARO successfully, please star the repository!

---

**Version**: 2.0  
**Last Updated**: December 2025  
**Tested With**: Azure CLI 2.55.0+, PowerShell 5.1+, ARO 4.14+  
**Maintainer**: Microsoft  

---

**Happy Deploying! **
