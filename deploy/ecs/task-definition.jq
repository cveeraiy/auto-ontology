# SPDX-FileCopyrightText: Copyright (c) 2026, NVIDIA CORPORATION & AFFILIATES.
# All rights reserved.
# SPDX-License-Identifier: Apache-2.0

def container($name): .containerDefinitions[] | select(.name == $name);
def depends_on_migration($name):
  .dependsOn += [{containerName: $name, condition: "SUCCESS"}];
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
| (. | container("backend") | .dependsOn) |= map(select(.containerName != "backend-migrate"))
| (. | container("frontend") | .dependsOn) |= map(select(.containerName != "frontend-migrate"))
| (. | container("backend") | depends_on_migration("backend-migrate")) as $backend_with_migration
| (. | container("frontend") | depends_on_migration("frontend-migrate")) as $frontend_with_migration
| .containerDefinitions |= map(
    if .name == "backend" then $backend_with_migration
    elif .name == "frontend" then $frontend_with_migration else . end)
| .containerDefinitions += [
    (. | container("backend") | migration("backend-migrate") | .command = ["migrate"]),
    (. | container("frontend") | migration("frontend-migrate") |
      .environment += [{name: "SSL_CERT_FILE", value: "/etc/ssl/avyxa-rds-ca.pem"}] |
      .command = ["sh", "-ec", "cd /app/migrate && exec node node_modules/prisma/build/index.js db push"])
  ]
