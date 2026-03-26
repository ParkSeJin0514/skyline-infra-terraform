variable "vpc_id" {
  description = "VPC ID for the cluster."
  type        = string
}

variable "private_subnet_ids" {
  description = "Private subnet IDs used by the EKS cluster and node group."
  type        = list(string)
}

variable "eks_public_access_cidrs" {
  description = "CIDR blocks allowed to access the public EKS API endpoint."
  type        = list(string)
}

variable "admin_role_arn" {
  description = "IAM role ARN for the admin EC2 instance that should receive cluster admin access."
  type        = string
}

variable "tags" {
  description = "Common tags applied to resources."
  type        = map(string)
}
