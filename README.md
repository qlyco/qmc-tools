# qmc-tools

Tools for [qmc](https://github.com/qlyco/qmc). In qmc, `pkg list qlycoworks.com/qmc-tools` shows them and `pkg install qlycoworks.com/qmc-tools/paint` gets one.

| Tool | |
|---|---|
| `edit ball.lua` | Text editor. It can also run the program |
| `hex hero.bmp` | View and edit the bytes of a file |
| `calc` | Calculator |
| `paint town.bmp 16x24` | Draw pictures and sprite sheets. The size is for the grid, 16x16 without it |
| `imgview hero.bmp` | Look at an image. The wheel zooms and dragging moves it |
| `meshview ship.obj` | Look at a 3D model. The wheel zooms and dragging turns it |
| `map level.qmap town.bmp 16x16 100x64` | Create a map with 100x64 tiles of 16x16 pixels. `map level.qmap` is enough, the rest is also in the menu |
| `sampler jump.wav` | Create a sound, or cut an instrument out of one |
| `sndplay jump.wav` | Play a sound |
| `tracker tune.mod` | Create a song. It can use the WAV files in the same folder. A right click on a pattern sets where the song repeats |

`edit`, `paint`, `map`, `sampler` and `tracker` open a new file without a name.
In `paint` and `map`, the right button erases, the middle button moves the view and the wheel zooms.
In `tracker`, A to K are the notes, 0 to 9 set the volume, O silences the channel and R repeats the last effect.

After a change, run `pkg pack` on the package and then on this folder. qmc downloads the files from GitHub Pages.

## Credits

The icons are from [1-bit Pixel Icons](https://nikoichu.itch.io/pixel-icons) by Nikoichu (CC0).
