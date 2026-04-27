# skyline-infra-terraform

Skyline 시스템 데모를 위한 소규모 AWS EKS 데모 환경용 Terraform.
이 레포지토리는 기반 인프라만 구축하며, 애플리케이션 워크로드, 인그레스, 상위 레벨 컨트롤러는 의도적으로 포함하지 않았습니다.

## 아키텍처 요약

이 스택이 생성하는 리소스:

- 2개의 퍼블릭 서브넷, 2개의 프라이빗 EKS 서브넷, 2개의 프라이빗 DB 서브넷을 2개의 가용 영역(AZ)에 걸쳐 배치한 VPC 1개
- 데모 비용 절감을 위한 인터넷 게이트웨이 1개 및 공유 NAT 게이트웨이 1개
- 퍼블릭 서브넷에 위치한 관리용 EC2 인스턴스 1개 — `kubectl`, `helm`, 이미지 빌드/푸시, 운영자 접근용
- Skyline 데모 애플리케이션 이미지를 위한 기존 ECR 레포지토리
- 관리형 노드 그룹과 표준 기본 애드온이 포함된 EKS 클러스터 1개
- 자격 증명을 AWS Systems Manager Parameter Store에 저장하는 프라이빗 RDS MySQL 인스턴스 1개

모듈 구성:

| 모듈 | 설명 |
|------|------|
| `modules/vpc` | VPC, 서브넷, 게이트웨이 |
| `modules/admin_ec2` | 관리용 EC2 인스턴스 |
| `modules/eks` | EKS 클러스터 및 노드 그룹 |
| `modules/rds_mysql` | RDS MySQL 인스턴스 |

## 사전 요구사항

- Terraform `1.14.7`
- VPC, EC2, EKS, RDS, IAM, SSM 리소스 생성 및 기존 ECR 레포지토리 읽기 권한이 있는 AWS 자격 증명
- 대상 AWS 계정 및 리전에 기존 EC2 키 페어
- kubeconfig 및 ECR 로그인 워크플로우를 위한 AWS CLI

## 설정

예시 파일을 복사한 후 환경에 맞는 값을 설정합니다:

```bash
cp terraform.tfvars.example terraform.tfvars
```

확인해야 할 주요 변수:

| 변수 | 설명 |
|------|------|
| `key_pair_name` | EC2 키 페어 이름 |
| `admin_access_cidr` | 관리용 EC2 SSH 접근 허용 CIDR |
| `eks_public_access_cidrs` | EKS 퍼블릭 엔드포인트 접근 허용 CIDR |
| `aws_region` | AWS 리전 |
| `existing_ecr_repository_name` | 기존 ECR 레포지토리 이름 |

## Terraform 명령어

프로바이더 초기화:

```bash
terraform init
```

플랜 검토:

```bash
terraform plan -var-file=terraform.tfvars
```

환경 적용:

```bash
terraform apply -var-file=terraform.tfvars
```

사용 완료 후 환경 삭제:

```bash
terraform destroy -var-file=terraform.tfvars
```

## 관리용 EC2 접근

허용된 소스 CIDR에서 SSH 접속:

```bash
ssh -i /path/to/your-key.pem ec2-user@<admin_public_ip>
```

Session Manager 접속:

```bash
aws ssm start-session --target <admin_instance_id>
```

인스턴스 부트스트랩 스크립트는 [`modules/admin_ec2/user_data.sh`](modules/admin_ec2/user_data.sh)에 있어서 검토 및 수정이 쉽습니다.
이 스크립트는 `git`, MySQL 클라이언트, Docker, `eksctl`, 그리고 몇 가지 소규모 지원 패키지를 설치합니다.

## EKS 접근

apply 완료 후, 출력된 클러스터 이름으로 kubeconfig를 업데이트합니다:

```bash
aws eks update-kubeconfig --name skyline-system-demo-eks --region <region>
```

루트 출력값에는 바로 실행 가능한 kubeconfig 명령어 예시도 포함되어 있습니다.

## ECR에 이미지 푸시

Docker 인증:

```bash
aws ecr get-login-password --region ap-northeast-2 \
  | docker login --username AWS --password-stdin 438916407893.dkr.ecr.ap-northeast-2.amazonaws.com
```

로컬 이미지 태그 지정:

```bash
docker tag skyline-demo:latest \
  438916407893.dkr.ecr.ap-northeast-2.amazonaws.com/skyline:latest
```

이미지 푸시:

```bash
docker push 438916407893.dkr.ecr.ap-northeast-2.amazonaws.com/skyline:latest
```

## 참고사항

- EKS 컨트롤 플레인은 퍼블릭과 프라이빗 엔드포인트를 모두 노출하며, 퍼블릭 접근은 `eks_public_access_cidrs`로 제한됩니다.
- RDS는 프라이빗 전용이며, EKS 워커 노드와 관리용 EC2 인스턴스에서만 MySQL 트래픽을 허용합니다.
- 데이터베이스 연결 값은 Parameter Store에 기록되며, 시크릿 값은 Terraform 출력값에 노출되지 않습니다.
- 이 스택은 새로운 ECR 레포지토리를 생성하지 않고 기존의 `438916407893.dkr.ecr.ap-northeast-2.amazonaws.com/skyline` 레포지토리를 사용합니다.
- AWS Load Balancer Controller 설치, ALB 리소스, 인그레스, DNS, 애플리케이션 배포는 이 레포지토리에 의도적으로 포함하지 않았습니다.
- 이 레포지토리는 기존 IAM 역할 `eksctl-skyline-system-demo-eks-addon-iamservi-Role1-wDzQK5gxJOD5`이 외부에서 관리되는 것을 전제로 합니다.
- Terraform은 해당 역할을 재생성하지 않고, AWS Load Balancer Controller 권한 정책과 그 연결(attachment)을 기존 역할에 맞춰 유지합니다.
- 관리용 EC2 부트스트랩은 `kube-system/aws-load-balancer-controller` 서비스 어카운트가 올바른 IRSA 어노테이션과 함께 존재하도록 보장하여, 이후 Helm이나 매니페스트 기반 컨트롤러 설치 시 두 번째 역할을 생성하지 않고 재사용할 수 있게 합니다.
