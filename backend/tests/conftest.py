import importlib
import sys

import boto3
import pytest
from fastapi.testclient import TestClient
from moto import mock_aws

BUCKET = "test-bucket"
REGION = "eu-north-1"


@pytest.fixture
def aws_env(monkeypatch):
    """Fake config + dummy credentials. Real AWS keys are never used in tests."""
    monkeypatch.setenv("AWS_ACCESS_KEY_ID", "testing")
    monkeypatch.setenv("AWS_SECRET_ACCESS_KEY", "testing")
    monkeypatch.setenv("AWS_SESSION_TOKEN", "testing")
    monkeypatch.delenv("AWS_PROFILE", raising=False)
    monkeypatch.setenv("AWS_REGION", REGION)
    monkeypatch.setenv("S3_BUCKET", BUCKET)
    monkeypatch.setenv("S3_PREFIX", "pdfs/")
    monkeypatch.delenv("CORS_ORIGINS", raising=False)


@pytest.fixture
def s3(aws_env):
    """Start moto's fake AWS and create an empty bucket in it."""
    with mock_aws():
        client = boto3.client("s3", region_name=REGION)
        client.create_bucket(
            Bucket=BUCKET,
            CreateBucketConfiguration={"LocationConstraint": REGION},
        )
        yield client


@pytest.fixture
def sample_files(s3):
    """Put two PDFs and one non-PDF into the fake bucket."""
    files = {
        "pdfs/beta.pdf": b"%PDF-1.4 beta",
        "pdfs/alpha.pdf": b"%PDF-1.4 alpha, a bit longer",
        "pdfs/notes.txt": b"not a pdf",
    }
    for key, body in files.items():
        s3.put_object(Bucket=BUCKET, Key=key, Body=body)
    return files


@pytest.fixture
def client(s3):
    """Import a fresh copy of main.py inside the mock, and wrap it in a TestClient."""
    sys.modules.pop("main", None)
    main = importlib.import_module("main")
    return TestClient(main.app)
