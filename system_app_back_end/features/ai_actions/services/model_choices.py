"""Only offer general tool-using models, excluding snapshots and special endpoints."""

import re
from time import monotonic

from config import OPENAI_MODEL
from infrastructure.ai_provider.openai_service import available_model_ids

_cached: tuple[float, tuple[str, ...]] = (0, ())


def agent_models() -> tuple[str, ...]:
    global _cached
    expires, models = _cached
    if monotonic() < expires:
        return models
    ids = available_model_ids()
    choices = sorted({
        name for name in ids
        if name == OPENAI_MODEL or re.fullmatch(
            r"gpt-5(?:[.]\d+)?(?:-mini|-nano|-luna|-terra)?", name
        )
    }, reverse=True)
    models = tuple(choices)
    _cached = (monotonic() + 600, models)
    return models


def valid_model(value) -> bool:
    return value == "" or (isinstance(value, str) and value in agent_models())
