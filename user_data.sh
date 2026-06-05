#!/bin/bash
set -euxo pipefail

exec > >(tee /var/log/user-data.log | logger -t user-data -s 2>/dev/console) 2>&1

KUBECTL_VERSION="v1.31.0"
MINIKUBE_VERSION="v1.34.0"
NODEPORT="30080"
KUBECONFIG_PATH="/root/.kube/config"

export HOME="/root"
export KUBECONFIG="${KUBECONFIG_PATH}"

echo "Starting EC2 bootstrap at $(date -Is)"

dnf update -y

# Amazon Linux 2023 includes curl-minimal by default. Installing the full
# curl package can conflict with curl-minimal, so keep the existing curl binary.
dnf install -y docker conntrack-tools iptables tar gzip
command -v curl

systemctl enable --now docker
usermod -aG docker ec2-user || true

curl -fsSL -o /usr/local/bin/kubectl "https://dl.k8s.io/release/${KUBECTL_VERSION}/bin/linux/amd64/kubectl"
chmod +x /usr/local/bin/kubectl

curl -fsSL -o /usr/local/bin/minikube "https://github.com/kubernetes/minikube/releases/download/${MINIKUBE_VERSION}/minikube-linux-amd64"
chmod +x /usr/local/bin/minikube

minikube version
kubectl version --client=true

minikube start --driver=docker --force --cpus=2 --memory=1700mb

kubectl apply -f - <<'EOF'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: web
  labels:
    app: web
spec:
  replicas: 2
  selector:
    matchLabels:
      app: web
  template:
    metadata:
      labels:
        app: web
    spec:
      containers:
        - name: nginx
          image: nginx:1.27
          ports:
            - containerPort: 80
---
apiVersion: v1
kind: Service
metadata:
  name: web
  labels:
    app: web
spec:
  type: NodePort
  selector:
    app: web
  ports:
    - name: http
      port: 80
      targetPort: 80
      nodePort: 30080
EOF

kubectl rollout status deployment/web --timeout=180s

cat >/usr/local/bin/minikube-web-forward.sh <<'EOF'
#!/bin/bash
set -euo pipefail

NODEPORT="30080"
KUBECTL_BIN="/usr/local/bin/kubectl"
KUBECONFIG_PATH="/root/.kube/config"

export HOME="/root"
export KUBECONFIG="${KUBECONFIG_PATH}"

for attempt in $(seq 1 90); do
  if "${KUBECTL_BIN}" get svc web >/dev/null 2>&1 && "${KUBECTL_BIN}" get endpoints web -o jsonpath='{.subsets[0].addresses[0].ip}' 2>/dev/null | grep -q .; then
    break
  fi
  sleep 2
done

if ! "${KUBECTL_BIN}" get endpoints web -o jsonpath='{.subsets[0].addresses[0].ip}' 2>/dev/null | grep -q .; then
  echo "Kubernetes service web has no ready endpoints" >&2
  exit 1
fi

exec "${KUBECTL_BIN}" port-forward --address 0.0.0.0 service/web "${NODEPORT}:80"
EOF

chmod +x /usr/local/bin/minikube-web-forward.sh

cat >/etc/systemd/system/minikube-web-forward.service <<'EOF'
[Unit]
Description=Forward EC2 host port 30080 to the minikube web service
After=docker.service
Requires=docker.service

[Service]
Type=simple
ExecStart=/usr/local/bin/minikube-web-forward.sh
Restart=always
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable --now minikube-web-forward.service
sleep 5

kubectl get nodes
kubectl get pods -o wide
kubectl get svc

curl -I "http://127.0.0.1:${NODEPORT}" || true
curl -I "http://$(hostname -I | awk '{print $1}'):${NODEPORT}" || true
systemctl status minikube-web-forward.service --no-pager || true

echo "EC2 bootstrap completed at $(date -Is)"
