#!/usr/bin/env bash
# Checks your answers to the 16 tasks in "ex280_v410_model exam/Questions.txt" on CRC.
# Run as a cluster-admin (jobs after task 2, or: export KUBECONFIG=~/.crc/machines/crc/kubeconfig).
# Usage: ./ex280-crc-grade.sh            all tasks
#        ./ex280-crc-grade.sh 5 6 10     only these tasks
set -uo pipefail
DOMAIN=$(oc get ingresses.config cluster -o jsonpath='{.spec.domain}' 2>/dev/null)
API=$(oc whoami --show-server 2>/dev/null)
[ -z "$DOMAIN" ] && { echo "Cannot read the cluster. Log in as a cluster-admin first."; exit 1; }
PASS=0; FAIL=0
ok()  { echo "  PASS  $1"; PASS=$((PASS+1)); }
bad() { echo "  FAIL  $1"; FAIL=$((FAIL+1)); }
chk() { local d=$1; shift; if "$@" >/dev/null 2>&1; then ok "$d"; else bad "$d"; fi; }
not() { ! "$@"; }
eq()  { [ "$1" = "$2" ]; }
jp()  { oc get "$@" 2>/dev/null; }
can() { [ "$(oc auth can-i "$@" 2>/dev/null)" = yes ]; }
AUTH="--as-group=system:authenticated --as-group=system:authenticated:oauth"
login() { local kc; kc=$(mktemp); oc login --kubeconfig="$kc" -u "$1" -p "$2" "$API" --insecure-skip-tls-verify >/dev/null 2>&1; local r=$?; rm -f "$kc"; return $r; }
web() { curl -sk --max-time 10 "$1" 2>/dev/null; }
webok() { [ -n "$(web "$1")" ] && [ "$(curl -sk -o /dev/null -w '%{http_code}' --max-time 10 "$1")" = 200 ]; }
want() { [ $# -eq 0 ] && return 0; for t in "${SEL[@]}"; do [ "$t" = "$1" ] && return 0; done; return 1; }
SEL=("$@"); run() { [ ${#SEL[@]} -eq 0 ] && return 0; want "$1"; }

if run 1; then echo "Task 1  HTPasswd identity provider"
  chk "IdP ex280-htpasswd uses secret ex280-idp-secret" eq "$(jp oauth cluster -o jsonpath='{.spec.identityProviders[?(@.name=="ex280-htpasswd")].htpasswd.fileData.name}')" ex280-idp-secret
  chk "secret ex280-idp-secret in openshift-config" jp secret ex280-idp-secret -n openshift-config
  for up in armstrong:indionce collins:veraster aldrin:roonkere jobs:sestiver wozniak:glegunge; do
    chk "login ${up%%:*}" login "${up%%:*}" "${up#*:}"; done
fi
if run 2; then echo "Task 2  Cluster permissions"
  chk "jobs is cluster-admin" can '*' '*' --all-namespaces --as=jobs
  chk "wozniak can create projects" can create projectrequests --as=wozniak $AUTH
  chk "wozniak is not cluster-admin" not can '*' '*' --all-namespaces --as=wozniak $AUTH
  chk "armstrong cannot create projects" not can create projectrequests --as=armstrong $AUTH
  chk "kubeadmin secret removed from kube-system" not jp secret kubeadmin -n kube-system
  KAPW=$(crc console --credentials 2>/dev/null | sed -n "s/.*-u kubeadmin -p \([^ ]*\).*/\1/p")
  if [ -n "$KAPW" ]; then chk "kubeadmin can no longer log in" not login kubeadmin "$KAPW"; fi
fi
if run 3; then echo "Task 3  Project permissions"
  for p in apollo manhattan gemini bluebook titan; do chk "project $p exists" jp project $p; done
  chk "armstrong admin in apollo" can create rolebindings -n apollo --as=armstrong $AUTH
  chk "armstrong admin in gemini" can create rolebindings -n gemini --as=armstrong $AUTH
  chk "wozniak can view titan" can get pods -n titan --as=wozniak $AUTH
  chk "wozniak cannot edit titan" not can create deployments -n titan --as=wozniak $AUTH
  chk "wozniak cannot delete titan" not can delete project titan --as=wozniak $AUTH
fi
if run 4; then echo "Task 4  Groups"
  chk "armstrong in commander" eval "jp group commander -o jsonpath='{.users}' | grep -qw armstrong"
  chk "collins in pilot" eval "jp group pilot -o jsonpath='{.users}' | grep -qw collins"
  chk "aldrin in pilot" eval "jp group pilot -o jsonpath='{.users}' | grep -qw aldrin"
  chk "commander can edit apollo" can create deployments -n apollo --as=nobody --as-group=commander
  chk "pilot can view apollo" can get pods -n apollo --as=nobody --as-group=pilot
  chk "pilot cannot edit apollo" not can create deployments -n apollo --as=nobody --as-group=pilot
fi
if run 5; then echo "Task 5  Quota ex280-quota in manhattan"
  H=$(jp resourcequota ex280-quota -n manhattan -o jsonpath='{.spec.hard}')
  chk "memory 1Gi" eval "echo '$H' | grep -Eq '\"(limits\\.|requests\\.)?memory\":\"1Gi\"'"
  chk "cpu 2"      eval "echo '$H' | grep -Eq '\"(limits\\.|requests\\.)?cpu\":\"2\"'"
  chk "replicationcontrollers 3" eval "echo '$H' | grep -q '\"replicationcontrollers\":\"3\"'"
  chk "pods 3"     eval "echo '$H' | grep -q '\"pods\":\"3\"'"
  chk "services 6" eval "echo '$H' | grep -q '\"services\":\"6\"'"
fi
if run 6; then echo "Task 6  LimitRange ex280-limits in bluebook"
  L="jp limitrange ex280-limits -n bluebook -o jsonpath"
  chk "Pod memory 5Mi-300Mi" eq "$($L='{.spec.limits[?(@.type=="Pod")].min.memory}-{.spec.limits[?(@.type=="Pod")].max.memory}')" 5Mi-300Mi
  chk "Pod cpu 10m-500m"     eq "$($L='{.spec.limits[?(@.type=="Pod")].min.cpu}-{.spec.limits[?(@.type=="Pod")].max.cpu}')" 10m-500m
  chk "Container memory 5Mi-300Mi" eq "$($L='{.spec.limits[?(@.type=="Container")].min.memory}-{.spec.limits[?(@.type=="Container")].max.memory}')" 5Mi-300Mi
  chk "Container cpu 10m-500m"     eq "$($L='{.spec.limits[?(@.type=="Container")].min.cpu}-{.spec.limits[?(@.type=="Container")].max.cpu}')" 10m-500m
  chk "Container defaultRequest 100Mi/100m" eq "$($L='{.spec.limits[?(@.type=="Container")].defaultRequest.memory}/{.spec.limits[?(@.type=="Container")].defaultRequest.cpu}')" 100Mi/100m
fi
if run 7; then echo "Task 7  rocky"
  chk "http://rocky.$DOMAIN gives output" webok "http://rocky.$DOMAIN"
  chk "node has no key1 taint" not eval "oc get nodes -o jsonpath='{.items[*].spec.taints[*].key}' | grep -qw key1"
fi
if run 8; then echo "Task 8  minion"
  chk "5 ready replicas" eq "$(jp deployment minion -n gru -o jsonpath='{.status.readyReplicas}')" 5
fi
if run 9; then echo "Task 9  hydra autoscaling"
  chk "HPA min 6 max 9" eq "$(jp hpa hydra -n lerna -o jsonpath='{.spec.minReplicas}-{.spec.maxReplicas}')" 6-9
  chk "HPA target 60% CPU" eq "$(jp hpa hydra -n lerna -o jsonpath='{.spec.metrics[0].resource.target.averageUtilization}')" 60
  chk "cpu request 25m / limit 100m" eq "$(jp deployment hydra -n lerna -o jsonpath='{.spec.template.spec.containers[0].resources.requests.cpu}/{.spec.template.spec.containers[0].resources.limits.cpu}')" 25m/100m
fi
if run 10; then echo "Task 10 oxcart secure route"
  chk "route oxcart host classified.$DOMAIN" eq "$(jp route oxcart -n area51 -o jsonpath='{.spec.host}')" "classified.$DOMAIN"
  chk "route uses TLS edge" eq "$(jp route oxcart -n area51 -o jsonpath='{.spec.tls.termination}')" edge
  chk "cert subject has O=CIA, CN=classified.$DOMAIN" eval "jp route oxcart -n area51 -o jsonpath='{.spec.tls.certificate}' | openssl x509 -noout -subject | grep -q 'CIA.*classified.$DOMAIN'"
  chk "cert is CA-signed (issuer differs from subject)" eval "jp route oxcart -n area51 -o jsonpath='{.spec.tls.certificate}' | openssl x509 -noout -subject -issuer | sed 's/^[a-z]*=//' | uniq | [ \$(wc -l) -eq 2 ]"
  chk "https://classified.$DOMAIN gives output" webok "https://classified.$DOMAIN"
  chk "http://classified.$DOMAIN does not" not webok "http://classified.$DOMAIN"
fi
if run 11; then echo "Task 11 secret magic"
  chk "decoder_ring value correct" eq "$(jp secret magic -n math -o jsonpath='{.data.decoder_ring}' | base64 -d)" "XpWy9KdcP3Tr9FFHGQgZgVRCKukQdrQsbcl0c2ZYhDk="
fi
if run 12; then echo "Task 12 qed uses the secret"
  chk "DECODER_RING comes from secret magic" eval "jp deployment qed -n math -o yaml | grep -q 'name: magic'"
  chk "output no longer says Sorry" eval "web http://qed-math.$DOMAIN | grep -q configured && ! web http://qed-math.$DOMAIN | grep -q Sorry"
fi
if run 13; then echo "Task 13 service account"
  chk "ex280sa exists" jp sa ex280sa -n apples
  chk "ex280sa can use SCC anyuid" can use scc/anyuid --as=system:serviceaccount:apples:ex280sa
fi
if run 14; then echo "Task 14 oranges"
  chk "uses ex280sa" eq "$(jp deployment oranges -n apples -o jsonpath='{.spec.template.spec.serviceAccountName}')" ex280sa
  chk "produces output" webok "http://oranges-apples.$DOMAIN"
fi
if run 15; then echo "Task 15 voyager"
  chk "nodeSelector unchanged (star=trek)" eq "$(jp deployment voyager -n pathfinder -o jsonpath='{.spec.template.spec.nodeSelector.star}')" trek
  chk "produces output" webok "http://voyager-pathfinder.$DOMAIN"
fi
if run 16; then echo "Task 16 atlas"
  chk "still reads configmap nasa" eval "jp deployment atlas -n mercury -o yaml | grep -q 'name: nasa'"
  chk "produces output" webok "http://atlas-mercury.$DOMAIN"
fi
echo; echo "Score: $PASS passed, $FAIL failed"
