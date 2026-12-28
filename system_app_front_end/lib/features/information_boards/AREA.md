# Information boards · Flutter

![Board architecture](architecture.svg)

[addInfoToBoard](board_page.dart) flushes the embed before picking or creating a board. AppState and [BoardStore](board_store.dart) exchange acknowledged information revisions without overwriting pending drafts. Verify both directions in shared_info_test.dart.

The sidebar separates task lists (Tasks) from information boards (Views). A board and the linked area in a topic share a BoardStore keyed by window ID. The body and bounded footer scroll independently. Both page kinds use the 260 × 260 WindowFrame with a 12 px gap. Document task embeds keep their natural height.

Editing uses independent title and body span controllers. The store coalesces writes for 450 ms, drains before navigation and AI runs, and preserves rejected drafts in memory until copied or explicitly discarded. An accepted edit updates only the matching window. Board reviews use their own identifiers and the existing adaptive dialog. Pending MCP proposals remain accessible from the Views heading.

Run `flutter test test/features/information_boards` and check both keyboard directions, narrow screens and task dragging across frames.

BoardPage uses the task canvas insets and directional start alignment. BoardBar floats above the desktop controls and joins PhoneBottomBar on mobile. The window ellipsis opens AppContextMenu.

TopicPicker provides the same name search, emoji and label rows across task placement, moving files, AI scopes, automations and information windows. Only window linking keeps the picker open for multiple selections before Save. WindowFrame keeps linked topic names in a bounded footer. Each navigates to the same topic shown in the picker. The first selected topic sets the accent.

Opening the topic tray watches the existing topic endpoint and displays a horizontal row of editable cards. Closing it releases the watch. The fixed footer scrolls horizontally, independently of vertical body scrolling.

TopicWindows is the linked-window content of TopicTray on non-Home topics. Home supports temporary board access and file search.

## Home work tray

Opening a board on Home watches its existing windows path and uses the same cards and writes as BoardPage. No link to Home is created. Only the full page exposes BoardBar and movable windows. The tray keeps editing and close controls.

The sidebar disclosure hides board names by default. Review and error controls remain available while collapsed.

Arrangement mode disables editing. The draggable must hit-test the entire window independently of its ignored editor. Drop onto another window to save the new order.
