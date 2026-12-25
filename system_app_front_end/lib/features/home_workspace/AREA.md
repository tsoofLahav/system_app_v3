# Home workspace (Flutter)

Owns the bring-file picker, its catalog and filters, local visit snapshots, merge rules and Home visit API client.

![Home workspace in Flutter](architecture.svg)

- Shell, topic header and keyboard shortcut open [the shared file tray](../../app/arrange/file_tray.dart).
- [The visit layout](home_visit_layout.dart) computes local add, dismiss and reorder changes. [The visit service](home_visit_service.dart) exchanges membership and order with Flask. AppState retains Home session orchestration and the shared file cache during the migration.
- General topic layout, navigation and document rendering remain in their existing modules.

## Visit behavior

Home can **project** one or more files that still belong to other topics. That visit is **the same file**, not a copy: one `files` row, one live record (`AppState.filesById`), opened on Home and on the source topic. ⌘K or the phone Bring control opens a searchable TopTray. Search matches a file name, a topic label, or a topic word followed by a file name. Both device sizes show horizontal previews with source, color and title. Choosing a file does not move it — `topic_id` stays put. Visits join Home’s order (newest first until rearranged). On desktop the layout’s slot count decides what is on screen; on phone every file in that order is in the swipe row. Arrange and cycle-files reorder the mixed list: visiting files keep their source `order_index`; the mixed canvas order is `workspaces.home_canvas_file_ids` on the same `GET`/`PUT /home-visits` payload (`canvas_order`) so phone and computer share it. Membership itself is `workspaces.home_visit_file_ids` so a scheduled **Project to Home** automation lands the file on Home after restart. A successful GET is the base (including `[]`); this-session bring/dismiss ops replay on top. Last-session prefs and the launch snapshot are paint only — they must not PUT themselves back over an empty server. After a GET, persist the merged list locally even when it is empty. An empty server canvas still seeds from this device’s last arrangement so the first PUT after upgrade writes it up. Each visiting pane is editable and wears its source topic’s colour, with the same origin line above the title. The file ⋯ menu has **Dismiss brought file**; that ends that visit only.

## Verification

Run `flutter test test/bring_file` from the frontend project.

## Versioned updates

Home persists a local layout immediately and sends its snapshot through the shared HTTP write queue. Only an acknowledged snapshot clears the local operations it captured. A late response leaves newer edits pending. On a revision conflict, the adapter replays pending visit changes on current server membership and preserves an explicit local reorder where possible.

Arrange includes Home-owned file positions in the versioned canvas request. Pending visit edits carry the reorder until its matching acknowledgment or definitive rejection. Visiting files retain the positions in their source topics.

Dragging a Bring preview onto a file inserts a single visit at the target index in canvas_order. A normal tap still prepends. Swipe up during horizontal Browse or sideways in the hero layout to remove only the visit, preserving its source file.

## Home work tray

Dropping a view opens editable source windows and leaves visits and file order intact. A valid Arrange drop on a file saves the whole draft and closes on success. Dismissing a visit keeps Browse active while files remain.
