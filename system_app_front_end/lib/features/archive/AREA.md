# Archive (Flutter)

Owns archive browsing, search, pagination, read-only previews and the user actions to restore or delete an archived file.

![Archive in Flutter](architecture.svg)

- Desktop and phone shells mount [the archive view](archive_topic_view.dart) after sidebar navigation.
- [ArchiveService](archive_service.dart) loads pages and accepts both the current paginated response and the legacy list. AppState retains session coordination and delegates shared file restoration and deletion to existing file operations.

### Archive

Opening a topic under **Archive** replaces the main pane with [`archive/archive_topic_view.dart`](archive_topic_view.dart) — desktop and phone use the same view. Phone hides the insert bar and uses the bottom bar’s trash for delete-mode. The page title is the topic headline (icon + name, same as the live topic) with `- Archive`. In the sidebar, archive type folders start closed. The built-in **Reports** topic (`is_system`) sits at the top of Archive and is not in the live sidebar; leftover-task reports land there as archived files and cannot be unarchived onto the main page.

| Piece | Does |
|-------|------|
| Search pill | Filters already-loaded cards immediately; after a short pause the server searches names and heading lines |
| Preview | Spotlight of the selected file: the shared read-only file ([`FilePreview`](../../areas/files/editor/file_preview.dart)) from `GET /files/:id/agent-text`. No `SuperDocumentEditor`, no marker text |
| Grid | Pages of 24 cards ([`archive_file_grid.dart`](archive_file_grid.dart)), also topic-tinted; scroll near the bottom loads more |
| File ⋯ / right-click | Unarchive (file returns first in its topic) or delete |
| Bottom-bar trash | Delete mode: multi-select cards, then confirm a real cascade delete |

Archived files are not editable. The live topic canvas is unchanged. Finishing an AI review also places a dated deep-copy of the **previous file** here — that is the Archive the review dialog creates. Tasks that disappear from a list are not archived; they are updated in place or deleted.


Run `flutter test test/archive` from the frontend project.
