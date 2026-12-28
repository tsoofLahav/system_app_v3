"""Delete embedded items and reconcile their document pointers."""

from features.documents.services.document_marker_text import embed_ids_in_text
from features.documents.services.document_v3 import remove_object_embeds
from infrastructure.persistence.models import EntityTag, File, InformationPiece, InformationWindow, Link, ObjectEmbed, db
from .object_graph import delete_links_for_object


def delete_object_embed_cascade(embed: ObjectEmbed, *, remove_from_document: bool) -> None:
    file = db.session.get(File, embed.file_id)
    if file and remove_from_document:
        file.document_json = remove_object_embeds(file.document_json or "", embed.id)
        from features.documents.services.file_ops import bump_content_revision

        bump_content_revision(file)

    delete_links_for_object(embed.id, embed.type)
    EntityTag.query.filter_by(
        entity_type="object", entity_id=embed.id
    ).delete(synchronize_session=False)

    if embed.type == "task_list" and embed.task_list_id:
        from areas.objects.services.delete_cascade import delete_task_list_cascade

        delete_task_list_cascade(embed.task_list_id)
    elif embed.type == "info" and embed.information_id:
        info = db.session.get(InformationPiece, embed.information_id)
        if info and not InformationWindow.query.filter_by(information_id=info.id).first():
            # Legacy rows that still key by information_id.
            Link.query.filter_by(
                source_type="info", source_id=info.id
            ).delete(synchronize_session=False)
            db.session.delete(info)

    db.session.delete(embed)


def purge_unreferenced_embeds_for_file(file: File) -> list[int]:
    """Delete object rows for this file whose pointers are gone from the body.

    Super Editor can drop an embed node and PATCH ``document_json`` without
    calling ``DELETE /objects/:id``. The objects map would keep showing orphans
    unless we cascade-delete them here.
    """
    live_ids = embed_ids_in_text(file.document_json or "")
    embeds = ObjectEmbed.query.filter_by(file_id=file.id).all()
    removed: list[int] = []
    for embed in embeds:
        if embed.id in live_ids:
            continue
        delete_object_embed_cascade(embed, remove_from_document=False)
        removed.append(embed.id)
    return removed
