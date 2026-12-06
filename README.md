# Containerized App on AWS EKS: Terraform, Jenkins, and GitOps

A Python Flask web app, containerized with Docker and deployed to Amazon EKS. All of the infrastructure is defined in Terraform, the app is packaged as a Helm chart, and it scales on two levels: pods with a Horizontal Pod Autoscaler and nodes with the Cluster Autoscaler. It ships through two separate CI/CD pipelines:

| Branch | CI | CD | How a deploy happens |
|---|---|---|---|
| `main` | Jenkins | Jenkins runs `helm upgrade` | Jenkins **pushes** the new version into the cluster |
| `gitops` | GitHub Actions | Argo CD | Actions records the new image tag in Git, and Argo CD **pulls** it into the cluster |

Both pipelines test, build, and push the same image to Amazon ECR, and both deploy the same Helm chart.

---

## Architecture

![Architecture and both delivery pipelines](docs/images/architecture.png)

```mermaid
flowchart LR
    user([User browser]) -->|HTTP :80| alb[Application Load Balancer<br/>public subnets, 2 AZs]

    subgraph vpc[VPC 10.0.0.0/16]
        alb -->|target-type ip| pods
        subgraph eks[EKS 1.37 cluster]
            subgraph ng[Managed node group: t3.small, 1 to 4 nodes, private subnets]
                pods[hello-world pods<br/>1 to 12, max 3 per node]
            end
            hpa[HPA<br/>50% CPU or memory] -.scales.-> pods
            ca[Cluster Autoscaler] -.adds/removes nodes.-> ng
            lbc[AWS Load Balancer Controller] -.creates.-> alb
            ms[metrics-server] -.feeds.-> hpa
        end
        nat[NAT gateway]
    end

    pods -->|pull image| ecr[(Amazon ECR<br/>immutable tags, scan on push)]
    ng -->|outbound only| nat
```

**Network:** two public subnets hold the ALB and NAT gateway. Two private subnets hold the worker nodes, which have no public IPs. The ALB sends traffic straight to pod IPs (`target-type: ip`), since the VPC CNI gives every pod a VPC address.

**IAM without access keys:** the Cluster Autoscaler and Load Balancer Controller get AWS permissions through **EKS Pod Identity**. Jenkins uses an **EC2 instance role**. GitHub Actions uses **OIDC federation**. No long-lived AWS keys exist anywhere.

### Jenkins pipeline (`main` branch)

```mermaid
flowchart LR
    dev([git push to main]) --> poll[Jenkins polls GitHub<br/>every 2 min]
    poll --> test[Test<br/>docker build --target test]
    test --> build[Build image<br/>tag = commit + build no.]
    build --> push[Push to ECR]
    push --> deploy[helm upgrade --install --wait]
    deploy --> smoke[Smoke test<br/>ALB serves the new tag]
```

### GitOps pipeline (`gitops` branch)

```mermaid
flowchart LR
    dev([git push to gitops]) --> gha[GitHub Actions]
    gha --> test[Test]
    test --> oidc[OIDC: temporary<br/>AWS credentials]
    oidc --> push[Build and push to ECR]
    push --> commit[Bot commits new tag<br/>to values.yaml]
    commit --> argo[Argo CD in the cluster<br/>detects the commit]
    argo --> sync[Sync: cluster matches Git<br/>self-heals any drift]
```

The GitOps workflow has **no Kubernetes credentials at all**. It can only push images. Argo CD runs inside the cluster and deploys whatever the `gitops` branch describes.

---

## Results

| What was measured | Result |
|---|---|
| Push to live (Jenkins, cached build) | 17 to 43 seconds |
| GitOps CI run (test, build, push, commit tag) | 25 seconds |
| Load test (ApacheBench, 10 min, 40 concurrent) | 245,921 requests, about 410 req/s, 99.98% success |
| Response times under load | p50 68 ms, p95 259 ms, p99 602 ms |
| Scaling under load | 1 pod / 1 node to 12 pods / 4 nodes (3 per node, across both AZs), then back down |
| Image vulnerabilities (ECR scan) | 34 to 6 (HIGH 11 to 4) after patching OS packages during the build |
| Full rebuild from code | 70 to 75 AWS resources, about 20 minutes |
| Argo CD self-heal | A manually deleted Service was recreated in about 1 second |

**Twelve pods spread three per node across four nodes during the load test:**

![Pods spread 3 per node across 4 nodes](docs/images/pods-per-node.png)

**HPA, pods, nodes, and Cluster Autoscaler logs during scale-up:**

![HPA and Cluster Autoscaler during load test](docs/images/scaling-panes.png)

**Jenkins pipeline:**

![Jenkins pipeline](docs/images/jenkins-pipeline.png)

**Argo CD, synced to the commit made by the GitOps workflow:**

![Argo CD resource tree](docs/images/argocd-tree.png)

---

## Repository layout

```
.
├── app/                         Flask app, tests, multi-stage Dockerfile
│   ├── app.py                   /  /healthz  /work (CPU load route for testing)
│   ├── requirements.txt
│   ├── Dockerfile               base -> test -> runtime stages, non-root user
│   └── tests/test_app.py
├── charts/hello-world/          Helm chart: Deployment, Service, Ingress (ALB), HPA
├── terraform/
│   ├── versions.tf, providers.tf, variables.tf, outputs.tf
│   ├── vpc.tf                   VPC, 2 public + 2 private subnets, NAT gateway
│   ├── eks.tf                   EKS cluster, managed node group, core add-ons
│   ├── addons.tf                metrics-server, Cluster Autoscaler, LB Controller (Pod Identity)
│   ├── ecr.tf                   ECR repository, scan on push, lifecycle policy
│   ├── jenkins.tf               (main) Jenkins EC2, IAM role, namespace-scoped EKS access
│   ├── templates/               (main) Jenkins bootstrap script
│   ├── github_oidc.tf           (gitops) GitHub OIDC provider and ECR push role
│   └── argocd.tf                (gitops) Argo CD and its Application
├── argocd/bootstrap/            (gitops) small chart that creates the Argo CD Application
├── docs/images/                 screenshots and architecture diagram
├── Jenkinsfile                  (main) the Jenkins pipeline
└── .github/workflows/           (gitops) the GitHub Actions workflow
```

---

## Prerequisites

- An AWS account and an IAM user or role with administrator access, configured with `aws configure`
- Terraform 1.6 or newer, the AWS CLI v2, kubectl, Helm 4, Docker, and Git
- Region: `us-east-1` (change `region` in `terraform/variables.tf` to use another)

> **Cost:** while running, this costs roughly $5 to $8 per day (EKS control plane, NAT gateway, nodes, ALB, and Jenkins on `main`). Tear it down when you're done (see [Teardown](#teardown)).

---

## Setup and deployment

### 1. Run the app locally (optional)

```bash
cd app
docker build --target test -t hello-world:test .   # runs the unit tests
docker build -t hello-world:local .
docker run --rm -p 8080:8080 hello-world:local      # http://localhost:8080
```

### 2a. Jenkins version (`main` branch)

```bash
git checkout main
helm repo add eks https://aws.github.io/eks-charts
helm repo add autoscaler https://kubernetes.github.io/autoscaler
helm repo add metrics-server https://kubernetes-sigs.github.io/metrics-server/
helm repo update

cd terraform
echo 'jenkins_allowed_cidrs = ["<your-ip>/32"]' > terraform.tfvars   # Jenkins UI is reachable only from your IP
terraform init
terraform apply                                     # about 20 minutes
aws eks update-kubeconfig --region us-east-1 --name hello-world-eks
```

Then set up Jenkins:
1. Get the unlock password through SSM Run Command (there is no SSH): `cat /var/lib/jenkins/secrets/initialAdminPassword`.
2. Open `terraform output jenkins_url`, install the suggested plugins, and create an admin user.
3. Create a **Pipeline** job: *Pipeline script from SCM* → Git → this repo → branch `*/main` → script path `Jenkinsfile`.
4. Click **Build Now** once. After that, Jenkins polls GitHub every 2 minutes and deploys every push to `main`.

Get the app URL:
```bash
kubectl get ingress hello-world -n hello-world -o jsonpath='{.status.loadBalancer.ingress[0].hostname}'
```

### 2b. GitOps version (`gitops` branch)

```bash
git checkout gitops
helm repo add argo https://argoproj.github.io/argo-helm
helm repo update
cd terraform
terraform init
terraform apply                                     # also installs Argo CD and its Application
```

1. Look up your GitHub owner and repo IDs and set `github_owner_id` and `github_repo_id` in `variables.tf`:
   `curl -s https://api.github.com/repos/<owner>/<repo>` (fields `owner.id` and `id`).
2. In GitHub: **Settings → Secrets and variables → Actions → New repository secret**, named `AWS_ROLE_ARN`, with the value of `terraform output -raw github_actions_role_arn`.
3. Push a change under `app/` to the `gitops` branch. The workflow builds, pushes, and commits the new tag, and Argo CD deploys it within about 3 minutes.

Open the Argo CD UI:
```bash
kubectl port-forward svc/argocd-server -n argocd 8081:80     # http://localhost:8081, user admin
kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d
```

### 3. Load test the autoscaling (optional)

The `/work` route uses about 20 ms of CPU per request (`?ms=` up to 200). From a machine with ApacheBench:
```bash
ab -t 600 -n 10000000 -c 40 -s 30 -r http://<alb-hostname>/work
```
Watch it scale:
```bash
kubectl get hpa -n hello-world -w
kubectl get pods -n hello-world -o wide -w
kubectl get nodes -w
```

---

## How the Terraform works

| File | What it builds | Notes |
|---|---|---|
| `vpc.tf` | VPC, 2 public and 2 private subnets across 2 AZs, internet gateway, one NAT gateway | Subnets are tagged so the LB Controller can find them. One NAT gateway keeps cost down; production would use one per AZ. |
| `eks.tf` | EKS 1.37 control plane, managed node group (t3.small, min 1, max 4), add-ons (VPC CNI, Pod Identity agent, kube-proxy, CoreDNS) | Uses `terraform-aws-modules/eks` v21. `before_compute` installs networking before nodes join, so they become Ready right away. |
| `addons.tf` | metrics-server, Cluster Autoscaler, AWS Load Balancer Controller (all with Helm) | Each controller gets a least-privilege IAM role through Pod Identity. A `time_sleep` waits for the Pod Identity associations to take effect before the charts install. |
| `ecr.tf` | ECR repository | Immutable tags, scan on push, lifecycle policy keeps the last 20 images |
| `jenkins.tf` (`main`) | Jenkins EC2 (t3.medium), security group, IAM role, EKS access entry | UI open only to your IP. No SSH (SSM only). IAM limited to this ECR repo and this cluster. EKS admin rights scoped to the app namespace. |
| `github_oidc.tf` (`gitops`) | GitHub OIDC provider and an ECR push role | The trust policy accepts only this repo's `gitops` branch, matched by GitHub's immutable owner and repo IDs |
| `argocd.tf` (`gitops`) | Argo CD, plus an Application from `argocd/bootstrap` | Terraform passes in the ECR URL, so no account-specific values are stored in Git |

---

## How "3 pods per node" is enforced

Kubernetes has no setting for "at most N copies of this app per node." This chart gets that result from **resource requests** sized against a t3.small:

| | CPU |
|---|---|
| Node allocatable | 1930m |
| Requested by system pods on the first node | 450m |
| Free on the first node | 1480m: **3 × 475m = 1425m fits** |
| Free on a new node (DaemonSets only) | about 1805m: **4 × 475m = 1900m does not fit** |

So each node takes up to 3 app pods. A 4th goes `Pending`, which makes the Cluster Autoscaler add a node. The HPA's `maxReplicas: 12` matches 4 nodes × 3 pods, and a topology spread constraint places pods on new nodes before stacking them. The t3.small's limit of 11 pods per node (an ENI limit) lands on the same number: 8 system pods + 3 app pods.

During the load test, the scheduler's own messages confirmed both limits: `Insufficient cpu`, `Too many pods`, then `TriggeredScaleUp`.

---

## Security choices

- **No long-lived credentials:** Pod Identity for in-cluster controllers, an instance role for Jenkins, OIDC for GitHub Actions
- **Least privilege:** each role can reach only its own ECR repository or cluster. Jenkins' Kubernetes access is limited to one namespace. The GitOps CI has no cluster access at all.
- **Hardened pods:** non-root user, read-only root filesystem, all Linux capabilities dropped, RuntimeDefault seccomp profile
- **Private nodes:** worker nodes have no public IPs. Only the ALB is internet-facing.
- **Image hygiene:** multi-stage build (tests aren't shipped), OS packages patched at build time, scan on push, immutable tags
- **No secrets in Git:** `terraform.tfvars`, state files, and kubeconfigs are git-ignored. The AWS account ID is looked up at runtime or stored in CI secrets.

---

## Troubleshooting notes

Problems hit while building this, and how each was fixed:

| Symptom | Cause | Fix |
|---|---|---|
| Cluster Autoscaler crash-looped: `no EC2 IMDS role found` | The pod started a few seconds before its Pod Identity association took effect, so it never got credentials | `rollout restart`, then a `time_sleep` in Terraform so later builds wait for the associations |
| Jenkins deploy failed: `dial tcp 10.0.10.x:443: i/o timeout` | Inside the VPC, the EKS API hostname resolves to private IPs (split-horizon DNS), and the cluster security group only allowed the nodes | A security group rule allowing the Jenkins security group to reach the API on port 443 |
| GitHub Actions: `Not authorized to perform sts:AssumeRoleWithWebIdentity` | GitHub's OIDC `sub` claim now includes immutable numeric IDs (`repo:owner@ID/repo@ID:ref:...`), and the trust policy used the older name-only format | Compared the trust policy with the token's `sub` from CloudTrail, then matched the new format exactly |
| Workflow bot push rejected (`fetch first`) | Another commit landed on the branch while the run was building | `git pull --rebase` before the bot's push |
| Load test reported 241,898 "failed" requests | ApacheBench counts any change in response length as a failure, and `/work` returns dynamic JSON | Every one was a `Length` mismatch. The real error count was 43 non-2xx responses. |
| 43 non-2xx responses under load | gunicorn's default keep-alive (2s) is shorter than the ALB idle timeout (60s), which causes occasional 502s | `--keep-alive 75` in the gunicorn command |
| Helm provider: `no cached repo found` | Windows cleared Helm's repository cache in `%TEMP%` | `helm repo update` |
| An extra node appeared during scale-down | EC2 Auto Scaling's AZ Rebalance moved a node to rebalance zones after the autoscaler removed both nodes in one AZ | Expected behavior. Some teams suspend `AZRebalance` on autoscaled node groups. |

---

## Teardown

Remove the app first, so the Load Balancer Controller deletes the ALB it created. Otherwise the ALB keeps the VPC in use and `terraform destroy` fails.

```bash
# main (Jenkins)
helm uninstall hello-world -n hello-world
# gitops (Argo CD): the finalizer removes the app and the ALB
kubectl delete application hello-world -n argocd

# wait until no k8s-hellowor ALB remains, then:
aws elbv2 describe-load-balancers --query "LoadBalancers[?starts_with(LoadBalancerName,'k8s-hellowor')].LoadBalancerName" --output text
cd terraform && terraform destroy
```

---

## Known issues and next steps

- **HTTPS:** add a domain, an ACM certificate, and an HTTPS listener on the ALB
- **Minimal base image:** a distroless or Chainguard Python image would remove most of the 6 remaining scan findings
- **Remote Terraform state:** an S3 backend with state locking, for team use
- **GitHub webhook instead of polling** for Jenkins, by allowing GitHub's published IP ranges to reach it
- **Argo CD Image Updater:** an alternative to having CI commit image tags
- **Prefix delegation** on the VPC CNI to raise the per-node pod limit
- **Update `amazon-ecr-login`** once a Node 24 version is released (the workflow shows a deprecation warning)
