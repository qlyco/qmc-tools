# qmc-tools

Tools for [qmc](https://github.com/qlyco/qmc). In qmc, `pkg list qlycoworks.com/qmc-tools` shows them and `pkg install qlycoworks.com/qmc-tools/paint` gets one.

| Tool | |
|---|---|
| `edit notes.txt` | Text editor |
| `hex hero.qspr` | View and edit the bytes of a file |
| `calc` | Calculator |
| `paint hero.qspr 16 16` | Draw 16x16 sprites. The size is only needed for a new or a raw file |
| `map level.qmap town.qspr 100 64` | Create a map with 100x64 tiles. Give another size later to change it |
| `sound jump.wav` | Create a sound |
| `tracker tune.qsong` | Create a song. It needs its WAV files in the same folder |

After a change, run `pkg pack` on the package and then on this folder. qmc downloads the files from GitHub Pages.
