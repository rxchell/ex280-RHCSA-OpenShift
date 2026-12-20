# EX280 extra practice scenarios: questions

17 scenarios that go beyond the akiilhan/ex280-1 mock exam. They follow the current EX280 objectives
(OpenShift 4.x: HTPasswd, routes, network policies, cron jobs, Helm, templates, Kustomize, operators, TLS,
quotas, service accounts, troubleshooting). Answers, concepts and explanations are in
`ex280-extra-answers.md`. Try each one before you read the answer.

## Before you start
```bash
cd ~/ex280-crc/extra                     # wherever you saved this folder
chmod +x *.sh
oc login -u jobs -p sestiver https://api.crc.testing:6443
./ex280-extra-setup.sh                   # or only some: ./ex280-extra-setup.sh 4 7 11
```
- Apps domain on CRC: `apps-crc.testing`. In the real exam it is something like `apps.ocp4.example.com`.
- Scenario 7 needs the `helm` CLI and scenario 14 needs CRC to reach the internet (operator catalog).
- **Git Bash users:** when a command contains a path *inside the container* (for example
  `--mount-path /data`), Git Bash rewrites it into a Windows path. Prefix such commands with
  `MSYS_NO_PATHCONV=1`, or run them from WSL.
- Grade: `./ex280-extra-grade.sh` (all) or `./ex280-extra-grade.sh 4 7`. Start over: `./ex280-extra-reset.sh`.
- Do everything as `jobs` (cluster-admin) unless the task says otherwise. Don't delete and recreate
  objects the task asks you to fix.

---

## Scenario 1: HTPasswd users (add, change password, delete)
Your cluster already authenticates with an HTPasswd identity provider (from the mock exam's task 1).
Without removing any existing user:
1. Add user `ripley` with password `nostromo`, and user `hicks` with password `sulaco`.
2. Add user `bishop` with password `synthetic`, and log in once as `bishop`.
3. Change `hicks`'s password to `marines`.
4. Delete `bishop` completely, so the account can't log in and leaves nothing behind in the cluster.
5. Give `ripley` the `edit` role in project `orbit`.

## Scenario 2: Find things across the cluster (`oc get route -A`, jsonpath, labels)
1. One route somewhere in the cluster has a host name that starts with `beacon`. Find it without guessing
   project names. Create a configmap `beacon-answer` in project `canyon` with two keys:
   `namespace` = the project that route is in, and `code` = the text the application returns.
2. Write the list of **all** routes in the cluster to `~/ex280-extra/routes.txt`, with exactly these
   columns: `NAMESPACE NAME HOST TERMINATION`.
3. Write every passthrough route in the cluster to `~/ex280-extra/passthrough.txt`, one per line, as
   `namespace/name`, and nothing else.
4. Scale every deployment in the cluster that has the label `tier=gold` to 2 replicas. Leave the others alone.

## Scenario 3: Expose an app with a Kubernetes Ingress
In project `canyon`, create an Ingress (not a route) named `mesa` that makes
`http://mesa.apps-crc.testing` serve the `mesa` service (port 8080). Check what OpenShift creates for you.

## Scenario 4: Network policies
Project `np-web` runs `frontend`, `backend` and `db`. Project `np-client` runs `tester` (pod label
`role=tester`) and `visitor` (`role=visitor`). Project `np-other` runs `probe`.
1. Create policy `deny-all` in `np-web` that blocks all incoming traffic to every pod in the project.
2. Create policy `allow-router` so `http://frontend-np-web.apps-crc.testing` works again. Nothing else
   may reach `frontend`.
3. Create policy `allow-frontend` so `backend` accepts traffic on TCP 8080 only from `frontend` pods.
4. Label project `np-client` with `team=qa`. Create policy `allow-qa` so `db` accepts traffic only from pods
   labelled `role=tester` in projects labelled `team=qa`.

## Scenario 5: Cron job and job
In project `chronos`:
1. Create service account `reporter`.
2. Create cron job `report` that runs every day at 04:05, uses image
   `registry.access.redhat.com/ubi9/ubi-minimal`, runs `date; echo report complete`, runs as service account
   `reporter`, keeps the last 3 successful jobs and the last 1 failed job.
3. Don't wait until 04:05: start a job named `report-manual` from the cron job now, and check its log.
4. Create a one-off job `countdown` (same image) that runs `echo counting down` 3 times successfully,
   one pod at a time.

## Scenario 6: Give an application access to the Kubernetes API
Deployment `lister` in project `inspector` runs `oc get pods` in a loop for projects `inspector` and
`inspector-target`, but its log shows `Forbidden`.
1. Create service account `lister-sa` in `inspector` and make `lister` run with it.
2. Create role `pod-reader` in `inspector` that can only `get`, `list` and `watch` pods, and bind it to `lister-sa`.
3. Let `lister-sa` read (view, not edit) project `inspector-target`.
4. The log must show both pod lists without errors.

## Scenario 7: Helm
A chart repository is served at `http://charts.apps-crc.testing`.
1. Add it to Helm under the name `ex280-charts`, and list the versions of chart `ex280-web`.
2. Create project `helm-app`. Install chart `ex280-web` **version 1.0.0** as release `greeter`, with
   `replicaCount=2` and `message=Hello from Helm`.
3. Upgrade `greeter` to chart version **1.1.0** without losing your two settings.
4. Look at the release history, and know how you would go back to revision 1 (don't leave it rolled back).

## Scenario 8: Deploy from a template
A template `quote-app` was added to the `openshift` project.
1. Find out which parameters it takes.
2. In a new project `quotes`, deploy it with `APP_NAME=wisdom`, `REPLICAS=2` and
   `QUOTE=Simplicity is prerequisite for reliability`.
3. The page at `http://wisdom-quotes.apps-crc.testing` must show the quote.

## Scenario 9: Project template (every new project gets defaults)
Make every new project created with `oc new-project` automatically contain:
- a LimitRange `ex280-defaults`: containers get default limits `cpu 500m / memory 256Mi` and default
  requests `cpu 100m / memory 128Mi`;
- a ResourceQuota `ex280-quota` with `pods: 10`.

Name the template `project-request`. Then create project `tmpl-test` and show the two objects are in it.

## Scenario 10: Kustomize overlays
Setup wrote a base to `~/ex280-extra/kustomize/base` (deployment `catalog`, its service, and a generated
configmap with a page that says `catalog BASE`). Without editing the base, create two overlays:
- `~/ex280-extra/kustomize/overlays/dev`: namespace `kz-dev`, label `env=dev` on everything, page text `catalog DEV`.
- `~/ex280-extra/kustomize/overlays/prod`: namespace `kz-prod`, name prefix `prod-`, label `env=prod`,
  3 replicas, page text `catalog PROD`.

Create both projects and apply both overlays.

## Scenario 11: TLS all the way: re-encrypt and passthrough routes
Deployment `vault` in project `vault` serves HTTPS on port 8443 but is stuck: it expects its certificate in
secret `vault-tls`, which doesn't exist.
1. Without creating a certificate yourself, get OpenShift to create `vault-tls` for service `vault`.
2. Create a **re-encrypt** route `vault` with host `vault.apps-crc.testing`.
3. Create a **passthrough** route `vault-direct` with host `vault-direct.apps-crc.testing`.
4. Both URLs must answer over HTTPS. Look at which certificate your browser or curl sees on each.

## Scenario 12: Expose a non-HTTP application
Deployment `fortune` in project `tcp-apps` answers raw TCP on port 9000 (not HTTP, so a route can't carry it).
Expose it with a service named `fortune-lb` of type `LoadBalancer`, port 9000. Find the port the cluster
opened on the node and test the TCP answer.

## Scenario 13: Cluster resource quota
Team blue owns projects `blue-web` and `blue-db`. Create a cluster resource quota `blue-team` that applies to
all projects labelled `team=blue` (label them) and limits them **together** to 8 pods, `requests.cpu` 2
and `requests.memory` 2Gi. Show how much of it is used.

## Scenario 14: Install and uninstall an operator
1. From the command line, install the **File Integrity Operator** (package `file-integrity-operator`,
   channel `stable`) into namespace `openshift-file-integrity`, with automatic updates.
   Make sure its CSV reaches `Succeeded`. (Grade: `./ex280-extra-grade.sh 14`)
2. Later, uninstall it completely: subscription, CSV and namespace. (Grade: `./ex280-extra-grade.sh 14u`)

## Scenario 15: Troubleshoot: the shop is down
`http://shop-market.apps-crc.testing` must return `shop is open`. Find and fix every fault in project
`market`. Don't delete or recreate the deployment, service or route, and don't remove the readiness probe.

## Scenario 16: Image digest, health probes and resources
For deployment `steady` in project `reliable`:
1. Pin the image to the **digest** of the image it runs now (`ubi9/python-311@sha256:...`), not a tag.
2. Add a readiness probe: HTTP GET `/` on port 8080, initial delay 5 seconds.
3. Add a liveness probe: TCP socket on port 8080.
4. Set requests `cpu=50m,memory=64Mi` and limit `memory=256Mi`.

## Scenario 17: ConfigMap and Secret in a deployment
Deployment `notice` in project `configs` serves files from `/site`, which is empty, so the page is a 404.
1. Create configmap `notice-page` from the file `~/ex280-extra/notice/index.html` and mount it at `/site`.
2. Create secret `notice-db` with `user=admin` and `password=redhat123`. Mount it read-only at
   `/etc/notice-db`, and also expose all its keys as environment variables with the prefix `DB_`.
3. `http://notice-configs.apps-crc.testing` must show the notice.
