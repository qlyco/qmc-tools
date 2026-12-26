# qmc-tools

Tools for [qmc](https://github.com/qlyco/qmc). In qmc, `pkg list qlycoworks.com/qmc-tools` shows them and `pkg install qlycoworks.com/qmc-tools/paint` gets one.

| Tool | |
|---|---|
| `edit notes.txt` | Text editor |
| `hex hero.bmp` | View and edit the bytes of a file |
| `calc` | Calculator |
| `paint hero.bmp 16 16` | Draw 16x16 sprites. 16x16 is also the normal size |
| `imgview hero.bmp` | Look at an image. The wheel zooms and dragging moves it |
| `meshview ship.obj` | Look at a 3D model. The wheel zooms and dragging turns it |
| `map level.qmap town.bmp 16 16 100 64` | Create a map with 100x64 tiles of 16x16 pixels. `map level.qmap` is enough, the rest can be chosen in the tool |
| `sound jump.wav` | Create a sound |
| `tracker tune.qsong` | Create a song. It needs its WAV files in the same folder |

After a change, run `pkg pack` on the package and then on this folder. qmc downloads the files from GitHub Pages.
