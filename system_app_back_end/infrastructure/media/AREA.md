# Media storage (Flask)

Owns upload and filename handling. Embedded item services own how a stored media reference is attached to a document.

![Media storage (Flask) architecture](architecture.svg)

Agent images are validated and stored as bytes in agent_images. GET /images/ serves the workspace asset or the original file store for manual uploads.
