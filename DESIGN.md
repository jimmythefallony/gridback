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
