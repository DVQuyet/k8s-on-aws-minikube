#!/bin/bash
set -euxo pipefail

exec > >(tee /var/log/user-data.log | logger -t user-data -s 2>/dev/console) 2>&1

KUBECTL_VERSION="v1.31.0"
MINIKUBE_VERSION="v1.34.0"
HOST_PORT="30080"
KUBECONFIG_PATH="/root/.kube/config"

export HOME="/root"
export KUBECONFIG="${KUBECONFIG_PATH}"

echo "Starting EC2 bootstrap at $(date -Is)"

dnf update -y

# Amazon Linux 2023 includes curl-minimal by default. Installing the full
# curl package can conflict with curl-minimal, so keep the existing curl binary.
dnf install -y docker conntrack-tools iptables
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
apiVersion: v1
kind: ConfigMap
metadata:
  name: web-content
  labels:
    app: web
data:
  index.html: |
    <!doctype html>
    <html lang="en">
      <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <title>Hello from Kubernetes</title>
        <style>
          :root {
            --ink: #121a31;
            --muted: #5c6675;
            --orange: #ff8a12;
            --orange-deep: #ff4f2f;
          }

          * {
            box-sizing: border-box;
          }

          body {
            margin: 0;
            min-height: 100vh;
            display: grid;
            place-items: center;
            font-family: Inter, ui-sans-serif, system-ui, -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif;
            color: var(--ink);
            background:
              radial-gradient(circle at 78% 38%, rgba(255, 138, 18, 0.18), transparent 0 22%, transparent 45%),
              linear-gradient(180deg, #ffffff 0%, #ffffff 68%, #f7f8fa 100%);
          }

          main {
            width: min(1120px, calc(100vw - 32px));
            padding: 64px 24px;
            text-align: center;
          }

          .eyebrow {
            margin: 0 0 26px;
            color: var(--orange);
            font-size: clamp(14px, 1.5vw, 20px);
            font-weight: 900;
            letter-spacing: 5px;
            text-transform: uppercase;
          }

          h1 {
            margin: 0;
            font-size: clamp(54px, 8vw, 118px);
            line-height: 1;
            letter-spacing: 0;
            font-weight: 900;
          }

          .accent {
            display: inline-block;
            color: transparent;
            background: linear-gradient(90deg, var(--orange), var(--orange-deep));
            -webkit-background-clip: text;
            background-clip: text;
          }

          .byline {
            margin: 34px 0 0;
            color: var(--muted);
            font-size: clamp(24px, 3vw, 40px);
            line-height: 1.3;
          }

          .name {
            color: var(--ink);
            font-weight: 900;
          }
        </style>
      </head>
      <body>
        <main>
          <p class="eyebrow">Kubernetes Deployment</p>
          <h1>Hello from <span class="accent">Kubernetes</span></h1>
          <p class="byline">Deployed by <span class="name">Quyet</span></p>
        </main>
      </body>
    </html>
---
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
          volumeMounts:
            - name: web-content
              mountPath: /usr/share/nginx/html/index.html
              subPath: index.html
              readOnly: true
      volumes:
        - name: web-content
          configMap:
            name: web-content
---
apiVersion: v1
kind: Service
metadata:
  name: web
  labels:
    app: web
spec:
  selector:
    app: web
  ports:
    - name: http
      port: 80
      targetPort: 80
EOF

kubectl rollout status deployment/web --timeout=180s

cat >/usr/local/bin/minikube-web-forward.sh <<'EOF'
#!/bin/bash
set -euo pipefail

HOST_PORT="30080"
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

exec "${KUBECTL_BIN}" port-forward --address 0.0.0.0 service/web "${HOST_PORT}:80"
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

curl -I "http://127.0.0.1:${HOST_PORT}" || true
curl -I "http://$(hostname -I | awk '{print $1}'):${HOST_PORT}" || true
systemctl status minikube-web-forward.service --no-pager || true

echo "EC2 bootstrap completed at $(date -Is)"
