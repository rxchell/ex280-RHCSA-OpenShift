#!/usr/bin/env bash
# Removes the practice projects, node label/taint, groups, quota/limit projects.
# Tasks 1-2 (OAuth, kubeadmin, self-provisioner) change the cluster itself: for a truly clean
# slate run `crc delete -f && crc start` instead (takes ~15 min).
# Run as a cluster-admin (kubeadmin, jobs, or system:admin via ~/.crc/machines/crc/kubeconfig).
set -uo pipefail
NODE=$(oc get nodes -o jsonpath='{.items[0].metadata.name}')
for p in bullwinkle gru lerna area51 math apples pathfinder mercury apollo manhattan gemini bluebook titan; do
  oc delete project "$p" --ignore-not-found --wait=false
done
oc label node "$NODE" star- >/dev/null 2>&1
oc adm taint node "$NODE" key1- >/dev/null 2>&1
oc delete group commander pilot --ignore-not-found
echo "Projects are terminating (check: oc get projects). Wait until they are gone before re-running setup."
