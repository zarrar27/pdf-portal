import importlib
import json
import sys
from urllib.parse import parse_qs, urlparse

import pytest

BUCKET = "test-bucket"


def test_health(client):
    response = client.get("/health")

    assert response.status_code == 200
    assert response.json() == {"status": "ok"}


def test_list_returns_only_pdfs_sorted(client, sample_files):
    response = client.get("/api/pdfs")

    assert response.status_code == 200
    data = response.json()
    assert data["count"] == 2
    assert [f["name"] for f in data["files"]] == ["alpha.pdf", "beta.pdf"]
    assert data["files"][0]["size_bytes"] == len(sample_files["pdfs/alpha.pdf"])


def test_list_empty_bucket(client):
    response = client.get("/api/pdfs")

    assert response.status_code == 200
    assert response.json() == {"count": 0, "files": []}


def test_read_redirects_to_presigned_url(client, sample_files):
    response = client.get("/api/pdfs/alpha.pdf", follow_redirects=False)

    assert response.status_code == 307
    url = urlparse(response.headers["location"])
    params = parse_qs(url.query)
    assert url.hostname == f"{BUCKET}.s3.eu-north-1.amazonaws.com"
    assert url.path == "/pdfs/alpha.pdf"
    assert "X-Amz-Signature" in params
    assert params["X-Amz-Expires"] == ["300"]
    assert params["response-content-disposition"] == ['inline; filename="alpha.pdf"']


def test_download_uses_attachment(client, sample_files):
    response = client.get("/api/pdfs/alpha.pdf?download=true", follow_redirects=False)

    assert response.status_code == 307
    params = parse_qs(urlparse(response.headers["location"]).query)
    assert params["response-content-disposition"] == ['attachment; filename="alpha.pdf"']


def test_missing_pdf_returns_404(client, sample_files):
    response = client.get("/api/pdfs/does-not-exist.pdf")

    assert response.status_code == 404
    assert response.json() == {"detail": "PDF not found"}


@pytest.mark.parametrize("bad_name", ["notes.txt", "a%5Cb.pdf"])
def test_invalid_names_return_400(client, sample_files, bad_name):
    response = client.get(f"/api/pdfs/{bad_name}")

    assert response.status_code == 400
    assert response.json() == {"detail": "Invalid file name"}


def test_missing_bucket_env_fails_fast(aws_env, monkeypatch):
    monkeypatch.delenv("S3_BUCKET")
    sys.modules.pop("main", None)

    with pytest.raises(KeyError, match="S3_BUCKET"):
        importlib.import_module("main")


def access_records(caplog):
    return [r for r in caplog.records if r.name == "pdf_portal.access"]


def test_requests_are_logged_with_fields(client, sample_files, caplog):
    caplog.set_level("INFO", logger="pdf_portal.access")

    client.get("/api/pdfs/alpha.pdf", follow_redirects=False)

    records = access_records(caplog)
    assert len(records) == 1
    fields = records[0].fields
    assert fields["method"] == "GET"
    assert fields["path"] == "/api/pdfs/alpha.pdf"
    assert fields["status"] == 307
    assert fields["pdf"] == "alpha.pdf"
    assert fields["duration_ms"] >= 0


def test_health_checks_are_not_logged(client, caplog):
    caplog.set_level("INFO", logger="pdf_portal.access")

    client.get("/health")

    assert access_records(caplog) == []


def test_log_lines_are_valid_json(client, sample_files, caplog):
    caplog.set_level("INFO", logger="pdf_portal.access")
    client.get("/api/pdfs/does-not-exist.pdf")
    main = sys.modules["main"]

    line = main.JsonFormatter().format(access_records(caplog)[0])

    entry = json.loads(line)
    assert entry["status"] == 404
    assert entry["level"] == "INFO"
    assert entry["time"].endswith("+00:00")
