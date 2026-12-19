#!/usr/bin/env bash
# Builds the "broken" practice apps for EX280 tasks 7-16 on a CRC (OpenShift Local) cluster.
# Adapted from github.com/akiilhan/ex280-1 (which only targets the Red Hat ROL lab).
# Run on your laptop after: eval $(crc oc-env); oc login -u kubeadmin ... https://api.crc.testing:6443
# Usage: ./ex280-crc-setup.sh            (default)
#        ./ex280-crc-setup.sh --taint    (also taint the node, like the real exam's task 7;
#                                         remove the taint soon, CRC has only one node)
set -euo pipefail

IMAGE=registry.access.redhat.com/ubi9/python-311:latest
TAINT=no
[ "${1:-}" = "--taint" ] && TAINT=yes

if ! oc auth can-i '*' '*' --all-namespaces >/dev/null 2>&1; then
  echo "Log in as kubeadmin (cluster-admin) first:  oc login -u kubeadmin https://api.crc.testing:6443"; exit 1
fi
NODE=$(oc get nodes -o jsonpath='{.items[0].metadata.name}')
DOMAIN=$(oc get ingresses.config cluster -o jsonpath='{.spec.domain}')
echo "Node: $NODE   Apps domain: $DOMAIN"

newproj() { oc get project "$1" >/dev/null 2>&1 || oc new-project "$1" >/dev/null; echo "project $1 ready"; }

# A deployment + service serving a one-line page with python's http.server on 8080.
# $1 project  $2 app  $3 replicas  $4 extra pod-spec yaml (indented 6)  $5 extra container yaml (indented 8)  $6 command
web() {
  local ns=$1 app=$2 reps=$3 podx=$4 ctrx=$5 cmd=$6
  oc apply -n "$ns" -f - <<YAML
apiVersion: v1
kind: ConfigMap
metadata: {name: ${app}-page}
data: {index.html: "Hello from ${app} in ${ns}\n"}
---
apiVersion: apps/v1
kind: Deployment
metadata: {name: ${app}, labels: {app: ${app}}}
spec:
  replicas: ${reps}
  selector: {matchLabels: {deployment: ${app}}}
  template:
    metadata: {labels: {deployment: ${app}, app: ${app}}}
    spec:
${podx}
      containers:
      - name: ${app}
        image: ${IMAGE}
        command: ["/bin/sh","-c"]
        args: ["${cmd}"]
        ports: [{containerPort: 8080}]
${ctrx}
        volumeMounts: [{name: page, mountPath: /data}]
      volumes: [{name: page, configMap: {name: ${app}-page}}]
---
apiVersion: v1
kind: Service
metadata: {name: ${app}, labels: {app: ${app}}}
spec:
  selector: {deployment: ${app}}
  ports: [{name: http, port: 8080, targetPort: 8080}]
YAML
}
SERVE='python3 -m http.server 8080 --directory /data'

# Task 7: rocky in bullwinkle. Fault: scaled to 0, no route (and optionally a node taint).
newproj bullwinkle
if [ "$TAINT" = yes ]; then oc adm taint node "$NODE" key1=value1:NoSchedule --overwrite; fi
web bullwinkle rocky 0 "" "" "$SERVE"

# Task 8: minion in gru, 1 replica.
newproj gru
web gru minion 1 "" "" "$SERVE"
oc expose svc minion -n gru >/dev/null 2>&1 || true

# Task 9: hydra in lerna, no resources set.
newproj lerna
web lerna hydra 1 "" "" "$SERVE"
oc expose svc hydra -n lerna >/dev/null 2>&1 || true

# Task 10: oxcart in area51, plain http route that must become an edge route.
newproj area51
web area51 oxcart 1 "" "" "$SERVE"
oc expose svc oxcart -n area51 >/dev/null 2>&1 || true

# Tasks 11-12: qed in math prints "Sorry" until DECODER_RING is set from secret magic.
newproj math
QED='if [ -n \"$DECODER_RING\" ]; then echo \"qed is configured. Decoder ring: $DECODER_RING\" > /tmp/index.html; else echo \"Sorry, application is not configured correctly.\" > /tmp/index.html; fi; python3 -m http.server 8080 --directory /tmp'
web math qed 1 "" "" "$QED"
oc expose svc qed -n math >/dev/null 2>&1 || true

# Tasks 13-14: oranges in apples. Faults: wants to run as root (needs anyuid SA), service selector typo.
newproj apples
web apples oranges 1 "      securityContext: {runAsUser: 0}" "" "$SERVE"
oc patch svc oranges -n apples --type=merge -p '{"spec":{"selector":{"deployment":"orange"}}}'
oc expose svc oranges -n apples >/dev/null 2>&1 || true

# Task 15: voyager in pathfinder. Fault: nodeSelector star=trek, node labelled star=trick.
newproj pathfinder
oc label node "$NODE" star=trick --overwrite
web pathfinder voyager 1 "      nodeSelector: {star: trek}" "" "$SERVE"
oc expose svc voyager -n pathfinder >/dev/null 2>&1 || true

# Task 16: atlas in mercury. Fault: requests 80Gi memory. Output comes from configmap nasa.
newproj mercury
oc create configmap nasa -n mercury --from-literal=RESPONSE="Hello from atlas, greetings from NASA" --dry-run=client -o yaml | oc apply -f -
ATLAS='echo \"$RESPONSE\" > /tmp/index.html; python3 -m http.server 8080 --directory /tmp'
web mercury atlas 1 "" "        env: [{name: RESPONSE, valueFrom: {configMapKeyRef: {name: nasa, key: RESPONSE}}}]
        resources: {requests: {memory: 80Gi}}" "$ATLAS"
oc expose svc atlas -n mercury >/dev/null 2>&1 || true

oc project default >/dev/null
echo
echo "Done. Projects:"
oc get projects | grep -E 'bullwinkle|gru|lerna|area51|math|apples|pathfinder|mercury'
echo
echo "Replace domainXX.example.com in the questions with: $DOMAIN"
echo "Image pulls can take a few minutes the first time. Start the exam with tasks 1-6, then 7-16."
