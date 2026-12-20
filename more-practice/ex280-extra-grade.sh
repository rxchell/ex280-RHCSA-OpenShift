#!/usr/bin/env bash
# Checks your answers to the 17 scenarios in ex280-extra-questions.md on CRC.
# Run as a cluster-admin (jobs, or: export KUBECONFIG=~/.crc/machines/crc/kubeconfig),
# from the same shell you used for the tasks (scenario 2 checks files in $EX280_DIR, default ~/ex280-extra).
# Usage: ./ex280-extra-grade.sh          all scenarios (14u, the operator uninstall, only when named)
#        ./ex280-extra-grade.sh 4 7 14u  only these
set -uo pipefail
DOMAIN=$(oc get ingresses.config cluster -o jsonpath='{.spec.domain}' 2>/dev/null)
API=$(oc whoami --show-server 2>/dev/null)
EXTRA_DIR=${EX280_DIR:-$HOME/ex280-extra}
[ -z "$DOMAIN" ] && { echo "Cannot read the cluster. Log in as a cluster-admin first."; exit 1; }
PASS=0; FAIL=0
ok()  { echo "  PASS  $1"; PASS=$((PASS+1)); }
bad() { echo "  FAIL  $1"; FAIL=$((FAIL+1)); }
chk() { local d=$1; shift; if "$@" >/dev/null 2>&1; then ok "$d"; else bad "$d"; fi; }
not() { ! "$@"; }
eq()  { [ "$1" = "$2" ]; }
has() { printf '%s' "$1" | grep -q -- "$2"; }
jp()  { oc get "$@" 2>/dev/null; }
can() { [ "$(oc auth can-i "$@" 2>/dev/null)" = yes ]; }
login() { local kc; kc=$(mktemp); oc login --kubeconfig="$kc" -u "$1" -p "$2" "$API" --insecure-skip-tls-verify >/dev/null 2>&1; local r=$?; rm -f "$kc"; return $r; }
web() { curl -sk --max-time 10 "$1" 2>/dev/null; }
webok() { [ "$(curl -sk -o /dev/null -w '%{http_code}' --max-time 10 "$1")" = 200 ]; }
# HTTP status code of a request made from inside a pod of a deployment (000 = blocked / no answer).
# MSYS_NO_PATHCONV stops Git Bash rewriting container paths when it calls oc.exe.
from() { MSYS_NO_PATHCONV=1 oc exec -n "$1" "deploy/$2" -- curl -s -o /dev/null -w '%{http_code}' --max-time 4 "$3" 2>/dev/null; }
reach()   { [ "$(from "$@")" = 200 ]; }
noreach() { local c; c=$(from "$@"); [ -n "$c" ] && [ "$c" != 200 ]; }
SEL=("$@")
run() { if [ ${#SEL[@]} -eq 0 ]; then [ "$1" != 14u ]; return; fi; for t in "${SEL[@]}"; do [ "$t" = "$1" ] && return 0; done; return 1; }

if run 1; then echo "Scenario 1  HTPasswd users"
  chk "ripley can log in (nostromo)" login ripley nostromo
  chk "hicks can log in with new password (marines)" login hicks marines
  chk "hicks old password (sulaco) refused" not login hicks sulaco
  chk "bishop cannot log in" not login bishop synthetic
  chk "user bishop deleted" not jp user bishop
  chk "identity for bishop deleted" not eval "oc get identity -o name | grep -q ':bishop$'"
  chk "jobs still logs in (existing users kept)" login jobs sestiver
  SECRETS=$(jp oauth cluster -o jsonpath='{.spec.identityProviders[?(@.type=="HTPasswd")].htpasswd.fileData.name}')
  INFILE=no; for s in $SECRETS; do jp secret "$s" -n openshift-config -o jsonpath='{.data.htpasswd}' | base64 -d | grep -q '^bishop:' && INFILE=yes; done
  chk "bishop removed from the htpasswd secret" eq "$INFILE" no
  chk "ripley has edit in project orbit" can create deployments -n orbit --as=ripley --as-group=system:authenticated
fi

if run 2; then echo "Scenario 2  Finding routes and labels"
  CODE=$(jp configmap lighthouse-page -n harbor -o jsonpath='{.data.index\.html}' | tr -d '\n')
  chk "configmap beacon-answer: namespace=harbor" eq "$(jp configmap beacon-answer -n canyon -o jsonpath='{.data.namespace}')" harbor
  chk "configmap beacon-answer: code=$CODE" eq "$(jp configmap beacon-answer -n canyon -o jsonpath='{.data.code}')" "$CODE"
  F="$EXTRA_DIR/routes.txt"
  chk "routes.txt exists" test -s "$F"
  chk "routes.txt has columns NAMESPACE NAME HOST TERMINATION" eval "head -1 '$F' | grep -q 'NAMESPACE.*NAME.*HOST.*TERMINATION'"
  chk "routes.txt lists every namespace (console and beacon)" eval "grep -q 'console-openshift-console' '$F' && grep -q 'beacon.$DOMAIN' '$F'"
  F="$EXTRA_DIR/passthrough.txt"
  chk "passthrough.txt has canyon/ridge" grep -qx 'canyon/ridge' "$F"
  chk "passthrough.txt has openshift-authentication/oauth-openshift" grep -qx 'openshift-authentication/oauth-openshift' "$F"
  chk "passthrough.txt has only passthrough routes" eq "$(grep -c . "$F" 2>/dev/null)" "$(oc get route -A -o jsonpath='{range .items[?(@.spec.tls.termination=="passthrough")]}{.metadata.name}{"\n"}{end}' | grep -c .)"
  chk "tier=gold satellite has 2 replicas" eq "$(jp deployment satellite -n orbit -o jsonpath='{.spec.replicas}')" 2
  chk "tier=gold mesa has 2 replicas" eq "$(jp deployment mesa -n canyon -o jsonpath='{.spec.replicas}')" 2
  chk "tier=silver lighthouse untouched (1)" eq "$(jp deployment lighthouse -n harbor -o jsonpath='{.spec.replicas}')" 1
fi

if run 3; then echo "Scenario 3  Ingress"
  chk "ingress mesa host mesa.$DOMAIN" eq "$(jp ingress mesa -n canyon -o jsonpath='{.spec.rules[0].host}')" "mesa.$DOMAIN"
  chk "OpenShift made a route from the ingress" eval "oc get route -n canyon -o jsonpath='{.items[*].metadata.ownerReferences[*].kind}' | grep -qw Ingress"
  chk "http://mesa.$DOMAIN gives output" webok "http://mesa.$DOMAIN"
fi

if run 4; then echo "Scenario 4  Network policies"
  chk "policy deny-all selects every pod" eq "$(jp networkpolicy deny-all -n np-web -o jsonpath='{.spec.podSelector}')" "{}"
  chk "router reaches frontend (http://frontend-np-web.$DOMAIN)" webok "http://frontend-np-web.$DOMAIN"
  chk "frontend -> backend allowed" reach np-web frontend http://backend.np-web.svc:8080
  chk "db -> backend blocked" noreach np-web db http://backend.np-web.svc:8080
  chk "other namespace -> backend blocked" noreach np-other probe http://backend.np-web.svc:8080
  chk "np-client labelled team=qa" eq "$(jp namespace np-client -o jsonpath='{.metadata.labels.team}')" qa
  chk "tester (role=tester, team=qa) -> db allowed" reach np-client tester http://db.np-web.svc:8080
  chk "visitor (team=qa, not tester) -> db blocked" noreach np-client visitor http://db.np-web.svc:8080
  chk "other namespace -> db blocked" noreach np-other probe http://db.np-web.svc:8080
  chk "frontend -> db blocked" noreach np-web frontend http://db.np-web.svc:8080
  chk "nothing reaches frontend except the router" noreach np-other probe http://frontend.np-web.svc:8080
fi

if run 5; then echo "Scenario 5  Cron job and job"
  CJ="jp cronjob report -n chronos -o jsonpath"
  chk "cronjob report: schedule '5 4 * * *'" eq "$($CJ='{.spec.schedule}')" "5 4 * * *"
  chk "cronjob report: image ubi-minimal" eval "$CJ='{.spec.jobTemplate.spec.template.spec.containers[0].image}' | grep -q ubi9/ubi-minimal"
  chk "cronjob report: service account reporter" eq "$($CJ='{.spec.jobTemplate.spec.template.spec.serviceAccountName}')" reporter
  chk "cronjob report: keeps 3 successful / 1 failed jobs" eq "$($CJ='{.spec.successfulJobsHistoryLimit}/{.spec.failedJobsHistoryLimit}')" 3/1
  chk "job report-manual succeeded" eq "$(jp job report-manual -n chronos -o jsonpath='{.status.succeeded}')" 1
  chk "job report-manual printed 'report complete'" eval "oc logs job/report-manual -n chronos | grep -q 'report complete'"
  chk "job countdown: 3 completions, 1 at a time" eq "$(jp job countdown -n chronos -o jsonpath='{.spec.completions}/{.spec.parallelism}')" 3/1
  chk "job countdown: 3 succeeded" eq "$(jp job countdown -n chronos -o jsonpath='{.status.succeeded}')" 3
fi

if run 6; then echo "Scenario 6  Application access to the Kubernetes API"
  SA=system:serviceaccount:inspector:lister-sa
  chk "deployment lister uses lister-sa" eq "$(jp deployment lister -n inspector -o jsonpath='{.spec.template.spec.serviceAccountName}')" lister-sa
  chk "role pod-reader exists in inspector" jp role pod-reader -n inspector
  chk "lister-sa can list pods in inspector" can list pods -n inspector --as=$SA
  chk "lister-sa cannot delete pods in inspector" not can delete pods -n inspector --as=$SA
  chk "lister-sa can list pods in inspector-target" can list pods -n inspector-target --as=$SA
  chk "lister-sa cannot edit inspector-target" not can create deployments -n inspector-target --as=$SA
  chk "lister logs show no Forbidden errors" not eval "oc logs deploy/lister -n inspector --tail=6 | grep -qi forbidden"
fi

if run 7; then echo "Scenario 7  Helm"
  chk "release greeter deployed in helm-app" eval "oc get secret -n helm-app -l owner=helm,name=greeter,status=deployed -o name | grep -q ."
  chk "release has at least 2 revisions (install + upgrade)" eval "[ \$(oc get secret -n helm-app -l owner=helm,name=greeter -o name | wc -l) -ge 2 ]"
  chk "running chart ex280-web-1.1.0" eq "$(jp deployment greeter -n helm-app -o jsonpath='{.metadata.labels.helm\.sh/chart}')" ex280-web-1.1.0
  chk "replicaCount 2 kept after upgrade" eq "$(jp deployment greeter -n helm-app -o jsonpath='{.spec.replicas}')" 2
  chk "page says 'Hello from Helm (chart 1.1.0)'" eval "web http://greeter-helm-app.$DOMAIN | grep -q 'Hello from Helm (chart 1.1.0)'"
fi

if run 8; then echo "Scenario 8  Template"
  chk "deployment wisdom in quotes has 2 ready pods" eq "$(jp deployment wisdom -n quotes -o jsonpath='{.status.readyReplicas}')" 2
  chk "objects carry label template=quote-app" eq "$(jp deployment wisdom -n quotes -o jsonpath='{.metadata.labels.template}')" quote-app
  chk "page shows the quote" eval "web http://wisdom-quotes.$DOMAIN | grep -q 'Simplicity is prerequisite for reliability'"
fi

if run 9; then echo "Scenario 9  Project template"
  chk "cluster uses template project-request" eq "$(jp project.config.openshift.io cluster -o jsonpath='{.spec.projectRequestTemplate.name}')" project-request
  chk "template project-request in openshift-config" jp template project-request -n openshift-config
  chk "project tmpl-test exists" jp project tmpl-test
  chk "tmpl-test has quota ex280-quota with pods 10" eq "$(jp resourcequota ex280-quota -n tmpl-test -o jsonpath='{.spec.hard.pods}')" 10
  chk "tmpl-test has limitrange ex280-defaults (default 256Mi)" eq "$(jp limitrange ex280-defaults -n tmpl-test -o jsonpath='{.spec.limits[?(@.type=="Container")].default.memory}')" 256Mi
  chk "tmpl-test limitrange defaultRequest 100m/128Mi" eq "$(jp limitrange ex280-defaults -n tmpl-test -o jsonpath='{.spec.limits[?(@.type=="Container")].defaultRequest.cpu}/{.spec.limits[?(@.type=="Container")].defaultRequest.memory}')" 100m/128Mi
fi

if run 10; then echo "Scenario 10 Kustomize"
  chk "kz-dev: deployment catalog, 1 replica" eq "$(jp deployment catalog -n kz-dev -o jsonpath='{.spec.replicas}')" 1
  chk "kz-dev: label env=dev" eq "$(jp deployment catalog -n kz-dev -o jsonpath='{.metadata.labels.env}')" dev
  chk "kz-dev: page says DEV" eval "MSYS_NO_PATHCONV=1 oc exec -n kz-dev deploy/catalog -- curl -s localhost:8080 | grep -q DEV"
  chk "kz-prod: deployment prod-catalog, 3 replicas" eq "$(jp deployment prod-catalog -n kz-prod -o jsonpath='{.spec.replicas}')" 3
  chk "kz-prod: label env=prod" eq "$(jp deployment prod-catalog -n kz-prod -o jsonpath='{.metadata.labels.env}')" prod
  chk "kz-prod: service prod-catalog" jp service prod-catalog -n kz-prod
  chk "kz-prod: page says PROD" eval "MSYS_NO_PATHCONV=1 oc exec -n kz-prod deploy/prod-catalog -- curl -s localhost:8080 | grep -q PROD"
  chk "overlay files exist" eval "test -f '$EXTRA_DIR/kustomize/overlays/dev/kustomization.yaml' && test -f '$EXTRA_DIR/kustomize/overlays/prod/kustomization.yaml'"
fi

if run 11; then echo "Scenario 11 Re-encrypt and passthrough routes"
  chk "service vault asks for serving cert vault-tls" eq "$(jp service vault -n vault -o jsonpath='{.metadata.annotations.service\.beta\.openshift\.io/serving-cert-secret-name}')" vault-tls
  chk "secret vault-tls is a TLS secret" eq "$(jp secret vault-tls -n vault -o jsonpath='{.type}')" kubernetes.io/tls
  chk "vault pod ready" eq "$(jp deployment vault -n vault -o jsonpath='{.status.readyReplicas}')" 1
  chk "route vault is reencrypt, host vault.$DOMAIN" eq "$(jp route vault -n vault -o jsonpath='{.spec.tls.termination} {.spec.host}')" "reencrypt vault.$DOMAIN"
  chk "https://vault.$DOMAIN gives output" webok "https://vault.$DOMAIN"
  chk "route vault-direct is passthrough, host vault-direct.$DOMAIN" eq "$(jp route vault-direct -n vault -o jsonpath='{.spec.tls.termination} {.spec.host}')" "passthrough vault-direct.$DOMAIN"
  chk "https://vault-direct.$DOMAIN gives output" webok "https://vault-direct.$DOMAIN"
fi

if run 12; then echo "Scenario 12 Non-HTTP app behind a LoadBalancer service"
  T=$(jp service fortune-lb -n tcp-apps -o jsonpath='{.spec.type}')
  NP=$(jp service fortune-lb -n tcp-apps -o jsonpath='{.spec.ports[0].nodePort}')
  NODEIP=$(oc get nodes -o jsonpath='{.items[0].status.addresses[?(@.type=="InternalIP")].address}')
  chk "service fortune-lb is type LoadBalancer" eq "$T" LoadBalancer
  chk "port 9000 -> 9000" eq "$(jp service fortune-lb -n tcp-apps -o jsonpath='{.spec.ports[0].port}/{.spec.ports[0].targetPort}')" 9000/9000
  chk "service has endpoints" eval "oc get endpoints fortune-lb -n tcp-apps -o jsonpath='{.subsets[*].addresses[*].ip}' | grep -q ."
  chk "TCP answer through the node port ($NODEIP:$NP)" eval "MSYS_NO_PATHCONV=1 oc exec -n tcp-apps deploy/fortune -- python3 -c \"import socket; s=socket.create_connection(('$NODEIP', int('$NP')), 4); print(s.recv(100).decode())\" | grep -q fortune"
fi

if run 13; then echo "Scenario 13 Cluster resource quota"
  Q="jp clusterresourcequota blue-team -o jsonpath"
  chk "blue-team selects label team=blue" eq "$($Q='{.spec.selector.labels.matchLabels.team}')" blue
  chk "hard pods 8" eq "$($Q='{.spec.quota.hard.pods}')" 8
  chk "hard requests.cpu 2" eq "$($Q='{.spec.quota.hard.requests\.cpu}')" 2
  chk "hard requests.memory 2Gi" eq "$($Q='{.spec.quota.hard.requests\.memory}')" 2Gi
  chk "covers blue-web and blue-db" eval "$Q='{.status.namespaces[*].namespace}' | grep -qw blue-web && $Q='{.status.namespaces[*].namespace}' | grep -qw blue-db"
fi

if run 14; then echo "Scenario 14 Install an operator"
  chk "subscription file-integrity-operator, channel stable" eq "$(jp subscription.operators.coreos.com -n openshift-file-integrity -o jsonpath='{.items[0].spec.name}/{.items[0].spec.channel}')" file-integrity-operator/stable
  chk "operator group exists" eval "oc get operatorgroup -n openshift-file-integrity -o name | grep -q ."
  chk "CSV phase Succeeded" eval "oc get csv -n openshift-file-integrity -o jsonpath='{.items[*].phase}' | grep -qw Succeeded"
fi
if run 14u; then echo "Scenario 14u Uninstall the operator"
  chk "no subscription left" not eval "oc get subscription.operators.coreos.com -n openshift-file-integrity -o name 2>/dev/null | grep -q ."
  chk "no file-integrity CSV left" not eval "oc get csv -n openshift-file-integrity -o name 2>/dev/null | grep -q file-integrity"
  chk "namespace openshift-file-integrity removed" not jp namespace openshift-file-integrity
fi

if run 15; then echo "Scenario 15 Troubleshoot shop"
  chk "same deployment as setup (not recreated)" eq "$(jp deployment shop -n market -o jsonpath='{.metadata.uid}')" "$(jp namespace market -o jsonpath='{.metadata.annotations.ex280/shop-uid}')"
  chk "pod ready" eq "$(jp deployment shop -n market -o jsonpath='{.status.readyReplicas}')" 1
  chk "a readiness probe is still configured" eval "oc get deployment shop -n market -o jsonpath='{.spec.template.spec.containers[0].readinessProbe}' | grep -q ."
  chk "http://shop-market.$DOMAIN says 'shop is open'" eval "web http://shop-market.$DOMAIN | grep -q 'shop is open'"
fi

if run 16; then echo "Scenario 16 Digest, probes and resources"
  D="jp deployment steady -n reliable -o jsonpath"
  chk "image pinned by digest (@sha256:)" eval "$D='{.spec.template.spec.containers[0].image}' | grep -q '@sha256:'"
  chk "digest is the python-311 image" eval "$D='{.spec.template.spec.containers[0].image}' | grep -q 'ubi9/python-311@sha256:'"
  chk "readiness: HTTP GET / on 8080" eq "$($D='{.spec.template.spec.containers[0].readinessProbe.httpGet.path}:{.spec.template.spec.containers[0].readinessProbe.httpGet.port}')" /:8080
  chk "readiness initial delay 5s" eq "$($D='{.spec.template.spec.containers[0].readinessProbe.initialDelaySeconds}')" 5
  chk "liveness: TCP 8080" eq "$($D='{.spec.template.spec.containers[0].livenessProbe.tcpSocket.port}')" 8080
  chk "requests cpu 50m memory 64Mi" eq "$($D='{.spec.template.spec.containers[0].resources.requests.cpu}/{.spec.template.spec.containers[0].resources.requests.memory}')" 50m/64Mi
  chk "limit memory 256Mi" eq "$($D='{.spec.template.spec.containers[0].resources.limits.memory}')" 256Mi
  chk "pod ready" eq "$($D='{.status.readyReplicas}')" 1
  chk "http://steady-reliable.$DOMAIN gives output" webok "http://steady-reliable.$DOMAIN"
fi

if run 17; then echo "Scenario 17 ConfigMap and Secret in a deployment"
  chk "configmap notice-page has index.html" eval "oc get configmap notice-page -n configs -o jsonpath='{.data.index\.html}' | grep -q 'Notice board'"
  chk "http://notice-configs.$DOMAIN shows the notice" eval "web http://notice-configs.$DOMAIN | grep -q 'Notice board'"
  chk "secret notice-db user=admin" eq "$(jp secret notice-db -n configs -o jsonpath='{.data.user}' | base64 -d)" admin
  chk "secret notice-db password=redhat123" eq "$(jp secret notice-db -n configs -o jsonpath='{.data.password}' | base64 -d)" redhat123
  chk "secret mounted at /etc/notice-db" eval "MSYS_NO_PATHCONV=1 oc exec -n configs deploy/notice -- cat /etc/notice-db/password | grep -qx redhat123"
  chk "env DB_user=admin from the secret" eval "MSYS_NO_PATHCONV=1 oc exec -n configs deploy/notice -- printenv DB_user | grep -qx admin"
  chk "env DB_password comes from secretRef, not plain text" eval "oc get deployment notice -n configs -o jsonpath='{.spec.template.spec.containers[0].envFrom[*].secretRef.name}' | grep -qw notice-db"
fi

echo; echo "Score: $PASS passed, $FAIL failed"
