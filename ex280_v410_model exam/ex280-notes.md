# EX280 study notes (mock exam on CRC)

Running notes for the mock exam at github.com/akiilhan/ex280-1, practised on CRC (OpenShift Local).
One section per question. Each section has: Task, Docs, Concepts, Hints, Answer, Verify, Common mistakes.

**Docs links** point to OpenShift Container Platform **4.22** (the version the current EX280 is based on), using the new one-page-per-topic addresses (`.../4.22/<area>-<topic>`). All were opened and checked on 2026-12-26. The exam gives you the product docs, so practise finding these pages.

**Imperative commands (`oc create ...`, `oc adm ...`) in the docs:** the topic pages mostly show YAML + `oc apply`. The one-line commands are in the CLI reference, with examples for every command (Ctrl+F e.g. `oc create secret generic`, `oc create quota`, `oc adm policy`):
- [OpenShift CLI (oc) developer commands](https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/reference-oc_by_example_content)
- [OpenShift CLI (oc) administrator commands](https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/reference-oc_adm_by_example_content)
- Fastest of all on the exam: `oc <command> --help` (e.g. `oc create secret generic --help`) shows the same examples in the terminal.

**Contents**
- [My lab setup (Windows/CRC)](#my-lab-setup-windowscrc)
- [Question 1: HTPasswd identity provider](#question-1-htpasswd-identity-provider)
- [Question 2: Cluster permissions](#question-2-cluster-permissions)
- [Question 3: Project permissions](#question-3-project-permissions)
- [Question 4: Groups](#question-4-groups)
- [Question 5: Quotas](#question-5-quotas)
- [Question 6: Limits (LimitRange)](#question-6-limits-limitrange)
- [Question 7: Deploy an application (rocky)](#question-7-deploy-an-application-rocky)
- [Question 8: Scale an application manually](#question-8-scale-an-application-manually)
- [Question 9: Scale an application automatically](#question-9-scale-an-application-automatically)
- [Question 10: Secure route (oxcart)](#question-10-secure-route-oxcart)
- [Question 11: Secret (magic)](#question-11-secret-magic)
- [Question 12: Use a secret in an app (qed)](#question-12-use-a-secret-in-an-app-qed)
- [Question 13: Service account (ex280sa)](#question-13-service-account-ex280sa)
- [Question 14: Deploy an application (oranges)](#question-14-deploy-an-application-oranges)
- [Question 15: Deploy an application (voyager)](#question-15-deploy-an-application-voyager)
- [Question 16: Deploy an application (atlas)](#question-16-deploy-an-application-atlas)

---

## My lab setup (Windows/CRC)

**Machine:** company Windows laptop. Git Bash (MINGW64) for `oc`. Windows `sudo` is disabled.

**What CRC gives you:** only `crc` and `oc` (Windows binaries). No `htpasswd` or other Linux tools.

**Getting htpasswd: WSL Ubuntu**
- Install: `sudo apt install apache2-utils` (Ubuntu). On the RHEL exam box it's `dnf install httpd-tools`.
- **Opening Ubuntu:** from PowerShell or Git Bash run
  ```bash
  wsl -d Ubuntu
  ```
  `wsl` = Windows Subsystem for Linux (runs a real Linux inside Windows). `-d` = `--distribution`: which installed Linux to start. It opens your existing Ubuntu; it doesn't install anything.
  - `wsl -l -v`: list installed distros and whether they're running
  - `exit`: leave Ubuntu and go back to Windows
  - `cd /mnt/c/Users/P1374838`: your Windows home folder, which Git Bash (`~`) and `oc.exe` can also read
  - Use Ubuntu for Linux tools CRC doesn't give you: `htpasswd` (Q1), `openssl` (Q10).
- Plain `wsl` opened a Docker/Podman distro (prompt `-sh`, paths like `/mnt/host/c`). Use `wsl -d Ubuntu`, or make it default once: `wsl --set-default Ubuntu`.
- Write files to `/mnt/c/Users/P1374838/` so Git Bash sees them as `~/users.htpasswd`.

**Using oc inside Ubuntu:** add to `~/.bashrc`
```bash
alias oc='/mnt/c/Users/P1374838/.crc/bin/oc/oc.exe'
```
Type it by hand. Pasting added a stray space before `.crc`, which gave `Is a directory`. Check with `tail -1 ~/.bashrc`, then `source ~/.bashrc`.

**No-WSL alternative:** run htpasswd inside a pod
```bash
oc run htpw --rm -i --restart=Never \
  --image=registry.access.redhat.com/ubi9/httpd-24 -- htpasswd -nbB user pass
```

**curl from WSL Ubuntu: use `curl.exe`**
- Plain `curl http://rocky.apps-crc.testing` in WSL fails: `Failed to connect ... port 80`.
- Why: CRC on Windows listens only on **Windows'** `127.0.0.1`, and `*.apps-crc.testing` is resolved through the **Windows** hosts file. WSL's Linux programs run in their own separate network, so they can't reach it.
- `curl.exe` works because WSL runs the **Windows** curl as a Windows process, using Windows networking and the Windows hosts file. Same reason `oc` works in WSL: it's the `oc.exe` alias.
- Git Bash `curl` and the browser also work. On the real exam, plain `curl` is fine.

**Running the practice scripts (questions 7-16) from Git Bash**
```bash
# scripts downloaded to C:\Users\P1374838\ex280-crc\  (= ~/ex280-crc in Git Bash)
cd ~/ex280-crc
sed -i 's/\r$//' *.sh                                  # only if you see $'\r': command not found
oc login -u jobs -p sestiver https://api.crc.testing:6443   # any cluster-admin
bash ex280-crc-setup.sh          # or: bash ex280-crc-setup.sh --taint
bash ex280-crc-grade.sh 7        # check one question;  no number = all
bash ex280-crc-reset.sh          # wipe the practice projects to start again
```

**CRC glitch: pod stuck in `ContainerCreating` with `Multus ... error waiting for pod: Unauthorized`**
Not an exam problem. CRC's network component (Multus) has stale credentials, usually after the VM was stopped/suspended. Fix (as a cluster-admin):
```bash
oc delete pod -n openshift-multus -l app=multus     # DaemonSet recreates them with fresh credentials
oc get pods -n openshift-multus -w                  # wait until Running
oc delete pod -n <project> <stuck-pod>              # or just wait; the deployment makes a new one
```
Still failing → `crc stop` then `crc start` (PowerShell).

**CRC glitch: pod `Evicted` (low on ephemeral-storage), new pod `Pending` with `untolerated taint(s)`**
CRC's VM disk is nearly full, so the node marks itself `node.kubernetes.io/disk-pressure:NoSchedule` and nothing new can start. Not an exam problem (don't remove that taint by hand; the node sets it).
```bash
oc describe node crc | grep -A3 Taints                       # disk-pressure?
oc delete pod -A --field-selector=status.phase=Failed        # clean up evicted/error pods
# give the node a few minutes: it deletes unused images itself, then lifts the taint
# lasting fix: a bigger VM disk (PowerShell)
crc stop
crc config set disk-size 60      # GiB; can only grow
crc start
```

**CRC glitch: `ImagePullBackOff` with `lookup registry.access.redhat.com on 192.168.127.1:53: no such host`**
The CRC VM can't resolve internet names (its DNS goes through the laptop). Often after the laptop switches network or VPN, or when the image was cleaned away under disk pressure and must be pulled again. Not an exam problem.
```bash
curl.exe -sI https://registry.access.redhat.com/v2/ | head -1     # from Windows: does the laptop reach it?
oc delete pod -n <project> <pod>                                  # retry now instead of waiting for back-off
```
Laptop reaches it but CRC doesn't → `crc stop` then `crc start`. Laptop can't either → fix VPN/proxy first (behind a corporate proxy: `crc config set http-proxy ...` / `https-proxy ...`).

**Useful CRC facts**
- kubeadmin password: `crc console --credentials`
- Console URL: `oc whoami --show-console` (works on the exam too), or `oc get route console -n openshift-console`, or on CRC `crc console --url`. On CRC it's `https://console-openshift-console.apps-crc.testing`.
- API: `https://api.crc.testing:6443` · apps domain: `apps-crc.testing`
- **`apps.domainXX.example.com` in any question is a placeholder.** On CRC replace it with `apps-crc.testing` (e.g. `rocky.apps-crc.testing`); on the exam use the real domain. Find a cluster's apps domain with `oc get ingresses.config cluster -o jsonpath='{.spec.domain}'; echo`

---

## Question 1: HTPasswd identity provider

### Task
Configure an HTPasswd identity provider named `ex280-htpasswd`, using secret `ex280-idp-secret`, with these users:

| User | Password |
|---|---|
| armstrong | indionce |
| collins | veraster |
| aldrin | roonkere |
| jobs | sestiver |
| wozniak | glegunge |

### Docs (OCP 4.22)
- [About htpasswd authentication](https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/secure-identity_provider_htpasswd_about)
- [Create an htpasswd file using Linux](https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/secure-identity_provider_creating_htpasswd_file_linux)
- [Create the htpasswd secret](https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/secure-identity_provider_htpasswd_secret)
- [Sample htpasswd CR](https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/secure-identity_provider_htpasswd_cr)
- [Add an identity provider to your cluster](https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/secure-identity_provider_add)
- [Update users for an htpasswd identity provider](https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/secure-identity_provider_htpasswd_update_users)

### Concepts
- A fresh cluster only has `kubeadmin`. Real users come from an identity provider (IdP).
- Three pieces, in order:
  1. **htpasswd file**: one `user:hash` line per user.
  2. **Secret** in `openshift-config`, with the file stored under the key **`htpasswd`**.
  3. **OAuth `cluster` CR**: an `identityProviders` entry (`type: HTPasswd`, `mappingMethod: claim`, `htpasswd.fileData.name: <secret>`).
- `htpasswd` flags:
  - `-c` create the file (**overwrites** it, so first user only)
  - `-B` bcrypt hash
  - `-b` take the password from the command line
  - `-n` print to stdout instead of a file
  - Combined: `-cBb` for the first user, `-Bb` for the rest.
- bcrypt is a one-way, salted, deliberately slow hash; OpenShift recommends it. The username isn't part of the hash, so a typo'd username can be fixed with `sed` without re-hashing.

### Hints
- Build the whole file first, `cat` it, then create the secret.
- Where the file lives doesn't matter (`/tmp` is fine on the exam).
- Use `oc edit oauth cluster` and **add** to the list; don't replace what's there.

### Answer
```bash
# 1. htpasswd file
htpasswd -cBb /tmp/users.htpasswd armstrong indionce
htpasswd -Bb  /tmp/users.htpasswd collins   veraster
htpasswd -Bb  /tmp/users.htpasswd aldrin    roonkere
htpasswd -Bb  /tmp/users.htpasswd jobs      sestiver
htpasswd -Bb  /tmp/users.htpasswd wozniak   glegunge
cat /tmp/users.htpasswd        # 5 lines, names spelled right

# 2. secret (key MUST be htpasswd)
oc create secret generic ex280-idp-secret \
  --from-file=htpasswd=/tmp/users.htpasswd -n openshift-config

# 3. OAuth CR
oc edit oauth cluster
```
Add under `spec:`
```yaml
spec:
  identityProviders:
  - name: ex280-htpasswd
    mappingMethod: claim
    type: HTPasswd
    htpasswd:
      fileData:
        name: ex280-idp-secret
```

### Verify
```bash
oc get pods -n openshift-authentication -w   # wait for new oauth pods to be Running
oc login -u armstrong -p indionce https://api.crc.testing:6443
oc whoami                                    # armstrong
```

### Updating users later
```bash
oc extract secret/ex280-idp-secret -n openshift-config --to /tmp --confirm   # writes /tmp/htpasswd
htpasswd -Bb /tmp/htpasswd newuser newpass        # or htpasswd -D /tmp/htpasswd user to delete
oc set data secret/ex280-idp-secret --from-file=htpasswd=/tmp/htpasswd -n openshift-config
```

### Common mistakes
- Using `-c` more than once wipes the file. Only the first user gets `-c`.
- Secret key not `htpasswd`: `--from-file=users.htpasswd` makes the key `users.htpasswd`, and the IdP fails. Use `--from-file=htpasswd=<path>`.
- Secret created in the wrong namespace. It must be `openshift-config`.
- Deleting CRC's existing IdP entry while editing OAuth. Append yours.
- Username typos (`armstong` vs `armstrong`). Always `cat` the file before creating the secret.

---

## Question 2: Cluster permissions

### Task
- `jobs` can perform cluster administration tasks
- `wozniak` can create projects
- `wozniak` cannot perform cluster administration tasks
- `armstrong` cannot create projects
- `kubeadmin` is not present

### Docs (OCP 4.22)
- [RBAC overview + default cluster roles table](https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/secure-rbac_overview)
- [Cluster role binding commands](https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/secure-rbac_cluster_role_binding_commands)
- [Create a cluster admin](https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/secure-rbac_creating_cluster_admin)
- [Disabling project self-provisioning](https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/administer-disabling_project_self_provisioning)
- [Remove the kubeadmin user](https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/secure-authentication_remove_kubeadmin)
- [Users (why "User not found" is OK)](https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/secure-rbac_users)

### Concepts
- **`cluster-admin`** cluster role = full control of the cluster. Grant with `add-cluster-role-to-user`.
- **`self-provisioner`** cluster role = can create projects (it allows `create projectrequests`).
- By default **every** logged-in user can create projects: the cluster role binding **`self-provisioners`** gives `self-provisioner` to the group **`system:authenticated:oauth`**.
  So "armstrong cannot create projects" means: take it away from that group, then give it back only to the users who should have it (wozniak).
- That binding has the annotation `rbac.authorization.kubernetes.io/autoupdate: "true"`. If left as true, the API server **restores the default subjects on restart**. Set it to `"false"` so your change sticks.
- **kubeadmin** is just a secret: `kubeadmin` in `kube-system`. Deleting the secret removes the user. **Irreversible**, so only do it after another cluster-admin works.
- Binding roles to a user name works even if the user hasn't logged in yet. `oc adm policy` warns `User "jobs" not found` because the `User` object is only created at first login (`mappingMethod: claim`). The binding just stores the name, so it applies once he logs in. Harmless; confirm with `oc get clusterrolebinding -o wide | grep jobs`.

### Hints
- Order matters: (1) jobs cluster-admin, (2) remove self-provisioning from everyone, (3) give it to wozniak, (4) log in as jobs and test, (5) delete kubeadmin last.
- "wozniak cannot do cluster admin" needs no command. Just don't give it to him, and verify.
- Docs pages to find (names are stable across 4.x): *Using RBAC to define and apply permissions*, *Disabling project self-provisioning* (under Projects > Configuring project creation), *Removing the kubeadmin user*.

### Answer
```bash
# as kubeadmin
# 1. jobs = cluster admin
oc adm policy add-cluster-role-to-user cluster-admin jobs

# 2. nobody self-provisions by default: empty the binding (keep it!), then stop auto-restore
oc describe clusterrolebinding self-provisioners      # see current subjects
oc patch clusterrolebinding.rbac self-provisioners -p '{"subjects": null}'
oc annotate clusterrolebinding self-provisioners \
  rbac.authorization.kubernetes.io/autoupdate=false --overwrite

# 3. wozniak can create projects
oc adm policy add-cluster-role-to-user self-provisioner wozniak

# 4. test jobs BEFORE deleting kubeadmin
oc login -u jobs -p sestiver https://api.crc.testing:6443
oc get nodes                                   # works = cluster admin

# 5. remove kubeadmin (logged in as jobs)
oc delete secret kubeadmin -n kube-system
```
**Gotcha (hit on CRC):** `oc adm policy remove-cluster-role-from-group self-provisioner system:authenticated:oauth` **deletes the whole binding** when that group was its only subject. Then `oc annotate ... self-provisioners` fails with `NotFound`, and on an API server restart OpenShift recreates the default binding, so everyone can create projects again. Use the patch method above instead.

Fix if you already deleted it: recreate the binding with no subjects and protect it.
```bash
oc create clusterrolebinding self-provisioners --clusterrole=self-provisioner
oc annotate clusterrolebinding self-provisioners \
  rbac.authorization.kubernetes.io/autoupdate=false --overwrite
oc auth can-i create projectrequests --as=armstrong   # no
oc auth can-i create projectrequests --as=wozniak     # yes (from his own binding)
```

### Verify
```bash
# as jobs (cluster-admin can impersonate with --as)
oc auth can-i create projectrequests --as=wozniak     # yes
oc auth can-i create projectrequests --as=armstrong   # no
oc auth can-i '*' '*' --as=wozniak                    # no
oc auth can-i '*' '*' --as=jobs                       # yes
oc get clusterrolebinding -o wide | grep jobs         # cluster-admin binding for jobs exists
oc get clusterrolebinding self-provisioners -o wide   # exists, no subjects
oc get clusterrolebinding -o wide | grep self-provisioner   # only wozniak has it
oc get secret kubeadmin -n kube-system                # NotFound

# or log in as each user
oc login -u armstrong -p indionce   # oc new-project test-a  -> Forbidden
oc login -u wozniak  -p glegunge    # oc new-project test-w  -> works; oc get nodes -> Forbidden
```

### Common mistakes
- Deleting kubeadmin before jobs has cluster-admin and you've logged in as jobs. You lock yourself out (on the exam there is no way back).
  On CRC only, rescue: `export KUBECONFIG=~/.crc/machines/crc/kubeconfig` (system:admin).
- Removing self-provisioner from `system:authenticated` (wrong group) instead of `system:authenticated:oauth`. Check the real subjects with `oc describe clusterrolebinding self-provisioners`.
- Forgetting the `autoupdate=false` annotation, so the default comes back after a restart.
- Using `add-role-to-user` (namespace role) instead of `add-cluster-role-to-user`.
- Testing armstrong with an old session: log in again after changing RBAC.
- **CRC only:** `oc delete secret kubeadmin -n kube-system` gives `NotFound`. CRC doesn't use that secret. kubeadmin is a line in CRC's own htpasswd IdP (secret `htpass-secret` in `openshift-config`, check with `oc get oauth cluster -o yaml`). To remove it on CRC, as jobs:
  ```bash
  oc extract secret/htpass-secret -n openshift-config --to /tmp/crc --confirm
  sed -i '/^kubeadmin:/d' /tmp/crc/htpasswd
  oc set data secret/htpass-secret --from-file=htpasswd=/tmp/crc/htpasswd -n openshift-config
  oc get identity | grep kubeadmin       # then oc delete identity <name>
  oc delete user kubeadmin
  ```
  `crc start` may add kubeadmin back. On the real exam, the `kube-system` secret method is the right one.
- Typo in the role name (`selfpprovisioner`): `oc` only **warns** `role not found` and still creates a binding to a role that doesn't exist. It grants nothing (`can-i` says `no - RBAC: clusterrole ... not found`). Re-run with the right name, then remove the junk binding:
  `oc adm policy remove-cluster-role-from-user selfpprovisioner wozniak`
  Read warnings, and find leftovers with `oc get clusterrolebinding -o wide | grep wozniak`.
- `Warning: resource 'projectrequests' is not namespace scoped`: harmless. `can-i` checks in your current project by default, but projectrequests is cluster-wide, so the namespace is ignored. Add `-A` to silence it: `oc auth can-i create projectrequests --as=wozniak -A`.

---

## Question 3: Project permissions

### Task
- Projects exist: `apollo`, `manhattan`, `gemini`, `bluebook`, `titan`
- `armstrong` is an administrator for `apollo` and `gemini`
- `wozniak` can view `titan` but not administer or delete it

### Docs (OCP 4.22)
- [Creating a project by using the CLI](https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/develop-creating_a_project_using_the_cli)
- [Default roles (admin / edit / view)](https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/secure-rbac_overview)
- [Add roles to users](https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/secure-rbac_adding_roles)
- [Local role binding commands](https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/secure-rbac_local_role_binding_commands)

### Concepts
- Default **project-level** roles (cluster roles used inside one namespace with a RoleBinding):
  | Role | Can do |
  |---|---|
  | `admin` | everything in the project, incl. managing rolebindings and deleting the project |
  | `edit` | create/change most objects, but not roles/rolebindings |
  | `view` | read-only, can't see secrets |
- `add-role-to-user ROLE USER -n PROJECT` = RoleBinding in **one** project.
  `add-cluster-role-to-user` = ClusterRoleBinding on **all** projects (wrong here).
- Whoever creates a project with `oc new-project` automatically becomes its `admin`.
  `oc adm new-project` (admin command) creates it **without** that binding and doesn't switch your current project.

### Hints
- Create the projects as a cluster admin (jobs), not as wozniak or armstrong, or they become admin of them.
- Always pass `-n <project>` so the binding lands in the right project.
- "View but not administer" = just `view`. Nothing to remove, as long as wozniak didn't create titan.

### Answer
```bash
# as jobs (cluster-admin)
# create the projects, one per line
oc new-project apollo
oc new-project manhattan
oc new-project gemini
oc new-project bluebook
oc new-project titan
# oc new-project switches you into the new project and makes you (jobs) its admin, which is harmless here

# alternative: create without switching project or adding you as admin
oc adm new-project apollo        # same for the others

# or all five in one line
for p in apollo manhattan gemini bluebook titan; do oc new-project $p; done

oc adm policy add-role-to-user admin armstrong -n apollo
oc adm policy add-role-to-user admin armstrong -n gemini
oc adm policy add-role-to-user view  wozniak   -n titan
```

### Verify
```bash
oc get projects
oc get rolebinding -n apollo -o wide | grep armstrong      # admin
oc get rolebinding -n titan  -o wide                       # wozniak only in view; not in admin
oc auth can-i create rolebindings -n apollo --as=armstrong # yes
oc auth can-i get pods            -n titan  --as=wozniak   # yes
oc auth can-i create deployments  -n titan  --as=wozniak   # no
oc auth can-i delete projects     -n titan  --as=wozniak   # no
```

### Common mistakes
- Forgetting `-n`: the binding goes into whatever project you're currently in.
- Using `add-cluster-role-to-user view wozniak`: he can then view **every** project.
- Creating titan while logged in as wozniak: he becomes its admin. Fix with `oc adm policy remove-role-from-user admin wozniak -n titan`.
- Role name typos (`veiw`): like Q2, `oc` only warns `role not found`. Read the warnings.

---

## Question 4: Groups

### Task
- `armstrong` is in group `commander`
- `collins` and `aldrin` are in group `pilot`
- `commander` has `edit` in project `apollo`
- `pilot` has `view` in project `apollo`

### Docs (OCP 4.22)
- [Groups](https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/secure-rbac_groups)
- [Local role binding commands (add-role-to-group)](https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/secure-rbac_local_role_binding_commands)
- [API impersonation (--as / --as-group)](https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/secure-authentication_api_impersonation)

### Concepts
- A **group** is a cluster-wide list of user names (`oc get groups`). Give a role to the group once, and every member gets it.
- Group commands live under `oc adm groups`: `new`, `add-users`, `remove-users`.
- Group roles use the `-group` version of the policy commands: `add-role-to-group ROLE GROUP -n PROJECT`.
- Permissions **add up**. armstrong is already `admin` in apollo (Q3), so getting `edit` through commander changes nothing for him; there is no "deny" in RBAC.

### Hints
- Create the group and add users in one command: `oc adm groups new <group> <user> <user>`.
- It's the same project role commands as Q3, just with `-group` and `-n apollo`.

### Answer
```bash
# as jobs (cluster-admin)
oc adm groups new commander armstrong
oc adm groups new pilot collins aldrin
# (if a group already exists: oc adm groups add-users pilot collins aldrin)

oc adm policy add-role-to-group edit commander -n apollo
oc adm policy add-role-to-group view pilot     -n apollo
```

### Verify
```bash
oc get groups                                   # commander: armstrong; pilot: collins, aldrin
oc get rolebinding -n apollo -o wide            # edit -> commander, view -> pilot
oc auth can-i create deployments -n apollo --as=collins --as-group=pilot   # no (view only)
oc auth can-i get pods           -n apollo --as=collins --as-group=pilot   # yes
# without --as-group, collins gets "no" for get pods: --as doesn't load his groups
oc auth can-i create deployments -n apollo --as=armstrong --as-group=commander   # yes
```
**Why `--as-group` is needed**
- `--as=collins` makes the API server pretend to be the user collins, but only with the name: **none of his groups come along**. Group membership is normally added when a user actually logs in.
- collins has no role of his own in apollo. His `view` comes only from the `pilot` group. So `--as=collins` alone answers `no` even for `get pods`, though the setup is correct.
- `--as-group=pilot` adds the group to the pretend user, so the check matches what collins really gets after logging in. You can repeat it for several groups.
- armstrong's checks say `yes` even without the group, because he also has `admin` on apollo from Q3 as a user. To test just the group role, use a user who only has it through the group.
- Most reliable check: log in as the user (`oc login -u collins -p veraster`) and try it, e.g. `oc get pods -n apollo` (works) and `oc create deployment test --image=nginx -n apollo` (Forbidden).
- Only a cluster admin can use `--as`/`--as-group` (impersonation), so run these checks as jobs.

### Common mistakes
- Using `add-role-to-user edit commander`: that grants the role to a **user** called "commander", not the group.
- Forgetting `-n apollo`.
- `oc adm groups new pilot collins` then `oc adm groups new pilot aldrin`: the second fails (`AlreadyExists`). Use `add-users`.
- Group name typos: groups aren't checked when you bind a role, so a typo makes a binding to an empty group. Check with `oc get groups`.

---

## Question 5: Quotas

### Task
ResourceQuota `ex280-quota` in project `manhattan`:
- memory across all containers ≤ `1Gi`
- CPU across all containers ≤ `2` cores
- replication controllers ≤ 3, pods ≤ 3, services ≤ 6

### Docs (OCP 4.22)
- [Resources managed by quotas](https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/optimize-quotas_resources_managed)
- [Sample resource quota definitions](https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/optimize-quotas_sample_resource_quotas_def)
- [Creating a quota](https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/optimize-quotas_creating_a_quota)
- [Creating object count quotas](https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/optimize-quotas_creating_object_count_quotas)
- [Viewing a quota](https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/optimize-quotas_viewing_quotas)

### Concepts
- A **ResourceQuota** caps the **total** used by one project (sum of all pods/objects). Compare LimitRange (Q6), which sets limits **per pod/container**.
- Two kinds of limits in one quota:
  - **Compute**: `cpu` / `memory` (same as `requests.cpu` / `requests.memory`), or `limits.cpu` / `limits.memory`.
  - **Object counts**: `pods`, `services`, `replicationcontrollers`, `secrets`, `configmaps`, ...
- CPU units: `2` = 2 cores = `2000m`. Memory: `1Gi` (binary, 1024 Mi), not `1G`.
- Once a quota limits cpu/memory, every new pod in the project **must set requests** for them, or it's rejected (unless a LimitRange adds defaults).
- Quotas only block **new** objects; existing ones over the limit stay.

### Hints
- One command does it all: `oc create quota NAME --hard=key=value,key=value -n PROJECT`.
- "consumed" here = `memory`/`cpu` (requests). The CRC grade script accepts `memory`, `requests.memory` or `limits.memory`.
- `oc create quota --help` shows the example syntax during the exam.

### Answer
```bash
oc create quota ex280-quota \
  --hard=memory=1Gi,cpu=2,replicationcontrollers=3,pods=3,services=6 \
  -n manhattan
```
YAML equivalent (`oc apply -f`):
```yaml
apiVersion: v1
kind: ResourceQuota
metadata:
  name: ex280-quota
  namespace: manhattan
spec:
  hard:
    memory: 1Gi
    cpu: "2"
    replicationcontrollers: "3"
    pods: "3"
    services: "6"
```

### Verify
```bash
oc describe quota ex280-quota -n manhattan    # shows Used vs Hard for each item
oc get quota -n manhattan
```

### Common mistakes
- Forgetting `-n manhattan`.
- `1G` instead of `1Gi` (1G = 1,000,000,000 bytes; not what's asked).
- `cpu=2000` (2000 cores) instead of `2` or `2000m`.
- Spaces after commas in `--hard`: `--hard=pods=3, services=6` breaks the command.
- Wrong resource name: it's `replicationcontrollers` (plural, lowercase), not `rc`.

---

## Question 6: Limits (LimitRange)

### Task
LimitRange `ex280-limits` in project `bluebook`:
- **Pod** memory 5Mi–300Mi, CPU 10m–500m
- **Container** memory 5Mi–300Mi (default request 100Mi), CPU 10m–500m (default request 100m)

### Docs (OCP 4.22)
- [About limit ranges](https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/optimize-nodes_cluster_limit_ranges_about)
- [About component limits (Container / Pod fields)](https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/optimize-nodes_cluster_limit_ranges_limits)
- [Create a Limit Range](https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/optimize-nodes_cluster_limit_ranges_creating)
- [View a limit](https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/optimize-nodes_cluster_limit_ranges_viewing)

### Concepts
- A **LimitRange** sets min/max **per pod or per container**, and can fill in defaults. A ResourceQuota (Q5) caps the **project total**.
- `spec.limits` is a list; each entry has a `type`: `Pod`, `Container` (also `PersistentVolumeClaim`, `openshift.io/Image`...).
- Fields per entry:
  | Field | Meaning | Allowed on |
  |---|---|---|
  | `min` / `max` | smallest / largest allowed | Pod, Container |
  | `defaultRequest` | request added if the container sets none | Container only |
  | `default` | limit added if the container sets none | Container only |
- If you set `max` but no `default`, the default limit becomes `max`.
- Like quotas, it only checks pods created **after** it exists.
- There is **no `oc create limitrange`** command: you write YAML.

### Hints
- Two entries: one `type: Pod` (min/max only), one `type: Container` (min/max + `defaultRequest`).
- Get a YAML skeleton from the docs (search "LimitRange") or `oc explain limitrange.spec.limits`.
- Indentation is where it goes wrong. Use 2 spaces, no tabs.
- **No need to memorise the YAML.** Remember the shape (`spec.limits` list → `type` + `min`/`max`/`defaultRequest`/`default`) and get the rest from:
  - **Web console:** Administration > LimitRanges > Create LimitRange gives a sample YAML. Edit the values, set the namespace, Create.
  - **Docs:** search "LimitRange" and copy the example.
  - **`oc explain limitrange.spec.limits --recursive`** lists every field name and where it goes.

### Answer
```bash
cat <<EOF | oc apply -f -
apiVersion: v1
kind: LimitRange
metadata:
  name: ex280-limits
  namespace: bluebook
spec:
  limits:
  - type: Pod
    min:
      memory: 5Mi
      cpu: 10m
    max:
      memory: 300Mi
      cpu: 500m
  - type: Container
    min:
      memory: 5Mi
      cpu: 10m
    max:
      memory: 300Mi
      cpu: 500m
    defaultRequest:
      memory: 100Mi
      cpu: 100m
EOF
```
(Or save it as `limits.yaml` with `vi` and run `oc apply -f limits.yaml`.)

### Verify
```bash
oc describe limitrange ex280-limits -n bluebook   # table: Type / Resource / Min / Max / Default Request
# optional real test: defaults get filled in
oc run test --image=registry.access.redhat.com/ubi9/ubi-minimal -n bluebook -- sleep 300
oc get pod test -n bluebook -o jsonpath='{.spec.containers[0].resources}'; echo
oc delete pod test -n bluebook
```

### Common mistakes
- Putting `defaultRequest` under `type: Pod`: it's rejected (Container only).
- Mixing up `default` (default **limit**) and `defaultRequest` (default **request**). The task asks for request.
- Wrong units: `100M` vs `100Mi`, `0.1` vs `100m` (the same CPU, but write `m` values to match the task).
- Missing `namespace: bluebook` in the YAML and no `-n bluebook`: it lands in your current project.

---

## Question 7: Deploy an application (rocky)

### Task
App `rocky` in project `bullwinkle` must be reachable at `http://rocky.apps.domainXX.example.com` and produce output.
**On CRC:** `http://rocky.apps-crc.testing` (the setup script must have been run first).

### Docs (OCP 4.22)
- [Create an HTTP-based route](https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/networking-nw_creating_a_route)
- [Scaling manually (from 0 replicas)](https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/develop-deployments_scaling_manually)
- [Manage workloads using taints and tolerations](https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/configure-manage_workloads_using_taints_and_tolerations_con)
- [Remove taints and tolerations](https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/configure-nodes_scheduler_taints_tolerations_removing)

### Concepts
- This is a **troubleshooting** task: the app already exists but is broken. Find what's wrong; don't recreate it.
- The chain to get traffic in: **Route** (hostname) → **Service** → **Pods** (Running and Ready). Any broken link = no output.
- Typical faults planted here:
  - scaled to **0 replicas**
  - **no route**, or a route with the wrong hostname
  - pod **Pending** because of a node **taint** (`key1=value1:NoSchedule`) or a bad **nodeSelector**
- A **taint** on a node repels pods that don't tolerate it. Remove it with the same command plus a trailing `-`.

### Hints
- Work from the bottom up: pods → deployment → service → route.
- `oc describe pod` **Events** tell you why a pod is Pending (taint, selector, quota, image).
- `oc expose svc <name> --hostname <host>` creates a route with an exact hostname.
- **No pods and no events?** Look at what `oc get all` lists:
  - `deployment.apps/rocky 0/0` → scaled to 0. No pods means no pod events either, so `oc get pods` / `oc get events` are empty. Fix: `oc scale deployment/rocky --replicas=1`, then `oc get pods -w` until `1/1 Running`.
  - `No resources found` → wrong project or the app was never created. Check `oc project`, `oc get all -n bullwinkle`, `oc get projects | grep bullwinkle` (on CRC, re-run the setup script if it's missing).
  - `0/0` in the READY column of `oc get deployment` is the first thing to look for when an app has no pods.
- **When to check nodes:** only if the pod is **Pending** (not scheduled). If it's `1/1 Running`, nodes are fine; move up to service and route.
  | Check | Command | Bad sign → fix |
  |---|---|---|
  | Node ready? | `oc get nodes` | `NotReady`; `SchedulingDisabled` → `oc adm uncordon <node>` |
  | Taints | `oc describe node <node> \| grep -A3 Taints` | `key1=value1:NoSchedule` → `oc adm taint node <node> key1-` |
  | Labels vs nodeSelector | `oc get nodes --show-labels` vs `oc get deploy rocky -o yaml \| grep -A3 nodeSelector` | no node has the label → fix/remove nodeSelector (or label the node) |
  | Capacity | `oc describe node <node>` → "Allocated resources" | requests near 100% → lower requests / free space |
- **Pod Running but no output?** Check the rest of the chain:
  ```bash
  oc get svc rocky                    # exists? right port?
  oc get endpoints rocky              # must list a pod IP; empty = service selector doesn't match pod labels
  oc get route                        # exists? HOST exactly rocky.apps-crc.testing?
  curl http://rocky.apps-crc.testing
  ```

### Answer (investigate, then fix what you find)
```bash
oc project bullwinkle
oc get all                                # deployment, pods, svc, route?
oc get pods                               # none? Pending? CrashLoop?
oc describe pod <pod>                     # read Events at the bottom

# fault: 0 replicas
oc scale deployment/rocky --replicas=1

# fault: node taint (Events: "had untolerated taint {key1: value1}")
oc describe node crc | grep -i taint      # exam: oc get nodes, check each
oc adm taint node crc key1-               # removes taint key1 (all effects)

# fault: nodeSelector no node matches (Events: "didn't match node selector")
oc get deployment rocky -o yaml | grep -A3 nodeSelector
oc edit deployment rocky                  # delete/fix the nodeSelector

# fault: no route
oc expose svc rocky --hostname rocky.apps-crc.testing     # exam: rocky.apps.domainXX.example.com
```

### Verify
```bash
oc get pods                     # 1/1 Running
oc get route rocky              # HOST = rocky.apps-crc.testing
curl http://rocky.apps-crc.testing     # prints output
```
**Done when:** curl to the exact hostname returns the app's output (on CRC: `Hello from rocky in bullwinkle`). Grade with `bash ex280-crc-grade.sh 7`.

**About the taint:** on CRC the taint fault only exists if you ran `ex280-crc-setup.sh --taint`. Without it, the faults are just "0 replicas" + "no route", so not seeing a taint is normal. A **taint** is a mark on a node (`key=value:Effect`) that keeps pods away unless they have a matching **toleration**. `NoSchedule` = new pods won't be placed there; `NoExecute` = existing ones are evicted too. In the real exam the node taint is part of rocky's fault, so always check: `oc describe nodes | grep -i taint`.

**What taints are for** (a "keep out" sign on a node):
- **Set by admins:** reserve nodes (e.g. GPU or dedicated team nodes: only pods with a matching toleration land there), keep workloads off control-plane nodes, or practice faults like `key1=value1:NoSchedule`.
- **Set automatically by the node** when it's unhealthy, so no new pods are sent to it: `node.kubernetes.io/disk-pressure`, `memory-pressure`, `not-ready`, `unreachable`, `unschedulable` (after `oc adm cordon`). These go away by themselves when the problem is fixed; don't remove them by hand.
- A **toleration** on a pod = "I'm allowed past that sign". Taints don't attract pods; to send a pod *to* a node, use a nodeSelector/affinity.
- Telling them apart: a custom key like `key1` = someone added it (remove with `oc adm taint node <n> key1-`); a `node.kubernetes.io/...` key = the node is reporting a problem (fix the problem).

On CRC from WSL Ubuntu use `curl.exe http://rocky.apps-crc.testing` (plain curl can't reach CRC from WSL; see lab setup). On the exam, plain `curl` is fine.

### Common mistakes
- Deleting and recreating the app instead of fixing it.
- `oc expose svc rocky` with no `--hostname`: you get `rocky-bullwinkle.apps...`, not the required host.
- Exposing the deployment instead of the service when no service exists. Check `oc get svc` first.
- Forgetting the `-` at the end of `oc adm taint ... key1-`: without it you add a taint instead of removing it.
- On CRC, leaving the node tainted for long: it's the only node, so other pods can't schedule either.

---

## Question 8: Scale an application manually

### Task
Manually scale `minion` in project `gru` to a total of **5 replicas**.

### Docs (OCP 4.22)
- [Scaling manually](https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/develop-deployments_scaling_manually)

### Concepts
- **Manual scaling** = set a fixed replica count on the Deployment. The ReplicaSet then keeps exactly that many pods.
- "Total of 5" means `--replicas=5`, not "add 5".
- If an HPA (autoscaler, Q9) controls the same deployment, it overrides manual scaling. Check `oc get hpa -n gru` first.
- Old 4.10 exam used a DeploymentConfig (`dc/minion`); on current clusters/CRC it's `deployment/minion`. Same command, different resource type.

### Hints
- One command. Check the resource type with `oc get all -n gru` first.

### Answer
```bash
oc scale deployment/minion --replicas=5 -n gru
```
(Exam with a DeploymentConfig: `oc scale dc/minion --replicas=5 -n gru`.)

### Verify
```bash
oc get deployment minion -n gru      # READY 5/5
oc get pods -n gru                   # 5 Running
```

### Common mistakes
- Scaling the ReplicaSet instead of the Deployment: the Deployment resets it back.
- Forgetting `-n gru`.
- Not waiting for 5/5: if pods stay Pending, check quota / limits / node capacity (`oc describe pod`).
- On CRC, 5 pods may be slow to start; give it a minute.

---

## Question 9: Scale an application automatically

### Task
Autoscale `hydra` in project `lerna`: min **6**, max **9** replicas, target average CPU **60%**, container CPU request **25m**, limit **100m**.

### Docs (OCP 4.22)
- [Understanding horizontal pod autoscalers](https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/optimize-nodes_pods_autoscaling_about)
- [About requests and limits (HPA)](https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/optimize-nodes_pods_autoscaling_requests_and_limits_hpa)
- [Create an HPA for a percent of CPU use](https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/optimize-nodes_pods_autoscaling_creating_cpu_percent)
- [View HPA status conditions](https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/optimize-nodes_pods_autoscaling_status_viewing)
- [Setting deployment resources](https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/develop-deployments_setting_resources)

### Concepts
- A **HorizontalPodAutoscaler (HPA)** adds/removes pods between min and max to keep average CPU near the target.
- CPU % is measured **against the request**: 60% of 25m = 15m per pod. No request → the HPA can't compute a % at all. That's why the task also asks for requests/limits.
- **Request** = what the pod is guaranteed (used for scheduling and HPA %). **Limit** = the most it may use (throttled above it).
- **Why resources first?** The HPA's % is relative to the request, so without a request it shows `<unknown>` and never scales. The order isn't strictly required (the HPA picks up the request once it's set), but setting resources first is the cleaner habit.
- **When to use HPA YAML instead of `oc autoscale`:** memory metrics, `behavior` (scale-up/down speed) settings, or a custom HPA name. When writing it:
  - leave out the `status:` block (the cluster fills it in)
  - `scaleTargetRef` must point at the real object: Deployment = `apiVersion: apps/v1, kind: Deployment`; exam DC = `apiVersion: apps.openshift.io/v1, kind: DeploymentConfig`
  - `autoscaling/v1` uses `targetCPUUtilizationPercentage: 60`; in `autoscaling/v2` the target goes under `metrics`:
    ```yaml
    apiVersion: autoscaling/v2
    kind: HorizontalPodAutoscaler
    metadata:
      name: hydra
      namespace: lerna
    spec:
      scaleTargetRef:
        apiVersion: apps/v1
        kind: Deployment
        name: hydra
      minReplicas: 6
      maxReplicas: 9
      metrics:
      - type: Resource
        resource:
          name: cpu
          target:
            type: Utilization
            averageUtilization: 60
    ```
- `oc set resources` edits the pod template, so the deployment rolls out new pods.
- Task says "deployment configuration" (4.10 exam = `dc/hydra`). On CRC / current clusters it's `deployment/hydra`. Same commands, different resource type.

### Hints
- Two commands: set resources first, then autoscale.
- `oc autoscale --help` shows the flags: `--min`, `--max`, `--cpu-percent`.

### Answer
```bash
# 1. requests/limits first
oc set resources deployment/hydra --requests=cpu=25m --limits=cpu=100m -n lerna
# 2. the HPA
oc autoscale deployment/hydra --min=6 --max=9 --cpu-percent=60 -n lerna
```
Exam with a DeploymentConfig:
```bash
oc set resources dc/hydra --requests=cpu=25m --limits=cpu=100m -n lerna
oc autoscale dc/hydra --min=6 --max=9 --cpu-percent=60 -n lerna
```

### Verify
```bash
oc get hpa -n lerna                   # MINPODS 6, MAXPODS 9, TARGETS <x>/60%
oc describe hpa hydra -n lerna
oc get deployment hydra -n lerna -o jsonpath='{.spec.template.spec.containers[0].resources}'; echo
#   {"limits":{"cpu":"100m"},"requests":{"cpu":"25m"}}
oc get pods -n lerna                  # scales up to at least 6
bash ex280-crc-grade.sh 9             # CRC
```
**CRC:** cluster monitoring/metrics are **off by default**, so `TARGETS` shows `<unknown>/60%` and `describe` may warn it can't get metrics. That's fine: the HPA config is what's graded. It still raises the pods to the minimum of 6.

### Common mistakes
- Autoscaling without CPU requests: TARGETS stays `<unknown>` even on a real cluster with metrics.
- Mixing up request and limit (`--requests=cpu=100m --limits=cpu=25m` is rejected: request > limit).
- `--cpu-percent=60%`: just `60`.
- Manually scaling the deployment afterwards: the HPA overrides it.
- Creating a second HPA: if one exists, `oc delete hpa hydra -n lerna` first, or `oc edit hpa hydra`.

---

## Question 10: Secure route (oxcart)

### Task
In project `area51`, app `oxcart`:
- route named `oxcart`
- CA-signed certificate, subject `/C=US/ST=NV/L=Hiko/O=CIA/OU=USAF/CN=classified.apps.domainXX.example.com`
- reachable **only** at `https://classified.apps.domainXX.example.com`, and produces output
- Exam provides a `newcert` script: it makes a key + CSR, the CA signs it, and the signed cert lands in your current directory.

**On CRC:** host = `classified.apps-crc.testing`. No `newcert`, so you play the CA yourself with openssl.

> **Which hostname?** `domainXX` is a placeholder; never type it literally. On CRC use `classified.apps-crc.testing`; on the exam use the real domain from your exam instructions. Use the **same** hostname in all three places: the cert's `CN=`, the route's `--hostname`, and the curl test.

**Find the cluster's apps domain:**
```bash
oc get ingresses.config cluster -o jsonpath='{.spec.domain}'; echo
# CRC output: apps-crc.testing   → hostname = classified.apps-crc.testing
```
- `ingresses.config`: the cluster-wide ingress setting (`config.openshift.io` group), not a normal Ingress
- `cluster`: the name of that one object
- `-o jsonpath='{.spec.domain}'`: print only the apps domain field (`; echo` adds a newline)

### Docs (OCP 4.22)
- [Create an edge route with a custom certificate](https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/networking-nw_ingress_creating_an_edge_route_with_a_custom_certificate)
- [Create a re-encrypt route with a custom certificate](https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/networking-nw_ingress_creating_a_reencrypt_route_with_a_custom_certificate)
- [Create a passthrough route](https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/networking-nw_ingress_creating_a_passthrough_route)

### Concepts
- **Route TLS types** (where HTTPS is decrypted):
  | Type | TLS ends at | Cert goes | Use when |
  |---|---|---|---|
  | `edge` | the router | on the route (`--key/--cert/--ca-cert`) | app speaks plain HTTP (this task) |
  | `passthrough` | the pod | inside the app; router just forwards | app does its own HTTPS |
  | `reencrypt` | router, then new TLS to the pod | on the route + `--dest-ca-cert` for the pod's cert | encryption all the way, router still sees traffic |
- **Why "edge = app speaks HTTP"?** Edge has **two connections**: browser → router is HTTPS (using the route's cert); router → pod is **plain HTTP** (oxcart on 8080). "Speaks HTTP" is about the second one. Passthrough would fail for oxcart: the router forwards encrypted TLS straight to the pod, which can't decrypt it.
- **How to tell what an app speaks:** service port 8080/80 → probably HTTP; 8443/443 → probably its own TLS. Stronger evidence: an existing plain http route that already works (like oxcart's) means the app speaks HTTP.
- **CA-signed vs self-signed:** self-signed = the cert signs itself (issuer = subject). CA-signed = a separate CA's key signs it (issuer = the CA). The task wants CA-signed. `--ca-cert` adds the CA so clients can build the chain.
- **"Reachable only at https"**: there must be no plain-http route. The setup's existing `oxcart` route is http, so delete it. An edge route by default doesn't serve http (`insecureEdgeTerminationPolicy` unset = None).
- A route's name and its hostname are separate: the name is `oxcart`, the host is `classified...`.
- **What's `classified` in the URL?** Just the hostname the task chose, the first label in front of the apps domain. `*.apps-crc.testing` (exam: `*.apps.domainXX...`) is a wildcard DNS that sends **every** name to the router; the router reads the hostname in the request and finds the route with that `host`. So any name works as long as the route's `--hostname`, the cert's CN and the URL all match. Without `--hostname`, OpenShift would have used `oxcart-area51.apps-crc.testing`.

### How to approach it (any secure-route question)
1. **Read the task for 4 things:** route name, hostname, cert subject (CN must equal the hostname), and whether http is allowed ("only at https" = no http).
2. **Inspect what exists:** `oc get pods,svc,endpoints,route -n area51`. If endpoints are empty or pods aren't Running, fix the app first (like Q7); TLS won't help a broken app.
   - **Healthy looks like:** pod `Running`; service `oxcart ClusterIP ... 8080/TCP`; endpoints show a pod IP like `10.217.0.x:8080`; route shows the hostname.
   - `EXTERNAL-IP <none>` on the service is **normal**: it's a ClusterIP (inside-the-cluster) service, and outside traffic comes in through the route. Only `type: LoadBalancer` services get an external IP (`<pending>` if nothing can assign one, e.g. on CRC).
3. **Choose the type:** app serves plain HTTP → `edge`; app serves HTTPS itself → `passthrough`; HTTPS to the pod too but router must terminate → `reencrypt`.
4. **Get the cert:** exam `newcert`; CRC openssl CA steps below.
5. **Check it:** `openssl x509 -in <crt> -noout -subject -issuer`: subject right, issuer = the CA (not the same as the subject).
6. **Replace the route:** delete the old http route, create the TLS route with the exact name, host, service and files.
7. **Test both ways:** https gives output; http doesn't.

### Troubleshooting
| Symptom | Likely cause | Check |
|---|---|---|
| https gives a **503** page | wrong hostname, wrong `--service`, or no endpoints | `oc get route -o wide`, `oc get endpoints oxcart` |
| route **rejected** / not admitted | key and cert don't match, bad PEM, wrong file in wrong flag | `oc describe route oxcart`; compare `openssl x509 -noout -modulus -in crt \| md5sum` with `openssl rsa -noout -modulus -in key \| md5sum` |
| **http still works** | old http route left, or `--insecure-policy Allow/Redirect` set | `oc get route -n area51`; `oc get route oxcart -o jsonpath='{.spec.tls}'` |

### Hints
- Exam: run `newcert` (pass the subject in quotes or answer its prompts), then `ls` to find the `.key` and `.crt` (plus the CA cert if provided).
- `oc create route edge --help` shows all the flags.
- Check the cert before using it: `openssl x509 -in classified.crt -noout -subject -issuer`.
- **No passphrase on the key.** The router loads the key unattended, so it can't type a password: password-protected keys aren't supported.
  - Check: `grep ENCRYPTED classified.key` (any match = protected).
  - Fix: `openssl rsa -in locked.key -out tls.key` (asks for the passphrase once, writes the same key unprotected, so the cert still matches).
  - `-nodes` in the CRC openssl commands already creates an unprotected key. On the exam, check the key `newcert` produces.

### Answer
**Exam (newcert):**
```bash
newcert "/C=US/ST=NV/L=Hiko/O=CIA/OU=USAF/CN=classified.apps.domainXX.example.com"
ls                                    # key + signed cert (+ CA cert)
oc delete route oxcart -n area51      # old http route
oc create route edge oxcart -n area51 --service oxcart \
  --hostname classified.apps.domainXX.example.com \
  --key <file>.key --cert <file>.crt [--ca-cert <ca>.crt]
```
**CRC (be your own CA)**, in WSL Ubuntu from `/mnt/c/Users/P1374838` so `oc.exe` can read the files:
```bash
cd /mnt/c/Users/P1374838
# 1. a CA
openssl req -x509 -newkey rsa:2048 -nodes -keyout ca.key -out ca.crt -days 365 -subj "/CN=EX280 Practice CA"
# 2. key + CSR with the required subject
openssl req -newkey rsa:2048 -nodes -keyout classified.key -out classified.csr \
  -subj "/C=US/ST=NV/L=Hiko/O=CIA/OU=USAF/CN=classified.apps-crc.testing"
# 3. CA signs the CSR (= what newcert's CA does)
openssl x509 -req -in classified.csr -CA ca.crt -CAkey ca.key -CAcreateserial -out classified.crt -days 365
# 4. replace the http route with an edge route
oc delete route oxcart -n area51
oc create route edge oxcart -n area51 --service oxcart --hostname classified.apps-crc.testing \
  --key classified.key --cert classified.crt --ca-cert ca.crt
```

### The commands explained
**Analogy:** the CA is an office that issues ID cards. The **CSR** is your application form (your details + your public key). The **certificate** is the ID card the office signs. Anyone who trusts the office trusts the card.

**Step 1: make a CA** (CRC only; on the exam the CA already exists)
`openssl req -x509 -newkey rsa:2048 -nodes -keyout ca.key -out ca.crt -days 365 -subj "/CN=EX280 Practice CA"`
| Part | Meaning |
|---|---|
| `req` | the certificate-request tool |
| `-x509` | output a finished **self-signed certificate** instead of a request (a CA signs its own cert) |
| `-newkey rsa:2048` | create a new 2048-bit RSA private key at the same time |
| `-nodes` | "no DES": don't put a passphrase on the key (routes can't use protected keys) |
| `-keyout ca.key` | where to save the private key (keep secret) |
| `-out ca.crt` | where to save the certificate |
| `-days 365` | valid for a year |
| `-subj "..."` | the subject, given inline so it doesn't prompt |

**Step 2: key + CSR for the app**
`openssl req -newkey rsa:2048 -nodes -keyout classified.key -out classified.csr -subj "/C=US/.../CN=classified.apps-crc.testing"`
Same flags but **no `-x509`**, so the output is a **CSR** (application), not a certificate.

**Step 3: the CA signs the CSR**
`openssl x509 -req -in classified.csr -CA ca.crt -CAkey ca.key -CAcreateserial -out classified.crt -days 365`
| Part | Meaning |
|---|---|
| `x509 -req` | the certificate tool, reading a request as input |
| `-in classified.csr` | the application to sign |
| `-CA ca.crt` / `-CAkey ca.key` | the CA's cert and private key used to sign |
| `-CAcreateserial` | create the serial-number file (`ca.srl`) if missing; each cert gets a unique serial |
| `-out classified.crt` | the signed certificate |

**Which files go on the route:** `--key classified.key`, `--cert classified.crt`, `--ca-cert ca.crt`. Never `ca.key` (the CA's secret) or the `.csr`.

**Subject fields:** `C` country, `ST` state, `L` locality (city), `O` organization, `OU` organizational unit, `CN` common name = **the route's hostname**.

**`newcert "/C=US/ST=NV/L=Hiko/O=CIA/OU=USAF/CN=classified.apps.domainXX.example.com"`** (exam only)
Does steps 2 and 3 for you: makes the key + CSR with that subject, uploads the CSR to the exam's CA, which signs it, and downloads the signed cert into your current directory. You skip step 1 because the exam's CA already exists. On CRC, `newcert: command not found` is expected; use the openssl steps.

### Verify
```bash
oc get route -n area51                          # only oxcart, TERMINATION edge, HOST classified...
openssl x509 -in classified.crt -noout -subject -issuer   # issuer = the CA, not the same as subject
curl.exe -k https://classified.apps-crc.testing # output   (-k: our CA isn't trusted by Windows)
curl.exe http://classified.apps-crc.testing     # should NOT give the app: router's "Application is not available" page = correct
bash ex280-crc-grade.sh 10                      # from Git Bash
```
Exam: same with `curl -k https://classified.apps.domainXX.example.com` (or `--cacert <ca>.crt` instead of `-k`).

### Common mistakes
- Leaving the old http route: the app is then reachable on http too, which breaks "only".
- Making a self-signed cert (one `openssl req -x509` with the final subject) instead of a CA-signed one.
- CN not matching the hostname exactly.
- File name typos between steps (e.g. step 1 `-out ca.cer`, step 3 `-CA ca.crt` → `No such file or directory`). Run `ls` to see the real names, then rename (`mv ca.cer ca.crt`) or use the name you actually created.
- Mixing up the files: `--key` = private key, `--cert` = signed cert, `--ca-cert` = CA's cert. Never pass the `.csr`.
- `oc create route edge` without `--service`: on the exam always name the service explicitly.
- Running openssl in a Linux-only path (`~` in WSL) and then `oc.exe` can't find the files. Work in `/mnt/c/Users/P1374838`.
- Using `--insecure-policy Redirect` or `Allow`: that makes http work too (Redirect sends http to https; still safest to leave it unset for "only https").

---

## Question 11: Secret (magic)

### Task
In project `math`, create secret `magic` with key `decoder_ring` = `XpWy9KdcP3Tr9FFHGQgZgVRCKukQdrQsbcl0c2ZYhDk=`.

### Docs (OCP 4.22)
- [Understand secrets](https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/secure-nodes_pods_secrets_about)
- [Create an opaque secret](https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/secure-nodes_pods_secrets_creating_opaque)

### Concepts
- A **Secret** stores sensitive key/value data in a project. Pods use it as environment variables or files (Q12 does the env var part).
- `generic` (type `Opaque`) = free-form key/value pairs, which is what this task wants. **`generic` and `Opaque` are the same thing**: `generic` is the `oc create secret` subcommand, `Opaque` is the type it stores (shown in `oc get secret`).
- **Choosing the type:** if the task just gives a name + key/value (or a file) with no special purpose → `generic`. Pick another only when the task names a purpose:
  | Task mentions | Command | Stored type |
  |---|---|---|
  | any key=value / file | `oc create secret generic` | `Opaque` |
  | TLS cert + key | `oc create secret tls NAME --cert=... --key=...` | `kubernetes.io/tls` |
  | registry login / pull secret | `oc create secret docker-registry NAME --docker-server=... --docker-username=... --docker-password=...` | `kubernetes.io/dockerconfigjson` |
  | username/password for a build | `oc create secret generic ... --type=kubernetes.io/basic-auth` | `kubernetes.io/basic-auth` |
- In the stored object, values are **base64-encoded**, not encrypted. `oc` does the encoding for you with `--from-literal`.
- The value here **looks** like base64 already (ends in `=`), but it's just the value to store. Don't decode it or encode it yourself; pass it as-is.
- Key name must match exactly: `decoder_ring` (underscore).

### How to approach it
1. Read the project, secret name, key and value.
2. Create it with one `oc create secret generic` command, in single quotes so the shell doesn't change any characters.
3. Read it back decoded and compare with the task.

### Answer
```bash
oc create secret generic magic -n math \
  --from-literal=decoder_ring='XpWy9KdcP3Tr9FFHGQgZgVRCKukQdrQsbcl0c2ZYhDk='
```
(If the `math` project doesn't exist yet: `oc new-project math` first. On CRC the setup script creates it.)

### Verify
```bash
oc get secret magic -n math                       # TYPE Opaque, DATA 1
oc extract secret/magic -n math --to=-            # prints: # decoder_ring  then the value
oc get secret magic -n math -o jsonpath='{.data.decoder_ring}' | base64 -d; echo
bash ex280-crc-grade.sh 11                         # CRC
```

### Common mistakes
- Base64-encoding the value yourself before `--from-literal`: it gets encoded twice, so the stored value is wrong.
- Typing the value by hand: copy-paste it; one wrong character fails the task.
- No quotes around the value: usually fine here, but quote values out of habit (`$`, `!`, spaces break things).
- Wrong key name (`decoder-ring`, `DECODER_RING`): the key is case- and character-exact.
- Forgetting `-n math`.
- Need to change it? `oc delete secret magic -n math` and create again, or `oc set data secret/magic -n math decoder_ring='...'`.

---

## Question 12: Use a secret in an app (qed)

### Task
App `qed` in project `math` must:
- use secret `magic` (from Q11)
- get it as environment variable `DECODER_RING`
- stop printing `Sorry, application is not configured correctly.`

### Docs (OCP 4.22)
- [Understand secrets](https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/secure-nodes_pods_secrets_about)
- [OpenShift CLI (oc) developer commands](https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/reference-oc_by_example_content) (Ctrl+F `oc set env`)

### Concepts
- A secret does nothing on its own; a pod must **reference** it. Two ways: as **environment variables** (this task) or as **files** in a volume.
- The app reads `$DECODER_RING` at start-up; while it's empty it prints "Sorry...". So the fix = put the secret's value into that variable.
- **Key name vs variable name:** the secret key is `decoder_ring`, the variable must be `DECODER_RING`. `oc set env --from=secret/...` turns each key into a variable name in **UPPERCASE** (and replaces invalid characters with `_`), so `decoder_ring` becomes `DECODER_RING` automatically.
- In the pod spec it becomes `env: - name: DECODER_RING  valueFrom: secretKeyRef: {name: magic, key: decoder_ring}`, a reference, not a copy.
- Changing env on the deployment changes the pod template, so it **rolls out new pods**; existing pods don't pick it up.
- Exam (4.10) uses `dc/qed`; on CRC it's `deployment/qed`. Same commands.

### How to approach it
1. Look at the app: `oc get all -n math`, and `curl` its route to see the "Sorry" message.
2. Check the secret's key name: `oc get secret magic -n math -o jsonpath='{.data}'` → `decoder_ring`.
3. Compare with the variable name the task wants (`DECODER_RING`) to choose the command (see Answer).
4. Inject it, wait for the new pod, then curl again.

### Answer
```bash
oc set env deployment/qed --from=secret/magic -n math
```
More explicit alternative (one key, exact variable name; use when the names differ in more than case):
```bash
oc set env deployment/qed -n math --from=secret/magic --keys=decoder_ring
# or edit the YAML: oc edit deployment/qed -n math, under the container add
#   env:
#   - name: DECODER_RING
#     valueFrom:
#       secretKeyRef:
#         name: magic
#         key: decoder_ring
```
(`--keys` needs a recent `oc`; if it's not accepted, use the plain command or the YAML.)

### Verify
```bash
oc set env deployment/qed --list -n math        # DECODER_RING from secret magic, key decoder_ring
oc get pods -n math                             # new pod Running
oc rsh -n math deployment/qed env | grep DECODER_RING
curl.exe http://qed-math.apps-crc.testing       # "qed is configured..." (no "Sorry")
bash ex280-crc-grade.sh 12
```

### Common mistakes
- Creating a variable with the **value pasted in** (`oc set env deployment/qed DECODER_RING=XpWy...`): output is fixed, but the app doesn't "use the secret", so the grader fails it.
- Ending up with `decoder_ring` (lowercase) or a prefixed name: check with `oc set env --list`.
- Wrong secret or project: the secret must be in the **same project** as the app (`math`).
- Curling before the new pod is ready: you still see "Sorry". Wait for `Running`.
- Secret created with the wrong value in Q11: the app shows it, so compare with the task.

---

## Question 13: Service account (ex280sa)

### Task
In project `apples`, create service account `ex280sa` that lets pods run as **any available user**.

### Docs (OCP 4.22)
- [Create service accounts](https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/secure-service_accounts_creating)
- [About security context constraints](https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/secure-security_context_constraints_about) (table of default SCCs, incl. `anyuid`)
- [Role-based access to security context constraints](https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/secure-security_context_constraints_rbac)

### Concepts
- A **service account (SA)** is an identity for **pods** (users are for people). Every pod runs as an SA; if you don't choose one it's `default`.
- **SCC (Security Context Constraints)** = OpenShift's rules for what a pod may do: which user ID it can run as, root or not, host access, etc.
- By default pods get the **`restricted-v2`** SCC: they must run as a random high, non-root user ID picked by the project. An image that insists on running as root (or a fixed UID like 0) is **refused**.
- **`anyuid`** SCC = the pod may run as **any user ID, including root**. "Run as any available user" in the task = `anyuid`.
- You give an SCC to an SA (not to the pod). Pods then get it by **using that SA**, which is Q14.
- `oc adm policy add-scc-to-user anyuid -z ex280sa`: `-z` means "service account in the current/`-n` project". Without `-z` you'd have to write the full name `system:serviceaccount:apples:ex280sa`.

### How to approach it
1. "Run as any user" → think **SCC `anyuid`**. "Service account" → `oc create sa`.
2. Create the SA in the right project.
3. Grant the SCC to that SA (needs cluster-admin, e.g. jobs).
4. Verify the SA can use the SCC. (Using it in a deployment is the next question.)

### Answer
```bash
oc create sa ex280sa -n apples
oc adm policy add-scc-to-user anyuid -z ex280sa -n apples
```

### Verify
```bash
oc get sa ex280sa -n apples
oc auth can-i use scc/anyuid --as=system:serviceaccount:apples:ex280sa -n apples   # yes
oc get clusterrolebinding -o wide | grep ex280sa       # system:openshift:scc:anyuid ... apples/ex280sa
bash ex280-crc-grade.sh 13
```

### Common mistakes
- Forgetting `-z`: `add-scc-to-user anyuid ex280sa` grants it to a **user** named ex280sa, not the SA.
- Forgetting `-n apples` (with `-z` the SA is looked up in the current project).
- Granting `privileged` instead of `anyuid`: far more than asked (host access etc.).
- Granting anyuid to the `default` SA: works, but every pod in the project gets it, and it isn't what the task asks.
- Expecting the app to change now: nothing happens until a deployment **uses** the SA (Q14).

---

## Question 14: Deploy an application (oranges)

### Task
App `oranges` in project `apples` must:
- use the `ex280sa` service account (from Q13)
- have **no configuration components added or removed** (fix what's there; don't create/delete deployments, services, routes)
- produce output

### Docs (OCP 4.22)
- [About security context constraints](https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/secure-security_context_constraints_about)
- [OpenShift CLI (oc) developer commands](https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/reference-oc_by_example_content) (Ctrl+F `oc set serviceaccount`)

### Concepts
- This is **troubleshooting with two faults** (like Q7). Fixing one isn't enough; the output only appears when the whole chain works.
- **Fault 1: pods can't start.** The pod template asks to run as root (`runAsUser: 0`). With the `default` SA it only gets `restricted-v2`, so the pod is **refused** (`unable to validate against any security context constraint`). Often you see **no pods at all**: the ReplicaSet can't create them, and the error is in **events**, not on a pod.
  Fix = make the deployment use `ex280sa`, which has `anyuid` (Q13).
- **Fault 2: the service doesn't reach the pods.** A Service finds pods by **label selector**. If the selector has a typo, `oc get endpoints` is **empty**, and the route gives the "Application is not available" page even though the pod is Running.
  Fix = correct the selector on the existing service (that's *changing* a component, allowed; deleting/recreating it is not).
- **"No components added or removed"** = use `oc set` / `oc edit` / `oc patch` on what exists. No `oc delete`, no new route/service/deployment.

### How to approach it
1. `oc get all -n apples`. Deployment `0/1` with no pods? → check events.
2. `oc get events -n apples --sort-by=.lastTimestamp | tail` → SCC / "forbidden" message = needs the SA.
3. `oc set serviceaccount deployment/oranges ex280sa -n apples`, wait for `1/1 Running`.
4. Curl the route. Still not available? → `oc get endpoints oranges -n apples`. Empty = selector problem.
5. Compare `oc get svc oranges -o jsonpath='{.spec.selector}'` with `oc get pods --show-labels`; fix the service selector.
6. Curl again.

**Reading `oc describe deploy oranges` (before the fix):**
| You see | Means |
|---|---|
| `Replicas: 1 desired \| 0 total` | no pod was ever created |
| `ReplicaFailure True FailedCreate` | the pod was **rejected before it started** (so no pod, no logs) |
| no `Service Account:` line in the Pod Template | it's using the `default` SA |
| `Events: <none>` on the Deployment | the error lives on the **ReplicaSet**, not here |

Next: `oc describe rs -n apples` (events show `unable to validate against any security context constraint`). If those events have expired (they last ~1 hour), `oc rollout restart deploy/oranges -n apples` produces fresh ones.

**Pattern to remember:** no pod → check **ReplicaSet events**. Pod Running but no output → check **endpoints**, then the service **selector**.

### Answer
```bash
# fault 1: run with the SA that has anyuid
oc set serviceaccount deployment/oranges ex280sa -n apples
oc get pods -n apples -w                         # wait for 1/1 Running

# fault 2: service selector typo
oc get svc oranges -n apples -o jsonpath='{.spec.selector}'; echo    # e.g. {"deployment":"orange"}
oc get pods -n apples --show-labels                                   # pod has deployment=oranges
oc edit svc oranges -n apples        # fix selector to match the pod label, save
#   or (simplest): oc set selector svc/oranges deployment=oranges -n apples
#      (replaces the WHOLE selector, so list every label the service should match)
#   or: oc patch svc oranges -n apples --type=merge -p '{"spec":{"selector":{"deployment":"oranges"}}}'
```
(Exam 4.10: `dc/oranges`; same `oc set serviceaccount dc/oranges ex280sa`.)

### Verify
```bash
oc get deployment oranges -n apples -o jsonpath='{.spec.template.spec.serviceAccountName}'; echo   # ex280sa
oc get pod -n apples -o yaml | grep 'openshift.io/scc'     # anyuid
oc get endpoints oranges -n apples                         # shows a pod IP:8080
curl.exe http://oranges-apples.apps-crc.testing            # output
bash ex280-crc-grade.sh 14
```

### Common mistakes
- Removing `runAsUser: 0` from the deployment instead of using the SA: that changes config the task didn't ask for, and it doesn't "use ex280sa".
- Stopping after fault 1: pod Running ≠ output. Always check endpoints.
- Deleting and recreating the service or route to "fix" it: breaks "no components added or removed".
- Looking only at `oc get pods` when there are none: the reason is in `oc get events` / `oc describe rs`.
- Q13 not done properly (SA missing anyuid): pods still refused. Check `oc auth can-i use scc/anyuid --as=system:serviceaccount:apples:ex280sa -n apples`.

---

## Question 15: Deploy an application (voyager)

### Task
App `voyager` in project `pathfinder` must produce output, with **no configuration components added or removed**.

### Docs (OCP 4.22)
- [About node selectors](https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/optimize-nodes_scheduler_node_selectors_about)
- [Use node selectors to control pod placement](https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/optimize-nodes_scheduler_node_selectors_pod)

### Concepts
- Another **troubleshooting** task. The fault is about **where the pod may run**.
- A **nodeSelector** in the pod template says "only run me on nodes with this label", e.g. `star: trek`. If **no node** has that exact label, the pod stays **Pending** forever: `0/1 nodes are available: 1 node(s) didn't match Pod's node affinity/selector`.
- **Node labels** are key=value tags on nodes (`oc get nodes --show-labels`). Here the node is labelled `star=trick` (typo), the pod wants `star=trek`.
- Two ways to make them match: change the pod's nodeSelector, **or** change the node's label. Which one? The deployment's nodeSelector is the app's intended config (the grader checks it's still `star=trek`), and the node label is the thing that's wrong. So **fix the node label**.
- `oc label ... --overwrite` changes an existing label's value; `oc label node <n> star-` would remove it.
- Exam 4.10: there are several workers (`worker0`, `worker1`); label the one(s) meant for it (check which already has the wrong `star=` label). CRC has one node: `crc`.

### How to approach it
1. `oc get all -n pathfinder`: pod `Pending`?
2. `oc describe pod <pod> -n pathfinder` → Events: `didn't match Pod's node affinity/selector`.
3. See what the pod wants: `oc get deployment voyager -n pathfinder -o jsonpath='{.spec.template.spec.nodeSelector}'`.
4. See what the nodes have: `oc get nodes --show-labels | grep star` (or `oc get nodes -L star`).
5. Fix the mismatch on the node side, wait for Running, curl.

### Answer
```bash
oc get deployment voyager -n pathfinder -o jsonpath='{.spec.template.spec.nodeSelector}'; echo   # {"star":"trek"}
oc get nodes -L star                                  # STAR column: trick
oc label node crc star=trek --overwrite               # exam: the node(s) that had star=trick
oc get pods -n pathfinder -w                          # Pending → Running
```

### Verify
```bash
oc get nodes -L star                                  # trek
oc get pods -n pathfinder                             # 1/1 Running
oc get endpoints voyager -n pathfinder                # pod IP:8080
curl.exe http://voyager-pathfinder.apps-crc.testing   # output
bash ex280-crc-grade.sh 15
```

### Common mistakes
- Deleting the nodeSelector from the deployment: the app runs, but you changed its configuration (grader checks `star=trek` is still there).
- `oc label node crc star=trek` without `--overwrite`: error `already has a value (trick)`.
- **Typo'd a label?** Wrong **key** (e.g. `stra=trek`): remove it with the key and a trailing minus, `oc label node crc stra-`. Wrong **value**: `oc label node crc star=trek --overwrite`. Check: `oc get nodes -L star` (or `--show-labels`). The same trailing `-` removes taints (`oc adm taint node crc key1-`) and annotations.
- Only reading `oc get pods`: Pending tells you nothing; the reason is in `oc describe pod` Events.
- Confusing this with a taint (Q7): taint message says `untolerated taint`; selector message says `didn't match Pod's node affinity/selector`.
- On CRC, if the pod is Pending with `untolerated taint` instead, it's the disk-pressure glitch (see lab setup), not this question's fault.

---

## Question 16: Deploy an application (atlas)

### Task
App `atlas` in project `mercury` must produce output, with **no configuration components added or removed**.

### Docs (OCP 4.22)
- [Understanding resource requests and limits](https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/administer-nodes_pods_understanding_requests_limits)
- [Setting deployment resources](https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/develop-deployments_setting_resources)

### Concepts
- Troubleshooting again; this time the fault is **resources**.
- A pod's **memory request** is what the scheduler must reserve on a node before placing it. If no node has that much free, the pod stays **Pending**: `0/1 nodes are available: 1 Insufficient memory`.
- atlas requests **80Gi** of memory, far more than any node (CRC has ~16Gi total). Almost certainly a typo for **80Mi**.
- The app's output text comes from **ConfigMap `nasa`** (env var `RESPONSE`). That's part of its config: leave it as is. Only the bad request is wrong.
- `oc set resources` edits the existing deployment (allowed); it rolls out a new pod.

### How to approach it
1. `oc get all -n mercury`: pod `Pending`?
2. `oc describe pod <pod> -n mercury` → Events: `Insufficient memory` (or `cpu`).
3. See what it asks for: `oc get deployment atlas -n mercury -o jsonpath='{.spec.template.spec.containers[0].resources}'`.
4. Compare with what a node has: `oc describe node <node>` → `Allocatable` and `Allocated resources`.
5. Lower the request to something sensible, wait for Running, curl.

### Answer
```bash
oc get deployment atlas -n mercury -o jsonpath='{.spec.template.spec.containers[0].resources}'; echo
#   {"requests":{"memory":"80Gi"}}
oc set resources deployment/atlas --requests=memory=80Mi -n mercury
oc get pods -n mercury -w                    # Pending → Running
```
(Exam 4.10: `dc/atlas`.)

### Verify
```bash
oc get pods -n mercury                       # 1/1 Running
oc get deployment atlas -n mercury -o yaml | grep -A3 configMapKeyRef   # still uses nasa
curl.exe http://atlas-mercury.apps-crc.testing   # Hello from atlas, greetings from NASA
bash ex280-crc-grade.sh 16
```

### Common mistakes
- Deleting the `resources` section or the deployment: "no components removed".
- Touching the `nasa` ConfigMap or the env var: the output comes from there.
- Seeing `Pending` and assuming a taint/selector problem: always read the Events message. `Insufficient memory` = requests too high; `didn't match ... selector` = Q15; `untolerated taint` = Q7 (or, on CRC, the disk-pressure glitch).
- Lowering a **limit** instead of the **request**: scheduling only looks at requests.

---

<!-- Next question goes here: copy the Question 1 headings (Task, Docs, Concepts, Hints, Answer, Verify, Common mistakes) -->
