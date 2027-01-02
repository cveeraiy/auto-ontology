# SPDX-FileCopyrightText: Copyright (c) 2026, NVIDIA CORPORATION & AFFILIATES.
# All rights reserved.
# SPDX-License-Identifier: Apache-2.0

import json
from collections.abc import Iterator
from http.client import HTTPResponse
from urllib.error import HTTPError, URLError
from urllib.request import Request as UpstreamRequest
from urllib.request import urlopen

import boto3
from botocore.auth import SigV4Auth
from botocore.awsrequest import AWSRequest
from botocore.exceptions import BotoCoreError, ClientError
from fastapi import FastAPI, HTTPException
from fastapi.responses import StreamingResponse
from pydantic import BaseModel, Field
from starlette.concurrency import run_in_threadpool

app = FastAPI()
bedrock = boto3.client("bedrock-runtime", region_name="us-east-2")
MODEL = "amazon.titan-embed-text-v2:0"


class EmbeddingRequest(BaseModel):
    input: list[str]


@app.post("/v1/embeddings")
def embeddings(request: EmbeddingRequest) -> dict:
    data = []
    tokens = 0
    for index, text in enumerate(request.input):
        try:
            response = bedrock.invoke_model(
                modelId=MODEL,
                contentType="application/json",
                body=json.dumps({"inputText": text, "dimensions": 1024}),
            )
            result = json.load(response["body"])
        except ClientError as error:
            raise HTTPException(502, error.response["Error"]["Code"]) from error
        except BotoCoreError as error:
            raise HTTPException(502, type(error).__name__) from error
        data.append(
            {"object": "embedding", "index": index, "embedding": result["embedding"]}
        )
        tokens += result["inputTextTokenCount"]
    return {
        "object": "list",
        "model": MODEL,
        "data": data,
        "usage": {"prompt_tokens": tokens, "total_tokens": tokens},
    }


RERANK_REGION = "us-east-1"
RERANK_MODEL = "cohere.rerank-v3-5:0"
reranker = boto3.client("bedrock-agent-runtime", region_name=RERANK_REGION)


class RerankRequest(BaseModel):
    query: str
    documents: list[str]
    top_n: int | None = Field(default=None, gt=0)


@app.post("/rerank")
def rerank(request: RerankRequest) -> dict:
    if not request.documents:
        return {"results": []}
    limit = min(request.top_n or len(request.documents), len(request.documents))
    try:
        response = reranker.rerank(
            queries=[{"type": "TEXT", "textQuery": {"text": request.query}}],
            sources=[
                {
                    "type": "INLINE",
                    "inlineDocumentSource": {
                        "type": "TEXT",
                        "textDocument": {"text": document},
                    },
                }
                for document in request.documents
            ],
            rerankingConfiguration={
                "type": "BEDROCK_RERANKING_MODEL",
                "bedrockRerankingConfiguration": {
                    "modelConfiguration": {
                        "modelArn": f"arn:aws:bedrock:{RERANK_REGION}::foundation-model/{RERANK_MODEL}",
                    },
                    "numberOfResults": limit,
                },
            },
        )
    except ClientError as error:
        raise HTTPException(502, error.response["Error"]["Code"]) from error
    except BotoCoreError as error:
        raise HTTPException(502, type(error).__name__) from error
    return {
        "results": [
            {"index": result["index"], "relevance_score": result["relevanceScore"]}
            for result in response["results"]
        ]
    }


@app.get("/health")
def health() -> dict[str, str]:
    return {"status": "ok"}


MANTLE_REGION = "us-east-2"
MANTLE_CHAT = f"https://bedrock-mantle.{MANTLE_REGION}.api.aws/v1/chat/completions"
CHAT_MODEL = "nvidia.nemotron-nano-3-30b"
session = boto3.Session()


@app.get("/v1/models")
def models() -> dict:
    return {
        "object": "list",
        "data": [{"id": CHAT_MODEL, "object": "model", "owned_by": "aws"}],
    }


def open_chat(body: bytes) -> HTTPResponse | HTTPError:
    signed_request = AWSRequest(
        method="POST",
        url=MANTLE_CHAT,
        data=body,
        headers={"Content-Type": "application/json"},
    )
    try:
        credentials = session.get_credentials()
        if credentials is None:
            raise HTTPException(502, "Bedrock credentials unavailable")
        SigV4Auth(
            credentials.get_frozen_credentials(), "bedrock-mantle", MANTLE_REGION
        ).add_auth(signed_request)
    except BotoCoreError as error:
        raise HTTPException(502, "Bedrock credentials unavailable") from error
    request = UpstreamRequest(
        MANTLE_CHAT, data=body, headers=dict(signed_request.headers)
    )
    try:
        return urlopen(request, timeout=120)
    except HTTPError as error:
        return error
    except URLError as error:
        raise HTTPException(502, "Bedrock connection failed") from error


@app.post("/v1/chat/completions")
async def chat(body: dict) -> StreamingResponse:
    # ChatNVIDIA sends guided_json to local endpoints. Mantle accepts that
    # field without enforcing it, so send the schema in its supported format.
    schema = body.pop("guided_json", None)
    if schema is not None:
        body.setdefault(
            "response_format",
            {
                "type": "json_schema",
                "json_schema": {"name": "response", "schema": schema, "strict": True},
            },
        )
    response = await run_in_threadpool(open_chat, json.dumps(body).encode("utf-8"))

    def chunks() -> Iterator[bytes]:
        with response:
            yield from response

    return StreamingResponse(
        chunks(),
        status_code=response.status,
        media_type=response.headers.get("Content-Type", "application/json"),
    )
