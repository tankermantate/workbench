# changes

One file per pull request: `changes/<YYYY-MM-DD>-<slug>.md`, holding the bullet(s) saying what
changed for users, in CHANGELOG.md's voice. Never edit CHANGELOG.md in a pull request: parallel
pull requests all writing its top lines conflict. `scripts/release X.Y` folds these files into a
dated section of CHANGELOG.md, newest first, and deletes them; `wb-update` shows the ones a pull
brings before they are released.
