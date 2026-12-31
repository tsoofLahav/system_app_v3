from datetime import datetime
from unittest.mock import patch
from tests.automations.test_review_lifecycle import database
from infrastructure.persistence.models import db, Topic, File, TopicType
from features.automations.services.actions.files import archive_files, fill_file, bring_file, files_in_scope
from features.automations.services.run_automation import run_steps
from features.automations.services.scope import resolve_scope


def setup_topics():
    db.session.add(Topic(id=2, workspace_id=1, name='Second', topic_type_id=1))
    db.session.add(Topic(id=3, workspace_id=1, name='Template', is_template=True, topic_type_id=1))
    db.session.add(Topic(id=4, workspace_id=1, name='Missing', topic_type_id=1))
    db.session.add(TopicType(id=1, workspace_id=1, name='Process', template_topic_id=3))
    db.session.get(Topic,1).topic_type_id = 1
    db.session.get(File,10).name = 'Journal'
    replacement = db.session.get(File,20)
    replacement.topic_id = 2
    replacement.name = 'Journal'
    replacement.meta = {}  # Replacement has no inherited slot metadata.
    db.session.add(File(id=40, topic_id=3, name='Journal', meta={'template_slot':'old-slot'}))
    db.session.flush()
    return {'workspace_id':1, 'topic_ids':[1,2,4]}


def test_archive_matches_independently_and_reports_missing(database):
    scope = setup_topics()
    result = archive_files(workspace_id=1, resolved_scope=scope, params={'file_name':'Journal'}, now=datetime.utcnow())
    assert result['file_ids'] == [10,20]
    assert result['missing_topics'][0]['topic_id'] == 4
    assert db.session.get(File,40).archived_at is None
    assert db.session.get(File,101).archived_at is None


def test_legacy_slot_resolves_name_and_replacement_without_slot(database):
    scope = setup_topics()
    with patch('features.documents.services.file_snapshot.apply_snippet_to_file') as apply:
        result = fill_file(workspace_id=1, resolved_scope=scope,
                           params={'template_slot':'old-slot', 'document_json':'note'}, now=datetime.utcnow())
    assert [call.args[0].id for call in apply.call_args_list] == [10,20]
    assert result['missing_topics'][0]['topic'] == 'Missing'


def test_saved_name_survives_template_replacement(database):
    scope = setup_topics()
    db.session.get(File,40).meta = {}
    result = archive_files(workspace_id=1, resolved_scope=scope, params={'file_name':'Journal'}, now=datetime.utcnow())
    assert result['file_ids'] == [10,20]


def test_bring_matches_each_topic(database):
    scope = setup_topics()
    with patch('features.home_workspace.home_visits.add_home_visit', return_value=True) as add:
        result = bring_file(workspace_id=1, resolved_scope=scope, params={'file_name':'Journal'}, now=datetime.utcnow())
    assert result['file_ids'] == [10,20]
    assert add.call_count == 2


def test_empty_type_never_expands_to_workspace(database):
    setup_topics()
    db.session.add(TopicType(id=2, workspace_id=1, name='Empty'))
    db.session.add(Topic(id=5, workspace_id=1, name='Only template', is_template=True, topic_type_id=2))
    resolved = resolve_scope({'kind':'topic_type','topic_type_id':2}, workspace_id=1)
    assert resolved['topic_ids'] == []
    assert files_in_scope(resolved) == []
    with patch('features.automations.services.run_automation.ACTIONS', {'archive_files': lambda **kw: (_ for _ in ()).throw(AssertionError('must not run'))}):
        result = run_steps(workspace_id=1, scope={'kind':'topic_type','topic_type_id':2}, steps=[{'kind':'archive_files'}])
    assert result['steps'] == []
    assert db.session.get(File,10).archived_at is None


def test_projection_flush_failure_can_still_finalize_run(database):
    from features.automations.services.run_automation import execute_run, new_run
    from infrastructure.persistence.models import Automation, Workspace

    automation = db.session.get(Automation, 1)
    automation.scope = {"kind": "topic", "topic_id": 1}
    automation.steps = [{"kind": "bring_file", "file_id": 10}]
    run = new_run(automation, "manual", status="running")

    def fail_projection(workspace, file):
        workspace.home_visit_file_ids = [file.id]
        db.session.add(Workspace(id=2, name=None))

    with patch("features.home_workspace.home_visits.add_home_visit", side_effect=fail_projection) as add:
        execute_run(automation, run)
    add.assert_called_once()
    db.session.commit()
    assert run.status == "failed"
    assert "NOT NULL" in run.error
    assert db.session.get(Workspace, 1).home_visit_file_ids == []


def test_near_and_duplicate_names_are_skipped_even_with_matching_slot(database):
    scope = setup_topics()
    db.session.get(File, 20).name = 'Daily Journal'
    db.session.get(File, 20).meta = {'template_slot': 'old-slot'}
    db.session.add(File(id=41, topic_id=1, name='Journal'))
    result = archive_files(workspace_id=1, resolved_scope=scope,
                           params={'file_name': 'Journal'}, now=datetime.utcnow())
    assert result['file_ids'] == []
    assert {m['topic_id']: m['reason'] for m in result['missing_topics']} == {
        1: 'ambiguous', 2: 'missing', 4: 'missing',
    }
    assert all(db.session.get(File, i).archived_at is None for i in (10, 20, 41))


def test_template_creation_by_name_and_legacy_reference(database):
    from features.automations.services.actions.files import create_file
    from features.automations.services.steps import validate_steps

    scope = setup_topics()
    step = {'kind': 'create_file', 'template_name': 'Journal'}
    assert validate_steps([step]) == [step]
    for params in (step, {'template_slot': 'old-slot'}):
        result = create_file(workspace_id=1, resolved_scope=scope, params=params, now=datetime.utcnow())
        created, = result['file_ids']
        file = db.session.get(File, created)
        assert file.name == 'Journal' and file.topic_id == 4
        file.archived_at = datetime.utcnow()
        db.session.flush()
    db.session.add(File(id=99, topic_id=3, name='Journal'))
    assert not create_file(workspace_id=1, resolved_scope=scope, params=step,
                           now=datetime.utcnow())['file_ids']
