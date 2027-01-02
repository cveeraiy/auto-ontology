# SPDX-FileCopyrightText: Copyright (c) 2026, NVIDIA CORPORATION & AFFILIATES.
# All rights reserved.
# SPDX-License-Identifier: Apache-2.0

def container($name): .containerDefinitions[] | select(.name == $name);
def depends_on_migration($name):
  .dependsOn = ((.dependsOn // []) | map(select(.containerName != $name)) +
    [{containerName: $name, condition: "SUCCESS"}]);
def with_gateway_secret($secret):
  .secrets = ((.secrets // []) | map(select(.name != "AUTH_SECRET")) + [$secret]);
def migration($name):
  {environment, secrets, logConfiguration} + {name: $name, image, essential: false};

del(.taskDefinitionArn, .revision, .status, .requiresAttributes, .compatibilities,
    .registeredAt, .registeredBy, .deregisteredAt)
| if ([.containerDefinitions[].name] | sort) != (["backend", "bedrock", "frontend", "ingestion", "model-import"] +
      (if any(.containerDefinitions[]; .name == "backend-migrate") then ["backend-migrate", "frontend-migrate"] else [] end) | sort)
  then error("Unexpected Auto-Ontology ECS containers") else . end
| .containerDefinitions |= map(select(.name != "backend-migrate" and .name != "frontend-migrate"))
| (. | container("bedrock") | .image) = $bedrock
| (. | container("ingestion") | .image) = $backend
| (. | container("backend") | .image) = $backend
| (. | container("backend") | .dockerLabels."org.opencontainers.image.revision") = $sha
| (. | container("model-import") | .image) = $backend
| (. | container("frontend") | .image) = $frontend
| [container("frontend").secrets[] | select(.name == "AUTH_SECRET")] as $gateway_secrets
| if ($gateway_secrets | length) != 1 then error("Expected one frontend AUTH_SECRET reference") else . end
| .containerDefinitions |= map(
    if .name == "backend" or .name == "ingestion" then
      with_gateway_secret($gateway_secrets[0]) | depends_on_migration("backend-migrate")
    elif .name == "frontend" then depends_on_migration("frontend-migrate")
    elif .name == "model-import" then
      with_gateway_secret($gateway_secrets[0]) |
      .entryPoint = ["/opt/venv/bin/python"] | .command = ["/app/ecs-model-import.py"]
    else . end)
| .containerDefinitions += [
    (. | container("backend") | migration("backend-migrate") | .command = ["migrate"]),
    (. | container("frontend") | migration("frontend-migrate") |
      .environment += [{name: "SSL_CERT_FILE", value: "/etc/ssl/avyxa-rds-ca.pem"}] |
      .command = ["sh", "-ec", "cd /app/migrate && exec node node_modules/prisma/build/index.js db push"])
  ]
