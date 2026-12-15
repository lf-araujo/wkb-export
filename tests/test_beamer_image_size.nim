## test_beamer_image_size -- #+ATTR_LATEX: :width/:height reaches
## \includegraphics with and without a #+CAPTION:, and px is LaTeX's 1/72 in.
##   nim c -r --hints:off --path:src tests/test_beamer_image_size.nim
import std/[os, strutils]
import wkbcore
import beamer_pdf

let dir = getTempDir() / "wkb_test_beamer_image_size"
createDir(dir)
var app: App
app.ed.lang = langOrg
app.ed.setText("""#+TITLE: Sizes
#+OPTIONS: H:2 toc:nil

* Section

** Captioned height
#+CAPTION: A caption.
#+ATTR_LATEX: :height 144px
[[file:a.png]]

** Attribute before the caption
#+ATTR_LATEX: :width 0.5\textwidth
#+CAPTION: A caption.
[[file:b.png]]

** No caption
#+ATTR_LATEX: :height 72px
[[file:c.png]]

** Captioned, no size
#+CAPTION: A caption.
[[file:d.png]]
""")
app.filePath = dir / "sizes.org"
beamerPdfExport(app)          # the images don't exist: LaTeX complains, the .tex is what counts

proc opts(tex, img: string): string =
  ## The \includegraphics options of one image.
  for ln in tex.splitLines:
    if ("{" & img & "}") in ln and "includegraphics" in ln: return ln
let tex = readFile(dir / "sizes.tex")
doAssert "height=2in" in opts(tex, "a.png"), opts(tex, "a.png")
doAssert "width=0.5\\" in opts(tex, "b.png"), opts(tex, "b.png")
doAssert "height=1in" in opts(tex, "c.png"), opts(tex, "c.png")
doAssert "height=" notin opts(tex, "d.png"), opts(tex, "d.png")
doAssert "A caption." in tex
doAssert not fileExists(dir / ".wkb-export-sizes.lua")
removeDir(dir)
echo "test_beamer_image_size: ok"
