# Argo CD runs inside the cluster and keeps it in sync with Git.
resource "helm_release" "argocd" {
  name             = "argocd"
  repository       = "https://argoproj.github.io/argo-helm"
  chart            = "argo-cd"
  version          = var.argocd_chart_version
  namespace        = "argocd"
  create_namespace = true
  timeout          = 900 # its pods may wait for the autoscaler to add a node

  values = [yamlencode({
    fullnameOverride = "argocd" # short names: argocd-server, argocd-repo-server, ...

    configs = {
      params = {
        "server.insecure" = true # plain HTTP inside the cluster; we reach it with port-forward
      }
    }

    dex           = { enabled = false } # single sign-on, not needed for a lab
    notifications = { enabled = false } # Slack/email alerts, not needed
  })]

  # The LB controller's webhook must be ready before any chart creates Services
  depends_on = [module.eks, helm_release.aws_lb_controller]
}

# The Argo CD Application, installed from a small local chart. Terraform passes
# in the ECR URL here, so the account number never appears in the repo.
resource "helm_release" "argocd_app" {
  name      = "hello-world-app"
  chart     = "${path.module}/../argocd/bootstrap"
  namespace = "argocd"

  values = [yamlencode({
    appName         = "hello-world"
    repoURL         = "https://github.com/${var.github_owner}/${var.github_repo}.git"
    targetRevision  = var.gitops_branch
    chartPath       = "charts/hello-world"
    namespace       = var.app_namespace
    imageRepository = aws_ecr_repository.app.repository_url
  })]

  depends_on = [helm_release.argocd]
}