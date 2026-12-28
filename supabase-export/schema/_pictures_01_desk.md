# _pictures_01: every quiz keeps its own picture and beat, and staff choose which picture stands where

1. A quiz may keep an exact picture and beat (`trophy-0k`, `music-0c`), not only a family (`trophy`). Quizzes already there are not touched; a phone that hasn't updated still sends the family.
2. When the picture a maker picked is already on another quiz of theirs, or on any quiz of the last 30 days, the quiz gets the same drawing in the next free colours.
3. `picture_desk_table` holds what staff chose for a place on the website or for a word. A choice is a new row, nothing is changed or deleted. Only administrators read or add (`picture_desk`, `picture_desk_set`); everybody sees the newest choice through `picture_desk_public`.

1. `_pictures_01_desk.precheck.sql`: all true. 2. `_pictures_01_desk.sql`, as one run. 3. Refresh the mirror, then push the website and app: a new website before this is live can't post a quiz.

Back: push the older website, then `_pictures_01_desk.rollback.sql`. Tested on a copy: `node dryrun/run.mjs _pictures_01_desk`.
