#!/bin/bash
set -euxo pipefail

exec > >(tee /var/log/skyline-admin-user-data.log | logger -t skyline-admin-user-data -s 2>/dev/console) 2>&1

export HOME=/root

REGION="${aws_region}"
CLUSTER_NAME="${cluster_name}"
LOAD_BALANCER_CONTROLLER_ROLE_ARN="${load_balancer_controller_role_arn}"
LINUX_USER="ec2-user"

dnf update -y
dnf install -y git jq sudo tar gzip unzip docker

if dnf list mariadb105 >/dev/null 2>&1; then
  dnf install -y mariadb105
else
  dnf install -y mariadb
fi

# Docker post-install
groupadd -f docker
usermod -aG docker ec2-user

# If you use Session Manager, this helps there too
if id ssm-user >/dev/null 2>&1; then
  usermod -aG docker ssm-user
fi

systemctl enable docker.service
systemctl enable containerd.service
systemctl start docker.service

# Install kubectl from the official Kubernetes release channel and verify the checksum.
arch="$(uname -m)"
case "$${arch}" in
  x86_64)
    kubectl_arch="amd64"
    ;;
  aarch64)
    kubectl_arch="arm64"
    ;;
  *)
    echo "Unsupported architecture for kubectl install: $${arch}" >&2
    exit 1
    ;;
esac

kubectl_tmp_dir="$(mktemp -d)"
trap 'rm -rf "$${kubectl_tmp_dir}"' EXIT

pushd "$${kubectl_tmp_dir}"
kubectl_version="$(curl -L -s https://dl.k8s.io/release/stable.txt)"
curl -LO "https://dl.k8s.io/release/$${kubectl_version}/bin/linux/$${kubectl_arch}/kubectl"
curl -LO "https://dl.k8s.io/release/$${kubectl_version}/bin/linux/$${kubectl_arch}/kubectl.sha256"
echo "$(cat kubectl.sha256)  kubectl" | sha256sum --check
install -o root -g root -m 0755 kubectl /usr/local/bin/kubectl
popd
rm -rf "$${kubectl_tmp_dir}"

# Install Helm from the official binary release.
helm_tmp_dir="$(mktemp -d)"
helm_version="v4.1.1"
pushd "$${helm_tmp_dir}"
curl -LO "https://get.helm.sh/helm-$${helm_version}-linux-$${kubectl_arch}.tar.gz"
tar -xzf "helm-$${helm_version}-linux-$${kubectl_arch}.tar.gz"
install -o root -g root -m 0755 "linux-$${kubectl_arch}/helm" /usr/local/bin/helm
popd
rm -rf "$${helm_tmp_dir}"

# Install eksctl from the official GitHub release maintained by AWS.
eksctl_tmp_dir="$(mktemp -d)"
eksctl_platform="Linux_$${kubectl_arch}"
pushd "$${eksctl_tmp_dir}"
curl -sLO "https://github.com/eksctl-io/eksctl/releases/latest/download/eksctl_$${eksctl_platform}.tar.gz"
curl -sL "https://github.com/eksctl-io/eksctl/releases/latest/download/eksctl_checksums.txt" | grep "$${eksctl_platform}" | sha256sum --check
tar -xzf "eksctl_$${eksctl_platform}.tar.gz"
install -o root -g root -m 0755 eksctl /usr/local/bin/eksctl
popd
rm -rf "$${eksctl_tmp_dir}"

# Configure kubeconfig automatically once the cluster is ready.
ROOT_KUBECONFIG="/root/.kube/config"
USER_HOME="/home/$${LINUX_USER}"
USER_KUBECONFIG="$${USER_HOME}/.kube/config"

mkdir -p "$(dirname "$${ROOT_KUBECONFIG}")"

wait_for_cluster_active() {
  local timeout_seconds="$${1:-1200}"
  local start now status

  start="$(date +%s)"
  while true; do
    status="$(aws eks describe-cluster \
      --region "$${REGION}" \
      --name "$${CLUSTER_NAME}" \
      --query 'cluster.status' \
      --output text 2>/dev/null || true)"

    if [ "$${status}" = "ACTIVE" ]; then
      return 0
    fi

    if [ -n "$${status}" ] && [ "$${status}" != "None" ]; then
      echo "EKS cluster '$${CLUSTER_NAME}' status is $${status}; waiting..."
    else
      echo "EKS cluster '$${CLUSTER_NAME}' is not reachable yet; waiting..."
    fi

    now="$(date +%s)"
    if [ $((now - start)) -ge "$${timeout_seconds}" ]; then
      return 1
    fi

    sleep 15
  done
}

verify_kubernetes_api() {
  local kubeconfig_path="$${1}"
  local timeout_seconds="$${2:-600}"
  local start now

  start="$(date +%s)"
  while true; do
    if KUBECONFIG="$${kubeconfig_path}" kubectl get --raw=/healthz --request-timeout=10s >/dev/null 2>&1; then
      return 0
    fi

    now="$(date +%s)"
    if [ $((now - start)) -ge "$${timeout_seconds}" ]; then
      return 1
    fi

    echo "Kubernetes API for '$${CLUSTER_NAME}' is not reachable yet; waiting..."
    sleep 15
  done
}

apply_load_balancer_controller_service_account() {
  cat <<EOF | kubectl apply -f -
apiVersion: v1
kind: ServiceAccount
metadata:
  name: aws-load-balancer-controller
  namespace: kube-system
  annotations:
    eks.amazonaws.com/role-arn: "$${LOAD_BALANCER_CONTROLLER_ROLE_ARN}"
EOF
}

if wait_for_cluster_active 1200; then
  echo "Configuring kubeconfig for root into $${ROOT_KUBECONFIG}..."
  aws eks update-kubeconfig \
    --region "$${REGION}" \
    --name "$${CLUSTER_NAME}" \
    --kubeconfig "$${ROOT_KUBECONFIG}"
  export KUBECONFIG="$${ROOT_KUBECONFIG}"

  if id "$${LINUX_USER}" >/dev/null 2>&1; then
    install -d -o "$${LINUX_USER}" -g "$${LINUX_USER}" -m 0755 "$${USER_HOME}/.kube"
    echo "Configuring kubeconfig for $${LINUX_USER} into $${USER_KUBECONFIG}..."
    sudo -u "$${LINUX_USER}" env HOME="$${USER_HOME}" \
      aws eks update-kubeconfig \
        --region "$${REGION}" \
        --name "$${CLUSTER_NAME}" \
        --kubeconfig "$${USER_KUBECONFIG}"
  fi

  if verify_kubernetes_api "$${ROOT_KUBECONFIG}" 600; then
    echo "Verified Kubernetes API connectivity for '$${CLUSTER_NAME}'."
    apply_load_balancer_controller_service_account
    echo "Ensured kube-system/aws-load-balancer-controller is annotated for IRSA."
    echo "AWS Load Balancer Controller is not installed automatically by user data."
    echo "Helm and eksctl are installed, and Terraform expects an existing IRSA role for manual controller deployment."
  else
    echo "Kubernetes API for '$${CLUSTER_NAME}' was not reachable before timeout." >&2
  fi
else
  echo "EKS cluster '$${CLUSTER_NAME}' did not become ACTIVE in time; kubeconfig not set." >&2
fi

# Optional verification
docker --version
systemctl is-active docker.service
aws --version
helm version
eksctl version
kubectl version --client --output=yaml
