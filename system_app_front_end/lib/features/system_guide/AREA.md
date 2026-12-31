# System guide · Flutter

![Architecture](architecture.svg)

Open through AppState.selectGuide. The guide is independent of the Reports archive, ordinary topics, file commands and pickers. FileLayouts and FileBrowseSurface handle desktop presentation. The circular contents control indexes each type by ID in its own structure document. Untyped topics share a separate page. The seven API keys remain stable. Phone uses a page per document. Generated fields are immutable. Tapping a manual field expands the formatted editor inline with explicit save and cancel. Page-local drafts retain their base revision across refreshes and paging. Purpose fields are plain multiline text. Reload affected form models after edits and review decisions. A revision conflict keeps the draft open. Test with flutter test test/system_guide_test.dart.

## Agent workspace tools

The System review badge includes operation proposals with previous settings, proposed arguments and reason.

ProductionPage and chat settings share AgentPreferencesEditor. GuideStore owns the chat and execution controllers, drafts, saved text and independent base revisions. Compare conflicts per field. Fixed prompts are available read-only on the page.

Structure differences reflect exact unique names. Show template_name for automation creation and label legacy slot references separately.
