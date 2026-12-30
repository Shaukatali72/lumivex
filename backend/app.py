"""Cutline rendering service. Intended for trusted, single-user local deployment."""
from __future__ import annotations

import base64
import hmac
import json
import math
import os
import re
import shutil
import subprocess
import tempfile
from pathlib import Path
from urllib.parse import unquote
from uuid import uuid4

import httpx
from fastapi import FastAPI, HTTPException, Request
from fastapi.responses import FileResponse, Response
from pydantic import BaseModel, Field, model_validator

ROOT = Path(os.getenv("CUTLINE_DATA", "./data")).resolve()
MAX_BYTES = 100 * 1024 * 1024
MAX_DURATION = 180
ID = re.compile(r"^[a-f0-9]{32}$")
IMAGE_EXTENSIONS = {".png", ".jpg", ".jpeg"}
EXTENSIONS = IMAGE_EXTENSIONS | {".mp4", ".mov", ".mkv", ".webm"}
RATIOS = {"16:9": (1280, 720), "9:16": (720, 1280), "1:1": (720, 720)}
STYLES = {
    "studio": "Fontname=Noto Sans,FontSize=22,PrimaryColour=&H00FFFFFF,OutlineColour=&H00000000,BorderStyle=3,Outline=2,Shadow=0,Alignment=2,MarginV=22",
    "bold": "Fontname=Noto Sans,FontSize=27,Bold=1,PrimaryColour=&H0000FFFF,OutlineColour=&H00000000,Outline=3,Alignment=2,MarginV=24",
    "minimal": "Fontname=Noto Sans,FontSize=18,PrimaryColour=&H00FFFFFF,OutlineColour=&H00000000,Outline=1,Shadow=1,Alignment=2,MarginV=20",
}
PROMPTS = {
    "Hinglish": "Transcribe the exact Hindi-English code-switched speech in Roman script; retain English words. Do not translate.",
    "Gunglish": "Transcribe the exact Gujarati-English code-switched speech in Roman script; retain English words. Do not translate.",
}
app = FastAPI(title="Cutline Studio", version="0.1.0")


@app.middleware("http")
async def authorize(request: Request, call_next):
    token = os.getenv("CUTLINE_API_TOKEN")
    if token and request.url.path != "/health":
        if not hmac.compare_digest(request.headers.get("authorization", ""), f"Bearer {token}"):
            return Response(status_code=401)
    return await call_next(request)


class Clip(BaseModel):
    asset_id: str = Field(pattern=ID.pattern)
    start: float = Field(ge=0, le=MAX_DURATION, allow_inf_nan=False)
    end: float = Field(gt=0, le=MAX_DURATION, allow_inf_nan=False)
    volume: float = Field(default=1, ge=0, le=2, allow_inf_nan=False)

    @model_validator(mode="after")
    def valid_range(self):
        if self.end - self.start < .099:
            raise ValueError("Clip must be at least 0.1 seconds")
        return self


class Caption(BaseModel):
    start: float = Field(ge=0, le=MAX_DURATION, allow_inf_nan=False)
    end: float = Field(gt=0, le=MAX_DURATION, allow_inf_nan=False)
    text: str = Field(min_length=1, max_length=500)

    @model_validator(mode="after")
    def valid_range(self):
        if self.end <= self.start:
            raise ValueError("Caption end must be after start")
        return self


class Timeline(BaseModel):
    clips: list[Clip] = Field(min_length=1, max_length=30)
    captions: list[Caption] = Field(default_factory=list, max_length=500)
    style: str = "studio"
    ratio: str = "16:9"

    @model_validator(mode="after")
    def validate_timeline(self):
        duration = sum(c.end - c.start for c in self.clips)
        if duration > MAX_DURATION or self.style not in STYLES or self.ratio not in RATIOS:
            raise ValueError("Unsupported timeline duration, caption style or aspect ratio")
        if any(c.end > duration + .05 for c in self.captions):
            raise ValueError("Caption lies outside timeline")
        return self


class Transcription(Timeline):
    language: str = Field(default="Auto detect", max_length=40)


class Generate(BaseModel):
    prompt: str = Field(min_length=1, max_length=1800)
    kind: str = Field(pattern="^(image|video)$")


def run(args: list[str], cwd: Path | None = None, timeout: int = 180) -> bytes:
    try:
        result = subprocess.run(args, cwd=cwd, capture_output=True, check=True, timeout=timeout)
        return result.stdout
    except FileNotFoundError as exc:
        raise HTTPException(503, "FFmpeg and FFprobe must be installed") from exc
    except (subprocess.CalledProcessError, subprocess.TimeoutExpired) as exc:
        raise HTTPException(422, "Media processing failed or timed out") from exc


def ffmpeg(args: list[str], cwd: Path | None = None) -> bytes:
    return run(["ffmpeg", "-nostdin", "-hide_banner", "-loglevel", "error", "-y", *args], cwd)


def probe(path: Path) -> dict:
    return json.loads(run(["ffprobe", "-v", "error", "-show_streams", "-show_format", "-of", "json", str(path)]))


def asset_dir(asset_id: str) -> Path:
    if not ID.fullmatch(asset_id):
        raise HTTPException(404, "Unknown asset")
    path = ROOT / "assets" / asset_id
    if not (path / "meta.json").is_file():
        raise HTTPException(404, "Unknown asset")
    return path


def read_asset(asset_id: str) -> tuple[dict, Path]:
    directory = asset_dir(asset_id)
    meta = json.loads((directory / "meta.json").read_text())
    return meta, directory / meta["file"]


def store_asset(name: str, data: bytes) -> dict:
    suffix = Path(name).suffix.lower()
    if suffix not in EXTENSIONS or not data or len(data) > MAX_BYTES:
        raise HTTPException(422, "Unsupported file or size exceeds 100 MB")
    asset_id = uuid4().hex
    directory = ROOT / "assets" / asset_id
    directory.mkdir(parents=True)
    path = directory / f"source{suffix}"
    try:
        path.write_bytes(data)
        info = probe(path)
        streams = info.get("streams", [])
        if not any(s.get("codec_type") == "video" for s in streams):
            raise HTTPException(422, "No video or image stream")
        image = suffix in IMAGE_EXTENSIONS
        duration = 5.0 if image else float(info.get("format", {}).get("duration", 0))
        if not math.isfinite(duration) or not .1 <= duration <= MAX_DURATION:
            raise HTTPException(422, "Media must be 0.1–180 seconds")
        meta = {"id": asset_id, "name": Path(name).name[:120], "duration": duration,
                "image": image, "audio": any(s.get("codec_type") == "audio" for s in streams),
                "file": path.name}
        (directory / "meta.json").write_text(json.dumps(meta))
        return meta
    except Exception:
        shutil.rmtree(directory, ignore_errors=True)
        raise


@app.get("/health")
def health():
    return {"status": "ok", "renderer": bool(shutil.which("ffmpeg") and shutil.which("ffprobe")),
            "transcription": bool(os.getenv("OPENAI_API_KEY")), "image_generation": bool(os.getenv("OPENAI_API_KEY")),
            "video_generation": bool(os.getenv("GEMINI_API_KEY"))}


@app.post("/assets")
async def upload(request: Request):
    data = bytearray()
    async for chunk in request.stream():
        data.extend(chunk)
        if len(data) > MAX_BYTES:
            raise HTTPException(413, "Maximum file size is 100 MB")
    return store_asset(unquote(request.headers.get("x-filename", "")), bytes(data))


@app.get("/assets/{asset_id}/frame")
def frame(asset_id: str, t: float = 0):
    meta, path = read_asset(asset_id)
    if not math.isfinite(t) or t < 0:
        raise HTTPException(422, "Invalid seek position")
    seek = 0 if meta["image"] else min(t, max(0, meta["duration"] - .1))
    data = ffmpeg(["-ss", str(seek), "-i", str(path), "-frames:v", "1",
                   "-vf", "scale=960:-2", "-f", "image2pipe", "-vcodec", "mjpeg", "-"])
    return Response(data, media_type="image/jpeg")


def srt_time(seconds: float) -> str:
    ms = round(seconds * 1000)
    return f"{ms//3600000:02}:{ms//60000%60:02}:{ms//1000%60:02},{ms%1000:03}"


def srt(captions: list[Caption]) -> str:
    return "\n\n".join(f"{i+1}\n{srt_time(c.start)} --> {srt_time(c.end)}\n{c.text.replace(chr(13), '').replace(chr(0), '').replace('<', '‹').replace('>', '›')}"
                       for i, c in enumerate(sorted(captions, key=lambda c: c.start))) + "\n"


def render_timeline(timeline: Timeline, directory: Path, burn: bool = True) -> Path:
    width, height = RATIOS[timeline.ratio]
    for i, clip in enumerate(timeline.clips):
        meta, path = read_asset(clip.asset_id)
        if clip.end > meta["duration"] + .01:
            raise HTTPException(422, "Clip exceeds source duration")
        length = str(clip.end - clip.start)
        args = ["-loop", "1", "-i", str(path)] if meta["image"] else ["-ss", str(clip.start), "-i", str(path)]
        if not meta["audio"]:
            args += ["-f", "lavfi", "-i", "anullsrc=r=48000:cl=stereo"]
        args += ["-t", length, "-map", "0:v:0", "-map", "0:a:0" if meta["audio"] else "1:a:0",
                 "-vf", f"scale={width}:{height}:force_original_aspect_ratio=decrease,pad={width}:{height}:(ow-iw)/2:(oh-ih)/2,setsar=1,fps=30",
                 "-af", f"volume={clip.volume},apad", "-c:v", "libx264", "-preset", "veryfast",
                 "-pix_fmt", "yuv420p", "-c:a", "aac", "-ar", "48000", "-ac", "2", "-threads", "2",
                 str(directory / f"clip{i}.mp4")]
        ffmpeg(args)
    (directory / "concat.txt").write_text("".join(f"file 'clip{i}.mp4'\n" for i in range(len(timeline.clips))))
    ffmpeg(["-f", "concat", "-safe", "1", "-i", "concat.txt", "-c", "copy", "joined.mp4"], directory)
    result = directory / "joined.mp4"
    if burn and timeline.captions:
        (directory / "captions.srt").write_text(srt(timeline.captions), encoding="utf-8")
        ffmpeg(["-i", "joined.mp4", "-vf", f"subtitles=captions.srt:force_style='{STYLES[timeline.style]}'",
                "-c:v", "libx264", "-preset", "veryfast", "-c:a", "copy", "-movflags", "+faststart", "final.mp4"], directory)
        result = directory / "final.mp4"
    return result


@app.post("/render")
def render(timeline: Timeline):
    ROOT.mkdir(parents=True, exist_ok=True)
    asset_id = uuid4().hex
    destination = ROOT / "renders"
    destination.mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(dir=ROOT) as tmp:
        result = render_timeline(timeline, Path(tmp))
        shutil.copyfile(result, destination / f"{asset_id}.mp4")
    return {"id": asset_id}


@app.get("/renders/{render_id}")
def download(render_id: str):
    path = ROOT / "renders" / f"{render_id}.mp4"
    if not ID.fullmatch(render_id) or not path.is_file():
        raise HTTPException(404, "Unknown render")
    return FileResponse(path, media_type="video/mp4", filename="cutline.mp4")


def provider_key(name: str) -> str:
    if not (key := os.getenv(name)):
        raise HTTPException(503, f"Configure {name} on the backend")
    return key


def provider_json(response: httpx.Response) -> dict:
    if not response.is_success:
        raise HTTPException(502, f"AI provider returned HTTP {response.status_code}")
    try:
        return response.json()
    except ValueError as exc:
        raise HTTPException(502, "Invalid AI provider response") from exc


@app.post("/transcript")
def transcribe(timeline: Transcription):
    key = provider_key("OPENAI_API_KEY")
    ROOT.mkdir(parents=True, exist_ok=True)
    captions = []
    duration = sum(c.end - c.start for c in timeline.clips)
    with tempfile.TemporaryDirectory(dir=ROOT) as tmp, httpx.Client(timeout=120) as client:
        directory = Path(tmp)
        path = render_timeline(timeline, directory, burn=False)
        # Short chunks supply coarse but editable time ranges without depending on legacy timestamp models.
        for start in range(0, math.ceil(duration), 5):
            end = min(duration, start + 5)
            audio = directory / "chunk.wav"
            ffmpeg(["-ss", str(start), "-i", str(path), "-t", str(end-start), "-vn", "-ar", "16000", "-ac", "1", str(audio)])
            body = {"model": os.getenv("CUTLINE_TRANSCRIBE_MODEL", "gpt-transcribe"), "response_format": "json"}
            if timeline.language != "Auto detect":
                body["prompt"] = PROMPTS.get(timeline.language, f"Transcribe in the original spoken language, with {timeline.language} as a language hint; do not translate.")
            with audio.open("rb") as handle:
                result = provider_json(client.post("https://api.openai.com/v1/audio/transcriptions",
                    headers={"Authorization": f"Bearer {key}"}, data=body, files={"file": ("chunk.wav", handle, "audio/wav")}))
            if text := str(result.get("text", "")).strip():
                captions.append({"start": start, "end": end, "text": text[:500]})
    return {"captions": captions, "timing": "5-second chunks; review and adjust boundaries"}


@app.post("/generate")
def generate(request: Generate):
    key = provider_key("OPENAI_API_KEY" if request.kind == "image" else "GEMINI_API_KEY")
    with httpx.Client(timeout=300) as client:
        if request.kind == "image":
            result = provider_json(client.post("https://api.openai.com/v1/images/generations",
                 headers={"Authorization": f"Bearer {key}"},
                 json={"model": os.getenv("CUTLINE_IMAGE_MODEL", "gpt-image-1"), "prompt": request.prompt, "size":"1536x1024"}))
            try:
                data = base64.b64decode(result["data"][0]["b64_json"], validate=True)
            except (KeyError, IndexError, ValueError) as exc:
                raise HTTPException(502, "Image not returned by provider") from exc
            return store_asset("AI image.png", data)
        result = provider_json(client.post("https://generativelanguage.googleapis.com/v1beta/interactions",
            headers={"x-goog-api-key": key}, json={
                "model": os.getenv("CUTLINE_VIDEO_MODEL", "gemini-omni-1.2-flash"),
                "input": [{"type":"text","text":request.prompt + " Create original footage; no soundtrack, music or recognizable copyrighted material."}],
                "response_format":{"type":"video","duration":"6s","resolution":"720p","aspect_ratio":"16:9"},
            }))
        for step in result.get("steps", []):
            for content in step.get("content", []):
                if content.get("type") == "video" and content.get("data"):
                    with tempfile.TemporaryDirectory() as tmp:
                        source = Path(tmp) / "source.mp4"
                        silent = Path(tmp) / "silent.mp4"
                        source.write_bytes(base64.b64decode(content["data"], validate=True))
                        ffmpeg(["-i", str(source), "-an", "-c:v", "copy", str(silent)])
                        return store_asset("AI video.mp4", silent.read_bytes())
        raise HTTPException(502, "Video provider did not return inline video content")
