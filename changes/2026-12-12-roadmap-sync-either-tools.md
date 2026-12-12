- The roadmap page's sync works with whichever artifact tools the session has (ArtifactData with the
  Artifact tool, or the claude-artifacts server's), and says which it needs when it has neither.
  Each space is now a file published beside the page from disk, so a full sync no longer has Claude
  re-type every space's beads; the page reads its old copy until its first sync with the new files.
