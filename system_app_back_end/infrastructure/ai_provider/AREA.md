# AI provider (Flask)

[OpenAI client helpers](openai_service.py) handle provider connections, Responses API calls, image generation and transport-specific parsing. Model settings stay in the shared deployment configuration. AI actions supply prompts and tools and own business decisions about the results.

![AI provider architecture](architecture.svg)

Run `python -m pytest -q tests/production_agent/test_model_choice.py` from the backend.
