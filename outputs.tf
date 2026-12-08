output "vm_public_ip" {
  description = "Public IP of the agent VM."
  value       = azurerm_public_ip.pip.ip_address
}

output "ssh_command" {
  description = "SSH command (only works if you set ssh_allowed_cidr; log in with the admin password)."
  value       = "ssh ${var.admin_username}@${azurerm_public_ip.pip.ip_address}"
}

output "agent_name" {
  description = "Name the agent registers with in Azure DevOps."
  value       = local.agent_name
}

output "check_agent_in_azure_devops" {
  description = "Azure DevOps agent-pool page; open the configured pool and check that the agent is Online."
  value       = "${trimsuffix(var.azdo_org_url, "/")}/_settings/agentpools"
}

output "bootstrap_log_on_vm" {
  description = "Command to read the cloud-init bootstrap log on the VM (via SSH or Azure Run Command)."
  value       = "sudo less /var/log/agent-bootstrap.log"
}
