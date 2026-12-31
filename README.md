# qmc-tools

Tools for [qmc](https://github.com/qlyco/qmc). In qmc, `pkg list qlycoworks.com/qmc-tools` shows them and `pkg install qlycoworks.com/qmc-tools/paint` gets one.

| Tool | |
|---|---|
| `edit ball.lua` | Text editor. It can also run the program |
| `hex hero.png` | View and edit the bytes of a file |
| `calc` | Calculator |
| `paint town.png 16x24` | Draw pictures and sprite sheets. The size is for the grid, 16x16 without it |
| `imgview hero.png` | Look at an image. The wheel zooms and dragging moves it |
| `meshview ship.obj` | Look at a 3D model. The wheel zooms and dragging turns it |
| `map2d level.qmap town.png 16x16 100x64` | Create a map with 100x64 tiles of 16x16 pixels. `map2d level.qmap` is enough, the rest is also in the menu |
| `map3d house.obj town.png` | Create a 3D model out of tiles from an image. It starts with the palette without one |
| `sampler jump.wav` | Create a sound, or cut an instrument out of one |
| `sndplay jump.wav` | Play a sound |
| `tracker tune.mod` | Create a song. It can use the WAV files in the same folder. A right click on a pattern sets where the song repeats |

`edit`, `paint`, `map2d`, `map3d`, `sampler` and `tracker` open a new file without a name.
In `paint` and `map2d`, the right button erases, the middle button moves the view and the wheel zooms.
In `map3d`, the middle button turns the view, with Shift it moves, and the wheel zooms. Tab changes between objects and tiles.
The keys are like in Blender: G moves, R rotates, E pulls, I insets, X deletes. While something moves, X, Y and Z lock the axis, and you can type a number.
In `tracker`, A to K are the notes, 0 to 9 set the volume, O silences the channel and R repeats the last effect.

After a change, run `pkg pack` on the package and then on this folder. qmc downloads the files from GitHub Pages.

## Credits

The icons are from [1-bit Pixel Icons](https://nikoichu.itch.io/pixel-icons) by Nikoichu (CC0).
