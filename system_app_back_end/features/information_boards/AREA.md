# Information boards · Flask

![Board architecture](architecture.svg)

Apply migration 032 before deploying Flask and MCP. A board owns ordered windows. Each owns one independent InformationPiece, never a File or ObjectEmbed. The optional topic reference supplies color and a second surface. Archiving the topic detaches it. Removal checks references before deleting the owned information in the same transaction.

GET/POST /information-boards and /information-boards/:id/windows manage collections. PATCH/DELETE use /information-boards/:id or /information-windows/:id. PUT /order on each collection requires a complete permutation. GET /topics/:id/information-windows returns the linked windows. Edits and removal use base_revision. Explicit HTTP deletion also requires confirmed and the board window_count when applicable.

The shared tool catalog calls the same service. Preview writes roll back in a savepoint. Reviews persist the command plus before and proposed data in information_board_reviews. GET /information-board-reviews lists outstanding proposals. POST /information-board-reviews/:id accepts or rejects after revalidation. Agent and MCP deletions always require review. Scoped automations only operate on windows linked to allowed topics.

Run `python -m pytest tests/production_agent/test_boards.py` with MCP dependencies installed.
