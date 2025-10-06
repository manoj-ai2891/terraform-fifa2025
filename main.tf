I'll create enterprise-grade Terraform code for your FIFA 2025 draft app infrastructure on Azure. Here's the complete solution:

## Directory Structure
```
fifa2025/
├── main.tf
├── variables.tf
├── outputs.tf
├── terraform.tfvars.example
├── versions.tf
└── modules/
    └── networking/
        ├── main.tf
        ├── variables.tf
        └── outputs.tf
```

## Root Configuration Files

### versions.tf
```hcl
terraform {
  required_version = ">= 1.0"
  
  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 3.80"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.4"
    }
  }

  # Configure remote state backend
  backend "azurerm" {
    # These values should be provided via backend config file or CLI
    # resource_group_name  = "rg-terraform-state"
    # storage_account_name = "sttfstateXXXXX"
    # container_name       = "tfstate"
    # key                  = "fifa2025/terraform.tfstate"
  }
}
```

### variables.tf
```hcl
# Project Configuration
variable "project_name" {
  description = "Name of the project"
  type        = string
  default     = "fifa2025"
  
  validation {
    condition     = can(regex("^[a-z0-9]{3,20}$", var.project_name))
    error_message = "Project name must be 3-20 characters, lowercase alphanumeric only."
  }
}

variable "environment" {
  description = "Environment name (dev, staging, prod)"
  type        = string
  default     = "dev"
  
  validation {
    condition     = contains(["dev", "staging", "prod"], var.environment)
    error_message = "Environment must be one of: dev, staging, prod."
  }
}

variable "location" {
  description = "Azure region for resource deployment"
  type        = string
  default     = "East US"
}

variable "location_short" {
  description = "Short form of Azure region for naming"
  type        = string
  default     = "eus"
}

# Networking Configuration
variable "vnet_address_space" {
  description = "Address space for the virtual network"
  type        = list(string)
  default     = ["10.0.0.0/16"]
}

variable "subnet_configs" {
  description = "Configuration for subnets"
  type = map(object({
    address_prefixes = list(string)
    service_endpoints = optional(list(string), [])
    delegations = optional(list(object({
      name = string
      service_delegation = object({
        name    = string
        actions = optional(list(string))
      })
    })), [])
  }))
  
  default = {
    vm = {
      address_prefixes = ["10.0.1.0/24"]
      service_endpoints = ["Microsoft.Storage", "Microsoft.KeyVault"]
    }
    function = {
      address_prefixes = ["10.0.2.0/24"]
      service_endpoints = ["Microsoft.Storage", "Microsoft.KeyVault", "Microsoft.Web"]
      delegations = [{
        name = "serverfarm-delegation"
        service_delegation = {
          name = "Microsoft.Web/serverFarms"
          actions = [
            "Microsoft.Network/virtualNetworks/subnets/action"
          ]
        }
      }]
    }
    private_endpoint = {
      address_prefixes = ["10.0.3.0/24"]
    }
  }
}

# Virtual Machine Configuration
variable "vm_size" {
  description = "Size of the virtual machine"
  type        = string
  default     = "Standard_B2s"
}

variable "vm_admin_username" {
  description = "Admin username for the virtual machine"
  type        = string
  default     = "azureuser"
  sensitive   = true
}

variable "vm_disable_password_authentication" {
  description = "Disable password authentication for VM"
  type        = bool
  default     = true
}

# Azure Functions Configuration
variable "function_app_service_plan_sku" {
  description = "SKU for the Function App Service Plan"
  type        = string
  default     = "Y1" # Consumption plan for cost efficiency
}

variable "function_app_runtime_stack" {
  description = "Runtime stack for Azure Functions"
  type        = string
  default     = "node"
}

variable "function_app_runtime_version" {
  description = "Runtime version for Azure Functions"
  type        = string
  default     = "18"
}

# Security Configuration
variable "allowed_ssh_source_ranges" {
  description = "List of CIDR blocks allowed to SSH to VMs"
  type        = list(string)
  default     = ["0.0.0.0/0"] # Should be restricted in production
}

variable "allowed_http_source_ranges" {
  description = "List of CIDR blocks allowed HTTP/HTTPS access"
  type        = list(string)
  default     = ["0.0.0.0/0"]
}

# Common Tags
variable "common_tags" {
  description = "Common tags to apply to all resources"
  type        = map(string)
  default = {
    Project     = "fifa2025"
    ManagedBy   = "terraform"
    CostCenter  = "development"
    Owner       = "platform-team"
  }
}
```

### main.tf
```hcl
# Configure the Azure Provider
provider "azurerm" {
  features {
    key_vault {
      purge_soft_delete_on_destroy    = true
      recover_soft_deleted_key_vaults = true
    }
    
    virtual_machine {
      delete_os_disk_on_deletion     = true
      graceful_shutdown              = false
      skip_shutdown_and_force_delete = false
    }
  }
}

# Generate random password for VM (if needed)
resource "random_password" "vm_password" {
  length  = 16
  special = true
}

# Generate random string for unique naming
resource "random_string" "suffix" {
  length  = 8
  special = false
  upper   = false
}

# Local values for consistent naming and tagging
locals {
  # Naming convention: {resource_type}-{project}-{environment}-{location_short}-{random_suffix}
  name_prefix = "${var.project_name}-${var.environment}-${var.location_short}"
  name_suffix = random_string.suffix.result
  
  common_tags = merge(var.common_tags, {
    Environment = var.environment
    Location    = var.location
    CreatedDate = timestamp()
  })
}

# Resource Group
resource "azurerm_resource_group" "main" {
  name     = "rg-${local.name_prefix}-${local.name_suffix}"
  location = var.location
  
  tags = local.common_tags
}

# Call networking module
module "networking" {
  source = "./modules/networking"
  
  resource_group_name          = azurerm_resource_group.main.name
  location                     = azurerm_resource_group.main.location
  project_name                 = var.project_name
  environment                  = var.environment
  name_prefix                  = local.name_prefix
  name_suffix                  = local.name_suffix
  vnet_address_space          = var.vnet_address_space
  subnet_configs              = var.subnet_configs
  allowed_ssh_source_ranges   = var.allowed_ssh_source_ranges
  allowed_http_source_ranges  = var.allowed_http_source_ranges
  
  tags = local.common_tags
}

# Storage Account for Function App and VM diagnostics
resource "azurerm_storage_account" "main" {
  name                     = "st${var.project_name}${var.environment}${random_string.suffix.result}"
  resource_group_name      = azurerm_resource_group.main.name
  location                 = azurerm_resource_group.main.location
  account_tier             = "Standard"
  account_replication_type = "LRS"
  
  # Security configurations
  min_tls_version                 = "TLS1_2"
  allow_nested_items_to_be_public = false
  
  blob_properties {
    delete_retention_policy {
      days = 7
    }
    container_delete_retention_policy {
      days = 7
    }
  }
  
  network_rules {
    default_action             = "Deny"
    virtual_network_subnet_ids = [
      module.networking.subnet_ids["vm"],
      module.networking.subnet_ids["function"]
    ]
    ip_rules = [] # Add your public IPs here for management access
  }
  
  tags = local.common_tags
}

# Key Vault for storing secrets
resource "azurerm_key_vault" "main" {
  name                = "kv-${local.name_prefix}-${local.name_suffix}"
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name
  tenant_id           = data.azurerm_client_config.current.tenant_id
  
  sku_name = "standard"
  
  # Security configurations
  purge_protection_enabled   = false # Set to true for production
  soft_delete_retention_days = 7
  
  network_acls {
    default_action = "Deny"
    bypass         = "AzureServices"
    virtual_network_subnet_ids = [
      module.networking.subnet_ids["vm"],
      module.networking.subnet_ids["function"]
    ]
  }
  
  tags = local.common_tags
}

# Current Azure configuration data
data "azurerm_client_config" "current" {}

# Key Vault access policy for current user/service principal
resource "azurerm_key_vault_access_policy" "current_user" {
  key_vault_id = azurerm_key_vault.main.id
  tenant_id    = data.azurerm_client_config.current.tenant_id
  object_id    = data.azurerm_client_config.current.object_id
  
  key_permissions = [
    "Get", "List", "Create", "Delete", "Update", "Recover", "Purge"
  ]
  
  secret_permissions = [
    "Get", "List", "Set", "Delete", "Recover", "Purge"
  ]
  
  certificate_permissions = [
    "Get", "List", "Create", "Delete", "Update", "Recover", "Purge"
  ]
}

# Store VM admin password in Key Vault
resource "azurerm_key_vault_secret" "vm_password" {
  depends_on   = [azurerm_key_vault_access_policy.current_user]
  name         = "vm-admin-password"
  value        = random_password.vm_password.result
  key_vault_id = azurerm_key_vault.main.id
  
  tags = local.common_tags
}

# SSH Key for VM authentication (recommended over password)
resource "azurerm_ssh_public_key" "vm_ssh" {
  name                = "ssh-${local.name_prefix}-${local.name_suffix}"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
  public_key          = file("~/.ssh/id_rsa.pub") # Update path as needed
  
  tags = local.common_tags
}

# Network Interface for VM
resource "azurerm_network_interface" "vm" {
  name                = "nic-${local.name_prefix}-vm-${local.name_suffix}"
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name
  
  ip_configuration {
    name                          = "internal"
    subnet_id                     = module.networking.subnet_ids["vm"]
    private_ip_address_allocation = "Dynamic"
    public_ip_address_id          = azurerm_public_ip.vm.id
  }
  
  tags = local.common_tags
}

# Public IP for VM
resource "azurerm_public_ip" "vm" {
  name                = "pip-${local.name_prefix}-vm-${local.name_suffix}"
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name
  allocation_method   = "Static"
  sku                = "Standard"
  
  tags = local.common_tags
}

# Virtual Machine
resource "azurerm_linux_virtual_machine" "main" {
  name                = "vm-${local.name_prefix}-${local.name_suffix}"
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name
  size                = var.vm_size
  admin_username      = var.vm_admin_username
  
  # Disable password authentication and use SSH keys
  disable_password_authentication = var.vm_disable_password_authentication
  
  network_interface_ids = [
    azurerm_network_interface.vm.id,
  ]
  
  admin_ssh_key {
    username   = var.vm_admin_username
    public_key = azurerm_ssh_public_key.vm_ssh.public_key
  }
  
  os_disk {
    caching              = "ReadWrite"
    storage_account_type = "Standard_SSD_LRS" # Cost-efficient option
  }
  
  source_image_reference {
    publisher = "Canonical"
    offer     = "0001-com-ubuntu-server-focal"
    sku       = "20_04-lts-gen2"
    version   = "latest"
  }
  
  # Boot diagnostics
  boot_diagnostics {
    storage_account_uri = azurerm_storage_account.main.primary_blob_endpoint
  }
  
  # Install Docker and basic tools
  custom_data = base64encode(templatefile("${path.module}/scripts/vm-init.sh", {
    project_name = var.project_name
    environment  = var.environment
  }))
  
  tags = local.common_tags
}

# App Service Plan for Azure Functions (Consumption Plan)
resource "azurerm_service_plan" "function" {
  name                = "asp-${local.name_prefix}-func-${local.name_suffix}"
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name
  os_type             = "Linux"
  sku_name           = var.function_app_service_plan_sku
  
  tags = local.common_tags
}

# Application Insights for Function App monitoring
resource "azurerm_application_insights" "function" {
  name                = "appi-${local.name_prefix}-func-${local.name_suffix}"
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name
  application_type    = "web"
  
  tags = local.common_tags
}

# Azure Function App
resource "azurerm_linux_function_app" "main" {
  name                = "func-${local.name_prefix}-${local.name_suffix}"
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name
  service_plan_id     = azurerm_service_plan.function.id
  
  storage_account_name       = azurerm_storage_account.main.name
  storage_account_access_key = azurerm_storage_account.main.primary_access_key
  
  # VNet integration