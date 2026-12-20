# Practising the akiilhan/ex280-1 mock exam on CRC (OpenShift Local)

The repo has 16 tasks (`ex280_v410_model exam/Questions.txt`) and answers (`answers/Q1..Q16`).
Its `model_exam_simulator.sh` is written for the Red Hat online lab (it scp's from a host called
`utility` and taints nodes `master02/03`) and it never creates the broken apps tasks 14-16 expect,
so **don't run it on CRC**. Use the three scripts in this folder instead:

| Script | What it does |
|---|---|
| `ex280-crc-setup.sh` | Creates the 8 exam projects with deliberately broken apps for tasks 7-16 |
| `ex280-crc-grade.sh` | Checks your work (all tasks, or e.g. `./ex280-crc-grade.sh 10 14`) |
| `ex280-crc-reset.sh` | Deletes the practice projects, groups, node label and taint |

## 1. Prepare CRC (once)
```bash
crc setup
crc config set cpus 6
crc config set memory 16384                    # 14 GB+ needed if you enable monitoring
crc config set enable-cluster-monitoring true  # optional: lets the task 9 HPA show real CPU %
crc start                                      # paste your pull secret when asked
eval $(crc oc-env)
crc console --credentials                      # shows the kubeadmin login command
oc login -u kubeadmin -p <password> https://api.crc.testing:6443
```
`htpasswd` is needed for task 1: built in on macOS, `sudo dnf install httpd-tools` on Fedora/RHEL.

## 2. Build the exam scenario
```bash
git clone https://github.com/akiilhan/ex280-1 && cd ex280-1   # for the questions and answers
chmod +x ~/ex280-crc/*.sh                                      # wherever you saved these scripts
~/ex280-crc/ex280-crc-setup.sh            # or --taint to also practise the node-taint fault (task 7)
```
First run pulls one UBI image, so give it a few minutes before checking pods.

### Ubuntu in Windows laptop
- `wsl --install`
- `sudo apt update`
- `sudo apt install apache2-utils`
- `cd /mnt/c/Users/P..`

Subsequent logins into Ubuntu 
- `wsl -d Ubuntu`

## 3. Translate the exam names to CRC
| Exam | CRC |
|---|---|
| `*.apps.domainXX.example.com` | `*.apps-crc.testing` (e.g. `rocky.apps-crc.testing`) |
| `https://api.domainXX.example.com:6443` | `https://api.crc.testing:6443` |
| `worker0` / `worker1` | the single node `crc` |
| `dc hydra` (DeploymentConfig) | `deployment/hydra` (current exams use Deployments) |
| `newcert` script | the openssl CA steps below |
| workbench system:admin certificate | `export KUBECONFIG=~/.crc/machines/crc/kubeconfig` |

## 4. CRC-specific gotchas per task
- **Before task 1:** CRC already has an htpasswd provider (users `developer` and `kubeadmin`).
  If you *replace* `spec.identityProviders` with `ex280-htpasswd` only, kubeadmin stops working. That's
  fine (task 2 wants kubeadmin gone anyway), but do task 2's `cluster-admin` for `jobs` straight away, and
  keep the system:admin kubeconfig above as your safety net.
- **Task 2:** also run `oc get secret kubeadmin -n kube-system` and delete it if it exists, as in the answer.
- **Task 7:** the default fault is "scaled to 0, no route". With `--taint` the only node is tainted:
  fix it quickly, because CRC has no other node for system pods. Route: `oc expose svc rocky --hostname rocky.apps-crc.testing`.
- **Task 9:** `oc autoscale deployment/hydra --min 6 --max 9 --cpu-percent 60` and
  `oc set resources deployment/hydra --requests cpu=25m --limits cpu=100m`. Without monitoring the HPA
  shows `<unknown>` targets; the config is still what counts.
- **Task 10:** no `newcert`, so be your own CA:
  ```bash
  openssl req -x509 -newkey rsa:2048 -nodes -keyout ca.key -out ca.crt -days 365 -subj "/CN=EX280 Practice CA"
  openssl req -newkey rsa:2048 -nodes -keyout classified.key -out classified.csr \
    -subj "/C=US/ST=NV/L=Hiko/O=CIA/OU=USAF/CN=classified.apps-crc.testing"
  openssl x509 -req -in classified.csr -CA ca.crt -CAkey ca.key -CAcreateserial -out classified.crt -days 365
  oc delete route oxcart -n area51
  oc create route edge oxcart -n area51 --service oxcart --hostname classified.apps-crc.testing \
    --key classified.key --cert classified.crt --ca-cert ca.crt
  curl -k https://classified.apps-crc.testing
  ```
  (The repo's answer uses a self-signed cert; the grader checks that yours is CA-signed, like the exam.)
- **Task 12:** `oc set env deployment/qed --from secret/magic -n math`, then check `curl http://qed-math.apps-crc.testing`.
- **Tasks 13-14:** pods for `oranges` aren't even created until the SA has `anyuid`
  (`oc get events -n apples`). Then `oc set serviceaccount deployment/oranges ex280sa`, and look at the
  service's endpoints.
- **Task 15:** compare the pod's nodeSelector with `oc get node crc --show-labels`.
- **Task 16:** `oc describe pod` shows why it's Pending; fix it with `oc set resources`, not by
  deleting anything.

## 5. Grade and repeat
```bash
~/ex280-crc/ex280-crc-grade.sh          # run as jobs or with the system:admin kubeconfig
~/ex280-crc/ex280-crc-reset.sh          # then run setup again for another attempt
```
Tasks 1-2 change the cluster's login setup, which the reset script leaves alone. For a fully fresh
cluster run `crc delete -f && crc start` (about 15 minutes).
