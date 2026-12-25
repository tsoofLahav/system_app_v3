"""Area packages — each area owns its routes, services, and AREA.md contract.

Blueprint imports live inside `register_blueprints` so that importing a single
leaf module (e.g. a service) does not pull in every route in every area.
"""


def register_blueprints(app):
    from features.information_boards.routes import board_bp
    app.register_blueprint(board_bp)
    from features.system_guide.routes import guide_bp
    app.register_blueprint(guide_bp)
    from features.automations.input.routes import automation_input_bp
    from features.automations.routes.automations import automations_bp
    from infrastructure.notifications.push_devices import push_devices_bp
    from features.documents.routes.file_versions import file_versions_bp
    from features.documents.routes.files import files_bp
    from features.catalog.topic_type_routes import topic_types_bp
    from features.catalog.topics_routes import topics_bp
    from features.embedded_items.information_routes import information_bp
    from features.embedded_items.routes import objects_bp
    from features.tasks.routes.task_lists import task_lists_bp
    from features.tasks.routes.tasks import tasks_bp
    from features.tasks.routes.views import views_bp
    from features.ai_actions.routes.agent import agent_bp
    from features.ai_actions.routes.ai_actions import ai_actions_bp
    from application.bootstrap_routes import bootstrap_bp
    from features.catalog.tags_routes import tags_bp
    from infrastructure.media.upload import upload_bp
    from application.workspace_routes import workspaces_bp

    app.register_blueprint(bootstrap_bp)
    app.register_blueprint(workspaces_bp)
    app.register_blueprint(topics_bp)
    app.register_blueprint(topic_types_bp)
    app.register_blueprint(files_bp)
    app.register_blueprint(file_versions_bp)
    app.register_blueprint(objects_bp)
    app.register_blueprint(tasks_bp)
    app.register_blueprint(task_lists_bp)
    app.register_blueprint(information_bp)
    app.register_blueprint(views_bp)
    app.register_blueprint(agent_bp)
    app.register_blueprint(ai_actions_bp)
    app.register_blueprint(automations_bp)
    app.register_blueprint(automation_input_bp)
    app.register_blueprint(push_devices_bp)
    app.register_blueprint(tags_bp)
    app.register_blueprint(upload_bp)
