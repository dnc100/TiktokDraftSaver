# TikTok Draft Saver

`~/Applications/TikTok Draft Saver.app` attempts to save drafts in the order
shown on TikTok's drafts list. It opens each draft's timeline, reads the
displayed duration, opens its full-screen player at 00:00, records the window
and system audio, and exports a cropped 9:16 MP4 to a new run folder under
`~/Movies/TikTok Drafts/`. It does not post or delete drafts.

1. Leave TikTok on the drafts list, at the top, in iPhone Mirroring.
2. Open the saver and grant Accessibility and Screen & System Audio Recording
   permissions if prompted. Quit and reopen the saver after granting screen
   recording permission.
3. Click **Save drafts**, then leave the mouse, keyboard, and mirroring window
   alone. The app stops if it loses focus, the window moves, or it cannot
   verify a screen, duration, thumbnail, or scroll.
4. Check the app's status and review the saved videos, including their audio.

The navigation is based on the observed English-language TikTok layout and
mirroring-window proportions. It assumes the editor has Share immediately
above Trim; editors without Share are not supported and may open a different
control. It stops if the timeline cannot be read after the click.
Similar thumbnails, missing audio tracks,
changed controls, hidden list headers, or ambiguous scrolling can cause a
safety stop. After scrolling hides the count, the saver checks the remaining
draft-list controls and thumbnail position; it cannot recheck the count until
it becomes visible again. Scrolling and the complete workflow have not yet been verified
end-to-end with the current saver: a separate probe has moved the list with
the same scroll event. The saver verifies the previous thumbnail after each
scroll and stops if it cannot identify the next row. A stopped recording may
remain as a hidden MP4 in the run folder for recovery. Each run uses a new
folder; there is no automatic resume.

The timeline displays whole seconds, so the exported clip may include a short
extra margin. Player controls, including the red arrow, can appear in the
video. The system-audio recording may include other Mac audio; the microphone
is not recorded.

The saver requires macOS 15 or later and `/opt/homebrew/bin/ffmpeg`. To build
it, run `sh build-saver.sh`; the script refuses to overwrite an existing app.

## Draft Clicker experiment

This is a one-click experiment, not a draft saver. It sends a mouse click to
the first thumbnail position observed on the TikTok drafts list. It does not
inspect the screen, record video, or verify that the draft opened.

1. Open iPhone Mirroring and leave TikTok on its drafts list.
2. Open `~/Applications/DraftClicker.app` and click **Click first draft**.
3. If prompted, allow Draft Clicker under macOS Accessibility settings. Return
   to the app and click the button again; macOS may require an app restart.
4. Leave the phone window and input alone during the two-second countdown.
   Check whether the first draft opens.

The click uses the window position and size, but assumes the drafts list has
the same layout as the observed screen. Do not use the button on another page.

To build the app, run `sh build.sh` from this folder. The script refuses to
overwrite an existing app at the destination.

## Recording test

`~/Applications/Draft Saver Recording Test.app` records the iPhone Mirroring
window and system audio for eight seconds into `~/Movies/DraftSaver Tests/`.
It does not navigate TikTok or detect loops. Play a draft with audible sound,
start the test, and listen to the saved video to confirm that its audio works.
The test may also capture other system audio; it does not capture the microphone.

The test requires macOS 15 or later and Screen & System Audio Recording
permission. If permission is newly granted, quit and reopen the test app. To
build it, run `sh build-recorder-test.sh`; the script refuses to overwrite an
existing app at the destination.

## Navigation test

`~/Applications/Draft Saver Navigation Test.app` is a separate, one-draft
test. Starting on the drafts list, it opens the first draft, reads its timeline
duration, returns to the editor, and opens the full-screen preview. It stops
there; it does not record, save, post, or process the remaining drafts.

It requires Accessibility and Screen & System Audio Recording permissions.
Leave the mirroring window stationary and do not interact during the test.
If it cannot identify an expected screen or the duration, it stops rather than
trying another click. To build it, run `sh build-navigation-test.sh`.
