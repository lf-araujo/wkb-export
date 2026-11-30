## test_rmd -- org -> R Markdown: src blocks become knitr chunks with the
## block's label, engine and header args (document #+PROPERTY defaults
## included), stored #+RESULTS are dropped, and the prose keeps its markup.
##   nim c -r --hints:off --path:src tests/test_rmd.nim
import std/[os, strutils]
import wkbcore
import rmd

let dir = getTempDir() / "wkb_test_rmd"
createDir(dir)
var app: App
app.ed.lang = langOrg
app.ed.setText("""#+TITLE: A "quoted" notebook
#+AUTHOR: Someone
#+DATE: \today
#+OPTIONS: ^:nil
#+PROPERTY: header-args R :session s :results output :eval never-export

* Setup

Uses ~umxPath()~ and =file.R=; it's /easy/, with $\beta_1$ and

\[
x_{t+1} = M x_t + s
\]

#+name: setup
#+begin_src R :results output none
  library(OpenMx)
  x <- 1
#+end_src

#+RESULTS[abc123]:
: stale output

#+begin_src R
  x + 1
#+end_src

#+RESULTS:
: [1] 2

#+begin_src R :exports none
  hidden <- TRUE
#+end_src

#+begin_src sh :eval no
  echo hi
#+end_src
""")
app.filePath = dir / "nb.org"
rmdExport(app)
doAssert app.msg.startsWith("rmd: wrote nb.Rmd"), app.msg
let t = readFile(dir / "nb.Rmd")
doAssert t.startsWith("---\ntitle: \"A \\\"quoted\\\" notebook\"\nauthor: \"Someone\"\ndate: \"`r format(Sys.Date())`\""), t
doAssert "```{r setup, results = \"hide\"}\nlibrary(OpenMx)\nx <- 1\n```" in t, t
doAssert "```{r}\nx + 1\n```" in t, t                   # :results output, :eval never-export: plain
doAssert "```{r, include = FALSE}\nhidden <- TRUE\n```" in t, t
doAssert "```{bash, eval = FALSE}\necho hi\n```" in t, t
doAssert "stale output" notin t and "[1] 2" notin t, t   # results dropped
doAssert "`umxPath()`" in t and "`file.R`" in t and "{.verbatim}" notin t, t
doAssert "it's *easy*" in t and "\\'" notin t, t
doAssert "$\\beta_1$" in t and "$$\nx_{t+1} = M x_t + s\n$$" in t, t
doAssert "#+" notin t, t
echo "rmd export ok"
removeDir(dir)
