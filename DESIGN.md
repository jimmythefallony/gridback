# GridBack design

## Interaction

### Making folders

Drag an app onto another app and rest there. Two things can happen, and they should look different.

**Touching.** The app you are holding is over the other icon, but you have not rested long enough. Letting go only rearranges the grid. A quiet folder shape sits behind that icon: a little larger than the icon, lightly filled, with a thin outline.

**Ready.** You have rested on the icon for half a second. Letting go makes a folder, or adds the app to a folder that is already there. The same folder shape becomes bold: larger, more filled, and a thicker outline. It eases into place, without a bounce, and fades away quickly if you move off. An existing folder uses this same Ready shape. Holding on that folder for about a second still opens it, as before.

The shape is drawn behind the icon and above the wallpaper. It does not cover the name, and it does not change what you can click.

The hold starts when the icon you are dragging sits on the other icon's picture, including a small margin around that picture. Resting on the name does not start the hold, so a folder is not made by accident. Once the hold has started, it stays until you move well clear of the icon. If you slip off and come back at once, the time you already waited still counts.

Moving through the space between icons does not slide the neighbouring icons aside unless you stay in that space for a short moment. That keeps the icon you are aiming at from jumping away, including at the end of a row.

On a photo or a bright wallpaper, a soft dark shadow sits behind the outline so the shape stays visible.

If Reduce Motion is on, the shape does not grow. It fades from the quiet look to the bold look. If Increase Contrast is on, the fill is stronger and the Ready outline is solid and heavier.

A light trackpad tick plays once, at the moment Ready begins. It does not repeat while you keep holding, and it never replaces the shape. Settings has "Trackpad feedback when making folders". It is on until you turn it off.

## Surfaces

Liquid Glass is used on the floating controls only: the search pill, the page-controls capsule, closed folder pods, and the open folder card. App icons, app labels, and the full-screen grid canvas stay ordinary views, so the grid does not become a sheet of glass.

Closed folders and the open card share the same glass. Opening a folder grows that pod into the card over 0.28 seconds, including when a dragged icon rests on a folder and spring-loads it open. Closing plays the same motion in reverse. If Reduce Motion is on, the card stays at its open size and cross-fades in 0.15 seconds.

If Reduce Transparency is on, those surfaces become an opaque plate with a 1 pt border. If Increase Contrast is on, the rim is 2 pt and a focused control draws a crisp ring. Light and Dark follow the grid ink, and labels stay at least 4.5:1 on light, dark, and busy wallpapers.

App icons carry a soft shadow so they sit above the blurred wallpaper. Folder corners stay continuous, and the closed pod uses the same corner as the start of the open morph.
