"""Exact live document names, scoped by callers to a single topic."""
from collections import Counter


def unique_by_name(files):
    counts = Counter(f.name for f in files)
    return {f.name: f for f in files if (f.name or "").strip() and counts[f.name] == 1}
