#!/usr/bin/env bash
# deploy/setup.sh — deploy book-service-mongodb to ECS Fargate.
# Architecture: single ECS task with two containers — Spring Boot app + MongoDB sidecar.
# Containers share a network namespace so the app connects to MongoDB via localhost:27017.

set -euo pipefail

APP_NAME="book-service-mongodb"
AWS_REGION="${AWS_REGION:-us-east-2}"
AWS_ACCOUNT_ID="$(aws sts get-caller-identity --query Account --output text)"
ECR_REPO="${AWS_ACCOUNT_ID}.dkr.ecr.${AWS_REGION}.amazonaws.com/${APP_NAME}"
ECS_CLUSTER="${APP_NAME}-cluster"
ECS_SERVICE="${APP_NAME}-service"
TASK_DEF_FAMILY="${APP_NAME}"
ECS_EXEC_ROLE_NAME="${APP_NAME}-exec-role"
LOG_GROUP="/ecs/${APP_NAME}"

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
STATE_FILE="${SCRIPT_DIR}/.state"

log() { echo "[$(date '+%H:%M:%S')] $*"; }


# ── [1/10] ECR ────────────────────────────────────────────────────────────────
log "[1/10] ECR — create repo and push image..."
aws ecr describe-repositories --repository-names "${APP_NAME}" \
  --region "${AWS_REGION}" &>/dev/null \
  || aws ecr create-repository --repository-name "${APP_NAME}" \
       --region "${AWS_REGION}" --query 'repository.repositoryUri' --output text

aws ecr get-login-password --region "${AWS_REGION}" \
  | docker login --username AWS --password-stdin \
      "${AWS_ACCOUNT_ID}.dkr.ecr.${AWS_REGION}.amazonaws.com"

docker buildx build \
  --platform linux/arm64 \
  --provenance=false \
  -t "${ECR_REPO}:latest" \
  --push \
  "${REPO_ROOT}"

log "Image pushed: ${ECR_REPO}:latest"


# ── [2/10] IAM execution role ─────────────────────────────────────────────────
log "[2/10] IAM — create/verify ECS task execution role..."
TRUST='{"Version":"2012-10-17","Statement":[{"Effect":"Allow","Principal":{"Service":"ecs-tasks.amazonaws.com"},"Action":"sts:AssumeRole"}]}'
ECS_EXEC_ROLE_ARN="$(aws iam get-role --role-name "${ECS_EXEC_ROLE_NAME}" \
  --query 'Role.Arn' --output text 2>/dev/null \
  || aws iam create-role --role-name "${ECS_EXEC_ROLE_NAME}" \
       --assume-role-policy-document "${TRUST}" \
       --query 'Role.Arn' --output text)"
aws iam attach-role-policy \
  --role-name "${ECS_EXEC_ROLE_NAME}" \
  --policy-arn "arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy" \
  2>/dev/null || true
log "Execution role: ${ECS_EXEC_ROLE_ARN}"


# ── [3/10] CloudWatch log group ───────────────────────────────────────────────
log "[3/10] CloudWatch — create log group ${LOG_GROUP}..."
aws logs create-log-group \
  --log-group-name "${LOG_GROUP}" \
  --region "${AWS_REGION}" 2>/dev/null || true


# ── [4/10] Networking — get VPC + subnets ────────────────────────────────────
log "[4/10] Networking — resolving default VPC and subnets..."
VPC_ID="$(aws ec2 describe-vpcs --region "${AWS_REGION}" \
  --filters "Name=isDefault,Values=true" \
  --query 'Vpcs[0].VpcId' --output text)"
SUBNET_IDS="$(aws ec2 describe-subnets --region "${AWS_REGION}" \
  --filters "Name=defaultForAz,Values=true" \
  --query 'Subnets[*].SubnetId' --output text | tr '\t' ',')"
log "VPC: ${VPC_ID}  Subnets: ${SUBNET_IDS}"


# ── [5/10] Security groups ────────────────────────────────────────────────────
log "[5/10] Security groups — ALB and ECS..."

ALB_SG="$(aws ec2 create-security-group \
  --group-name "${APP_NAME}-alb-sg" \
  --description "Book MongoDB ALB public HTTP" \
  --vpc-id "${VPC_ID}" \
  --region "${AWS_REGION}" \
  --query 'GroupId' --output text 2>/dev/null \
  || aws ec2 describe-security-groups \
       --filters "Name=group-name,Values=${APP_NAME}-alb-sg" \
                 "Name=vpc-id,Values=${VPC_ID}" \
       --region "${AWS_REGION}" \
       --query 'SecurityGroups[0].GroupId' --output text)"

ECS_SG="$(aws ec2 create-security-group \
  --group-name "${APP_NAME}-ecs-sg" \
  --description "Book MongoDB ECS tasks" \
  --vpc-id "${VPC_ID}" \
  --region "${AWS_REGION}" \
  --query 'GroupId' --output text 2>/dev/null \
  || aws ec2 describe-security-groups \
       --filters "Name=group-name,Values=${APP_NAME}-ecs-sg" \
                 "Name=vpc-id,Values=${VPC_ID}" \
       --region "${AWS_REGION}" \
       --query 'SecurityGroups[0].GroupId' --output text)"

aws ec2 authorize-security-group-ingress \
  --group-id "${ALB_SG}" --protocol tcp --port 80 --cidr 0.0.0.0/0 \
  --region "${AWS_REGION}" 2>/dev/null || true

aws ec2 authorize-security-group-ingress \
  --group-id "${ECS_SG}" --protocol tcp --port 8080 \
  --source-group "${ALB_SG}" --region "${AWS_REGION}" 2>/dev/null || true

log "ALB SG: ${ALB_SG}  ECS SG: ${ECS_SG}"


# ── [6/10] ALB + Target Group ─────────────────────────────────────────────────
log "[6/10] ALB + Target Group..."

SUBNET_LIST="${SUBNET_IDS//,/ }"

TG_ARN="$(aws elbv2 describe-target-groups \
  --names "${APP_NAME}-tg" --region "${AWS_REGION}" \
  --query 'TargetGroups[0].TargetGroupArn' --output text 2>/dev/null \
  || aws elbv2 create-target-group \
       --name "${APP_NAME}-tg" \
       --protocol HTTP --port 8080 \
       --vpc-id "${VPC_ID}" \
       --target-type ip \
       --health-check-path "/actuator/health" \
       --health-check-interval-seconds 30 \
       --healthy-threshold-count 2 \
       --unhealthy-threshold-count 3 \
       --region "${AWS_REGION}" \
       --query 'TargetGroups[0].TargetGroupArn' --output text)"

ALB_ARN="$(aws elbv2 describe-load-balancers \
  --names "${APP_NAME}-alb" --region "${AWS_REGION}" \
  --query 'LoadBalancers[0].LoadBalancerArn' --output text 2>/dev/null \
  || aws elbv2 create-load-balancer \
       --name "${APP_NAME}-alb" \
       --subnets ${SUBNET_LIST} \
       --security-groups "${ALB_SG}" \
       --scheme internet-facing \
       --type application \
       --region "${AWS_REGION}" \
       --query 'LoadBalancers[0].LoadBalancerArn' --output text)"

ALB_DNS="$(aws elbv2 describe-load-balancers \
  --load-balancer-arns "${ALB_ARN}" --region "${AWS_REGION}" \
  --query 'LoadBalancers[0].DNSName' --output text)"

LISTENER_ARN="$(aws elbv2 describe-listeners \
  --load-balancer-arn "${ALB_ARN}" --region "${AWS_REGION}" \
  --query 'Listeners[0].ListenerArn' --output text 2>/dev/null)"
if [[ -z "${LISTENER_ARN}" || "${LISTENER_ARN}" == "None" ]]; then
  LISTENER_ARN="$(aws elbv2 create-listener \
    --load-balancer-arn "${ALB_ARN}" \
    --protocol HTTP --port 80 \
    --default-actions "Type=forward,TargetGroupArn=${TG_ARN}" \
    --region "${AWS_REGION}" \
    --query 'Listeners[0].ListenerArn' --output text)"
fi

log "ALB DNS: ${ALB_DNS}"
log "TG ARN: ${TG_ARN}"
log "Listener ARN: ${LISTENER_ARN}"


# ── [7/10] ECS cluster ────────────────────────────────────────────────────────
log "[7/10] ECS cluster..."
aws ecs create-cluster \
  --cluster-name "${ECS_CLUSTER}" \
  --region "${AWS_REGION}" \
  --query 'cluster.clusterArn' --output text 2>/dev/null || true


# ── [8/10] Task definition (Spring Boot app + MongoDB sidecar) ────────────────
log "[8/10] ECS task definition (app + MongoDB sidecar)..."
TASK_DEF_ARN="$(aws ecs register-task-definition \
  --family "${TASK_DEF_FAMILY}" \
  --network-mode awsvpc \
  --requires-compatibilities FARGATE \
  --cpu "512" \
  --memory "1024" \
  --execution-role-arn "${ECS_EXEC_ROLE_ARN}" \
  --runtime-platform "cpuArchitecture=ARM64,operatingSystemFamily=LINUX" \
  --container-definitions "[
    {
      \"name\": \"mongodb\",
      \"image\": \"mongo:7\",
      \"portMappings\": [{\"containerPort\": 27017, \"protocol\": \"tcp\"}],
      \"environment\": [
        {\"name\": \"MONGO_INITDB_DATABASE\", \"value\": \"bookdb\"}
      ],
      \"logConfiguration\": {
        \"logDriver\": \"awslogs\",
        \"options\": {
          \"awslogs-group\": \"${LOG_GROUP}\",
          \"awslogs-region\": \"${AWS_REGION}\",
          \"awslogs-stream-prefix\": \"mongo\"
        }
      }
    },
    {
      \"name\": \"${APP_NAME}\",
      \"image\": \"${ECR_REPO}:latest\",
      \"portMappings\": [{\"containerPort\": 8080, \"protocol\": \"tcp\"}],
      \"dependsOn\": [{\"containerName\": \"mongodb\", \"condition\": \"START\"}],
      \"environment\": [
        {\"name\": \"SPRING_DATA_MONGODB_HOST\",     \"value\": \"localhost\"},
        {\"name\": \"SPRING_DATA_MONGODB_PORT\",     \"value\": \"27017\"},
        {\"name\": \"SPRING_DATA_MONGODB_DATABASE\", \"value\": \"bookdb\"}
      ],
      \"logConfiguration\": {
        \"logDriver\": \"awslogs\",
        \"options\": {
          \"awslogs-group\": \"${LOG_GROUP}\",
          \"awslogs-region\": \"${AWS_REGION}\",
          \"awslogs-stream-prefix\": \"ecs\"
        }
      },
      \"healthCheck\": {
        \"command\": [\"CMD-SHELL\", \"curl -f http://localhost:8080/actuator/health || exit 1\"],
        \"interval\": 30,
        \"timeout\": 10,
        \"retries\": 3,
        \"startPeriod\": 60
      }
    }
  ]" \
  --region "${AWS_REGION}" \
  --query 'taskDefinition.taskDefinitionArn' --output text)"
log "Task def: ${TASK_DEF_ARN}"


# ── [9/10] ECS service ────────────────────────────────────────────────────────
log "[9/10] ECS service..."
SUBNET_JSON="$(echo "${SUBNET_IDS}" | python3 -c "import sys,json; s=sys.stdin.read().strip(); print(json.dumps(s.split(',')))")"

ECS_SERVICE_ARN="$(aws ecs create-service \
  --cluster "${ECS_CLUSTER}" \
  --service-name "${ECS_SERVICE}" \
  --task-definition "${TASK_DEF_ARN}" \
  --desired-count 1 \
  --launch-type FARGATE \
  --network-configuration "awsvpcConfiguration={subnets=${SUBNET_JSON},securityGroups=[\"${ECS_SG}\"],assignPublicIp=ENABLED}" \
  --load-balancers "targetGroupArn=${TG_ARN},containerName=${APP_NAME},containerPort=8080" \
  --health-check-grace-period-seconds 90 \
  --region "${AWS_REGION}" \
  --query 'service.serviceArn' --output text 2>/dev/null \
  || aws ecs update-service \
       --cluster "${ECS_CLUSTER}" \
       --service "${ECS_SERVICE}" \
       --task-definition "${TASK_DEF_ARN}" \
       --force-new-deployment \
       --region "${AWS_REGION}" \
       --query 'service.serviceArn' --output text)"
log "ECS service: ${ECS_SERVICE_ARN}"


# ── [10/10] Save state ────────────────────────────────────────────────────────
log "[10/10] Saving state..."
cat > "${STATE_FILE}" <<EOF
APP_NAME="${APP_NAME}"
AWS_REGION="${AWS_REGION}"
ECR_REPO="${ECR_REPO}"
ECS_CLUSTER="${ECS_CLUSTER}"
ECS_SERVICE="${ECS_SERVICE}"
TASK_DEF_FAMILY="${TASK_DEF_FAMILY}"
ECS_EXEC_ROLE_NAME="${ECS_EXEC_ROLE_NAME}"
ECS_EXEC_ROLE_ARN="${ECS_EXEC_ROLE_ARN}"
ALB_ARN="${ALB_ARN}"
ALB_DNS="${ALB_DNS}"
ALB_SG="${ALB_SG}"
ECS_SG="${ECS_SG}"
TG_ARN="${TG_ARN}"
LISTENER_ARN="${LISTENER_ARN}"
LOG_GROUP="${LOG_GROUP}"
EOF

log ""
log "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
log " ${APP_NAME} deployed!"
log " Health: http://${ALB_DNS}/actuator/health"
log " Books:  http://${ALB_DNS}/api/v1/books"
log "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
