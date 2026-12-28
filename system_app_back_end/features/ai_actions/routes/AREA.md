# Agent endpoints · Flask

[Parent guide](../AREA.md)

![Run or action request → Agent blueprints → Runner or saved action](architecture.svg)

Keep model selection and request handling here. Delegate tool execution to the runner and proposal handling to Change Review.

Start with [agent.py](agent.py), [ai_actions.py](ai_actions.py).

## Verification

Submit an invalid model and confirm the runner is skipped.

## Agent chat

Accept only user and assistant text messages. Default chat to consult. Reject invalid modes before running. Keep /agent/run defaults for existing callers.
