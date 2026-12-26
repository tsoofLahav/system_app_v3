"""Receive an existing image. No generation or arbitrary URL imports."""

import base64
from io import BytesIO
from urllib.parse import urlsplit
from uuid import uuid4

import httpx
from PIL import Image

from infrastructure.persistence.models import AgentImage

MAX_BYTES = 8 * 1024 * 1024
FORMATS = {"PNG": "png", "JPEG": "jpg", "WEBP": "webp", "GIF": "gif"}


def _download(ref):
    if not isinstance(ref, dict) or not ref.get("file_id"):
        raise ValueError("Expected a ChatGPT file")
    url = ref.get("download_url")
    if not isinstance(url, str):
        raise ValueError("Missing file download URL")
    parsed = urlsplit(url)
    if (parsed.scheme != "https" or parsed.username is not None or parsed.port not in (None, 443)
            or not (parsed.hostname or "").endswith((".oaiusercontent.com", ".openai.com", ".chatgpt.com"))
            or "\\" in url):
        raise ValueError("Use a ChatGPT file or image_base64")
    data = bytearray()
    with httpx.stream("GET", url, timeout=15, follow_redirects=False,
                      headers={"Accept-Encoding": "identity"}) as response:
        response.raise_for_status()
        for chunk in response.iter_raw():
            if len(data) + len(chunk) > MAX_BYTES:
                raise ValueError("Image exceeds 8 MiB")
            data.extend(chunk)
    return bytes(data)


def prepare_image(workspace_id, args):
    encoded, ref = args.get("image_base64"), args.get("image")
    if bool(encoded) == bool(ref):
        raise ValueError("Supply one image file or image_base64")
    if encoded:
        if not isinstance(encoded, str) or len(encoded) > 4 * ((MAX_BYTES + 2) // 3):
            raise ValueError("Expected base64 of at most 8 MiB")
        data = base64.b64decode(encoded, validate=True)
    else:
        try:
            data = _download(ref)
        except (httpx.HTTPError, httpx.InvalidURL):
            raise ValueError("File unavailable. Refresh the file attachment.") from None
    if not data or len(data) > MAX_BYTES:
        raise ValueError("Expected an image of at most 8 MiB")
    try:
        with Image.open(BytesIO(data), formats=list(FORMATS)) as image:
            fmt = image.format
            if image.width * image.height > 20_000_000:
                raise ValueError()
            image.verify()
        with Image.open(BytesIO(data), formats=[fmt]) as image:
            image.load()
    except (OSError, ValueError, SyntaxError, Image.DecompressionBombError):
        raise ValueError("Invalid PNG, JPEG, WebP or GIF, or over 20 MP") from None
    filename = f"agent-{uuid4().hex}.{FORMATS[fmt]}"
    return AgentImage(filename=filename, workspace_id=workspace_id, data=data, mime_type=Image.MIME[fmt])
