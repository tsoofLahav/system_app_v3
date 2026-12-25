# Information boards · Flutter

![Board architecture](architecture.svg)

The sidebar separates task lists (Tasks) from information boards (Views). A board and the linked area in a topic share a BoardStore keyed by window ID. Only the body scrolls. Both page kinds use the 260 × 260 WindowFrame with a 12 px gap. Document task embeds keep their natural height.

Editing uses independent title and body span controllers. The store coalesces writes for 450 ms, drains before navigation and AI runs, and preserves rejected drafts in memory until copied or explicitly discarded. An accepted edit updates only the matching window. Board reviews use their own identifiers and the existing adaptive dialog. Pending MCP proposals remain accessible from the Views heading.

Run `flutter test test/features/information_boards` and check both keyboard directions, narrow screens and task dragging across frames.

BoardPage uses the task canvas insets and directional start alignment. BoardBar floats above the desktop controls and joins PhoneBottomBar on mobile. The window ellipsis opens AppContextMenu.
