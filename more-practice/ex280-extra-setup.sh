#!/usr/bin/env bash
# Builds the starting state for the 17 extra EX280 practice scenarios (questions in ex280-extra-questions.md)
# on a CRC (OpenShift Local) cluster. Works from Git Bash on Windows, WSL, Linux and macOS.
# Run as a cluster-admin (jobs, or: export KUBECONFIG=~/.crc/machines/crc/kubeconfig).
# Usage: ./ex280-extra-setup.sh          build everything
#        ./ex280-extra-setup.sh 4 7 11   build only these scenarios
# Local files (kustomize base, notice page) go to $EX280_DIR, default ~/ex280-extra.
set -euo pipefail

IMAGE=registry.access.redhat.com/ubi9/python-311:latest
EXTRA_DIR=${EX280_DIR:-$HOME/ex280-extra}
mkdir -p "$EXTRA_DIR"

if ! oc auth can-i '*' '*' --all-namespaces >/dev/null 2>&1; then
  echo "Log in as a cluster-admin first (jobs, or export KUBECONFIG=~/.crc/machines/crc/kubeconfig)."; exit 1
fi
DOMAIN=$(oc get ingresses.config cluster -o jsonpath='{.spec.domain}')
echo "Apps domain: $DOMAIN   Local files: $EXTRA_DIR"

SEL=("$@")
run() { [ ${#SEL[@]} -eq 0 ] && return 0; for t in "${SEL[@]}"; do [ "$t" = "$1" ] && return 0; done; return 1; }
newproj() { oc get project "$1" >/dev/null 2>&1 || oc new-project "$1" >/dev/null; echo "  project $1 ready"; }

# Simple web app: configmap page + deployment (python http.server on 8080) + service.
# $1 project  $2 app  $3 replicas  $4 page text (no double quotes)
webapp() {
  local ns=$1 app=$2 reps=$3 msg=$4
  oc apply -n "$ns" -f - >/dev/null <<YAML
apiVersion: v1
kind: ConfigMap
metadata: {name: ${app}-page, labels: {app: ${app}}}
data: {index.html: "${msg}\n"}
---
apiVersion: apps/v1
kind: Deployment
metadata: {name: ${app}, labels: {app: ${app}}}
spec:
  replicas: ${reps}
  selector: {matchLabels: {app: ${app}}}
  template:
    metadata: {labels: {app: ${app}}}
    spec:
      containers:
      - name: ${app}
        image: ${IMAGE}
        command: ["python3", "-m", "http.server", "8080", "--directory", "/data"]
        ports: [{containerPort: 8080}]
        volumeMounts: [{name: page, mountPath: /data}]
      volumes: [{name: page, configMap: {name: ${app}-page}}]
---
apiVersion: v1
kind: Service
metadata: {name: ${app}, labels: {app: ${app}}}
spec:
  selector: {app: ${app}}
  ports: [{name: http, port: 8080, targetPort: 8080}]
YAML
}

if run 1; then echo "Scenario 1: HTPasswd users (nothing to build)"
  oc get oauth cluster -o jsonpath='{range .spec.identityProviders[*]}  identity provider: {.name} ({.type}){"\n"}{end}'
fi

if run 2 || run 3; then echo "Scenarios 2-3: routes, labels and ingress"
  newproj orbit; newproj harbor; newproj canyon
  CODE="BEACON-$(( (RANDOM % 9000) + 1000 ))"
  webapp orbit satellite 1 "satellite telemetry OK"
  webapp harbor lighthouse 1 "$CODE"
  webapp canyon mesa 1 "mesa reached through an Ingress"
  webapp canyon ridge 1 "ridge"
  oc label deployment satellite -n orbit tier=gold --overwrite >/dev/null
  oc label deployment mesa -n canyon tier=gold --overwrite >/dev/null
  oc label deployment lighthouse -n harbor tier=silver --overwrite >/dev/null
  oc get route satellite -n orbit >/dev/null 2>&1 || oc expose svc satellite -n orbit >/dev/null
  oc get route lighthouse -n harbor >/dev/null 2>&1 || oc expose svc lighthouse -n harbor --hostname "beacon.$DOMAIN" >/dev/null
  oc get route ridge -n canyon >/dev/null 2>&1 || oc create route passthrough ridge -n canyon --service ridge --hostname "ridge.$DOMAIN" >/dev/null
fi

if run 4; then echo "Scenario 4: network policies"
  newproj np-web; newproj np-client; newproj np-other
  webapp np-web frontend 1 "frontend page"
  webapp np-web backend 1 "backend API"
  webapp np-web db 1 "database"
  oc get route frontend -n np-web >/dev/null 2>&1 || oc expose svc frontend -n np-web >/dev/null
  webapp np-client tester 1 "tester"
  webapp np-client visitor 1 "visitor"
  oc patch deployment tester -n np-client --type=merge -p '{"spec":{"template":{"metadata":{"labels":{"role":"tester"}}}}}' >/dev/null
  oc patch deployment visitor -n np-client --type=merge -p '{"spec":{"template":{"metadata":{"labels":{"role":"visitor"}}}}}' >/dev/null
  webapp np-other probe 1 "probe"
fi

if run 5; then echo "Scenario 5: cron jobs and jobs"
  newproj chronos
fi

if run 6; then echo "Scenario 6: application access to the Kubernetes API"
  newproj inspector; newproj inspector-target
  webapp inspector-target target 1 "target"
  CLI_IMAGE=$(oc get is cli -n openshift -o jsonpath='{.status.dockerImageRepository}' 2>/dev/null || true)
  if [ -n "$CLI_IMAGE" ]; then CLI_IMAGE="$CLI_IMAGE:latest"; else CLI_IMAGE=registry.redhat.io/openshift4/ose-cli:latest; fi
  oc apply -n inspector -f - >/dev/null <<YAML
apiVersion: apps/v1
kind: Deployment
metadata: {name: lister, labels: {app: lister}}
spec:
  replicas: 1
  selector: {matchLabels: {app: lister}}
  template:
    metadata: {labels: {app: lister}}
    spec:
      containers:
      - name: lister
        image: ${CLI_IMAGE}
        command: ["/bin/bash", "-c"]
        args:
        - |
          while true; do
            echo "=== \$(date) pods in inspector"; oc get pods -n inspector 2>&1
            echo "=== pods in inspector-target"; oc get pods -n inspector-target 2>&1
            sleep 15
          done
YAML
fi

if run 7; then echo "Scenario 7: Helm chart repository"
  if ! command -v helm >/dev/null 2>&1; then
    echo "  SKIPPED: the helm CLI is not installed. Get it from the cluster: oc get consoleclidownloads helm-download-links -o jsonpath='{.spec.links[*].href}'"
  else
    newproj helm-repo
    B="$EXTRA_DIR/helm-build"; rm -rf "$B"; mkdir -p "$B/out"
    for v in 1.0.0 1.1.0; do
      C="$B/$v/ex280-web"; mkdir -p "$C/templates"
      cat > "$C/Chart.yaml" <<EOF
apiVersion: v2
name: ex280-web
description: Small web page for EX280 Helm practice
type: application
version: $v
appVersion: "$v"
EOF
      cat > "$C/values.yaml" <<EOF
replicaCount: 1
message: "Hello from ex280-web"
image: $IMAGE
EOF
      cat > "$C/templates/configmap.yaml" <<'EOF'
apiVersion: v1
kind: ConfigMap
metadata:
  name: {{ .Release.Name }}-page
data:
  index.html: |
    {{ .Values.message }} (chart {{ .Chart.Version }})
EOF
      cat > "$C/templates/deployment.yaml" <<'EOF'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: {{ .Release.Name }}
  labels:
    app: {{ .Release.Name }}
    helm.sh/chart: {{ .Chart.Name }}-{{ .Chart.Version }}
spec:
  replicas: {{ .Values.replicaCount }}
  selector:
    matchLabels:
      app: {{ .Release.Name }}
  template:
    metadata:
      labels:
        app: {{ .Release.Name }}
      annotations:
        checksum/page: {{ printf "%s-%s" .Values.message .Chart.Version | sha256sum }}
    spec:
      containers:
      - name: web
        image: {{ .Values.image }}
        command: ["python3", "-m", "http.server", "8080", "--directory", "/data"]
        ports:
        - containerPort: 8080
        volumeMounts:
        - name: page
          mountPath: /data
      volumes:
      - name: page
        configMap:
          name: {{ .Release.Name }}-page
EOF
      cat > "$C/templates/service.yaml" <<'EOF'
apiVersion: v1
kind: Service
metadata:
  name: {{ .Release.Name }}
spec:
  selector:
    app: {{ .Release.Name }}
  ports:
  - name: http
    port: 8080
    targetPort: 8080
EOF
      cat > "$C/templates/route.yaml" <<'EOF'
apiVersion: route.openshift.io/v1
kind: Route
metadata:
  name: {{ .Release.Name }}
spec:
  to:
    kind: Service
    name: {{ .Release.Name }}
  port:
    targetPort: http
EOF
      (cd "$B/$v" && helm package ex280-web -d ../out >/dev/null)
    done
    (cd "$B/out" && helm repo index . >/dev/null && \
      oc create configmap charts -n helm-repo --from-file=. --dry-run=client -o yaml | oc apply -n helm-repo -f - >/dev/null)
    oc apply -n helm-repo -f - >/dev/null <<YAML
apiVersion: apps/v1
kind: Deployment
metadata: {name: charts, labels: {app: charts}}
spec:
  replicas: 1
  selector: {matchLabels: {app: charts}}
  template:
    metadata: {labels: {app: charts}}
    spec:
      containers:
      - name: charts
        image: ${IMAGE}
        command: ["python3", "-m", "http.server", "8080", "--directory", "/charts"]
        ports: [{containerPort: 8080}]
        volumeMounts: [{name: charts, mountPath: /charts}]
      volumes: [{name: charts, configMap: {name: charts}}]
---
apiVersion: v1
kind: Service
metadata: {name: charts}
spec:
  selector: {app: charts}
  ports: [{name: http, port: 8080, targetPort: 8080}]
YAML
    oc rollout restart deployment/charts -n helm-repo >/dev/null
    oc get route charts -n helm-repo >/dev/null 2>&1 || oc expose svc charts -n helm-repo --hostname "charts.$DOMAIN" >/dev/null
    echo "  chart repo: http://charts.$DOMAIN (charts ex280-web 1.0.0 and 1.1.0)"
  fi
fi

if run 8; then echo "Scenario 8: OpenShift template quote-app in project openshift"
  oc apply -n openshift -f - >/dev/null <<'YAML'
apiVersion: template.openshift.io/v1
kind: Template
metadata:
  name: quote-app
  annotations:
    description: "Serves one quote on a web page. EX280 practice template."
    tags: "ex280,quickstart"
labels:
  template: quote-app
parameters:
- name: APP_NAME
  description: Name used for every object
  required: true
- name: QUOTE
  description: Text shown on the page
  value: "Keep calm and oc describe"
- name: REPLICAS
  description: Number of pods
  value: "1"
objects:
- apiVersion: v1
  kind: ConfigMap
  metadata:
    name: ${APP_NAME}-page
  data:
    index.html: "${QUOTE}\n"
- apiVersion: apps/v1
  kind: Deployment
  metadata:
    name: ${APP_NAME}
    labels: {app: "${APP_NAME}"}
  spec:
    replicas: ${{REPLICAS}}
    selector: {matchLabels: {app: "${APP_NAME}"}}
    template:
      metadata: {labels: {app: "${APP_NAME}"}}
      spec:
        containers:
        - name: web
          image: registry.access.redhat.com/ubi9/python-311:latest
          command: ["python3", "-m", "http.server", "8080", "--directory", "/data"]
          ports: [{containerPort: 8080}]
          volumeMounts: [{name: page, mountPath: /data}]
        volumes: [{name: page, configMap: {name: "${APP_NAME}-page"}}]
- apiVersion: v1
  kind: Service
  metadata:
    name: ${APP_NAME}
  spec:
    selector: {app: "${APP_NAME}"}
    ports: [{name: http, port: 8080, targetPort: 8080}]
- apiVersion: route.openshift.io/v1
  kind: Route
  metadata:
    name: ${APP_NAME}
  spec:
    to: {kind: Service, name: "${APP_NAME}"}
YAML
fi

if run 9; then echo "Scenario 9: project template (nothing to build)"; fi

if run 10; then echo "Scenario 10: Kustomize base in $EXTRA_DIR/kustomize/base"
  K="$EXTRA_DIR/kustomize/base"; mkdir -p "$K"
  cat > "$K/kustomization.yaml" <<'EOF'
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization
resources:
- deployment.yaml
- service.yaml
configMapGenerator:
- name: catalog-page
  files:
  - index.html
EOF
  echo "catalog BASE" > "$K/index.html"
  cat > "$K/deployment.yaml" <<EOF
apiVersion: apps/v1
kind: Deployment
metadata:
  name: catalog
  labels:
    app: catalog
spec:
  replicas: 1
  selector:
    matchLabels:
      app: catalog
  template:
    metadata:
      labels:
        app: catalog
    spec:
      containers:
      - name: catalog
        image: $IMAGE
        command: ["python3", "-m", "http.server", "8080", "--directory", "/data"]
        ports:
        - containerPort: 8080
        volumeMounts:
        - name: page
          mountPath: /data
      volumes:
      - name: page
        configMap:
          name: catalog-page
EOF
  cat > "$K/service.yaml" <<'EOF'
apiVersion: v1
kind: Service
metadata:
  name: catalog
spec:
  selector:
    app: catalog
  ports:
  - name: http
    port: 8080
    targetPort: 8080
EOF
fi

if run 11; then echo "Scenario 11: vault (HTTPS app waiting for a certificate)"
  newproj vault
  oc apply -n vault -f - >/dev/null <<YAML
apiVersion: v1
kind: ConfigMap
metadata: {name: vault-page}
data: {index.html: "vault: TLS all the way to the pod\n"}
---
apiVersion: apps/v1
kind: Deployment
metadata: {name: vault, labels: {app: vault}}
spec:
  replicas: 1
  selector: {matchLabels: {app: vault}}
  template:
    metadata: {labels: {app: vault}}
    spec:
      containers:
      - name: vault
        image: ${IMAGE}
        command: ["python3", "-c"]
        args:
        - |
          import http.server, ssl, os
          os.chdir("/data")
          s = http.server.HTTPServer(("", 8443), http.server.SimpleHTTPRequestHandler)
          c = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
          c.load_cert_chain("/certs/tls.crt", "/certs/tls.key")
          s.socket = c.wrap_socket(s.socket, server_side=True)
          s.serve_forever()
        ports: [{containerPort: 8443}]
        volumeMounts:
        - {name: page, mountPath: /data}
        - {name: certs, mountPath: /certs, readOnly: true}
      volumes:
      - {name: page, configMap: {name: vault-page}}
      - {name: certs, secret: {secretName: vault-tls}}
---
apiVersion: v1
kind: Service
metadata: {name: vault, labels: {app: vault}}
spec:
  selector: {app: vault}
  ports: [{name: https, port: 8443, targetPort: 8443}]
YAML
fi

if run 12; then echo "Scenario 12: fortune (plain TCP app on port 9000)"
  newproj tcp-apps
  oc apply -n tcp-apps -f - >/dev/null <<YAML
apiVersion: apps/v1
kind: Deployment
metadata: {name: fortune, labels: {app: fortune}}
spec:
  replicas: 1
  selector: {matchLabels: {app: fortune}}
  template:
    metadata: {labels: {app: fortune}}
    spec:
      containers:
      - name: fortune
        image: ${IMAGE}
        command: ["python3", "-c"]
        args:
        - |
          import socketserver
          class H(socketserver.BaseRequestHandler):
              def handle(self):
                  self.request.sendall(b"fortune: you will pass EX280\n")
          socketserver.TCPServer.allow_reuse_address = True
          socketserver.TCPServer(("", 9000), H).serve_forever()
        ports: [{containerPort: 9000, protocol: TCP}]
YAML
fi

if run 13; then echo "Scenario 13: projects for the cluster resource quota"
  newproj blue-web; newproj blue-db
fi

if run 14; then echo "Scenario 14: operator (nothing to build; needs internet access from CRC)"
  oc get packagemanifests -n openshift-marketplace file-integrity-operator >/dev/null 2>&1 \
    && echo "  file-integrity-operator is in the catalog" \
    || echo "  WARNING: file-integrity-operator not found in the catalog (is the marketplace running? oc get catalogsource -n openshift-marketplace)"
fi

if run 15; then echo "Scenario 15: shop (broken in three places)"
  newproj market
  oc apply -n market -f - >/dev/null <<YAML
apiVersion: v1
kind: ConfigMap
metadata: {name: shop-page}
data: {index.html: "shop is open\n"}
---
apiVersion: apps/v1
kind: Deployment
metadata: {name: shop, labels: {app: shop}}
spec:
  replicas: 1
  selector: {matchLabels: {app: shop}}
  template:
    metadata: {labels: {app: shop}}
    spec:
      containers:
      - name: shop
        image: registry.access.redhat.com/ubi9/python-311:latst
        command: ["python3", "-m", "http.server", "8080", "--directory", "/data"]
        ports: [{containerPort: 8080}]
        readinessProbe:
          httpGet: {path: /healthz, port: 8080}
          periodSeconds: 5
        volumeMounts: [{name: page, mountPath: /data}]
      volumes: [{name: page, configMap: {name: shop-page}}]
---
apiVersion: v1
kind: Service
metadata: {name: shop, labels: {app: shop}}
spec:
  selector: {app: shop}
  ports: [{name: http, port: 8080, targetPort: 8081}]
YAML
  oc get route shop -n market >/dev/null 2>&1 || oc expose svc shop -n market >/dev/null
  oc annotate namespace market ex280/shop-uid="$(oc get deployment shop -n market -o jsonpath='{.metadata.uid}')" --overwrite >/dev/null
fi

if run 16; then echo "Scenario 16: steady (needs a digest, probes and resources)"
  newproj reliable
  webapp reliable steady 1 "steady as she goes"
  oc get route steady -n reliable >/dev/null 2>&1 || oc expose svc steady -n reliable >/dev/null
fi

if run 17; then echo "Scenario 17: notice (needs a configmap volume and a secret)"
  newproj configs
  mkdir -p "$EXTRA_DIR/notice"
  echo "Notice board: the EX280 exam is 3 hours, read every task twice." > "$EXTRA_DIR/notice/index.html"
  oc apply -n configs -f - >/dev/null <<YAML
apiVersion: apps/v1
kind: Deployment
metadata: {name: notice, labels: {app: notice}}
spec:
  replicas: 1
  selector: {matchLabels: {app: notice}}
  template:
    metadata: {labels: {app: notice}}
    spec:
      containers:
      - name: notice
        image: ${IMAGE}
        command: ["python3", "-m", "http.server", "8080", "--directory", "/site"]
        ports: [{containerPort: 8080}]
---
apiVersion: v1
kind: Service
metadata: {name: notice, labels: {app: notice}}
spec:
  selector: {app: notice}
  ports: [{name: http, port: 8080, targetPort: 8080}]
YAML
  oc get route notice -n configs >/dev/null 2>&1 || oc expose svc notice -n configs >/dev/null
fi

oc project default >/dev/null 2>&1 || true
echo
echo "Done. Image pulls take a few minutes the first time. Questions: ex280-extra-questions.md"
echo "Grade with: ./ex280-extra-grade.sh   (or e.g. ./ex280-extra-grade.sh 4 7)"
