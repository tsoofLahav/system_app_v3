# Home workspace (Flutter)

Owns the bring-file picker, its catalog and filters, local visit snapshots, merge rules and Home visit API client.

![Home workspace in Flutter](architecture.svg)

- Shell, topic header and keyboard shortcut open [the picker](bring_file_picker_dialog.dart).
- [The visit layout](home_visit_layout.dart) computes local add, dismiss and reorder changes. [The visit service](home_visit_service.dart) exchanges membership and order with Flask. AppState retains Home session orchestration and the shared file cache during the migration.
- General topic layout, navigation and document rendering remain in their existing modules.

## Visit behavior

Home can **project** one or more files that still belong to other topics. That visit is **the same file**, not a copy: one `files` row, one live record (`AppState.filesById`), opened on Home and on the source topic. ⌘K (or the phone Bring control) opens a searchable overlay: first word matches the topic, the rest the file name. Each card (and each phone row) shows an origin line **above** the file name: `{type} - {topic}{emoji}` when the source topic has a type, otherwise `{topic}{emoji}` (`AppState.broughtFileOriginLabel`). Desktop rolls the matches sideways, each card showing the shared read-only file (not marker text); phone is a **bottom sheet of names** with each row wearing the topic colour ([`bring_file/phone_bring_file_sheet.dart`](phone_bring_file_sheet.dart)). Choosing a file does not move it — `topic_id` stays put. Visits join Home’s order (newest first until rearranged). On desktop the layout’s slot count decides what is on screen; on phone every file in that order is in the swipe row. Arrange and cycle-files reorder the mixed list: visiting files keep their source `order_index`; the mixed canvas order is `workspaces.home_canvas_file_ids` on the same `GET`/`PUT /home-visits` payload (`canvas_order`) so phone and computer share it. Membership itself is `workspaces.home_visit_file_ids` so a scheduled **Project to Home** automation lands the file on Home after restart. A successful GET is the base (including `[]`); this-session bring/dismiss ops replay on top. Last-session prefs and the launch snapshot are paint only — they must not PUT themselves back over an empty server. After a GET, persist the merged list locally even when it is empty. An empty server canvas still seeds from this device’s last arrangement so the first PUT after upgrade writes it up. Each visiting pane is editable and wears its source topic’s colour, with the same origin line above the title. The file ⋯ menu has **Dismiss brought file**; that ends that visit only.

## Verification

Run `flutter test test/bring_file` from the frontend project.

## Versioned updates

Home persists a local layout immediately and sends its snapshot through the shared HTTP write queue. Only an acknowledged snapshot clears the local operations it captured. A late response leaves newer edits pending. On a revision conflict, the adapter replays pending visit changes on current server membership and preserves an explicit local reorder where possible.

Arrange includes Home-owned file positions in the versioned canvas request. Pending visit edits carry the reorder until its matching acknowledgment or definitive rejection. Visiting files retain the positions in their source topics.
