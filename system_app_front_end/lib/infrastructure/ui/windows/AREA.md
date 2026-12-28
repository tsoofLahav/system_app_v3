# Window controls · Flutter

[Parent guide](../AREA.md)

![Host content → Window frame and bar → Window actions](architecture.svg)

Provide reusable window chrome. The host supplies content and handles window actions.

Start with [window_frame.dart](window_frame.dart), [window_bar.dart](window_bar.dart).

## Verification

Exercise a bar action and check that it reaches the intended host.

Chat supplies its own bodyScrollController for transcript scrolling. The host owns its controller. Existing windows retain their internal scroll controller.
