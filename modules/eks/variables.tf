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

variable "admin_security_group_id" {
  description = "Security group ID of the admin EC2 instance that needs private endpoint access."
  type        = string
}

variable "load_balancer_controller_role_name" {
  description = "Existing IAM role name for the AWS Load Balancer Controller service account."
  type        = string
}

variable "tags" {
  description = "Common tags applied to resources."
  type        = map(string)
}
