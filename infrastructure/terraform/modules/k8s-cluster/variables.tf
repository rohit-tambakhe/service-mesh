# Variables for Kubernetes Cluster Module

variable "cluster_name" {
  description = "Name of the EKS cluster"
  type        = string
}

variable "kubernetes_version" {
  description = "Kubernetes version"
  type        = string
  default     = "1.28"
}

variable "vpc_cidr" {
  description = "CIDR block for VPC"
  type        = string
  default     = "10.0.0.0/16"
}

variable "public_subnet_cidrs" {
  description = "CIDR blocks for public subnets"
  type        = list(string)
  default     = ["10.0.1.0/24", "10.0.2.0/24", "10.0.3.0/24"]
}

variable "private_subnet_cidrs" {
  description = "CIDR blocks for private subnets"
  type        = list(string)
  default     = ["10.0.101.0/24", "10.0.102.0/24", "10.0.103.0/24"]
}

variable "endpoint_public_access" {
  description = "Enable public API server endpoint"
  type        = bool
  default     = true
}

variable "endpoint_public_access_cidrs" {
  description = "List of CIDR blocks that can access the public API server endpoint"
  type        = list(string)
  default     = ["0.0.0.0/0"]
}

variable "cluster_log_types" {
  description = "List of control plane logging types to enable"
  type        = list(string)
  default     = ["api", "audit", "authenticator", "controllerManager", "scheduler"]
}

variable "cluster_log_retention_days" {
  description = "Number of days to retain cluster logs"
  type        = number
  default     = 30
}

variable "node_groups" {
  description = "Map of EKS node group configurations"
  type = map(object({
    capacity_type                = string
    instance_types              = list(string)
    ami_type                    = string
    disk_size                   = number
    desired_size                = number
    max_size                    = number
    min_size                    = number
    max_unavailable_percentage  = number
    labels                      = map(string)
    taints = optional(list(object({
      key    = string
      value  = string
      effect = string
    })))
    launch_template = optional(object({
      id      = string
      version = string
    }))
  }))
  default = {
    general = {
      capacity_type              = "ON_DEMAND"
      instance_types            = ["t3.medium"]
      ami_type                  = "AL2_x86_64"
      disk_size                 = 50
      desired_size              = 2
      max_size                  = 10
      min_size                  = 1
      max_unavailable_percentage = 25
      labels = {
        role = "general"
      }
      taints = null
      launch_template = null
    }
    spot = {
      capacity_type              = "SPOT"
      instance_types            = ["t3.medium", "t3.large", "t3a.medium", "t3a.large"]
      ami_type                  = "AL2_x86_64"
      disk_size                 = 50
      desired_size              = 1
      max_size                  = 5
      min_size                  = 0
      max_unavailable_percentage = 50
      labels = {
        role = "spot"
        "node.kubernetes.io/capacity-type" = "spot"
      }
      taints = [{
        key    = "spot"
        value  = "true"
        effect = "NO_SCHEDULE"
      }]
      launch_template = null
    }
  }
}

variable "cluster_addons" {
  description = "Map of cluster addon configurations"
  type = map(object({
    version                  = string
    resolve_conflicts        = string
    service_account_role_arn = optional(string)
  }))
  default = {
    coredns = {
      version           = "v1.10.1-eksbuild.5"
      resolve_conflicts = "OVERWRITE"
    }
    kube-proxy = {
      version           = "v1.28.2-eksbuild.2"
      resolve_conflicts = "OVERWRITE"
    }
    vpc-cni = {
      version           = "v1.15.4-eksbuild.1"
      resolve_conflicts = "OVERWRITE"
    }
    aws-ebs-csi-driver = {
      version           = "v1.24.0-eksbuild.1"
      resolve_conflicts = "OVERWRITE"
    }
  }
}

variable "common_tags" {
  description = "Common tags to apply to all resources"
  type        = map(string)
  default = {
    Terraform   = "true"
    Environment = "dev"
    Project     = "microservices-platform"
  }
}

# Storage Classes Configuration
variable "storage_classes" {
  description = "Storage classes to create"
  type = map(object({
    provisioner          = string
    volume_binding_mode  = string
    allow_volume_expansion = bool
    reclaim_policy       = string
    parameters           = map(string)
  }))
  default = {
    gp3-fast = {
      provisioner          = "ebs.csi.aws.com"
      volume_binding_mode  = "WaitForFirstConsumer"
      allow_volume_expansion = true
      reclaim_policy       = "Delete"
      parameters = {
        type      = "gp3"
        iops      = "3000"
        throughput = "125"
        encrypted = "true"
      }
    }
    gp3-standard = {
      provisioner          = "ebs.csi.aws.com"
      volume_binding_mode  = "WaitForFirstConsumer"
      allow_volume_expansion = true
      reclaim_policy       = "Delete"
      parameters = {
        type      = "gp3"
        encrypted = "true"
      }
    }
  }
}

# Network Policy Configuration
variable "enable_network_policies" {
  description = "Enable Kubernetes network policies"
  type        = bool
  default     = true
}

variable "network_policy_provider" {
  description = "Network policy provider (calico, cilium, etc.)"
  type        = string
  default     = "calico"
}

# Resource Quotas
variable "resource_quotas" {
  description = "Resource quotas for namespaces"
  type = map(object({
    hard = map(string)
  }))
  default = {
    default = {
      hard = {
        "requests.cpu"    = "4"
        "requests.memory" = "8Gi"
        "limits.cpu"      = "8"
        "limits.memory"   = "16Gi"
        "persistentvolumeclaims" = "10"
        "services"        = "10"
        "secrets"         = "10"
        "configmaps"      = "10"
      }
    }
  }
}

# Pod Security Standards
variable "pod_security_standards" {
  description = "Pod Security Standards configuration"
  type = map(object({
    enforce = string
    audit   = string
    warn    = string
  }))
  default = {
    default = {
      enforce = "baseline"
      audit   = "restricted"
      warn    = "restricted"
    }
    kube-system = {
      enforce = "privileged"
      audit   = "privileged"
      warn    = "privileged"
    }
    istio-system = {
      enforce = "privileged"
      audit   = "privileged"
      warn    = "privileged"
    }
  }
}

# Monitoring Configuration
variable "enable_cluster_autoscaler" {
  description = "Enable cluster autoscaler"
  type        = bool
  default     = true
}

variable "enable_metrics_server" {
  description = "Enable metrics server"
  type        = bool
  default     = true
}

variable "enable_aws_load_balancer_controller" {
  description = "Enable AWS Load Balancer Controller"
  type        = bool
  default     = true
}

# Security Configuration
variable "enable_irsa" {
  description = "Enable IAM Roles for Service Accounts"
  type        = bool
  default     = true
}

variable "enable_pod_security_policy" {
  description = "Enable Pod Security Policy (deprecated in K8s 1.25+)"
  type        = bool
  default     = false
}

variable "enable_admission_controllers" {
  description = "List of admission controllers to enable"
  type        = list(string)
  default = [
    "NamespaceLifecycle",
    "LimitRanger",
    "ServiceAccount",
    "DefaultStorageClass",
    "DefaultTolerationSeconds",
    "MutatingAdmissionWebhook",
    "ValidatingAdmissionWebhook",
    "ResourceQuota",
    "PodSecurityPolicy"
  ]
}
