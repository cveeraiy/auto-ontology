#!/usr/bin/env bash
# SPDX-FileCopyrightText: Copyright (c) 2026, NVIDIA CORPORATION & AFFILIATES.
# All rights reserved.
# SPDX-License-Identifier: Apache-2.0

set -euo pipefail

service_state() {
  aws ecs describe-services --cluster "$ECS_CLUSTER" --services "$ECS_SERVICE" --output json
}

work_dir=$(mktemp -d)
trap 'rm -rf "$work_dir"' EXIT

main_sha=$(gh api "repos/$GITHUB_REPOSITORY/git/ref/heads/main" --jq '.object.sha')
if [[ "$SOURCE_SHA" != "$main_sha" ]]; then
  echo 'A newer main commit is available.'
  exit 0
fi

previous=$(service_state | jq -er '.services[0] | select(.deploymentConfiguration.deploymentCircuitBreaker.rollback) | .taskDefinition')
aws ecs describe-task-definition --task-definition "$previous" --query taskDefinition --output json > "$work_dir/current.json"
if jq -e --arg sha "$SOURCE_SHA" 'any(.containerDefinitions[]; .name == "backend" and .dockerLabels."org.opencontainers.image.revision" == $sha)' "$work_dir/current.json" >/dev/null; then
  echo 'This commit is already deployed.'
  exit 0
fi

if [[ "$ALLOW_SCHEMA_CHANGES" != true ]]; then
  # A schema upgrade can make the previous image fail its readiness check.
  deployed_sha=$(jq -er '.containerDefinitions[] | select(.name == "backend") |
    .dockerLabels."org.opencontainers.image.revision" | select(test("^[0-9a-f]{40}$"))' "$work_dir/current.json") || {
    echo 'The active ECS revision has no source SHA. Review its database schema before dispatching a deployment.' >&2
    exit 1
  }
  git fetch --no-tags --depth=1 origin "$deployed_sha"
  if ! git diff --quiet "$deployed_sha" "$SOURCE_SHA" -- alembic/versions frontend/prisma/schema.prisma frontend/prisma/migrations; then
    echo 'Database schema changed. Run the deployment from main with allow_schema_changes during a maintenance window.' >&2
    exit 1
  fi
fi

registry="$(aws sts get-caller-identity --query Account --output text).dkr.ecr.$AWS_REGION.amazonaws.com"
repository="$registry/$ECR_REPOSITORY"
aws ecr get-login-password | docker login --username AWS --password-stdin "$registry"

build_image() {
  local component=$1 context=$2 dockerfile=$3
  shift 3
  local tag="$repository:$component-$SOURCE_SHA-$GITHUB_RUN_ID-$GITHUB_RUN_ATTEMPT"
  docker buildx build --platform linux/amd64 --push --provenance=false --sbom=false \
    --metadata-file "$work_dir/$component.json" --tag "$tag" --file "$dockerfile" "$@" "$context" >&2 || return
  local digest
  digest=$(jq -er '.["containerimage.digest"] | select(test("^sha256:[0-9a-f]{64}$"))' "$work_dir/$component.json") || return
  printf '%s@%s\n' "$repository" "$digest"
}

# The live PostgreSQL clients verify RDS against this AWS CA bundle.
cat Dockerfile deploy/ecs/Dockerfile.rds > "$work_dir/Dockerfile.backend"
printf '\nCOPY --chown=auto_ontology:auto_ontology deploy/ecs/model-import.py /app/ecs-model-import.py\n' >> "$work_dir/Dockerfile.backend"
cat frontend/Dockerfile deploy/ecs/Dockerfile.rds > "$work_dir/Dockerfile.frontend"
backend=$(build_image backend . "$work_dir/Dockerfile.backend")
frontend=$(build_image frontend frontend "$work_dir/Dockerfile.frontend" \
  --build-arg NEXT_PUBLIC_APP_BASE_PATH=/ava/ontology \
  --build-arg PYTHON_API_URL=http://127.0.0.1:3001)
bedrock=$(build_image bedrock deploy/bedrock-adapter deploy/bedrock-adapter/Dockerfile)

main_sha=$(gh api "repos/$GITHUB_REPOSITORY/git/ref/heads/main" --jq '.object.sha')
if [[ "$SOURCE_SHA" != "$main_sha" ]]; then
  echo 'A newer main commit is available. Leaving the service on its current revision.'
  exit 0
fi

# Clone the active revision so its networking, environment and secret references carry forward.
active=$(service_state | jq -er '.services[0] | select(.deploymentConfiguration.deploymentCircuitBreaker.rollback) | .taskDefinition')
if [[ "$active" != "$previous" ]]; then
  echo 'The live ECS revision changed during the build. Rerun the deployment from main.' >&2
  exit 1
fi
jq --arg backend "$backend" --arg frontend "$frontend" --arg bedrock "$bedrock" --arg sha "$SOURCE_SHA" \
  -f deploy/ecs/task-definition.jq "$work_dir/current.json" > "$work_dir/next.json"
next=$(aws ecs register-task-definition --cli-input-json "file://$work_dir/next.json" \
  --query 'taskDefinition.taskDefinitionArn' --output text)

aws ecs update-service --cluster "$ECS_CLUSTER" --service "$ECS_SERVICE" --task-definition "$next" --output json >/dev/null
aws ecs wait services-stable --cluster "$ECS_CLUSTER" --services "$ECS_SERVICE"
service_state | jq -e --arg task "$next" '.services[0] | .taskDefinition == $task and .runningCount > 0' >/dev/null
curl --fail --silent --show-error --max-time 15 --retry 4 "$APP_URL/api/health" | jq -e '.status == "ok"'
printf 'Deployed `%s` to `%s`. Previous revision `%s`.\n' "$SOURCE_SHA" "$next" "$previous" >> "$GITHUB_STEP_SUMMARY"
