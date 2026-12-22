# Changelog

## Unreleased

- Closed folders now use Liquid Glass, and opening a folder grows that same glass into the open card. A folder that opens while you drag an icon onto it grows the same way. App icons sit a little above the wallpaper. Reduce Motion cross-fades the folder instead.
- The search field, page controls, and open folder now use Liquid Glass. They stay solid and easy to read when Reduce Transparency or Increase Contrast is on.
- You can now open GridBack with a four- or five-finger pinch on the trackpad, and close it with a spread. The pinch stays off until you turn it on in Settings.
- You can now set the shortcut to F4 with no extra keys. Settings explains what to do if F4 opens Spotlight.
- You can now open and close GridBack by moving the pointer into a screen corner you choose in Settings.

## v0.7.0 (2026-12-20)

- You can now export your layout to a file and restore it later. GridBack tells you which apps from the file aren't on this Mac.
- Opening GridBack no longer looks for Apple's older full-screen Launchpad or tries to close it.

## v0.6.0 (2026-12-14)

- New users now see a short tip showing how to open GridBack, and can check or change the shortcut right away.
- Settings now has a short How to use GridBack section, and Settings scrolls when there's a lot to show.
- You can now open the how-to straight from the menu bar menu.
- GridBack now tells you clearly when your shortcut can't be set up, and suggests another one if you use VoiceOver.
- The first-run tip now explains a shortcut that failed, suggests another one when VoiceOver is on, and sits in the centre of the screen when the menu bar icon is hidden.
- The first-run tip now follows you when you switch desktops, and only goes away for good once you close it.
- The menu bar menu now also suggests another shortcut when VoiceOver uses Control-Option.
- Settings now shows which version of GridBack you're running.

## v0.5.0 (2026-12-07)

- On first start, GridBack can bring in your old Launchpad layout, including folders. You can also do it later from Settings.
- Settings now opens in front of other apps.
- Making a folder is easier: icons stop sliding away and a folder shape shows when it's ready to drop.
- After a folder is made, the icon shows once, and clicking outside the folder closes it.
- A folder left with only one app now turns back into a single app, like Launchpad.
- GridBack now runs with Apple's Hardened Runtime, an extra layer of system protection.

## v0.4.0 (2026-11-29)

- Closing the grid plays the opening animation in reverse. Launching an app still closes quickly.
- Pressing Escape while dragging an icon slides it back to where it was.
- Icons no longer highlight when the pointer rests on them, matching Launchpad. A press still highlights until you let go or start a drag.
- You can rearrange apps inside an open folder.
- The grid fades and zooms gently when it opens and closes, like Launchpad.
- Swiping between pages responds to quick flicks and settles more smoothly.
- GridBack asks once before using a wallpaper from a private folder like Downloads.
- After that folder is allowed, opening the grid shows the blurred wallpaper even when GridBack Settings is closed. Settings shows whether GridBack can read the folder, and what to do next.
- A colour you pick yourself in Wallpaper settings is matched, with dark or light text so it stays readable.
- An Aerial desktop shows a blurred frame of that scene. A Shuffle or time-of-day Aerial updates the next time the grid opens.
- GridBack records its speed and memory use on your Mac only, for troubleshooting. Nothing is sent anywhere.
- Behind the scenes: checks run on every pull request, including the folder-access tests, and the GitHub check tools stay up to date.

## v0.3.7 (2026-11-18)

- The plain fallback background follows Light and Dark: pale grey with dark text in Light, charcoal in Dark, and it fades across when you switch.
- Command-A, C, V, X, Z, Undo and Redo work in search.
- Search holds up to 100 characters, and pasted text is tidied onto one line.
- Press Command-Q twice to quit. A short note appears on the first press.
- Pressing Command-Q twice matches the Q you type, so it works on a French keyboard and other layouts.
- Labels, page dots and search text are now readable on light and mid-tone solid-colour wallpapers.
