# EX280 extra practice scenarios: answers, guides and concepts

Answers to `ex280-extra-questions.md`. Each scenario has **Concepts** (what the exam is really testing),
an **Answer** (commands you can type in the exam), **Verify**, and **Traps**.

Conventions used below:
- Commands run as `jobs` (cluster-admin) unless noted. Apps domain is `apps-crc.testing`.
- **Git Bash on Windows:** Git Bash turns any argument that *starts with `/`* into a Windows path before it
  reaches `oc.exe` (`/data` becomes `C:/Program Files/Git/data`). Commands below that pass a container path
  are written with `MSYS_NO_PATHCONV=1` in front. Don't use that prefix on commands that pass a file from
  your laptop (like `--from-file=$HOME/...`), because those *need* the conversion. In WSL or on the exam
  (RHEL), ignore the prefix.
- `oc explain <kind>.spec... --recursive` and `oc create <kind> --dry-run=client -o yaml` are your two best
  friends for writing YAML without the docs.

---

## Scenario 1: HTPasswd users (add, change password, delete)

### Concepts
- The HTPasswd identity provider reads **one secret** in `openshift-config` whose key **must be `htpasswd`**.
  The OAuth CR (`oauth/cluster`) points at it via `spec.identityProviders[].htpasswd.fileData.name`.
- Changing users = *edit the file, replace the secret's data*. You never touch the OAuth CR for that.
- When the secret changes, the authentication operator rolls out new `oauth-openshift` pods
  (namespace `openshift-authentication`). Logins fail for ~1-2 minutes during the rollout.
- A first login creates two objects: a **User** (`oc get users`) and an **Identity**
  (`oc get identities`, named `<idp-name>:<username>`). Removing someone from the file stops new logins,
  but the User/Identity objects (and their role bindings) stay until you delete them.

### Answer
```bash
# 1. which secret does the cluster use?
oc get oauth cluster -o jsonpath='{.spec.identityProviders[*].htpasswd.fileData.name}{"\n"}'
#    -> ex280-idp-secret (from the mock exam). Use your name below if it differs.

# 2. pull the current file out of the secret (never start from an empty file: you'd lose every user)
oc extract secret/ex280-idp-secret -n openshift-config --to=. --confirm     # writes ./htpasswd

# 3. edit it (in WSL, in the same folder; NEVER use -c on an existing file, -c creates a new empty one)
htpasswd -B -b htpasswd ripley nostromo
htpasswd -B -b htpasswd hicks sulaco
htpasswd -B -b htpasswd bishop synthetic

# 4. put it back
oc set data secret/ex280-idp-secret -n openshift-config --from-file=htpasswd=htpasswd
oc get pods -n openshift-authentication -w          # wait for the new oauth pods, Ctrl+C

# 5. bishop logs in once (creates user + identity)
oc login -u bishop -p synthetic https://api.crc.testing:6443
oc login -u jobs -p sestiver https://api.crc.testing:6443

# 6. change hicks's password and remove bishop from the file
htpasswd -B -b htpasswd hicks marines               # same command as "add": it overwrites the entry
htpasswd -D htpasswd bishop
oc set data secret/ex280-idp-secret -n openshift-config --from-file=htpasswd=htpasswd

# 7. remove bishop's objects
oc get identities | grep bishop                      # ex280-htpasswd:bishop
oc delete user bishop
oc delete identity ex280-htpasswd:bishop

# 8. role for ripley (works even before ripley ever logged in; you get a harmless warning)
oc adm policy add-role-to-user edit ripley -n orbit
```

### Verify
```bash
oc extract secret/ex280-idp-secret -n openshift-config --to=- | cut -d: -f1   # list of users in the file
oc login -u hicks -p marines https://api.crc.testing:6443       # works
oc login -u hicks -p sulaco  https://api.crc.testing:6443       # Login failed
oc get users; oc get identities
```

### Traps
- `htpasswd -c` on the existing file wipes everyone else, including your cluster-admin.
- Secret key name must be `htpasswd`. `--from-file=htpasswd` (no `key=`) works only because the file
  is called `htpasswd`. If you named it `users.htpasswd`, write `--from-file=htpasswd=users.htpasswd`.
- Deleting only the user leaves the identity; the next login would fail with "could not create user"
  mapping errors if you later re-add the same name. Delete both.
- Using `-B` (bcrypt) is the safe default; `htpasswd -n` prints without writing a file.
- Console alternative: Administration > Cluster Settings > Configuration > OAuth (only for adding the IdP;
  users are still in the secret).

---

## Scenario 2: Find things across the cluster

### Concepts
- `-A` (`--all-namespaces`) works on every `oc get`. Combine it with `-l` (label selector), `-o wide`,
  `-o custom-columns`, `-o jsonpath` and `--sort-by` to answer "find X anywhere" questions quickly.
- `custom-columns` gives tables with your own headers; `jsonpath` with `range` gives free-form text.
- jsonpath filters: `{.items[?(@.spec.tls.termination=="passthrough")]}`.
- Labels select things; `oc scale`, `oc delete`, `oc get`, `oc label` all accept `-l`.

### Answer
```bash
# 1. find the beacon route
oc get route -A | grep -i beacon
#   harbor   lighthouse   beacon.apps-crc.testing   lighthouse   http   None
curl http://beacon.apps-crc.testing                    # -> BEACON-xxxx
oc create configmap beacon-answer -n canyon \
  --from-literal=namespace=harbor --from-literal=code=BEACON-xxxx

# 2. every route with chosen columns
oc get route -A -o custom-columns=NAMESPACE:.metadata.namespace,NAME:.metadata.name,HOST:.spec.host,TERMINATION:.spec.tls.termination \
  > ~/ex280-extra/routes.txt

# 3. only passthrough routes, as namespace/name
oc get route -A -o jsonpath='{range .items[?(@.spec.tls.termination=="passthrough")]}{.metadata.namespace}/{.metadata.name}{"\n"}{end}' \
  > ~/ex280-extra/passthrough.txt
cat ~/ex280-extra/passthrough.txt     # canyon/ridge and openshift-authentication/oauth-openshift

# 4. scale every tier=gold deployment
oc get deployment -A -l tier=gold                      # orbit/satellite, canyon/mesa
oc scale deployment -l tier=gold --replicas=2 -n orbit
oc scale deployment -l tier=gold --replicas=2 -n canyon
# or in one go, for any number of projects:
oc get deployment -A -l tier=gold -o jsonpath='{range .items[*]}{.metadata.namespace} {.metadata.name}{"\n"}{end}' |
  while read ns d; do oc scale deployment "$d" -n "$ns" --replicas=2; done
```

### Useful query patterns to memorise
```bash
oc get pods -A -o wide --field-selector=status.phase!=Running   # anything not running, cluster-wide
oc get pods -A --sort-by=.metadata.creationTimestamp
oc get events -A --sort-by=.lastTimestamp | tail -20
oc get route -A -o jsonpath='{.items[*].spec.host}'             # just the hosts
oc get nodes -o jsonpath='{.items[*].status.addresses[?(@.type=="InternalIP")].address}'
oc get deploy -A -o custom-columns=NS:.metadata.namespace,NAME:.metadata.name,IMAGE:.spec.template.spec.containers[*].image
oc get clusterversion; oc get co                                 # cluster health at a glance
oc whoami --show-console                                         # console URL (exam favourite)
```

### Traps
- `oc get route` without `-A` shows only your current project; the question says "in the cluster".
- A route without TLS has no `.spec.tls`, so custom-columns prints `<none>`. That's correct output.
- In jsonpath, put the whole expression in single quotes so the shell leaves `{}` and `"` alone.

---

## Scenario 3: Expose an app with a Kubernetes Ingress

### Concepts
- OpenShift's **ingress-to-route controller** turns each Ingress rule into a Route (named
  `<ingress>-<random>`), owned by the Ingress. Edit the Ingress, not the generated route; changes to the
  route are overwritten.
- Ingress needs a host; the host must sit under the cluster's apps domain to be reachable through the
  default router. TLS on an Ingress (`spec.tls` + a TLS secret) becomes an edge route.

### Answer
```bash
oc create ingress mesa -n canyon --rule="mesa.apps-crc.testing/*=mesa:8080"
oc get ingress,route -n canyon          # a route mesa-xxxxx appears, owned by the ingress
curl http://mesa.apps-crc.testing
```
YAML equivalent:
```yaml
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata: {name: mesa, namespace: canyon}
spec:
  rules:
  - host: mesa.apps-crc.testing
    http:
      paths:
      - path: /
        pathType: Prefix
        backend: {service: {name: mesa, port: {number: 8080}}}
```

### Traps
- `--rule="host/path=service:port"`; `/*` means "Prefix /". Without `*` it's an Exact match on `/` only.
- Deleting the generated route does nothing useful; the controller recreates it.

---

## Scenario 4: Network policies

### Concepts
- With **no** NetworkPolicy in a namespace, everything is allowed. As soon as **one** policy selects a pod
  for `Ingress`, that pod accepts only what some policy allows. Policies only **add** allowed traffic;
  there is no "deny" rule. Policies are combined with OR.
- `podSelector: {}` = every pod in the namespace. `policyTypes: [Ingress]` with no `ingress:` rules = deny all
  incoming.
- Inside one `from` entry, `namespaceSelector` **and** `podSelector` together mean **AND** (pods with that
  label *in* namespaces with that label). Two separate `- ` entries mean **OR**. This is the #1 trap.
- A bare `podSelector` in `from` means pods in the **same** namespace only.
- The OpenShift router runs in `openshift-ingress`. To let it in, select the namespace label
  `policy-group.network.openshift.io/ingress: ""`. When the router uses host networking (as on CRC
  and many bare-metal clusters), the traffic comes from the host network, which OVN-Kubernetes maps to the
  label `policy-group.network.openshift.io/host-network: ""`. Allowing both always works. Check with
  `oc get ns -l policy-group.network.openshift.io/ingress` and `oc get ns --show-labels | grep policy-group`.
- **MultiNetworkPolicy** (API `k8s.cni.cncf.io/v1beta1`) is the same idea for **secondary** networks attached
  with Multus (NetworkAttachmentDefinitions). It's only used when `useMultiNetworkPolicy: true` is set in
  `networks.operator.openshift.io/cluster`, and it targets a network with the annotation
  `k8s.v1.cni.cncf.io/policy-for: <namespace>/<nad-name>`. Normal pod traffic, routes and services always use
  the standard `NetworkPolicy` shown here. CRC has no secondary networks, so practise standard policies.

### Answer
```bash
oc project np-web
```
```yaml
# deny-all.yaml
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata: {name: deny-all, namespace: np-web}
spec:
  podSelector: {}
  policyTypes: [Ingress]
---
# allow-router
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata: {name: allow-router, namespace: np-web}
spec:
  podSelector:
    matchLabels: {app: frontend}
  policyTypes: [Ingress]
  ingress:
  - from:
    - namespaceSelector:
        matchLabels: {policy-group.network.openshift.io/ingress: ""}
    - namespaceSelector:
        matchLabels: {policy-group.network.openshift.io/host-network: ""}
---
# allow-frontend
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata: {name: allow-frontend, namespace: np-web}
spec:
  podSelector:
    matchLabels: {app: backend}
  policyTypes: [Ingress]
  ingress:
  - from:
    - podSelector:
        matchLabels: {app: frontend}
    ports:
    - {protocol: TCP, port: 8080}
---
# allow-qa  (ONE from entry with both selectors = AND)
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata: {name: allow-qa, namespace: np-web}
spec:
  podSelector:
    matchLabels: {app: db}
  policyTypes: [Ingress]
  ingress:
  - from:
    - namespaceSelector:
        matchLabels: {team: qa}
      podSelector:
        matchLabels: {role: tester}
```
```bash
oc label namespace np-client team=qa
oc apply -f deny-all.yaml        # (or put all four in one file separated by ---)
oc get networkpolicy -n np-web
```

### Verify
```bash
curl http://frontend-np-web.apps-crc.testing                                        # 200
oc exec -n np-web deploy/frontend -- curl -s -m3 backend.np-web.svc:8080            # backend API
oc exec -n np-other deploy/probe  -- curl -s -m3 backend.np-web.svc:8080 || echo blocked
oc exec -n np-client deploy/tester -- curl -s -m3 db.np-web.svc:8080                # database
oc exec -n np-client deploy/visitor -- curl -s -m3 db.np-web.svc:8080 || echo blocked
oc describe networkpolicy allow-qa -n np-web      # read how OpenShift interpreted AND/OR
```

### Traps
- Writing `- namespaceSelector` and `- podSelector` as two list items in allow-qa lets **any** pod in team=qa
  namespaces **and** role=tester pods in np-web in. Read `oc describe` output: it says "AND" or shows
  separate "From" blocks.
- Forgetting the router policy after deny-all: the route returns 503/timeouts while `oc get pods` looks fine.
- Labelling the *pods* `team=qa` instead of the *namespace*.
- `oc label namespace` works for projects; `oc label project` does not.
- Egress isn't restricted unless `policyTypes` contains `Egress`. If you ever deny egress, remember DNS
  (UDP/TCP 53 to `openshift-dns`, port 5353 on OVN).

---

## Scenario 5: Cron job and job

### Concepts
- **Job**: runs pods until a number of them succeed (`completions`), `parallelism` at a time, retrying up to
  `backoffLimit`. Pod `restartPolicy` must be `Never` or `OnFailure`.
- **CronJob**: creates a Job on a schedule (`minute hour day-of-month month day-of-week`, in the
  kube-controller-manager's time zone, UTC, unless `spec.timeZone` is set).
  `successfulJobsHistoryLimit` (default 3) and `failedJobsHistoryLimit` (default 1) decide how many finished
  jobs are kept. `suspend: true` pauses it; `concurrencyPolicy` (Allow/Forbid/Replace) handles overlaps.
- `oc create job NAME --from=cronjob/NAME` runs a cron job immediately: the standard way to test one.
- Job specs (completions, template) are **immutable**: decide them before `oc create`.

### Answer
```bash
oc project chronos
oc create sa reporter

# generate, then edit, then create (the safest exam pattern)
MSYS_NO_PATHCONV=1 oc create cronjob report --image=registry.access.redhat.com/ubi9/ubi-minimal \
  --schedule='5 4 * * *' --dry-run=client -o yaml -- /bin/sh -c 'date; echo report complete' > report.yaml
```
Edit `report.yaml` so it looks like this, then `oc create -f report.yaml`:
```yaml
apiVersion: batch/v1
kind: CronJob
metadata: {name: report, namespace: chronos}
spec:
  schedule: "5 4 * * *"
  successfulJobsHistoryLimit: 3
  failedJobsHistoryLimit: 1
  jobTemplate:
    spec:
      template:
        spec:
          serviceAccountName: reporter
          restartPolicy: OnFailure
          containers:
          - name: report
            image: registry.access.redhat.com/ubi9/ubi-minimal
            command: ["/bin/sh", "-c", "date; echo report complete"]
```
Or patch after a plain `oc create cronjob`:
```bash
oc patch cronjob report --type=merge -p '{"spec":{"successfulJobsHistoryLimit":3,"failedJobsHistoryLimit":1,"jobTemplate":{"spec":{"template":{"spec":{"serviceAccountName":"reporter"}}}}}}'
oc set serviceaccount cronjob/report reporter     # also works for cron jobs
```
```bash
# run it now
oc create job report-manual --from=cronjob/report
oc get jobs,pods; oc logs job/report-manual          # ... report complete

# one-off job with 3 completions, 1 at a time
oc create job countdown --image=registry.access.redhat.com/ubi9/ubi-minimal \
  --dry-run=client -o yaml -- echo counting down > countdown.yaml
#   add under spec:   completions: 3   parallelism: 1
oc create -f countdown.yaml
oc get job countdown -w                              # COMPLETIONS 3/3
```

### Traps
- Schedules are 5 fields; `5 4 * * *` = 04:05 daily. `*/5 * * * *` = every 5 minutes. `0 */2 * * 1-5` =
  every 2 hours on weekdays. Quote them so the shell doesn't expand `*`.
- In Git Bash, `-- /bin/sh -c` becomes a Windows path unless you use `MSYS_NO_PATHCONV=1`.
- `oc create job` sets `restartPolicy: Never`; `oc create cronjob` sets `OnFailure`. Both are valid.
- To change a job's completions, delete and recreate it (jobs can't be edited).

---

## Scenario 6: Give an application access to the Kubernetes API

### Concepts
- Every pod runs as a **service account** (default: `default`) whose token is mounted in the pod; `oc`/`kubectl`
  inside the pod use it automatically. Its identity is `system:serviceaccount:<namespace>:<name>`.
- RBAC: a **Role** (namespaced) or **ClusterRole** (cluster-wide definition) lists verbs on resources; a
  **RoleBinding** grants it inside one namespace; a **ClusterRoleBinding** grants it everywhere. A RoleBinding
  can reference a ClusterRole (like `view`, `edit`, `admin`) to grant it in just that namespace.
- `-z NAME` means "service account NAME **in the namespace given by -n**". To grant a service account from
  another project, use its full name.

### Answer
```bash
oc project inspector
oc create sa lister-sa
oc create role pod-reader --verb=get,list,watch --resource=pods
oc create rolebinding pod-reader --role=pod-reader --serviceaccount=inspector:lister-sa
oc policy add-role-to-user view system:serviceaccount:inspector:lister-sa -n inspector-target
oc set serviceaccount deployment/lister lister-sa
oc logs -f deploy/lister                              # both lists, no Forbidden
```

### Verify
```bash
oc auth can-i list pods -n inspector --as=system:serviceaccount:inspector:lister-sa         # yes
oc auth can-i delete pods -n inspector --as=system:serviceaccount:inspector:lister-sa       # no
oc auth can-i list pods -n inspector-target --as=system:serviceaccount:inspector:lister-sa  # yes
oc get rolebinding -n inspector-target -o wide
```

### Traps
- `oc policy add-role-to-user view -z lister-sa -n inspector-target` grants the role to
  `inspector-target:lister-sa`, which doesn't exist. Use the full `system:serviceaccount:...` name.
- `oc adm policy add-role-to-user` defaults to a ClusterRole; for your own Role add `--role-namespace=inspector`.
  `oc create rolebinding --role=` is clearer.
- `oc set serviceaccount` changes the pod template, so it rolls out new pods; an existing pod never changes SA.

---

## Scenario 7: Helm

### Concepts
- A **chart** is a package of templated YAML; a **release** is one installed copy of a chart in a namespace;
  each install/upgrade/rollback creates a **revision**, stored as a secret
  `sh.helm.release.v1.<release>.v<N>` in the release's namespace.
- Values: chart defaults (`helm show values`) < `-f file.yaml` < `--set key=value`.
- `helm upgrade` with **no** value flags reuses the previous values. With **any** `--set` or `-f`, everything
  you don't repeat goes back to the chart's defaults, unless you add `--reuse-values`.
- OpenShift's console can also install charts (Developer > +Add > Helm Chart, with a HelmChartRepository CR),
  but the CLI is faster in the exam.

### Answer
```bash
helm repo add ex280-charts http://charts.apps-crc.testing
helm repo update
helm search repo ex280-charts/ex280-web --versions        # 1.1.0 and 1.0.0
helm show values ex280-charts/ex280-web --version 1.0.0   # replicaCount, message, image

oc new-project helm-app
helm install greeter ex280-charts/ex280-web --version 1.0.0 -n helm-app \
  --set replicaCount=2 --set message="Hello from Helm"
helm list -n helm-app
curl http://greeter-helm-app.apps-crc.testing             # Hello from Helm (chart 1.0.0)

helm upgrade greeter ex280-charts/ex280-web --version 1.1.0 -n helm-app --reuse-values
helm history greeter -n helm-app                          # revision 1 superseded, 2 deployed
curl http://greeter-helm-app.apps-crc.testing             # Hello from Helm (chart 1.1.0)

# how to roll back (try it, then upgrade again so the grader sees 1.1.0)
helm rollback greeter 1 -n helm-app
helm upgrade greeter ex280-charts/ex280-web --version 1.1.0 -n helm-app --reuse-values
```
Other handy commands: `helm get values greeter -n helm-app` (your overrides), `helm get manifest`,
`helm template greeter ex280-charts/ex280-web --version 1.1.0` (render without installing),
`helm pull ex280-charts/ex280-web --version 1.1.0 --untar` (look inside), `helm uninstall greeter -n helm-app`.

### No helm or the host doesn't resolve?
- CRC serves the helm binary itself: `oc get consoleclidownloads helm-download-links -o jsonpath='{.spec.links[*].href}'`.
- If `charts.apps-crc.testing` doesn't resolve on Windows, use a port-forward (the repo index uses relative
  URLs, so this works): `oc port-forward svc/charts 8080:8080 -n helm-repo` in one window and
  `helm repo add ex280-charts http://localhost:8080` in another.

### Traps
- Forgetting `-n helm-app` installs into your current project.
- `--version` is the **chart** version, not the app version.
- Upgrading with `--set message=...` only (no `--reuse-values`) drops `replicaCount=2` back to 1.

---

## Scenario 8: Deploy from a template

### Concepts
- A **Template** is a list of objects with `${PARAM}` placeholders. `oc process` fills in parameters and
  prints the objects; `oc new-app --template` processes and creates them in one step.
- Templates in the `openshift` project are shared with everyone (the "catalog").
- `${{PARAM}}` (double braces) inserts the value **unquoted**, needed for numbers like `replicas`.
- `labels:` at the template's top level are added to every created object (here `template=quote-app`).
- `oc adm create-bootstrap-project-template` and `oc get template -n openshift` are the places to look for
  examples.

### Answer
```bash
oc get templates -n openshift | grep quote
oc process --parameters quote-app -n openshift      # APP_NAME (required), QUOTE, REPLICAS
oc describe template quote-app -n openshift          # parameters + the objects it creates

oc new-project quotes
oc new-app --template=openshift/quote-app -p APP_NAME=wisdom -p REPLICAS=2 \
  -p QUOTE="Simplicity is prerequisite for reliability"
# or, same result:
oc process quote-app -n openshift -p APP_NAME=wisdom -p REPLICAS=2 \
  -p QUOTE="Simplicity is prerequisite for reliability" | oc apply -n quotes -f -

oc get all -n quotes; curl http://wisdom-quotes.apps-crc.testing
```
From a template **file**: `oc process -f template.yaml -p ... | oc apply -f -`, or
`oc new-app -f template.yaml -p ...`. To keep a copy: `oc get template quote-app -n openshift -o yaml > t.yaml`.

### Traps
- Missing a `required` parameter: `oc process` stops with "template.parameters[0]: Required value".
- `-p` values with spaces need quotes.
- `oc process ... -n openshift` reads the template from `openshift`; add `-n quotes` to the **apply**.

---

## Scenario 9: Project template

### Concepts
- `oc new-project` (and the console's Create Project) sends a **ProjectRequest**. The API server builds the
  project from a template: by default a built-in one; if `projects.config.openshift.io/cluster` names
  `spec.projectRequestTemplate.name`, it uses that Template from namespace **`openshift-config`**.
- Objects in the template use `${PROJECT_NAME}`, `${PROJECT_ADMIN_USER}`, `${PROJECT_REQUESTING_USER}`, etc.
- Only **new** projects get the objects. `oc create namespace` skips the template entirely.
- After the change the `openshift-apiserver` pods restart; give it a minute or two.

### Answer
```bash
oc adm create-bootstrap-project-template -o yaml > project-request.yaml
```
Edit `project-request.yaml`: keep `name: project-request`, keep the existing Project and RoleBinding objects,
and **append** to `objects:`
```yaml
- apiVersion: v1
  kind: LimitRange
  metadata:
    name: ex280-defaults
    namespace: ${PROJECT_NAME}
  spec:
    limits:
    - type: Container
      default:
        cpu: 500m
        memory: 256Mi
      defaultRequest:
        cpu: 100m
        memory: 128Mi
- apiVersion: v1
  kind: ResourceQuota
  metadata:
    name: ex280-quota
    namespace: ${PROJECT_NAME}
  spec:
    hard:
      pods: "10"
```
```bash
oc create -f project-request.yaml -n openshift-config
oc patch project.config.openshift.io/cluster --type=merge \
  -p '{"spec":{"projectRequestTemplate":{"name":"project-request"}}}'
oc get pods -n openshift-apiserver -w             # wait for the new pods, Ctrl+C
oc new-project tmpl-test
oc get limitrange,resourcequota -n tmpl-test
```
Tip: if you don't remember the LimitRange/Quota YAML, create them in a scratch project with
`oc create quota ex280-quota --hard=pods=10 --dry-run=client -o yaml` and copy the `spec`.

### Traps
- Putting the template in the wrong namespace (it must be `openshift-config`).
- Indentation: the new objects are items of `objects:` (start with `- apiVersion` at the same level as the others).
- Testing too early, before openshift-apiserver restarted: the first new project still has no defaults.
  Delete it and create it again.
- Once a quota on `requests.cpu`/`memory` exists, pods without requests are rejected. That's why defaults in a
  LimitRange usually go together with a quota.

---

## Scenario 10: Kustomize overlays

### Concepts
- Kustomize builds YAML from a **base** plus **overlays** that change it without templates. `oc apply -k DIR`
  applies it; `oc kustomize DIR` prints the result (always look before you apply).
- Common overlay fields: `resources` (points at the base), `namespace`, `namePrefix`/`nameSuffix`, `labels`
  (or the older `commonLabels`, which also changes selectors), `replicas`, `images` (change image name/tag/digest),
  `patches` (strategic-merge or JSON6902), `configMapGenerator`/`secretGenerator`.
- Generators add a **hash suffix** to the configmap name and update every reference to it, so changing the
  content rolls out new pods automatically. `behavior: replace` or `merge` changes a generator from the base.
- Overlays refer to base objects by their **original** names (`catalog`), even when a prefix is added.

### Answer
```bash
cd ~/ex280-extra/kustomize
mkdir -p overlays/dev overlays/prod
echo "catalog DEV"  > overlays/dev/index.html
echo "catalog PROD" > overlays/prod/index.html
```
`overlays/dev/kustomization.yaml`
```yaml
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization
namespace: kz-dev
resources:
- ../../base
labels:
- pairs:
    env: dev
configMapGenerator:
- name: catalog-page
  behavior: replace
  files:
  - index.html
```
`overlays/prod/kustomization.yaml`
```yaml
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization
namespace: kz-prod
namePrefix: prod-
resources:
- ../../base
labels:
- pairs:
    env: prod
replicas:
- name: catalog
  count: 3
configMapGenerator:
- name: catalog-page
  behavior: replace
  files:
  - index.html
```
```bash
oc kustomize overlays/prod                # check: prod-catalog, 3 replicas, prod-catalog-page-<hash>
oc new-project kz-dev; oc new-project kz-prod
oc apply -k overlays/dev
oc apply -k overlays/prod
oc get deploy,cm,svc -n kz-prod --show-labels
oc exec -n kz-prod deploy/prod-catalog -- curl -s localhost:8080     # catalog PROD
```
(These two overlays were tested with Kustomize v5.)
Other patterns worth knowing:
```yaml
images:
- name: registry.access.redhat.com/ubi9/python-311
  newTag: "1"                          # or digest: sha256:...
patches:
- target: {kind: Deployment, name: catalog}
  patch: |-
    - op: add
      path: /spec/template/spec/containers/0/env
      value: [{name: MODE, value: prod}]
```

### Traps
- `namespace:` in kustomization doesn't create the project; create it first.
- `commonLabels` also adds the label to `spec.selector`, which is immutable on Deployments: applying it to
  an existing deployment fails. `labels:` without `includeSelectors` avoids that.
- `oc apply -k` takes a **directory**, not the kustomization.yaml file.
- The exam may give the base in a Git repo: `git clone` then `oc apply -k path/to/overlay`. `oc apply -k` can
  also take a remote URL like `https://github.com/org/repo/overlays/prod?ref=main`.

---

## Scenario 11: TLS all the way: re-encrypt and passthrough routes

### Concepts
| Route type | TLS ends at | Certificate on the route | Pod must speak |
|---|---|---|---|
| edge | router | route's cert (or the router's wildcard) | HTTP |
| re-encrypt | router, then new TLS to pod | route's cert outside; router checks the pod's cert (destination CA) | HTTPS |
| passthrough | the pod | none; the client sees the **pod's** cert | HTTPS (SNI) |
- The **service CA** operator signs certificates for services. Annotate a Service with
  `service.beta.openshift.io/serving-cert-secret-name=<secret>` and it creates a `kubernetes.io/tls` secret
  (`tls.crt`/`tls.key`) for `<service>.<namespace>.svc`. Routers trust the service CA automatically, so a
  re-encrypt route to such a service needs no `--dest-ca-cert`.
- For clients inside the cluster, annotate a ConfigMap with
  `service.beta.openshift.io/inject-cabundle=true` to get the service CA bundle injected (`service-ca.crt`).
- `insecureEdgeTerminationPolicy` (`None`, `Allow`, `Redirect`) decides what happens to plain HTTP on
  edge/re-encrypt routes.

### Answer
```bash
oc project vault
oc get pods                                        # ContainerCreating
oc describe pod -l app=vault | tail -5             # MountVolume.SetUp failed ... secret "vault-tls" not found

oc annotate service vault service.beta.openshift.io/serving-cert-secret-name=vault-tls
oc get secret vault-tls                            # kubernetes.io/tls, appears within seconds
oc rollout restart deployment/vault                # optional: don't wait for the kubelet's retry
oc get pods -w

oc create route reencrypt vault --service=vault --hostname=vault.apps-crc.testing
oc create route passthrough vault-direct --service=vault --hostname=vault-direct.apps-crc.testing
oc get route

curl -k https://vault.apps-crc.testing             # vault: TLS all the way to the pod
curl -k https://vault-direct.apps-crc.testing
# which certificate does the client see?
openssl s_client -connect vault-direct.apps-crc.testing:443 -servername vault-direct.apps-crc.testing </dev/null 2>/dev/null \
  | openssl x509 -noout -subject -issuer          # issuer: openshift-service-serving-signer (the pod's cert)
openssl s_client -connect vault.apps-crc.testing:443 -servername vault.apps-crc.testing </dev/null 2>/dev/null \
  | openssl x509 -noout -subject -issuer          # the router's wildcard *.apps-crc.testing cert
```
With your own certificate (exam style, like the mock exam's task 10) re-encrypt is:
`oc create route reencrypt NAME --service S --hostname H --cert c.crt --key c.key --ca-cert ca.crt --dest-ca-cert pod-ca.crt`.

### Traps
- Choosing edge for an app that only speaks HTTPS: router sends HTTP to an HTTPS port, you get 502/503.
- Passthrough routes can't use paths or the route's cert fields; the hostname must match what the client sends (SNI).
- `--port` matters when the service has several ports; here there's only `https`.

---

## Scenario 12: Expose a non-HTTP application

### Concepts
- Routes carry only HTTP, HTTPS, and TLS with SNI. For other TCP/UDP traffic use a **Service** that is reachable
  from outside:
  - `NodePort`: opens the same port (30000-32767) on every node.
  - `LoadBalancer`: a NodePort plus an external IP from a cloud or **MetalLB** (bare metal; this is what the
    exam environment uses). `EXTERNAL-IP` stays `<pending>` where no load balancer exists, like on CRC.
  - `externalIPs` on a ClusterIP service, if the admin allowed the range in `network.config/cluster`.
- `oc expose deployment` creates a service from the deployment's selector; `--type` chooses its type.

### Answer
```bash
oc project tcp-apps
oc expose deployment fortune --name=fortune-lb --type=LoadBalancer --port=9000 --target-port=9000
oc get svc fortune-lb                 # TYPE LoadBalancer, EXTERNAL-IP <pending> on CRC, PORT(S) 9000:3xxxx/TCP
oc get endpoints fortune-lb           # pod IP:9000, so the selector is right

NP=$(oc get svc fortune-lb -o jsonpath='{.spec.ports[0].nodePort}')
NODEIP=$(oc get nodes -o jsonpath='{.items[0].status.addresses[?(@.type=="InternalIP")].address}')
oc exec deploy/fortune -- python3 -c "import socket; print(socket.create_connection(('$NODEIP', $NP)).recv(100).decode())"
#   fortune: you will pass EX280
```
On a Linux/macOS CRC host you can also try `nc $(crc ip) $NP`. In the exam, with MetalLB, use the external IP
and the service port: `nc <EXTERNAL-IP> 9000` or `curl telnet://<EXTERNAL-IP>:9000`.

MetalLB, for reference (installed by an admin as an operator):
```yaml
apiVersion: metallb.io/v1beta1
kind: IPAddressPool
metadata: {name: lab-pool, namespace: metallb-system}
spec: {addresses: ["192.168.50.20-192.168.50.30"]}
---
apiVersion: metallb.io/v1beta1
kind: L2Advertisement
metadata: {name: lab-l2, namespace: metallb-system}
```

### Traps
- `--port` is the service port, `--target-port` the container port; get them backwards and endpoints exist but
  nothing answers.
- A route to a TCP service "works" in `oc get route` but never carries raw TCP.

---

## Scenario 13: Cluster resource quota

### Concepts
- A **ResourceQuota** limits one project. A **ClusterResourceQuota** limits a **group** of projects **in total**,
  chosen by a project **label** selector or **annotation** selector (for example everything one user requested:
  `openshift.io/requester=<user>`).
- Project users see their share with `oc describe appliedclusterresourcequota` (they can't read the cluster object).
- When a quota covers `requests.cpu`/`requests.memory`, every new pod must declare requests (or get them from a
  LimitRange), or it is rejected with "must specify requests".

### Answer
```bash
oc label namespace blue-web team=blue
oc label namespace blue-db team=blue
oc create clusterresourcequota blue-team --project-label-selector=team=blue \
  --hard=pods=8,requests.cpu=2,requests.memory=2Gi
oc describe clusterresourcequota blue-team        # Namespace Selector: [blue-db blue-web], Used vs Hard
```
By requester instead of label: `oc create clusterresourcequota for-ripley --project-annotation-selector=openshift.io/requester=ripley --hard=pods=10`.

### Traps
- `--project-label-selector` matches **namespace** labels; labelling deployments does nothing.
- Hard values are totals across all selected projects, not per project.

---

## Scenario 14: Install and uninstall an operator

### Concepts
- Operators come from **catalog sources** in `openshift-marketplace` (redhat-operators, certified-operators,
  community-operators, redhat-marketplace). `oc get packagemanifests` lists what's available.
- OLM install = **OperatorGroup** (which namespaces the operator watches) + **Subscription** (package, channel,
  catalog source, approval). OLM then creates an **InstallPlan** and a **ClusterServiceVersion (CSV)**; the CSV
  reaching `Succeeded` means installed.
- `installPlanApproval: Manual` means every install/upgrade waits until you approve the InstallPlan.
- Uninstall = delete Subscription **and** CSV (deleting only the subscription leaves the operator running).
  CRDs and the operator's custom resources stay unless you delete them.
- Console way: Operators > OperatorHub > search > Install (choose channel, namespace, approval). Uninstall from
  Operators > Installed Operators > ⋮ > Uninstall Operator. Fine in the exam if it's faster for you.

### Answer
```bash
oc get packagemanifests -n openshift-marketplace | grep -i integrity
oc describe packagemanifest file-integrity-operator -n openshift-marketplace | grep -A3 -i -E 'channels|install modes|catalog source'
```
```yaml
# fio.yaml
apiVersion: v1
kind: Namespace
metadata:
  name: openshift-file-integrity
  labels:
    openshift.io/cluster-monitoring: "true"
    pod-security.kubernetes.io/enforce: privileged
---
apiVersion: operators.coreos.com/v1
kind: OperatorGroup
metadata:
  name: file-integrity-operator
  namespace: openshift-file-integrity
spec:
  targetNamespaces:
  - openshift-file-integrity
---
apiVersion: operators.coreos.com/v1alpha1
kind: Subscription
metadata:
  name: file-integrity-operator
  namespace: openshift-file-integrity
spec:
  channel: stable
  installPlanApproval: Automatic
  name: file-integrity-operator
  source: redhat-operators
  sourceNamespace: openshift-marketplace
```
```bash
oc apply -f fio.yaml
oc get sub,installplan,csv -n openshift-file-integrity -w     # wait for PHASE Succeeded
oc get pods -n openshift-file-integrity

# with installPlanApproval: Manual you would approve like this:
oc get installplan -n openshift-file-integrity
oc patch installplan <install-xxxxx> -n openshift-file-integrity --type=merge -p '{"spec":{"approved":true}}'
```
Uninstall:
```bash
CSV=$(oc get subscription file-integrity-operator -n openshift-file-integrity -o jsonpath='{.status.installedCSV}')
oc delete subscription file-integrity-operator -n openshift-file-integrity
oc delete csv "$CSV" -n openshift-file-integrity
oc delete namespace openshift-file-integrity
# optional full clean-up: oc get crd | grep fileintegrit  then oc delete crd <name>
```

### Traps
- `source` must be the catalog's name from the packagemanifest (`redhat-operators` here), not "Red Hat Operators".
- The OperatorGroup's target namespaces must fit the operator's supported install modes
  (OwnNamespace / SingleNamespace / AllNamespaces). AllNamespaces operators go in `openshift-operators`, which
  already has a global OperatorGroup; don't add a second one there.
- `oc new-project` refuses names starting with `openshift-`; use `oc create namespace` or YAML.
- On CRC the catalog pods need internet access and some memory; if `packagemanifests` is empty, check
  `oc get catalogsource,pods -n openshift-marketplace`.

---

## Scenario 15: Troubleshoot: the shop is down

### Concepts: a troubleshooting order that always works
1. `oc get pods` → status? (`ImagePullBackOff`, `CrashLoopBackOff`, `Pending`, `0/1 Running`)
2. `oc describe pod` → **Events** at the bottom say why. `oc get events --sort-by=.lastTimestamp`.
3. `oc logs pod` (add `--previous` for a crashed container).
4. Service: `oc get endpoints SVC`. Empty = selector doesn't match ready pods. IP:wrong-port = targetPort wrong.
5. Route: `oc describe route` → which service and port it targets; `curl -v` the host.
6. From inside: `oc exec deploy/x -- curl -s localhost:8080` (app itself OK?) and
   `oc debug deploy/x` (a copy of the pod with a shell, useful when the pod crashes).

### Answer
```bash
oc project market
oc get pods                                    # ImagePullBackOff
oc describe pod -l app=shop | tail             # ...python-311:latst: manifest unknown
oc set image deployment/shop shop=registry.access.redhat.com/ubi9/python-311:latest

oc get pods                                    # Running but 0/1 READY
oc describe pod -l app=shop | tail             # Readiness probe failed: HTTP probe failed with statuscode: 404
oc set probe deployment/shop --readiness --get-url=http://:8080/ --period-seconds=5

oc get pods                                    # 1/1, but the route still answers 503
oc get endpoints shop                          # 10.x.x.x:8081  <- service sends to the wrong port
oc get svc shop -o yaml | grep -A4 ports       # targetPort: 8081
oc patch svc shop --type=json -p '[{"op":"replace","path":"/spec/ports/0/targetPort","value":8080}]'
#   (or oc edit svc shop)
curl http://shop-market.apps-crc.testing       # shop is open
```

### Traps
- Deleting and recreating instead of fixing loses points when the task says "fix".
- Removing the probe "fixes" readiness but breaks the requirement; fix its path or port instead.
- `oc expose` again won't help a wrong targetPort; the route points at the service, the service at the pods.

---

## Scenario 16: Image digest, health probes and resources

### Concepts
- A **tag** (`:latest`, `:1`) can move to a new image; a **digest** (`@sha256:...`) is the content hash and
  never changes. Pinning by digest makes deployments repeatable. A multi-arch image has an index (manifest list)
  digest plus one digest per architecture; either is valid in an image reference.
- Where to find a digest: a running pod's `status.containerStatuses[].imageID`, `oc image info <image>`,
  `skopeo inspect docker://<image>`, or `oc get istag` for image streams.
- Image streams (`oc import-image`, `oc tag`, `oc get is,istag`) track tags and digests inside OpenShift;
  `oc set triggers` can roll out a deployment when an image stream tag changes.
- **Readiness** probe failing → pod removed from service endpoints (no traffic), not restarted.
  **Liveness** failing → container restarted. **Startup** probe → holds the other two until the app has started.
- Requests = what the scheduler reserves (and what HPA percentages use); limits = the hard cap (CPU throttled,
  memory over limit → OOMKilled).

### Answer
```bash
oc project reliable
oc get pod -l app=steady -o jsonpath='{.items[0].status.containerStatuses[0].imageID}{"\n"}'
#   registry.access.redhat.com/ubi9/python-311@sha256:abc...
oc set image deployment/steady steady=registry.access.redhat.com/ubi9/python-311@sha256:abc...
#   alternative: oc image info registry.access.redhat.com/ubi9/python-311:latest   (look at Digest:)

oc set probe deployment/steady --readiness --get-url=http://:8080/ --initial-delay-seconds=5
oc set probe deployment/steady --liveness --open-tcp=8080
oc set resources deployment/steady --requests=cpu=50m,memory=64Mi --limits=memory=256Mi

oc rollout status deployment/steady
oc describe deployment steady | grep -E 'Image|Liveness|Readiness|Limits|Requests' -A1
```
Tip: every `oc set` triggers a rollout. `oc rollout pause deployment/steady` first and
`oc rollout resume deployment/steady` at the end gives a single rollout. `oc rollout history` and
`oc rollout undo deployment/steady --to-revision=N` take you back.

### Traps
- `--get-url=http://:8080/` (empty host = the pod's IP). `--open-tcp=8080` for a TCP probe.
- A liveness probe with too short a delay on a slow app gives an endless restart loop.
- `oc set image` needs the **container** name (`steady=`), not the deployment name; check with
  `oc get deploy steady -o jsonpath='{.spec.template.spec.containers[*].name}'`.

---

## Scenario 17: ConfigMap and Secret in a deployment

### Concepts
- ConfigMaps hold plain configuration, Secrets hold sensitive values (base64-encoded, not encrypted, but
  access-controlled separately). Both can be used as **environment variables** or **files** (volumes).
- As a volume, each key becomes a file in the mount directory. Volume contents update in running pods after a
  short delay; environment variables only change when pods restart.
- `oc set env --from=secret/NAME --prefix=P_` adds an `envFrom` with all keys; `oc set env --from=secret/NAME
  --keys=a,b` adds individual `valueFrom` entries.

### Answer
```bash
oc project configs
oc create configmap notice-page --from-file=$HOME/ex280-extra/notice/index.html   # key = file name index.html
MSYS_NO_PATHCONV=1 oc set volume deployment/notice --add --name=page \
  --type=configmap --configmap-name=notice-page --mount-path=/site

oc create secret generic notice-db --from-literal=user=admin --from-literal=password=redhat123
MSYS_NO_PATHCONV=1 oc set volume deployment/notice --add --name=db \
  --type=secret --secret-name=notice-db --mount-path=/etc/notice-db --read-only
oc set env deployment/notice --from=secret/notice-db --prefix=DB_

curl http://notice-configs.apps-crc.testing
oc exec deploy/notice -- env | grep DB_                    # DB_user=admin DB_password=redhat123
MSYS_NO_PATHCONV=1 oc exec deploy/notice -- ls /etc/notice-db    # password user
```

### Traps
- Without `MSYS_NO_PATHCONV=1`, Git Bash mounts the volume at `C:/Program Files/Git/site`. With it on the
  `--from-file=$HOME/...` command, `oc.exe` gets `/c/Users/...`, which Windows can't open. Use it only where
  the path is inside the container.
- `oc set volume --add` on a path that is already mounted needs `--overwrite`.
- `oc create secret generic --from-literal` encodes for you; in YAML `data:` you must base64 yourself, or use
  `stringData:` for plain text.
- `oc extract secret/notice-db --to=-` prints decoded values: quick check.

---

## Quick reference: things the exam assumes you can do without thinking

| Task | Command |
|---|---|
| Who am I / which cluster | `oc whoami`, `oc whoami --show-server`, `oc whoami --show-console` |
| Can X do Y? | `oc auth can-i create pods -n P --as=user` |
| Who can do Y? | `oc adm policy who-can delete pods -n P` |
| Which SCC does a pod need? | `oc get pod P -o yaml \| oc adm policy scc-subject-review -f -` |
| Let an SA run as any UID | `oc adm policy add-scc-to-user anyuid -z SA -n P` |
| Self-provisioning off | `oc adm policy remove-cluster-role-from-group self-provisioner system:authenticated:oauth` |
| Generate YAML | `oc create deployment x --image=i --dry-run=client -o yaml` |
| Field docs | `oc explain deployment.spec.template.spec.containers.livenessProbe` |
| Cluster health | `oc get nodes`, `oc get co`, `oc adm top nodes`, `oc get clusterversion` |
| Node debugging | `oc debug node/NAME` then `chroot /host` |
| Logs of a crashed container | `oc logs POD --previous` |
| Events | `oc get events -n P --sort-by=.lastTimestamp` |
| Taints / labels | `oc adm taint node N key=val:NoSchedule-`, `oc label node N key=val` |
| Rollouts | `oc rollout status/history/undo/restart deployment/x` |
| HPA | `oc autoscale deployment/x --min 2 --max 5 --cpu-percent 70` |
| Docs in the exam | the product documentation is available offline in the exam browser; know where "Authentication and authorization", "Networking" and "Nodes" live |
