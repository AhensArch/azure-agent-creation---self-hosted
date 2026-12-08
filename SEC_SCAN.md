# Security Scan Example

This file contains example terminal output from running the checks. Results may differ between runs.

## Terraform and ShellCheck

```text
➜ agentCreation terraform fmt -check
➜ agentCreation
terraform init -backend=false
Initializing provider plugins...
- Reusing previous version of hashicorp/azurerm from the dependency lock file
- Using previously-installed hashicorp/azurerm v4.81.0

Terraform has been successfully initialized!

You may now begin working with Terraform. Try running "terraform plan" to see
any changes that are required for your infrastructure. All Terraform commands
should now work.

If you ever set or change modules or backend configuration for Terraform,
rerun this command to reinitialize your working directory. If you forget, other
commands will detect it and remind you if necessary.
➜ agentCreation terraform validate
Success! The configuration is valid.

➜ agentCreation shellcheck install-agent.sh
```

## Trivy configuration scan

Command:

```bash
trivy config --skip-dirs .terraform .
```

Output:

```text
2026-12-08T14:27:16+04:00       INFO    [misconfig] Misconfiguration scanning is enabled
2026-12-08T14:27:16+04:00       INFO    [checks-client] Need to update the checks bundle
2026-12-08T14:27:16+04:00       INFO    [checks-client] Downloading the checks bundle...
234.57 KiB / 234.57 KiB [---------------------------------------------------------------------------------------------------------] 100.00% 754.01 KiB p/s 500ms
2026-12-08T14:27:24+04:00       INFO    [terraform scanner] Scanning root module        file_path="."
2026-12-08T14:27:24+04:00       WARN    [terraform parser] Variable values were not found in the environment or variable files. Evaluating may not work correctly.      module="root" variables="azdo_org_url, resource_group_name"
2026-12-08T14:27:24+04:00       INFO    [terraform scanner] Scanning root module        file_path="."
2026-12-08T14:27:24+04:00       INFO    Detected config files   num=2

Report Summary

┌─────────┬────────────────────────┬───────────────────┐
│ Target  │          Type          │ Misconfigurations │
├─────────┼────────────────────────┼───────────────────┤
│ .       │ terraformplan-snapshot │         0         │
├─────────┼────────────────────────┼───────────────────┤
│ main.tf │ terraformplan-snapshot │         3         │
└─────────┴────────────────────────┴───────────────────┘
Legend:
- '-': Not scanned
- '0': Clean (no security findings detected)


main.tf (terraformplan-snapshot)

Tests: 3 (SUCCESSES: 0, FAILURES: 3, UNKNOWN: 0, LOW: 0, MEDIUM: 2, HIGH: 1, CRITICAL: 0)

AZU-0039 (HIGH): Linux virtual machine allows password authentication.
════════════════════════════════════════════════════════════════════════════════════════════════════════════════════════════════════════════════════════════════
Access to virtual machines should be authenticated using SSH keys. Removing the option of password authentication enforces more secure methods while removing the risks inherent with passwords.


See https://avd.aquasec.com/misconfig/azu-0039
────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────
 main.tf:102
   via main.tf:92-128 (azurerm_linux_virtual_machine.agent)
────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────
  92   resource "azurerm_linux_virtual_machine" "agent" {
  ..
 102 [   disable_password_authentication = false
 ...
 128   }
────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────


AZU-0068 (MEDIUM): Virtual machine network interface is not associated with a network security group.
════════════════════════════════════════════════════════════════════════════════════════════════════════════════════════════════════════════════════════════════
VMs without NSGs are exposed without traffic control or inspection.


See https://avd.aquasec.com/misconfig/azu-0068
────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────
 main.tf:77-89
────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────
  77 ┌ resource "azurerm_network_interface" "nic" {
  78 │   name                = "${var.name_prefix}-nic"
  79 │   location            = local.location
  80 │   resource_group_name = local.rg_name
  81 │   tags                = var.tags
  82 │
  83 │   ip_configuration {
  84 │     name                          = "internal"
  85 └     subnet_id                     = azurerm_subnet.subnet.id
  ..
────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────


AZU-0076 (MEDIUM): Network interface has a public IP address assigned, which increases attack surface.
════════════════════════════════════════════════════════════════════════════════════════════════════════════════════════════════════════════════════════════════
Avoid assigning public IP addresses to network interfaces unless necessary.


See https://avd.aquasec.com/misconfig/azu-0076
────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────
 main.tf:87
   via main.tf:83-88 (ip_configuration)
    via main.tf:77-89 (azurerm_network_interface.nic)
────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────
  77   resource "azurerm_network_interface" "nic" {
  ..
  87 [     public_ip_address_id          = azurerm_public_ip.pip.id
  ..
  89   }
────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────

➜ agentCreation
```

## Gitleaks secret scan

Command:

```bash
gitleaks dir --redact .
```

Output:

```text
    ○
    │╲
    │ ○
    ○ ░
    ░    gitleaks

2:28PM INF scanned ~89098 bytes (89.10 KB) in 56.7ms
2:28PM WRN leaks found: 1
➜ agentCreation
```
