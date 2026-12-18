"""PDF Portal API — version 3: lists PDFs in S3, hands out presigned URLs, logs JSON."""

import json
import logging
import os
import sys
import time
from datetime import UTC, datetime

import boto3
from botocore.config import Config
from botocore.exceptions import ClientError
from fastapi import FastAPI, HTTPException, Request
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import RedirectResponse

S3_BUCKET = os.environ["S3_BUCKET"]
S3_PREFIX = os.getenv("S3_PREFIX", "pdfs/")
URL_EXPIRY_SECONDS = int(os.getenv("URL_EXPIRY_SECONDS", "300"))
AWS_REGION = os.environ["AWS_REGION"]
CORS_ORIGINS = [o.strip() for o in os.getenv("CORS_ORIGINS", "").split(",") if o.strip()]


class JsonFormatter(logging.Formatter):
    """Turn each log record into one line of JSON, so every field is searchable."""

    def format(self, record):
        entry = {
            "time": datetime.fromtimestamp(record.created, UTC).isoformat(timespec="milliseconds"),
            "level": record.levelname,
            "logger": record.name,
            "message": record.getMessage(),
        }
        entry.update(getattr(record, "fields", {}))
        return json.dumps(entry)


access_log = logging.getLogger("pdf_portal.access")
if not access_log.handlers:
    handler = logging.StreamHandler(sys.stdout)
    handler.setFormatter(JsonFormatter())
    access_log.addHandler(handler)
    access_log.setLevel(logging.INFO)

s3 = boto3.client(
    "s3",
    region_name=AWS_REGION,
    endpoint_url=f"https://s3.{AWS_REGION}.amazonaws.com",
    config=Config(signature_version="s3v4", s3={"addressing_style": "virtual"}),
)

app = FastAPI(title="PDF Portal API", version="0.3.0")
if CORS_ORIGINS:
    app.add_middleware(CORSMiddleware, allow_origins=CORS_ORIGINS, allow_methods=["GET"])


@app.middleware("http")
async def log_requests(request: Request, call_next):
    """Write one JSON log line per request (health checks are skipped)."""
    if request.url.path == "/health":
        return await call_next(request)

    start = time.perf_counter()
    status = 500
    try:
        response = await call_next(request)
        status = response.status_code
        return response
    finally:
        fields = {
            "method": request.method,
            "path": request.url.path,
            "status": status,
            "duration_ms": round((time.perf_counter() - start) * 1000, 1),
        }
        if request.url.path.startswith("/api/pdfs/"):
            fields["pdf"] = request.url.path.removeprefix("/api/pdfs/")
        access_log.info("request", extra={"fields": fields})


@app.get("/health")
def health():
    """Health check, used by load balancers to see if the app is alive."""
    return {"status": "ok"}


@app.get("/api/pdfs")
def list_pdfs():
    """List every PDF under S3_PREFIX in the bucket."""
    files = []
    paginator = s3.get_paginator("list_objects_v2")
    for page in paginator.paginate(Bucket=S3_BUCKET, Prefix=S3_PREFIX):
        for obj in page.get("Contents", []):
            key = obj["Key"]
            if key.lower().endswith(".pdf"):
                files.append(
                    {
                        "name": key[len(S3_PREFIX) :],
                        "size_bytes": obj["Size"],
                        "last_modified": obj["LastModified"].isoformat(),
                    }
                )
    files.sort(key=lambda f: f["name"])
    return {"count": len(files), "files": files}


@app.get("/api/pdfs/{filename}")
def get_pdf(filename: str, download: bool = False):
    """Redirect to a short-lived presigned S3 URL for one PDF."""
    if "/" in filename or "\\" in filename or not filename.lower().endswith(".pdf"):
        raise HTTPException(status_code=400, detail="Invalid file name")

    key = S3_PREFIX + filename
    try:
        s3.head_object(Bucket=S3_BUCKET, Key=key)
    except ClientError as err:
        if err.response["Error"]["Code"] in ("404", "NoSuchKey"):
            raise HTTPException(status_code=404, detail="PDF not found") from err
        raise

    disposition = "attachment" if download else "inline"
    url = s3.generate_presigned_url(
        "get_object",
        Params={
            "Bucket": S3_BUCKET,
            "Key": key,
            "ResponseContentType": "application/pdf",
            "ResponseContentDisposition": f'{disposition}; filename="{filename}"',
        },
        ExpiresIn=URL_EXPIRY_SECONDS,
    )
    return RedirectResponse(url, status_code=307)
