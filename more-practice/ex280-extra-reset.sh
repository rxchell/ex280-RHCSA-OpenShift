#!/usr/bin/env bash
# Removes what the extra scenarios created, so you can run ex280-extra-setup.sh again.
# Leaves alone: the HTPasswd users of scenario 1 and the operator of scenario 14 (uninstalling it IS scenario 14u).
# Run as a cluster-admin (jobs, or: export KUBECONFIG=~/.crc/machines/crc/kubeconfig).
set -uo pipefail
EXTRA_DIR=${EX280_DIR:-$HOME/ex280-extra}

# Scenario 9 first, so the projects created later by setup don't get your quota and limits.
oc patch project.config.openshift.io cluster --type=json -p '[{"op":"remove","path":"/spec/projectRequestTemplate"}]' >/dev/null 2>&1 \
  && echo "project request template unset"
oc delete template project-request -n openshift-config --ignore-not-found
oc delete template quote-app -n openshift --ignore-not-found
oc delete clusterresourcequota blue-team --ignore-not-found

for p in orbit harbor canyon np-web np-client np-other chronos inspector inspector-target helm-repo helm-app \
         quotes tmpl-test kz-dev kz-prod vault tcp-apps blue-web blue-db market reliable configs; do
  oc delete project "$p" --ignore-not-found --wait=false
done

rm -f "$EXTRA_DIR/routes.txt" "$EXTRA_DIR/passthrough.txt"
rm -rf "$EXTRA_DIR/kustomize/overlays" "$EXTRA_DIR/helm-build"
command -v helm >/dev/null 2>&1 && helm repo remove ex280-charts >/dev/null 2>&1 && echo "helm repo ex280-charts removed"

echo
echo "Projects are terminating (check: oc get projects). Wait until they are gone before running setup again."
echo "Scenario 1 users (ripley, hicks) stay in your htpasswd secret; remove them by hand if you want to redo it."
