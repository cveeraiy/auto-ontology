# SPDX-FileCopyrightText: Copyright (c) 2026, NVIDIA CORPORATION & AFFILIATES.
# All rights reserved.
# SPDX-License-Identifier: Apache-2.0

"""Restore the preconfigured semantic model if the ECS database has no terms."""

import json
import os
from typing import Any
from urllib.request import Request, urlopen

import boto3

from auto_ontology.infra.gateway_auth import gateway_headers, require_gateway_secret


def call(
    path: str, body: bytes | None = None, content_type: str = "application/json"
) -> dict[str, Any]:
    request = Request(
        f"http://127.0.0.1:3001/api/{path}",
        data=body,
        headers={"Content-Type": content_type, **gateway_headers()},
    )
    with urlopen(request, timeout=900) as response:
        return json.load(response)


def main() -> None:
    require_gateway_secret()
    if not call("semantic-compilation/status")["calculated"]:
        obj = boto3.client("s3").get_object(
            Bucket=os.environ["MODEL_BUCKET"], Key="model/import.yaml"
        )
        with obj["Body"] as stream:
            call(
                "model/import?replace=false&embed=true",
                stream.read(),
                "application/x-yaml",
            )
        if not call("semantic-compilation/status")["calculated"]:
            raise RuntimeError(
                "Semantic model import finished without a compiled model"
            )
    print("Semantic model ready", flush=True)


if __name__ == "__main__":
    main()
