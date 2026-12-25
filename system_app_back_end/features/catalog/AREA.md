# Catalog (Flask)

Owns topic organization, topic types, templates, tag routes and archived-document search.

![Catalog in Flask](architecture.svg)

- [Topic routes](topics_routes.py), [type routes](topic_type_routes.py), and [tag routes](tags_routes.py) retain their registered HTTP contracts.
- [Topic copies](clone_topic_content.py) and [template skeletons](clone_topic_skeleton.py) use document storage and embedded item services. Automations resolve stable template slots through [the slot service](template_slots.py).
- The Files blueprint still serves archive pages and calls [catalog search](archive_files.py). File revision and lifecycle operations remain with the existing file services during this migration.
- The [Home workspace](../home_workspace/AREA.md) supplies Home identity, which topic mutations preserve.

## Topic types

`topics.is_system` (migration [`022_topic_is_system.sql`](../../migrations/022_topic_is_system.sql)) marks the built-in **Reports** topic. It is created on `GET /topics`, never listed as a working topic, and cannot be PATCHed or deleted. Leftover-task reports and closed one-time section archives are standing archived files in that topic.

A type is a row in `topic_types`, not a tag. Each type has an English `name` and a Hebrew `name_he`; the app shows the one that matches the UI language. `topics.topic_type_id` is optional (Home stays untyped). A type points at a hidden `is_template` topic (`template_topic_id`), edited from Preferences — not a working topic. Creating a topic of that type copies the template's **files with content**. Changing a topic's type later does not re-apply the template. **Duplicate** (`clone_from_topic_id`) copies that topic in full: live file bodies, object content (tasks, info, tables/graphs, images), in-topic links, tags, icon, and colour. Archived files, views, and automations are not copied. If a type still points at a live topic, listing types clones it into a new hidden template and leaves the original visible.

`files.meta.template_slot` is a stable key (`doc`, `plan`, …) stamped from the file name when the topic is set as the template, so automations can still find “the doc file” after a rename. Copies inherit the same key. Hebrew or empty names fall back to `file-{id}`.


## Verification

Run `python -m pytest -q tests/files/test_topic_types.py tests/files/test_topic_file_layout.py tests/files/test_system_topics.py tests/automations/test_file_targets.py`.

The [topic operations service](topic_operations.py) supplies workspace-scoped type lookup, protected-topic checks, bilingual type creation, and template-aware topic creation to HTTP and the agent.

POST /topics/:id/archive timestamps an ordinary topic and its live files in one transaction. Home, templates and system topics are protected.

Archiving a topic detaches information windows. Their text and independent colors survive.

## System guide

The optional purpose field is separate from execution settings. Share its revision with System Guide. Update only when edited and send the observed purpose_revision.

## Agent workspace tools

Workspace tools reuse topic mutations and hidden templates. Template edits target stable file IDs and slots for future topics only.
