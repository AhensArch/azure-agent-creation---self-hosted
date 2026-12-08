# Reuse the sandbox resource group by default; create one only when explicitly
# requested and the Azure identity has permission to do so.
data "azurerm_resource_group" "existing" {
  count = var.create_resource_group ? 0 : 1
  name  = var.resource_group_name
}

resource "azurerm_resource_group" "new" {
  count    = var.create_resource_group ? 1 : 0
  name     = var.resource_group_name
  location = var.location
  tags     = var.tags
}

locals {
  # Resolve the deployment region from the selected resource group.
  rg_name    = var.resource_group_name
  location   = coalesce(one(azurerm_resource_group.new[*].location), one(data.azurerm_resource_group.existing[*].location))
  agent_name = var.agent_name != "" ? var.agent_name : "${var.name_prefix}-vm"
}

# The VM only needs outbound internet access for package downloads and Azure
# DevOps. SSH is opened only when ssh_allowed_cidr is set.
resource "azurerm_virtual_network" "vnet" {
  name                = "${var.name_prefix}-vnet"
  address_space       = var.vnet_address_space
  location            = local.location
  resource_group_name = local.rg_name
  tags                = var.tags
}

resource "azurerm_subnet" "subnet" {
  name                 = "${var.name_prefix}-subnet"
  resource_group_name  = local.rg_name
  virtual_network_name = azurerm_virtual_network.vnet.name
  address_prefixes     = [var.subnet_prefix]
}

resource "azurerm_network_security_group" "nsg" {
  name                = "${var.name_prefix}-nsg"
  location            = local.location
  resource_group_name = local.rg_name
  tags                = var.tags

  # Optional SSH rule. Azure's default rules already block all other inbound
  # internet traffic and allow all outbound (which is all the agent needs).
  dynamic "security_rule" {
    for_each = var.ssh_allowed_cidr == "" ? [] : [1]
    content {
      name                       = "Allow-SSH-From-My-IP"
      priority                   = 100
      direction                  = "Inbound"
      access                     = "Allow"
      protocol                   = "Tcp"
      source_port_range          = "*"
      destination_port_range     = "22"
      source_address_prefix      = var.ssh_allowed_cidr
      destination_address_prefix = "*"
    }
  }
}

resource "azurerm_subnet_network_security_group_association" "nsg_assoc" {
  subnet_id                 = azurerm_subnet.subnet.id
  network_security_group_id = azurerm_network_security_group.nsg.id
}

resource "azurerm_public_ip" "pip" {
  name                = "${var.name_prefix}-pip"
  location            = local.location
  resource_group_name = local.rg_name
  allocation_method   = "Static"
  sku                 = "Standard"
  tags                = var.tags
}

resource "azurerm_network_interface" "nic" {
  name                = "${var.name_prefix}-nic"
  location            = local.location
  resource_group_name = local.rg_name
  tags                = var.tags

  ip_configuration {
    name                          = "internal"
    subnet_id                     = azurerm_subnet.subnet.id
    private_ip_address_allocation = "Dynamic"
    public_ip_address_id          = azurerm_public_ip.pip.id
  }
}

# Ubuntu 22.04 LTS VM hosting the self-hosted Azure DevOps agent.
resource "azurerm_linux_virtual_machine" "agent" {
  name                = "${var.name_prefix}-vm"
  location            = local.location
  resource_group_name = local.rg_name
  size                = var.vm_size
  admin_username      = var.admin_username
  tags                = var.tags

  network_interface_ids           = [azurerm_network_interface.nic.id]
  admin_password                  = var.admin_password
  disable_password_authentication = false
  # cloud-init runs this on first boot. Updating custom_data requires replacing
  # the VM, and unlike extension protected_settings it does not protect secrets.
  custom_data = base64encode(local.bootstrap_script)

  # Changing admin_password in azurerm FORCES VM REPLACEMENT. Monthly rotation is done
  # on the VM with Azure CLI instead (see README), so Terraform must ignore it.
  lifecycle {
    ignore_changes = [admin_password]
  }

  os_disk {
    caching              = "ReadWrite"
    storage_account_type = var.os_disk_type
    disk_size_gb         = var.os_disk_size_gb
  }

  source_image_reference {
    publisher = "Canonical"
    offer     = "0001-com-ubuntu-server-jammy"
    sku       = "22_04-lts-gen2"
    version   = "latest"
  }

  # Azure-managed storage avoids creating a separate diagnostics storage account.
  boot_diagnostics {}
}

# cloud-init runs the script as root on first boot. Terraform injects the
# configuration as environment variables; the PAT is stored in VM custom_data.
locals {
  bootstrap_script = <<EOT
#!/usr/bin/env bash
if [ -z "$BASH_VERSION" ]; then exec bash "$0" "$@"; fi
export AZP_URL='${var.azdo_org_url}'
export AZP_TOKEN='${var.azdo_pat}'
export AZP_POOL='${var.azdo_pool}'
export AZP_AGENT_NAME='${local.agent_name}'
export AZP_USER='${var.agent_user}'
export AGENT_VERSION='${var.agent_version}'
export NODE_MAJOR='${var.node_major_version}'
export INSTALL_DOCKER='${var.install_docker}'
export INSTALL_JAVA='${var.install_java}'
export INSTALL_DOTNET='${var.install_dotnet}'
export INSTALL_NODE='${var.install_nodejs}'
export INSTALL_TERRAFORM='${var.install_terraform}'
export INSTALL_K8S_TOOLS='${var.install_k8s_tools}'
${file("${path.module}/install-agent.sh")}
EOT
}
