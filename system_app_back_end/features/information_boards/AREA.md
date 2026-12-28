# Information boards · Flask

![Board architecture](architecture.svg)

Apply migrations 032 and 033 before deploying Flask and MCP. A board owns ordered windows. Each references one InformationPiece, optionally shared with a document embed. Archiving removes only the affected membership. Scoped writes require every existing and requested link to be in scope. Removal checks references before deleting the owned information in the same transaction.

GET/POST /information-boards and /information-boards/:id/windows manage collections. PATCH/DELETE use /information-boards/:id or /information-windows/:id. PUT /order on each collection requires a complete permutation. GET /topics/:id/information-windows returns the linked windows. Edits and removal use base_revision. Explicit HTTP deletion also requires confirmed and the board window_count when applicable.

The shared tool catalog calls the same service. Preview writes roll back in a savepoint. Reviews persist the command plus before and proposed data in information_board_reviews. GET /information-board-reviews lists outstanding proposals. POST /information-board-reviews/:id accepts or rejects after revalidation. Agent and MCP deletions always require review. Scoped automations only operate on windows linked to allowed topics.

Run `python -m pytest tests/production_agent/test_boards.py` with MCP dependencies installed.

Window writes accept ordered, distinct topic_ids. Omission preserves links, [] clears them. The first ID supplies color and remains available as topic_id for compatibility. A topic filter matches any membership in information_window_topics.

Window link validation excludes the workspace Home topic for both single and multiple links, through HTTP, agent and MCP.

[link_embed](service.py) locks the workspace and checks the live file and topic. New windows inherit the source file’s topic through replace_links, except for Home, system and template topics. Repeated requests preserve user edits to the links. Removing either reference preserves the other. See test_boards.py.

The agent and MCP call link_information_object_to_board(board_id, object_id) through [tools.py](tools.py). Review acceptance rechecks the source file, topic, information revision and target board before calling link_embed. Topic-restricted automations cannot create shared links.
