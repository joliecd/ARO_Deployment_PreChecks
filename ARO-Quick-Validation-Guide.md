# ARO Quick Validation Script - Enhanced Features Guide

## ?? New in Version 2.0

The ARO-Quick-Validation.ps1 script now includes **interactive VM selection** capabilities!

---

## ?? Quick Start

### **Option 1: Fully Interactive (Recommended for first-time users)**
```powershell
.\ARO-Quick-Validation.ps1
```

**What happens:**
1. Select Azure region from menu (or use default: East US)
2. Choose whether to customize VM sizes (y/N)
3. If yes, select for Control Plane:
   - VM Family (D, E, F series)
   - Generation (v5, v4, v3, v2)
   - Core count (8, 16, 32 vCPUs)
   - Specific SKU if multiple available
4. Repeat for Worker nodes
5. Comprehensive validation runs
6. Get deployment-ready configuration

---

## ?? Usage Examples

### **Quick Validation with Defaults**
```powershell
# Uses East US, Standard_D8s_v3 (control), Standard_D4s_v3 (worker)
.\ARO-Quick-Validation.ps1 -Location "eastus"
```

### **Customize VMs Interactively**
```powershell
# Prompts for region, then VM customization
.\ARO-Quick-Validation.ps1
# Choose: y (to customize VMs)
```

### **Specify Everything via Parameters**
```powershell
# Fully automated - no prompts
.\ARO-Quick-Validation.ps1 `
    -Location "westus2" `
    -ControlPlaneVMSize "Standard_D16s_v3" `
    -WorkerVMSize "Standard_D8s_v3" `
    -CheckZones $true
```

### **With Report Export and Verbose Logging**
```powershell
# Detailed validation with file export
.\ARO-Quick-Validation.ps1 `
    -Location "eastus" `
    -ExportReport `
    -Verbose
```

---

## ?? VM Selection Process

When you choose to customize VMs, you'll go through 4 steps:

### **Step 1: Select VM Family**
```
??????????????????????????????????????????????????????????
?          VM Selection for Control Plane                ?
??????????????????????????????????????????????????????????

Step 1 of 4: Select VM Family

  1. D-Series ?
     General purpose (Balanced CPU/Memory)
  2. E-Series
     Memory optimized (High memory/CPU ratio)
  3. F-Series
     Compute optimized (High CPU/Memory ratio)

Select (1-3, Enter=D-Series): _
```

### **Step 2: Select Generation**
```
Step 2 of 4: Select Generation

  1. v5 - Latest generation
  2. v4 - Previous generation
  3. v3 - Stable generation (Recommended)
  4. v2 - Older generation

Select (1-4, Enter=v3): _
```

### **Step 3: Select Core Count**
```
Step 3 of 4: Select Core Count

  1. ? 8 vCPUs - 32 GB RAM
  2. ? 16 vCPUs - 64 GB RAM
  3. ? 32 vCPUs - 128 GB RAM

Select (1-3, Enter=default): _
```

### **Step 4: Select Specific SKU** (if multiple available)
```
Step 4 of 4: Select Specific SKU

  1. Standard_D8s_v3
  2. Standard_D8as_v3
  3. Standard_D8ds_v3

Select (1-3, Enter=first): _
```

---

## ?? Validation Checks Performed

The script validates:

1. ? **Subscription Status** - Active and enabled
2. ? **Resource Providers** - ARO, Compute, Storage, Network
3. ? **Quota** - Sufficient DSv3 vCPUs (40+ required)
4. ? **VM Availability** - Selected VMs available in region
5. ? **Zone Support** - VMs available in zones 1, 2, 3
6. ? **Network Resources** - Existing VNets (optional)
7. ? **Pull Secret** - Valid Red Hat authentication

---

## ?? Sample Output

### **Successful Validation**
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

? ALL CRITICAL CHECKS PASSED!

Your subscription is ready to deploy ARO!

??????????????????????????????????????????????????????????
?             Next Steps: ARO Deployment                 ?
??????????????????????????????????????????????????????????

1. Register providers (if needed):
   .\2-ARO-Register-Providers.ps1

2. Create network infrastructure:
   .\3-ARO-Create-Network.ps1 -Location eastus

3. Create service principal:
   .\4-ARO-Create-ServicePrincipal.ps1

4. Deploy ARO cluster with your selected VMs:
   .\5-ARO-Deploy-Cluster.ps1 \
     -ClusterName "my-aro-cluster" \
     -Location eastus \
     -MasterVMSize Standard_D16s_v3 \
     -WorkerVMSize Standard_D8s_v3

?? Save this configuration for deployment!
```

---

## ?? Parameters Reference

| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| `Location` | String | (prompt) | Azure region (eastus, westus2, etc.) |
| `PullSecretPath` | String | pull-secret.txt | Path to Red Hat pull secret |
| `CheckZones` | Boolean | $true | Verify zone availability |
| `ControlPlaneVMSize` | String | (prompt) | Control plane VM SKU |
| `WorkerVMSize` | String | (prompt) | Worker node VM SKU |
| `ExportReport` | Switch | Off | Export results to file |
| `Verbose` | Switch | Off | Enable detailed logging |

---

## ?? Pro Tips

### **1. Save Your Configuration**
After validation, copy the deployment command shown in the output. This preserves your VM selections.

### **2. Use Verbose Mode for Troubleshooting**
```powershell
.\ARO-Quick-Validation.ps1 -Verbose
```
Shows Azure CLI commands being executed and detailed status.

### **3. Export Reports for Documentation**
```powershell
.\ARO-Quick-Validation.ps1 -ExportReport
```
Creates a timestamped report file for your records.

### **4. Test Multiple Configurations**
Run validation multiple times with different VM sizes to compare options:
```powershell
# Option 1: Balanced
.\ARO-Quick-Validation.ps1 -ControlPlaneVMSize "Standard_D8s_v3" -WorkerVMSize "Standard_D4s_v3"

# Option 2: High-performance
.\ARO-Quick-Validation.ps1 -ControlPlaneVMSize "Standard_D16s_v3" -WorkerVMSize "Standard_D8s_v3"

# Option 3: Memory-optimized
.\ARO-Quick-Validation.ps1 -ControlPlaneVMSize "Standard_E8s_v3" -WorkerVMSize "Standard_E4s_v3"
```

### **5. Automation & CI/CD**
For automated pipelines, specify all parameters:
```powershell
.\ARO-Quick-Validation.ps1 `
    -Location $env:AZURE_REGION `
    -ControlPlaneVMSize $env:CONTROL_PLANE_SIZE `
    -WorkerVMSize $env:WORKER_SIZE `
    -PullSecretPath $env:PULL_SECRET_PATH `
    -ExportReport
```

---

## ?? VM Selection Recommendations

### **For Development/Testing**
- **Control Plane**: Standard_D8s_v3 (8 vCPUs, 32 GB)
- **Workers**: Standard_D4s_v3 (4 vCPUs, 16 GB)
- **Cost**: ~$3,800/month

### **For Production (Balanced)**
- **Control Plane**: Standard_D16s_v3 (16 vCPUs, 64 GB)
- **Workers**: Standard_D8s_v3 (8 vCPUs, 32 GB)
- **Cost**: ~$6,500/month

### **For High-Performance Production**
- **Control Plane**: Standard_D32s_v3 (32 vCPUs, 128 GB)
- **Workers**: Standard_D16s_v3 (16 vCPUs, 64 GB)
- **Cost**: ~$12,000/month

### **For Memory-Intensive Workloads**
- **Control Plane**: Standard_E16s_v3 (16 vCPUs, 128 GB)
- **Workers**: Standard_E8s_v3 (8 vCPUs, 64 GB)
- **Cost**: ~$8,000/month

---

## ?? Important Notes

1. **Minimum Requirements**
   - Control Plane: 8 vCPUs minimum
   - Workers: 4 vCPUs minimum

2. **Zone Availability**
   - ARO requires zones 1, 2, and 3
   - Not all VM sizes available in all zones
   - Script validates zone availability

3. **Quota Requirements**
   - Need sufficient DSv3 family vCPUs
   - Larger VMs require more quota
   - Request quota increases in advance

4. **Region Availability**
   - Not all VM sizes available in all regions
   - Script queries real-time availability
   - Falls back to defaults if selection unavailable

---

## ?? Troubleshooting

### **Issue: No matching SKUs found**
**Solution**: Choose different generation or core count, or use defaults

### **Issue: Insufficient quota error**
**Solution**: Request quota increase in Azure Portal (2-24 hour wait)

### **Issue: VM not available in selected zones**
**Solution**: Select different VM family/generation or choose different region

### **Issue: Script prompts don't appear**
**Solution**: Ensure running in interactive PowerShell session (not ISE or automation)

---

## ?? Support

For issues or questions:
1. Check verbose output: `-Verbose`
2. Review validation report: `-ExportReport`
3. Consult Azure documentation
4. Open support ticket in Azure Portal

---

## ?? Version History

### **v2.0** (January 2025)
- ? Added interactive VM selection
- ? Support for custom VM families, generations, cores
- ? Real-time VM availability checking
- ? Enhanced summary with deployment commands
- ? Verbose logging support
- ? Export report functionality

### **v1.0** (November 2024)
- Initial release with basic validation

---

**Happy Deploying! ??**
