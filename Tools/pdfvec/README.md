# pdfvec – measuring architect's PDF drawings

Vector drawings exported from CAD keep their geometry; reading it beats measuring pixels.

```sh
swiftc -O -o pdfvec main.swift                      # CoreGraphics PDF scanner
./pdfvec "Plan 1.pdf" > plan1.txt                   # "L x1 y1 x2 y2 [f]" lines and "T x y text", page points
python3 -I frame.py plan1.txt 13800 8000            # find the house frame (vertical/horizontal line pairs that far apart)
python3 -I plan_mm.py plan1.txt <x0> <y0> 35.276    # lines and text in mm, X east of x0, Y south of y0 (1:100)
python3 -I elevation_mm.py fasade.txt <x0> <z0> 35.276
```

At 1:100 one PDF point is 35.276 mm. Wall faces show up as long axis-aligned lines; openings
as gaps in the stroke; the `f` suffix marks filled paths (door leaves, wall fills).
