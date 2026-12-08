###############################################################################
# Azure / sandbox settings
###############################################################################
variable "subscription_id" {
  description = "Azure subscription ID. Leave null to use the ARM_SUBSCRIPTION_ID environment variable."
  type        = string
  default     = null
}

variable "resource_group_name" {
  description = "Resource group to deploy into. In Pluralsight/KodeKloud sandboxes this is the PRE-CREATED group (e.g. 1-xxxxxxxx-playground-sandbox)."
  type        = string
}

variable "create_resource_group" {
  description = "false = use an existing resource group (sandbox default). true = create it (normal Azure subscription)."
  type        = bool
  default     = false
}

variable "location" {
  description = "Only used when create_resource_group = true. Otherwise the location of the existing resource group is used automatically."
  type        = string
  default     = "eastus"
}

variable "name_prefix" {
  description = "Prefix for all resource names."
  type        = string
  default     = "azdo-agent"
}

variable "tags" {
  description = "Tags applied to all resources."
  type        = map(string)
  default = {
    purpose = "azure-devops-self-hosted-agent"
    managed = "terraform"
  }
}

###############################################################################
# VM settings
###############################################################################
variable "vm_size" {
  description = "VM size. Must be allowed by your sandbox policy. Standard_B2s (2 vCPU / 4 GB) is a sensible minimum for builds + Docker."
  type        = string
  default     = "Standard_B2s"
}

variable "admin_username" {
  description = "Linux local admin user."
  type        = string
  default     = "azureuser"
}

variable "admin_password" {
  description = "Local admin password for the VM (12-72 chars, 3 of: upper, lower, digit, special). Pass with: export TF_VAR_admin_password='...'. Rotate later with 'az vm user update' (see README), not by editing Terraform."
  type        = string
  sensitive   = true

  validation {
    condition     = length(var.admin_password) >= 12 && length(var.admin_password) <= 72
    error_message = "admin_password must be 12-72 characters."
  }
}

variable "os_disk_size_gb" {
  description = "OS disk size. Docker images and build caches fill 30 GB quickly, so default is 64."
  type        = number
  default     = 64
}

variable "os_disk_type" {
  description = "OS disk SKU. Some sandboxes block Premium_LRS, so default is StandardSSD_LRS."
  type        = string
  default     = "StandardSSD_LRS"
}

variable "ssh_allowed_cidr" {
  description = "Your public IP in CIDR form (e.g. 203.0.113.10/32) to allow SSH. Empty string = no inbound rule at all (recommended: the agent only needs OUTBOUND internet)."
  type        = string
  default     = ""
}

variable "vnet_address_space" {
  description = "CIDR address range for the virtual network."
  type        = list(string)
  default     = ["10.10.0.0/16"]
}

variable "subnet_prefix" {
  description = "CIDR range for the VM subnet; it must fit inside vnet_address_space."
  type        = string
  default     = "10.10.1.0/24"
}

###############################################################################
# Azure DevOps agent settings
###############################################################################
variable "azdo_org_url" {
  description = "Azure DevOps organization URL, e.g. https://dev.azure.com/my-org (no project name, no trailing path)."
  type        = string

  validation {
    condition     = can(regex("^https://", var.azdo_org_url))
    error_message = "azdo_org_url must start with https:// (example: https://dev.azure.com/my-org)."
  }
}

variable "azdo_pat" {
  description = "Personal Access Token with scope 'Agent Pools (Read & manage)'. Pass it with: export TF_VAR_azdo_pat='...' (do NOT put it in a file)."
  type        = string
  sensitive   = true
}

variable "azdo_pool" {
  description = "Name of the agent pool to join. The pool must already exist in your organization."
  type        = string
  default     = "self-hosted"
}

variable "agent_name" {
  description = "Agent name shown in Azure DevOps. Empty = '<name_prefix>-vm'."
  type        = string
  default     = ""
}

variable "agent_user" {
  description = "Linux user that runs the agent service (the agent refuses to run as root)."
  type        = string
  default     = "azagent"
}

variable "agent_version" {
  description = "Agent version like 4.258.1, or 'latest' to look it up from GitHub at install time."
  type        = string
  default     = "latest"
}

###############################################################################
# Which tools to install on the agent
###############################################################################
variable "node_major_version" {
  description = "Node.js major version to install from NodeSource."
  type        = string
  default     = "22"
}

variable "install_docker" {
  description = "Install Docker Engine, buildx, and the Compose plugin on the agent VM."
  type        = bool
  default     = true
}

variable "install_java" {
  description = "OpenJDK 17 + Maven."
  type        = bool
  default     = true
}

variable "install_dotnet" {
  description = ".NET SDK (latest LTS)."
  type        = bool
  default     = true
}

variable "install_nodejs" {
  description = "Install Node.js from NodeSource using node_major_version."
  type        = bool
  default     = true
}

variable "install_terraform" {
  description = "Terraform CLI (so pipelines can run terraform on this agent)."
  type        = bool
  default     = true
}

variable "install_k8s_tools" {
  description = "kubectl + Helm."
  type        = bool
  default     = true
}
