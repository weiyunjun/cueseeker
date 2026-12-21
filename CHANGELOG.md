# Changelog

## 0.1.3

- Added an “Add Cues” option in excerpt lists to batch-add cues in order by pasting links, text, or tables containing cue deep links.
- Added a “Quick Save to Excerpt List” shortcut (unassigned by default) to save the current cue directly to the first excerpt list during cue queue playback.
- Fixed an issue where playback paused at the end of a video instead of advancing to the next video when “Auto Play Next Video” was enabled.
- Fixed an issue with HEVC videos where seeking within a video or resuming after cue auto-pause could cause video frames to rewind, briefly flash old frames, or go out of sync with audio.
- Fixed an issue on the empty Files page where the indexing status indicator overlapped with the “Add Folder” button when adding the first folder.
- Fixed an issue where deleting the last excerpt list after removing the last folder failed to immediately show the no-folder prompt in Excerpts and Recent Excerpt Lists (or briefly showed a blank state or deleted card).

## 0.1.2

- Fixed an issue where videos without watch history could not have their watch status changed to Finished.

## 0.1.1

- Fixed an issue where copied tables pasted into Markdown note apps had an extra blank header row.
- Added onboarding instructions on the Files page explaining video and subtitle pairing rules when no folders have been added yet.

## 0.1.0

CueSeeker is a fully offline productivity tool centered around subtitle search and queue playback. Deeply optimized for complex subtitle formats (ASS/SSA), it offers streamlined interactive workflows and deep links, making it well-suited for language learning, knowledge management, and similar workflows.
