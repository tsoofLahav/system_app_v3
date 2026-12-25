# System guide · Flutter

![Architecture](architecture.svg)

Open through AppState.selectGuide. The guide is independent of the Reports archive, ordinary topics, file commands and pickers. FileLayouts and FileBrowseSurface handle desktop presentation. Phone uses a page per document. Generated fields are immutable. Tapping a manual field opens the shared formatted editor with explicit save. Purpose fields are plain multiline text. Reload affected form models after edits and review decisions. A revision conflict keeps the draft open. Test with flutter test test/system_guide_test.dart.
