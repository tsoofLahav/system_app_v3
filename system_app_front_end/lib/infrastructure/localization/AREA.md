# Localization (Flutter)

Owns application language and translated strings. Document and embedded editors own their caret behavior and field-specific direction rules.

![Localization (Flutter) architecture](architecture.svg)

Document lifecycle review labels are available in English and Hebrew.

Agent model selection, default and retry labels are bilingual. Provider IDs stay unchanged.

The sidebar calls task views Tasks and information boards Views. Keep both sets of Hebrew labels distinct.

## Agent chat

Keep chat hints, execution choices and empty saved-action instructions aligned in Hebrew and English.

Use localized discussion, execution, review and settings labels. No fallback execution request is generated.
