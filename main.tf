data "aws_availability_zones" "available" {
  state = "available"
}

data "aws_ecr_repository" "existing" {
  name = var.existing_ecr_repository_name
}

data "aws_iam_role" "load_balancer_controller" {
  name = local.load_balancer_controller_role_name
}

locals {
  cluster_name                       = "skyline-system-demo-eks"
  load_balancer_controller_role_name = "eksctl-skyline-system-demo-eks-addon-iamservi-Role1-wDzQK5gxJOD5"

  common_tags = {
    Project     = "skyline-system-demo"
    Environment = "demo"
    ManagedBy   = "terraform"
  }
}

module "vpc" {
  source = "./modules/vpc"

  vpc_cidr                 = var.vpc_cidr
  availability_zones       = slice(data.aws_availability_zones.available.names, 0, 2)
  public_subnet_cidrs      = var.public_subnet_cidrs
  private_eks_subnet_cidrs = var.private_eks_subnet_cidrs
  private_db_subnet_cidrs  = var.private_db_subnet_cidrs
  cluster_name             = local.cluster_name
  tags                     = local.common_tags
}

module "admin_ec2" {
  source = "./modules/admin_ec2"

  vpc_id                            = module.vpc.vpc_id
  public_subnet_id                  = module.vpc.public_subnet_ids[0]
  key_pair_name                     = var.key_pair_name
  admin_access_cidr                 = var.admin_access_cidr
  parameter_store_prefix            = var.parameter_store_prefix
  ecr_repository_arn                = data.aws_ecr_repository.existing.arn
  aws_region                        = var.aws_region
  cluster_name                      = local.cluster_name
  load_balancer_controller_role_arn = data.aws_iam_role.load_balancer_controller.arn
  tags                              = local.common_tags
}

module "eks" {
  source = "./modules/eks"

  vpc_id                             = module.vpc.vpc_id
  private_subnet_ids                 = module.vpc.private_eks_subnet_ids
  eks_public_access_cidrs            = var.eks_public_access_cidrs
  admin_role_arn                     = module.admin_ec2.role_arn
  admin_security_group_id            = module.admin_ec2.security_group_id
  load_balancer_controller_role_name = local.load_balancer_controller_role_name
  tags                               = local.common_tags
}

module "rds_mysql" {
  source = "./modules/rds_mysql"

  vpc_id                        = module.vpc.vpc_id
  private_db_subnet_ids         = module.vpc.private_db_subnet_ids
  worker_node_security_group_id = module.eks.worker_node_security_group_id
  admin_security_group_id       = module.admin_ec2.security_group_id
  parameter_store_prefix        = var.parameter_store_prefix
  db_name                       = var.db_name
  db_username                   = var.db_username
  tags                          = local.common_tags
}
