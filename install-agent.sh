#!/usr/bin/env bash
# =============================================================================
# install-agent.sh
#
# Runs ONCE as root on the VM via cloud-init custom_data.
#   1. Installs the tools a typical CI/CD pipeline needs
#   2. Creates a non-root user for the agent
#   3. Downloads, configures and starts the Azure DevOps agent as a systemd service
# Note: custom_data is not secret storage; the PAT is also present in Terraform state.
#
# Expected environment variables (Terraform prepends them as `export` lines):
#   AZP_URL AZP_TOKEN AZP_POOL AZP_AGENT_NAME AZP_USER AGENT_VERSION NODE_MAJOR
#   INSTALL_DOCKER INSTALL_JAVA INSTALL_DOTNET INSTALL_NODE INSTALL_TERRAFORM INSTALL_K8S_TOOLS
#
# Full log: /var/log/agent-bootstrap.log
# =============================================================================
set -Eeuo pipefail

LOG_FILE=/var/log/agent-bootstrap.log
exec > >(tee -a "$LOG_FILE") 2>&1

log() { echo "[$(date -u +%Y-%m-%dT%H:%M:%SZ)] $*"; }
trap 'log "ERROR: failed at line $LINENO (see messages above)"' ERR

: "${AZP_URL:?AZP_URL is required}"
: "${AZP_TOKEN:?AZP_TOKEN is required}"
AZP_POOL="${AZP_POOL:-self-hosted}"
AZP_AGENT_NAME="${AZP_AGENT_NAME:-$(hostname)}"
AZP_USER="${AZP_USER:-azagent}"
AGENT_VERSION="${AGENT_VERSION:-latest}"
NODE_MAJOR="${NODE_MAJOR:-22}"
INSTALL_DOCKER="${INSTALL_DOCKER:-true}"
INSTALL_JAVA="${INSTALL_JAVA:-true}"
INSTALL_DOTNET="${INSTALL_DOTNET:-true}"
INSTALL_NODE="${INSTALL_NODE:-true}"
INSTALL_TERRAFORM="${INSTALL_TERRAFORM:-true}"
INSTALL_K8S_TOOLS="${INSTALL_K8S_TOOLS:-true}"

export DEBIAN_FRONTEND=noninteractive
APT_OPTS=(-y -qq -o DPkg::Lock::Timeout=600 -o Dpkg::Options::=--force-confold)

# ----------------------------------------------------------------------------
# Helpers
# ----------------------------------------------------------------------------
retry() {   # retry <command...> : up to 5 attempts, 10s apart (networks are flaky on first boot)
  local n=1
  until "$@"; do
    if [ "$n" -ge 5 ]; then log "Giving up on: $*"; return 1; fi
    log "Attempt $n failed for: $*  -> retrying in 10s"
    n=$((n + 1)); sleep 10
  done
}
apt_install() { retry apt-get install "${APT_OPTS[@]}" "$@"; }
is_true()     { [ "${1,,}" = "true" ]; }
add_key()     { curl -fsSL "$1" | gpg --dearmor --yes -o "$2" && chmod a+r "$2"; }   # add_key <url> <keyring-path>

# ----------------------------------------------------------------------------
# 1. Base packages
# ----------------------------------------------------------------------------
log "=== Installing base packages ==="
retry apt-get update -qq
apt_install ca-certificates curl wget gnupg lsb-release apt-transport-https \
  software-properties-common git git-lfs jq unzip zip tar rsync openssh-client \
  build-essential make gcc g++ libssl-dev libffi-dev \
  python3 python3-pip python3-venv python3-dev \
  net-tools dnsutils
install -m 0755 -d /etc/apt/keyrings
UBUNTU_CODENAME="$(lsb_release -cs)"
ARCH="$(dpkg --print-architecture)"
git lfs install --system || true

# yq (YAML processor used in many pipelines)
retry curl -fsSL "https://github.com/mikefarah/yq/releases/latest/download/yq_linux_${ARCH}" -o /usr/local/bin/yq
chmod +x /usr/local/bin/yq

# ----------------------------------------------------------------------------
# 2. Azure CLI (always installed: pipelines almost always need it)
# ----------------------------------------------------------------------------
log "=== Installing Azure CLI ==="
retry bash -c 'curl -fsSL https://aka.ms/InstallAzureCLIDeb | bash'

# ----------------------------------------------------------------------------
# 3. Docker Engine + buildx + compose
# ----------------------------------------------------------------------------
if is_true "$INSTALL_DOCKER"; then
  log "=== Installing Docker ==="
  add_key https://download.docker.com/linux/ubuntu/gpg /etc/apt/keyrings/docker.gpg
  echo "deb [arch=${ARCH} signed-by=/etc/apt/keyrings/docker.gpg] https://download.docker.com/linux/ubuntu ${UBUNTU_CODENAME} stable" \
    > /etc/apt/sources.list.d/docker.list
  retry apt-get update -qq
  apt_install docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
  systemctl enable --now docker
fi

# ----------------------------------------------------------------------------
# 4. Node.js (NodeSource)
# ----------------------------------------------------------------------------
if is_true "$INSTALL_NODE"; then
  log "=== Installing Node.js ${NODE_MAJOR}.x ==="
  retry bash -c "curl -fsSL https://deb.nodesource.com/setup_${NODE_MAJOR}.x | bash -"
  apt_install nodejs
fi

# ----------------------------------------------------------------------------
# 5. Java 17 + Maven
# ----------------------------------------------------------------------------
if is_true "$INSTALL_JAVA"; then
  log "=== Installing OpenJDK 17 + Maven ==="
  apt_install openjdk-17-jdk-headless maven
fi

# ----------------------------------------------------------------------------
# 6. .NET SDK (latest LTS, via Microsoft's install script)
# ----------------------------------------------------------------------------
if is_true "$INSTALL_DOTNET"; then
  log "=== Installing .NET SDK (LTS) ==="
  retry curl -fsSL https://dot.net/v1/dotnet-install.sh -o /tmp/dotnet-install.sh
  retry bash /tmp/dotnet-install.sh --channel LTS --install-dir /usr/share/dotnet
  ln -sf /usr/share/dotnet/dotnet /usr/local/bin/dotnet
  rm -f /tmp/dotnet-install.sh
fi

# ----------------------------------------------------------------------------
# 7. Terraform CLI (HashiCorp apt repo)
# ----------------------------------------------------------------------------
if is_true "$INSTALL_TERRAFORM"; then
  log "=== Installing Terraform ==="
  add_key https://apt.releases.hashicorp.com/gpg /etc/apt/keyrings/hashicorp.gpg
  echo "deb [arch=${ARCH} signed-by=/etc/apt/keyrings/hashicorp.gpg] https://apt.releases.hashicorp.com ${UBUNTU_CODENAME} main" \
    > /etc/apt/sources.list.d/hashicorp.list
  retry apt-get update -qq
  apt_install terraform
fi

# ----------------------------------------------------------------------------
# 8. kubectl + Helm
# ----------------------------------------------------------------------------
if is_true "$INSTALL_K8S_TOOLS"; then
  log "=== Installing kubectl and Helm ==="
  KUBECTL_VERSION="$(retry curl -fsSL https://dl.k8s.io/release/stable.txt)"
  retry curl -fsSL "https://dl.k8s.io/release/${KUBECTL_VERSION}/bin/linux/${ARCH}/kubectl" -o /usr/local/bin/kubectl
  chmod +x /usr/local/bin/kubectl
  retry bash -c 'curl -fsSL https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-3 | bash'
fi

# ----------------------------------------------------------------------------
# 9. Agent user (non-root; the agent refuses to run as root)
# ----------------------------------------------------------------------------
log "=== Creating agent user '${AZP_USER}' ==="
id "$AZP_USER" >/dev/null 2>&1 || useradd -m -s /bin/bash "$AZP_USER"
if is_true "$INSTALL_DOCKER"; then usermod -aG docker "$AZP_USER"; fi
# Passwordless sudo so pipeline steps can 'sudo apt-get install ...' (same as Microsoft-hosted agents).
echo "${AZP_USER} ALL=(ALL) NOPASSWD:ALL" > "/etc/sudoers.d/90-${AZP_USER}"
chmod 440 "/etc/sudoers.d/90-${AZP_USER}"

# ----------------------------------------------------------------------------
# 10. Download the Azure DevOps agent
# ----------------------------------------------------------------------------
AGENT_DIR="/home/${AZP_USER}/agent"

latest_agent_version() {
  curl -fsSL https://api.github.com/repos/microsoft/azure-pipelines-agent/releases/latest \
    | jq -r '.tag_name' | sed 's/^v//'
}

if [ "$AGENT_VERSION" = "latest" ]; then
  log "=== Looking up latest agent version ==="
  AGENT_VERSION=""
  for _ in 1 2 3 4 5; do
    v="$(latest_agent_version || true)"
    if [ -n "$v" ] && [ "$v" != "null" ]; then AGENT_VERSION="$v"; break; fi
    sleep 10
  done
  [ -n "$AGENT_VERSION" ] || { log "Could not determine latest agent version. Set agent_version in Terraform (e.g. 4.258.1)."; exit 1; }
fi
log "Using agent version ${AGENT_VERSION}"

# Re-run safety: stop & remove an existing service first
if [ -x "${AGENT_DIR}/svc.sh" ]; then
  log "Existing agent found - stopping and uninstalling its service"
  (cd "$AGENT_DIR" && ./svc.sh stop || true && ./svc.sh uninstall || true)
fi

AGENT_URL="https://download.agent.dev.azure.com/agent/${AGENT_VERSION}/vsts-agent-linux-x64-${AGENT_VERSION}.tar.gz"
log "Downloading ${AGENT_URL}"
retry curl -fsSL "$AGENT_URL" -o /tmp/vsts-agent.tar.gz
mkdir -p "$AGENT_DIR"
tar -xzf /tmp/vsts-agent.tar.gz -C "$AGENT_DIR"
rm -f /tmp/vsts-agent.tar.gz
chown -R "${AZP_USER}:${AZP_USER}" "$AGENT_DIR"

log "=== Installing agent OS dependencies (libicu, libssl, ...) ==="
"${AGENT_DIR}/bin/installdependencies.sh"

# ----------------------------------------------------------------------------
# 11. Register the agent with Azure DevOps (as the non-root user)
# ----------------------------------------------------------------------------
log "=== Registering agent '${AZP_AGENT_NAME}' in pool '${AZP_POOL}' ==="
sudo -u "$AZP_USER" -H bash -c '
  cd "$1" &&
  ./config.sh --unattended \
    --url "$2" --auth pat --token "$3" \
    --pool "$4" --agent "$5" \
    --work _work --replace
' _ "$AGENT_DIR" "$AZP_URL" "$AZP_TOKEN" "$AZP_POOL" "$AZP_AGENT_NAME"

# Environment variables available to every pipeline job on this agent
{
  echo "DOTNET_CLI_TELEMETRY_OPTOUT=1"
  echo "DOTNET_NOLOGO=1"
  if command -v javac >/dev/null 2>&1; then
    echo "JAVA_HOME=$(dirname "$(dirname "$(readlink -f "$(command -v javac)")")")"
  fi
} >> "${AGENT_DIR}/.env"
chown "${AZP_USER}:${AZP_USER}" "${AGENT_DIR}/.env"

# ----------------------------------------------------------------------------
# 12. Install + start as a systemd service (survives reboots)
# ----------------------------------------------------------------------------
log "=== Installing agent as a systemd service ==="
cd "$AGENT_DIR"
./svc.sh install "$AZP_USER"
./svc.sh start
./svc.sh status || true

# ----------------------------------------------------------------------------
# 13. Summary
# ----------------------------------------------------------------------------
log "=== Installed tool versions ==="
for cmd in "git --version" "az version --query '\"azure-cli\"' -o tsv" "docker --version" \
           "node --version" "npm --version" "python3 --version" "java -version" "mvn -version" \
           "dotnet --version" "terraform version" "kubectl version --client" "helm version --short" "yq --version" "jq --version"; do
  bin="${cmd%% *}"
  if command -v "$bin" >/dev/null 2>&1; then
    echo "--- $cmd"; bash -c "$cmd" 2>&1 | head -n 2 || true
  fi
done

log "=== DONE: agent '${AZP_AGENT_NAME}' should now be Online in pool '${AZP_POOL}' ==="
