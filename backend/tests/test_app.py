import shutil
from pathlib import Path

import pytest
from fastapi.testclient import TestClient
from pydantic import ValidationError

from backend import app as service

ASSET_ID = "a" * 32


def test_validation_and_unicode_srt():
    with pytest.raises(ValidationError):
        service.Clip(asset_id="../secret", start=0, end=1)
    with pytest.raises(ValidationError):
        service.Clip(asset_id=ASSET_ID, start=2, end=1)
    with pytest.raises(ValidationError):
        service.Timeline(clips=[{"asset_id": ASSET_ID, "start": 0, "end": 2}], ratio="bad")
    caption = service.Caption(start=1.25, end=4, text="Kem cho! नमस्ते ગુજરાતી")
    assert "00:00:01,250 --> 00:00:04,000" in service.srt([caption])
    assert caption.text in service.srt([caption])


def test_health_auth_and_missing_keys(monkeypatch):
    monkeypatch.setenv("CUTLINE_API_TOKEN", "demo-token")
    monkeypatch.delenv("OPENAI_API_KEY", raising=False)
    monkeypatch.delenv("GEMINI_API_KEY", raising=False)
    client = TestClient(service.app)
    assert client.get("/health").status_code == 200
    assert client.post("/generate", json={"kind": "image", "prompt": "lake"}).status_code == 401
    headers = {"Authorization": "Bearer demo-token"}
    for kind in ["image", "video"]:
        assert client.post("/generate", json={"kind": kind, "prompt": "lake"}, headers=headers).status_code == 503
    assert client.get("/assets/not-an-asset/frame", headers=headers).status_code == 404


@pytest.mark.skipif(not (shutil.which("ffmpeg") and shutil.which("ffprobe")), reason="FFmpeg/FFprobe unavailable")
def test_import_render_caption_export(tmp_path, monkeypatch):
    monkeypatch.setattr(service, "ROOT", tmp_path / "data")
    monkeypatch.delenv("CUTLINE_API_TOKEN", raising=False)
    client = TestClient(service.app)
    sample = Path(__file__).resolve().parents[2] / "assets" / "sample.jpg"
    response = client.post("/assets", content=sample.read_bytes(), headers={"X-Filename": "sample.jpg"})
    assert response.status_code == 200, response.text
    asset = response.json()
    assert client.get(f"/assets/{asset['id']}/frame").status_code == 200
    response = client.post("/render", json={
        "clips": [{"asset_id":asset["id"],"start":0,"end":1}, {"asset_id":asset["id"],"start":1,"end":2}],
        "captions":[{"start":0,"end":1,"text":"Hello Cutline"}], "style":"studio","ratio":"16:9"
    })
    assert response.status_code == 200, response.text
    download = client.get(f"/renders/{response.json()['id']}")
    assert download.status_code == 200 and download.content[4:8] == b"ftyp"
