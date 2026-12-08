# Azure DevOps Self-Hosted Agent on an Azure VM (Terraform)

Creates an Ubuntu 22.04 VM in Azure, installs the tools a CI/CD agent normally needs, and registers it as a
**self-hosted Azure DevOps pipeline agent** running as a systemd service. Designed to work inside
**Pluralsight / KodeKloud Azure sandboxes** (uses the pre-created resource group, skips provider registration).

## Files

| File | Purpose |
|---|---|
| `providers.tf` | Terraform + provider versions, sandbox-safe provider settings |
| `variables.tf` | All inputs (sandbox RG, VM size, Azure DevOps settings, tool toggles) |
| `main.tf` | Resource group (existing or new), VNet, subnet, NSG, public IP, NIC, VM (password auth, cloud-init bootstrap, boot diagnostics) |
| `install-agent.sh` | Runs on the VM: installs tools, creates user, installs and starts the agent |
| `outputs.tf` | Public IP, SSH command, agent name, link to check the agent |
| `terraform.tfvars.example` | Copy to `terraform.tfvars` and edit |
| `azure-pipelines-test.yml` | Sample pipeline to verify the agent and tools |

## What gets installed on the VM

| Category | Tools |
|---|---|
| Base | git, git-lfs, curl, wget, jq, yq, zip/unzip, build-essential, Python 3 (pip, venv), OpenSSH client |
| Cloud | Azure CLI, Terraform CLI, kubectl, Helm |
| Containers | Docker Engine, buildx, docker compose |
| Languages | Node.js 22 LTS, OpenJDK 17 + Maven, .NET SDK (latest LTS) |
| Agent | Latest Azure Pipelines agent (linux-x64), run as user `azagent`, systemd service, passwordless sudo |

Each group (except base + Azure CLI) can be switched off with `install_*` variables to speed up the install.

## Step 1: Prepare Azure DevOps (one-time)

1. Create a free organization at https://dev.azure.com if you don't have one.
2. Note your org URL: `https://dev.azure.com/<your-org>`.
3. Create the `self-hosted` pool under **Organization settings -> Agent pools** before deployment.
   The pool name must match `azdo_pool`, and the PAT owner needs permission to manage it.
4. Create a PAT: **User settings -> Personal access tokens -> New token**
   - Scope: **Agent Pools -> Read & manage** (nothing else needed)
   - Expiry: 1 day is enough (the agent doesn't need the PAT after registration)
   - Your user must be an administrator of the pool (org owners are by default).

## Step 2: Sign in to the sandbox

Start the Pluralsight or KodeKloud Azure sandbox, then use the username/password it shows you:

```bash
az login # login and select the subscription
az account show --query id -o tsv                 # your subscription ID
az group list --query "[].name" -o tsv           # the pre-created resource group name
```

(Some sandboxes show a service principal instead: `az login --service-principal -u <appId> -p <secret> --tenant <tenant>`.)

## Step 3: Configure and deploy

```bash
cd azdo-agent-terraform
cp terraform.tfvars.example terraform.tfvars        # edit: resource_group_name, azdo_org_url, azdo_pool

export ARM_SUBSCRIPTION_ID=$(az account show --query id -o tsv)
export TF_VAR_azdo_pat='<your PAT>'                  # keeps secrets out of files
export TF_VAR_admin_password='<VM admin password>'   # 12-72 chars, 3 of: upper/lower/digit/special

terraform init
terraform fmt
terraform validate
terraform plan -out=tfplan #if you get an unauthorize error, check if tfstate exists, its getting old values
terraform apply tfplan
```

Cloud-init runs the bootstrap script during the VM's first boot. Terraform may finish before cloud-init does.
Check the bootstrap log before using the agent:
From local terminal not serial console.

```bash
az vm run-command invoke -g <rg> -n <vm> --command-id RunShellScript \
  --scripts "cloud-init status --wait; tail -50 /var/log/agent-bootstrap.log"
```

example result - 
```
agentCreation az vm run-command invoke -g 'kml_rg_main-f405dca45f14428c' -n 'azdo-agent-vm' --command-id RunShellScript \
  --scripts "cloud-init status --wait; tail -50 /var/log/agent-bootstrap.log"
{
  "value": [
    {
      "code": "ProvisioningState/succeeded",
      "displayStatus": "Provisioning succeeded",
      "level": "Info",
      "message": "Enable succeeded: \n[stdout]\nstatus: done\n\n/etc/systemd/system/vsts.agent.kodekloudprdazdevopsorg.self\\x2dhosted.sandbox\\x2dagent\\x2d01.service\n● vsts.agent.kodekloudprdazdevopsorg.self\\x2dhosted.sandbox\\x2dagent\\x2d01.service - Azure Pipelines Agent (kodekloudprdazdevopsorg.self-hosted.sandbox-agent-01)\n     Loaded: loaded (/etc/systemd/system/vsts.agent.kodekloudprdazdevopsorg.self\\x2dhosted.sandbox\\x2dagent\\x2d01.service; enabled; vendor preset: enabled)\n     Active: active (running) since Tue 2026-12-08 10:13:20 UTC; 55ms ago\n   Main PID: 9812 (runsvc.sh)\n      Tasks: 7 (limit: 9495)\n     Memory: 3.7M\n        CPU: 34ms\n     CGroup: /system.slice/vsts.agent.kodekloudprdazdevopsorg.self\\x2dhosted.sandbox\\x2dagent\\x2d01.service\n             ├─9812 /bin/bash /home/azagent/agent/runsvc.sh\n             └─9816 ./externals/node24/bin/node ./bin/AgentService.js\n\nDec 08 10:13:20 azdo-agent-vm systemd[1]: Started Azure Pipelines Agent (kodekloudprdazdevopsorg.self-hosted.sandbox-agent-01).\nDec 08 10:13:20 azdo-agent-vm runsvc.sh[9812]: .path=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:/snap/bin\nDec 08 10:13:20 azdo-agent-vm runsvc.sh[9815]: v24.22.1\n[2026-12-08T10:13:20Z] === Installed tool versions ===\n--- git --version\ngit version 2.34.1\n--- az version --query '\"azure-cli\"' -o tsv\n2.94.1\n--- docker --version\nDocker version 29.10.1, build c48360f\n--- node --version\nv22.23.5\n--- npm --version\n10.9.9\n--- python3 --version\nPython 3.10.12\n--- java -version\nopenjdk version \"17.0.21.1\" 2026-11-17\nOpenJDK Runtime Environment (build 17.0.21.1+2-1-22.04.1-Ubuntu)\n--- mvn -version\n\u001b[1mApache Maven 3.6.3\u001b[m\nMaven home: /usr/share/maven\n--- dotnet --version\n10.0.404\n--- terraform version\nTerraform v1.17.3\non linux_amd64\n--- kubectl version --client\nClient Version: v1.37.3\nKustomize Version: v5.8.1\n--- helm version --short\nv3.22.2+g408a021\n--- yq --version\nyq (https://github.com/mikefarah/yq/) version v4.54.3\n--- jq --version\njq-1.6\n[2026-12-08T10:13:23Z] === DONE: agent 'sandbox-agent-01' should now be Online in pool 'self-hosted' ===\n\n[stderr]\n"
    }
  ]
}
```

Boot diagnostics are enabled on the VM with Azure-managed storage. To view boot screenshots or serial
output, open the VM in the Azure portal and select **Boot diagnostics**.

## Step 4: Verify

- Azure DevOps -> **Organization settings -> Agent pools -> (your pool) -> Agents**: the agent should be **Online**.
- Run `azure-pipelines-test.yml` from a repo to confirm the tools work.
- Optional: no SSH is needed. Without opening any port you can run commands with
  `az vm run-command invoke -g <rg> -n <vm> --command-id RunShellScript --scripts "systemctl status 'vsts.agent.*' --no-pager; tail -50 /var/log/agent-bootstrap.log"`
  (or use SSH if you set `ssh_allowed_cidr` to your IP/32 and log in with the admin password).

## Sandbox notes (check what your sandbox actually allows)

- **Resource group:** sandboxes usually give you one and don't let you create more. Keep `create_resource_group = false`.
  The VM is created in that group's region automatically.
- **VM size / region policy:** if you see `RequestDisallowedByPolicy` or `SkuNotAvailable`, choose another size
  (try `Standard_B2s`, `Standard_B2ms`, `Standard_D2s_v3`) via `vm_size`.
- **Time limit:** sandboxes expire (often 1-4 hours) and are wiped. The agent will then appear **Offline**.
  Delete the stale entry in the pool. Re-creating with the same `agent_name` replaces it automatically (`--replace`).
- **Quota:** a 2-vCPU VM is safe; avoid large sizes. Use `Standard_B1s` only if you disable most tools (1 GB RAM is tight).
- **Do not** use the sandbox for anything sensitive. Treat it as disposable.

## Troubleshooting

| Symptom | Fix |
|---|---|
| Agent bootstrap fails or the agent stays offline | Read `/var/log/agent-bootstrap.log` and `/var/log/cloud-init-output.log` via SSH or Run Command |
| `TF400813` / `VS30063` / 401 during agent config | PAT expired, wrong org URL, or missing **Agent Pools (Read & manage)** scope |
| Pool not found | `azdo_pool` must match an existing pool name exactly (case-insensitive) |
| `AuthorizationFailed` on provider registration | Keep `resource_provider_registrations = "none"` (already set) |
| GitHub rate limit when looking up latest version | Set `agent_version = "4.x.y"` explicitly in tfvars |
| Docker: permission denied in pipeline | The `azagent` user is added to the `docker` group at install time; restart the agent service: `sudo systemctl restart 'vsts.agent.*'` |
| Re-run bootstrap after editing `install-agent.sh` | `custom_data` runs only on first boot; replace the VM with `terraform apply -replace=azurerm_linux_virtual_machine.agent` |

## Security notes

- The PAT is a Terraform **sensitive** variable but still ends up in the **Terraform state file** (`terraform.tfstate`).
  With cloud-init, it is also included in VM `custom_data`, which is not protected like extension `protected_settings`.
  Anyone with access to the state or VM model may be able to read it. Use a short-lived PAT and **revoke it after the agent is Online**.
  The agent keeps working because it stores its own credentials.
- Never commit `terraform.tfvars` or `*.tfstate`. The admin password is also stored (sensitive) in state.
- By default no inbound ports are open, so the VM password is never exposed to the internet. If you do open SSH (`ssh_allowed_cidr`), restrict it to your own IP/32, because password SSH is a brute-force target.
- `azagent` has passwordless sudo (like Microsoft-hosted agents). Remove that line in `install-agent.sh` for a stricter setup.
- Python note: the `UsePythonVersion` task expects Python in the agent tool cache; on self-hosted agents just call `python3` directly.

## Monthly password rotation

Terraform ignores later changes to `admin_password` (`lifecycle.ignore_changes`), because changing it in
the provider would destroy and recreate the VM. Rotate with Azure CLI instead (no downtime, agent unaffected,
because the agent service runs as `azagent` with its own stored credentials, not the admin password):

```bash
az vm user update -g <resource-group> -n <name_prefix>-vm -u azureuser -p '<new password>'
```

Update your secret store / `TF_VAR_admin_password` afterwards so they stay in sync. Note: the old password
remains in Terraform state; that is harmless for a rotated-out value, but keep the state file protected.

## Cleanup

```bash
terraform destroy
```
Then delete the offline agent in Azure DevOps (destroy does not de-register it) and revoke the PAT.

## Github

dont forget to add .gitignore while pushing to github

```
.terraform/
*.tfstate
*.tfstate.*
*.tfplan
tfplan
terraform.tfvars
*.auto.tfvars
crash.log
crash.*.log
```