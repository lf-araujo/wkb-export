## Notebook HTML export -- the Emacs "notebook" look (org-html + the Tufte
## tweaks in init.el + the file's style.theme), without Emacs.
##
##   M-x notebook-html-export   (or Export -> "html")   writes <file>.html
##
## Pipeline: the org buffer is pre-processed here (babel `:exports` applied the
## org way -- pandoc ignores `#+PROPERTY` defaults and never sees `#+RESULTS[hash]`
## as results), then pandoc renders it with a Lua filter that emits org-html's
## markup (#content, h1.title, div.org-src-container > pre.src, pre.example,
## div.figure + span.figure-number, table numbers) so the same CSS applies; code
## blocks are collapsed in <details> (summary = caption, else #+name, else
## "<Lang> code"), footnotes and citations become numbered sidenotes, and
## [[mn:][...]] / #+begin_marginnote become margin notes. The CSS comes from the
## file's #+HTML_HEAD lines, following #+SETUPFILE (as Emacs does). Nothing is
## evaluated: the stored results are exported. Images are embedded as base64 so
## the report is one self-contained file.

import std/[os, strutils, sequtils]
import wkbcore
import orgbabel          # blockTable, runningPrefix (wkb-babel)
import wkblayout         # expandLayout (backend-neutral layout directives)
import notebookcore      # the look: filter, template, CSS collection, pandoc run
export notebookcore


proc isAffiliatedKeyword(line: string): bool =
  ## org affiliated keywords that belong to the element below them.
  let low = line.strip().toLowerAscii
  for k in ["#+name:", "#+caption:", "#+header:", "#+attr_", "#+label:"]:
    if low.startsWith(k): return true

proc resultsEnd(lines: seq[string]; resultsLine: int): int =
  ## One past the last line of the results element starting at `resultsLine`
  ## (same rule babel uses: stop at a blank line, a new #+ keyword or a heading).
  var p = resultsLine + 1
  while p < lines.len:
    let t = lines[p].strip()
    if t.len == 0 or (t.startsWith("#+") and not t.toLowerAscii.startsWith("#+begin_") and
                      not t.toLowerAscii.startsWith("#+end_")) or t.startsWith("*"):
      break
    inc p
  p

proc applyExports*(app: App; lines: seq[string]; running: var int): seq[string] =
  ## Babel's `:exports` done the org way (document defaults included):
  ## none -> drop code and results; code -> drop results; results -> drop code;
  ## both -> keep both. `#+RESULTS...:` keywords go, so pandoc exports what is
  ## left as plain results. Works bottom-up so earlier line numbers stay valid.
  result = lines
  let blocks = blockTable(app)
  for i in countdown(blocks.high, 0):
    let b = blocks[i]
    let ex = argValues(b.args, ":exports")
    let mode = if ex.len > 0: ex[0].toLowerAscii else: "code"   # org's default
    var codeStart = b.header
    while codeStart > 0 and isAffiliatedKeyword(result[codeStart - 1]):
      dec codeStart                                    # #+name / #+caption / #+header
    if b.resultsLine >= 0:
      let rEnd = resultsEnd(result, b.resultsLine)
      for k in b.resultsLine + 1 ..< rEnd:
        if result[k].contains(runningPrefix): inc running
      if mode in ["code", "none"]:
        result.delete(b.resultsLine .. rEnd - 1)
      else:
        result.delete(b.resultsLine)                   # keep the results, drop the keyword
    if mode in ["results", "none"]:
      result.delete(codeStart .. b.endLine)
    else:
      # pandoc applies its own :exports (code by default): hand it plain blocks
      var toks = result[b.header].strip().splitWhitespace()
      var keep: seq[string]
      var k = 0
      while k < toks.len:
        if toks[k] == ":exports":
          inc k
          while k < toks.len and not toks[k].startsWith(":"): inc k
        else:
          keep.add toks[k]; inc k
      result[b.header] = keep.join(" ")

proc notebookHtmlExport*(app: var App) =
  ## Export this org file as a self-contained HTML notebook (<name>.html
  ## beside it): code, results and figures, in the style of an Emacs
  ## notebook. Needs pandoc.
  if app.filePath.len == 0 or not app.filePath.toLowerAscii.endsWith(".org"):
    app.msg = "notebook-html: save the buffer as an .org file first"; return
  if findExe("pandoc").len == 0:
    app.msg = "notebook-html: pandoc not on PATH"; return
  let src = absolutePath(app.filePath)
  var lines: seq[string]
  for i in 0 ..< app.ed.getLineCount(): lines.add app.ed.getLineText(i)
  var running = 0
  var usedLandscape = false   # landscape is a no-op for HTML; pagebreak -> CSS div
  let body = expandLayout(applyExports(app, lines, running), ltHtml, usedLandscape)

  let outFile = src.changeFileExt("html")
  let r = renderNotebookHtml(src, lines, body, outFile)
  if not r.ok:
    app.msg = "notebook-html: " & r.msg
    return
  app.msg = "notebook-html: wrote " & extractFilename(outFile) & " (" &
            $(getFileSize(outFile) div 1024) & " KB; " & $r.embedded & " image(s) embedded" &
            (if r.linked > 0: ", " & $r.linked & " linked" else: "") &
            (if running > 0: "; WARNING: " & $running & " block(s) still running" else: "") & ")"

proc extend*(app: var App) =
  defcommand("notebook-html-export", "Export: HTML notebook (Emacs notebook style, self-contained)",
             notebookHtmlExport)
  registerExport("html", "HTML notebook (Emacs notebook style, self-contained)",
                 "notebook-html-export")
