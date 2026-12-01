# Test fixtures

Official NASA astronaut portraits from Wikimedia Commons, retrieved 1 December 2026. Each file page
carries the `PD-USGov-NASA` template, and the Commons API (`extmetadata`) lists them as
**Public domain** (`License: pd`, `Copyrighted: False`), as works of NASA employees.

The pages for portrait-3 and portrait-5 also carry Commons' `Personality rights` template: the
people shown have rights that restrict some uses of their likeness. Here the images are used only
as test data. NASA does not endorse this project.

Processing: the Commons 1920 px-wide thumbnail was cropped to 900 x 1125 px around the head and
shoulders (offset given as x, y in that thumbnail), then downscaled to 819 x 1024 with `sips`.
All are sRGB JPEGs with no EXIF orientation tag.

| File | Source | Author | Licence | Crop offset |
|---|---|---|---|---|
| portrait-1.jpg | https://commons.wikimedia.org/wiki/File:Leland_D._Melvin.jpg | NASA | Public domain | 522, 0 |
| portrait-2.jpg | https://commons.wikimedia.org/wiki/File:Jessica_Watkins_official_portrait.jpg | Bill Stafford (NASA) | Public domain | 570, 60 |
| portrait-3.jpg | https://commons.wikimedia.org/wiki/File:Jeanette_J._Epps.jpg | Robert Markowitz (NASA) | Public domain | 600, 0 |
| portrait-4.jpg | https://commons.wikimedia.org/wiki/File:Anil_Menon_portrait.jpg | Robert Markowitz (NASA) | Public domain | 540, 50 |
| portrait-5.jpg | https://commons.wikimedia.org/wiki/File:Kalpana_Chawla,_official_portrait.jpg | NASA | Public domain | 462, 300 |
| portrait-6.jpg | https://commons.wikimedia.org/wiki/File:Kayla_Barron_official_portrait.jpg | Bill Stafford (NASA) | Public domain | 540, 180 |

Skin depth: deep (1), medium-deep (2, 3), medium (4, 5), fair (6).
Hair: shaved (1), very short and thinning (4), short curly (2), shoulder-length or longer (3, 5, 6).
