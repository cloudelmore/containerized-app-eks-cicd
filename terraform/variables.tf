variable "region" {
  description = "AWS region for every resource"
  type        = string
  default     = "us-east-1"
}

variable "project_name" {
  description = "Name prefix for the VPC, cluster, ECR repository, and Jenkins server"
  type        = string
  default     = "hello-world"
}

variable "vpc_cidr" {
  description = "CIDR block for the VPC"
  type        = string
  default     = "10.0.0.0/16"
}

variable "cluster_version" {
  description = "EKS Kubernetes version. Must be in EKS standard support."
  type        = string
  default     = "1.37"
}

variable "node_instance_type" {
  description = "EC2 instance type for worker nodes"
  type        = string
  default     = "t3.small"
}

variable "node_min_size" {
  description = "Nodes that are always running"
  type        = number
  default     = 1
}

variable "node_max_size" {
  description = "Most nodes the Cluster Autoscaler can scale out to"
  type        = number
  default     = 4
}

variable "node_desired_size" {
  description = "Starting node count. The Cluster Autoscaler manages it after creation."
  type        = number
  default     = 1
}

variable "app_namespace" {
  description = "Kubernetes namespace the app runs in. Jenkins can only deploy here."
  type        = string
  default     = "hello-world"
}

variable "github_owner" {
  description = "GitHub user or organization that owns the repo"
  type        = string
  default     = "cloudelmore"
}

variable "github_repo" {
  description = "GitHub repository name"
  type        = string
  default     = "containerized-app-eks-cicd"
}

variable "gitops_branch" {
  description = "Branch that GitHub Actions builds from and Argo CD deploys from"
  type        = string
  default     = "gitops"
}

variable "argocd_chart_version" {
  description = "argo-cd Helm chart version (https://argoproj.github.io/argo-helm)"
  type        = string
  default     = "10.20.4"
}

variable "github_owner_id" {
  description = "Numeric GitHub account ID of the repo owner (from api.github.com). Part of the OIDC sub claim."
  type        = string
  default     = "312297302"
}

variable "github_repo_id" {
  description = "Numeric GitHub repository ID (from api.github.com). Part of the OIDC sub claim."
  type        = string
  default     = "1467938312"
}