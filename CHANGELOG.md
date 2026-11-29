# Changelog

## Unreleased

## v0.4.0 (2026-11-29)

- Closing the grid plays the opening animation in reverse. Launching an app still closes quickly.
- Pressing Escape while dragging an icon slides it back to where it was.
- Icons no longer highlight when the pointer rests on them, matching Launchpad. A press still highlights until you let go or start a drag.
- You can rearrange apps inside an open folder.
- The grid fades and zooms gently when it opens and closes, like Launchpad.
- Swiping between pages responds to quick flicks and settles more smoothly.
- GridBack asks once, in a small window, before it opens a wallpaper in Desktop, Documents, Downloads, or on a removable disk. The window is visible on every Space. If macOS has already refused that folder, the plain fallback stays. An iCloud Drive image is opened only when it is already on this Mac. A shortcut pressed while the system folder prompt is open is ignored.
- After that folder is allowed, opening the grid shows the blurred wallpaper even when GridBack Settings is closed. Settings shows whether GridBack can read the folder, and what to do next.
- A colour you pick yourself in Wallpaper settings is matched, with dark or light text so it stays readable.
- An Aerial desktop shows a blurred frame of that scene. A Shuffle or time-of-day Aerial updates the next time the grid opens.
- The open summary treats a gap of a minute or longer as idle. Each open still records how long the grid stayed closed, and the average over every gap is still shown.
- GridBack writes how fast the grid opened, and the CPU and memory around that open, to this Mac's log.
- Behind the scenes: checks run on every pull request, including the folder-access tests, and the GitHub check tools stay up to date.

## v0.3.7 (2026-11-18)

- The plain fallback background follows Light and Dark: pale grey with dark text in Light, charcoal in Dark, and it fades across when you switch.
- Command-A, C, V, X, Z, Undo and Redo work in search.
- Search holds up to 100 characters, and pasted text is tidied onto one line.
- Press Command-Q twice to quit. A short note appears on the first press.
- Pressing Command-Q twice matches the Q you type, so it works on a French keyboard and other layouts.
- Labels, page dots and search text are now readable on light and mid-tone solid-colour wallpapers.
