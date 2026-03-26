# skyline-infra-terraform

Terraform for a small AWS EKS demo environment for the Skyline system demo. This repository builds the foundational infrastructure only. Application workloads, ingress, and higher-level controllers are intentionally deferred.

## Architecture Summary

This stack creates:

- one VPC with two public subnets, two private EKS subnets, and two private DB subnets across two Availability Zones
- one Internet Gateway and one shared NAT Gateway for demo-friendly cost control
- one admin EC2 instance in a public subnet for `kubectl`, `helm`, image build/push, and operator access
- an existing ECR repository for the Skyline demo application image
- one EKS cluster with a managed node group and the standard baseline add-ons
- one private RDS MySQL instance with credentials stored in AWS Systems Manager Parameter Store

Module layout:

- `modules/vpc`
- `modules/admin_ec2`
- `modules/eks`
- `modules/rds_mysql`

## Prerequisites

- Terraform `1.14.7`
- AWS credentials with permission to create VPC, EC2, EKS, RDS, IAM, and SSM resources, plus read the existing ECR repository
- an existing EC2 key pair in the target AWS account and region
- AWS CLI for kubeconfig and ECR login workflows

## Configuration

Copy the example file and set your environment-specific values:

```bash
cp terraform.tfvars.example terraform.tfvars
```

Important variables to review:

- `key_pair_name`
- `admin_access_cidr`
- `eks_public_access_cidrs`
- `aws_region`
- `existing_ecr_repository_name`

## Terraform Commands

Initialize providers:

```bash
terraform init
```

Review the plan:

```bash
terraform plan -var-file=terraform.tfvars
```

Apply the environment:

```bash
terraform apply -var-file=terraform.tfvars
```

Destroy the environment when you are done:

```bash
terraform destroy -var-file=terraform.tfvars
```

## Admin EC2 Access

SSH from an allowed source CIDR:

```bash
ssh -i /path/to/your-key.pem ec2-user@<admin_public_ip>
```

Session Manager access:

```bash
aws ssm start-session --target <admin_instance_id>
```

The instance bootstrap is kept in [`modules/admin_ec2/user_data.sh`](/c:/Users/M/Desktop/code/skyline-infra-terraform/modules/admin_ec2/user_data.sh) so it is easy to review and update. The script installs `git`, a MySQL client, Docker, `eksctl`, and a few small support packages.

## EKS Access

After apply, update kubeconfig with the cluster name output:

```bash
aws eks update-kubeconfig --name skyline-system-demo-eks --region <region>
```

The root outputs also include a ready-to-run kubeconfig command example.

## Push an Image to ECR

Authenticate Docker:

```bash
aws ecr get-login-password --region ap-northeast-2 | docker login --username AWS --password-stdin 438916407893.dkr.ecr.ap-northeast-2.amazonaws.com
```

Tag your local image:

```bash
docker tag skyline-demo:latest 438916407893.dkr.ecr.ap-northeast-2.amazonaws.com/skyline:latest
```

Push the image:

```bash
docker push 438916407893.dkr.ecr.ap-northeast-2.amazonaws.com/skyline:latest
```

## Notes

- The EKS control plane exposes both public and private endpoints. Public access is restricted by `eks_public_access_cidrs`.
- RDS is private only and accepts MySQL traffic only from the EKS worker nodes and the admin EC2 instance.
- Database connection values are written to Parameter Store. Secret values are not exposed in Terraform outputs.
- The stack uses the existing ECR repository `438916407893.dkr.ecr.ap-northeast-2.amazonaws.com/skyline` instead of creating a new one.
- AWS Load Balancer Controller installation, ALB resources, ingress, DNS, and application deployment are intentionally not included in this repository.
- The repository expects the existing IAM role `eksctl-skyline-system-demo-eks-addon-iamservi-Role1-wDzQK5gxJOD5` to remain externally managed.
- Terraform keeps the AWS Load Balancer Controller permissions policy and its attachment aligned with that existing role, rather than recreating the role itself.
- The admin EC2 bootstrap ensures the `kube-system/aws-load-balancer-controller` service account exists with the correct IRSA annotation so a later Helm or manifest-based controller install can reuse it without creating a second role.
