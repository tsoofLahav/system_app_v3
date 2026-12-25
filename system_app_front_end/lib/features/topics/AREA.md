# Topics (Flutter)

Owns the topic screen, topic creation, appearance, topic types, and template editing. Each topic persists through typed models and services in [data](data/).

![Topics in Flutter](architecture.svg)

- Shells open desktop or phone topic views. The sidebar and Preferences open topic and type controls.
- The topic views compose the existing document editor and shared layout. Home visits, archiving, and tag widgets retain their existing entry points while their consumers link to the relocated topic models.
- AppState continues to coordinate session and navigation state. The catalog API and save barriers are unchanged.

Run `flutter test test/files/topic_types_test.dart test/files/launch_snapshot_store_test.dart` from the frontend project.

TopicService archives a topic through POST /topics/:id/archive.



TopicPicker provides the same name search, emoji and label rows across task placement, moving files, AI scopes, automations and information windows. Only window linking keeps the picker open for multiple selections before Save.

Shared TopicPicker excludes Home. TopicTray overlays the desktop canvas or phone pager and chooses windows, bring or arrange.

TopicView previews draft file order through TopicPresentationController. Desktop panes and the current phone page expose document bounds for tray drops. The phone pager stays at the drop position.

## Home work tray

Home accepts a temporary editable tray from sidebar items. Its clock reflects open task sections. Other topics keep linked windows. Render TopicTray above the header, including above PhoneTopBar in the phone shell.

## System guide

The optional purpose field is separate from execution settings. Share its revision with System Guide. Update only when edited and send the observed purpose_revision.
