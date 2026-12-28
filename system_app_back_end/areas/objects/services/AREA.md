# Deletion services · Flask

[Parent guide](../AREA.md)

![Scoped parent ID → Cascade functions → Dependent ORM rows](architecture.svg)

Workspace deletion delegates to topic, view and automation cleanup. File deletion delegates embedded content to Embedded Items. The caller controls the transaction.

Start with [delete_cascade.py](delete_cascade.py).

## Verification

Delete a fixture topic and verify unrelated files survive rollback and commit.
