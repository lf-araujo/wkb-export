## R Markdown export -- an org notebook to a shareable .Rmd, without Emacs.
##
##   M-x rmd-export   (or Export -> "rmd")   writes <file>.Rmd
##
## The prose goes through pandoc (org -> markdown, maths as $...$ / $$...$$ for
## MathJax); each #+begin_src block becomes a knitr chunk; #+RESULTS are dropped,
## since knitting re-runs the code.  The chunk takes the block's language
## (knitr engine), its #+name as the label, and its header args with the
## document's #+PROPERTY header-args defaults (the block wins):
##   :results none / output none / silent  -> results = "hide"
##   :eval no / never                      -> eval = FALSE
##   :exports none                         -> include = FALSE
##   :exports results                      -> echo = FALSE
## (:eval never-export is an org export setting, so the chunk still runs.)
## #+TITLE / #+AUTHOR / #+DATE become the YAML header, with an html_document
## output; other #+KEYWORDS go to pandoc as usual.

import std/[os, strutils, re]
import wkbcore
import ./beamer_pdf      # run

type Chunk = object
  engine, label: string
  opts, code: seq[string]

proc chunkOpts(toks: seq[string]): seq[string] =
  ## knitr options from org header-arg tokens (first occurrence of a key wins).
  var seen: seq[string]
  var k = 0
  while k < toks.len:
    let key = toks[k].toLowerAscii
    var vals: seq[string]
    var j = k + 1
    while j < toks.len and not toks[j].startsWith(":"): vals.add toks[j].toLowerAscii; inc j
    if key notin seen:
      seen.add key
      case key
      of ":results":
        if "none" in vals or "silent" in vals: result.add "results = \"hide\""
      of ":eval":
        if vals.len > 0 and vals[0] in ["no", "never"]: result.add "eval = FALSE"
      of ":exports":
        if vals.len > 0 and vals[0] == "none": result.add "include = FALSE"
        elif vals.len > 0 and vals[0] == "results": result.add "echo = FALSE"
      else: discard
    k = j

proc knitrLabel(name: string): string =
  ## A #+name as a knitr chunk label (letters, digits, - and _).
  result = name.strip.replace(re"[^A-Za-z0-9_-]+", "-").strip(chars = {'-'})

proc orgToRmd*(app: App; lines: seq[string]; dir: string): tuple[ok: bool; text, err: string] =
  ## The .Rmd text for the org `lines` (pandoc runs in `dir`).
  var title, author, date = ""
  var body: seq[string]
  var chunks: seq[Chunk]
  var pendingName = ""
  var i = 0
  while i < lines.len:
    let ln = lines[i]
    let low = ln.strip.toLowerAscii
    if low.startsWith("#+title:"): title = ln.strip[8 .. ^1].strip; inc i; continue
    if low.startsWith("#+author:"): author = ln.strip[9 .. ^1].strip; inc i; continue
    if low.startsWith("#+date:"): date = ln.strip[7 .. ^1].strip; inc i; continue
    if low.startsWith("#+options:") or low.startsWith("#+property:") or
       low.startsWith("#+startup:") or low.startsWith("#+setupfile:"): inc i; continue
    if low.startsWith("#+name:"):
      # a name directly above a src block labels the chunk; otherwise pandoc keeps it
      var j = i + 1
      while j < lines.len and lines[j].strip.toLowerAscii.startsWith("#+header:"): inc j
      if j < lines.len and lines[j].strip.toLowerAscii.startsWith("#+begin_src"):
        pendingName = ln.strip[7 .. ^1].strip; inc i; continue
    if low.startsWith("#+header:"): inc i; continue
    if low.startsWith("#+results"):
      # drop the stored results: a :RESULTS: drawer, else up to the next blank line
      inc i
      if i < lines.len and lines[i].strip.toUpperAscii == ":RESULTS:":
        while i < lines.len and lines[i].strip.toUpperAscii != ":END:": inc i
        inc i
      else:
        while i < lines.len and lines[i].strip.len > 0: inc i
      continue
    if low.startsWith("#+begin_src"):
      let hdr = ln.strip.splitWhitespace
      let lang = if hdr.len >= 2: hdr[1] else: "r"
      var toks = (if hdr.len > 2: hdr[2 .. ^1] else: @[])
      # #+header: lines above, then the document's #+PROPERTY defaults
      var h = i - 1
      while h >= 0 and lines[h].strip.toLowerAscii.startsWith("#+header:"):
        toks.add lines[h].strip.splitWhitespace[1 .. ^1]; dec h
      toks.add headerArgTokens(app, lang)
      var code: seq[string]
      inc i
      while i < lines.len and not lines[i].strip.toLowerAscii.startsWith("#+end_src"):
        code.add lines[i]; inc i
      var ind = high(int)
      for c in code:
        if c.strip.len > 0: ind = min(ind, c.len - c.strip(trailing = false).len)
      if ind == high(int): ind = 0
      for c in code.mitems: c = (if c.len >= ind: c[ind .. ^1] else: c.strip)
      let engine = case lang.toLowerAscii
        of "sh", "shell": "bash"
        of "jupyter-python": "python"
        else: lang.toLowerAscii
      chunks.add Chunk(engine: engine, label: knitrLabel(pendingName),
                       opts: chunkOpts(toks), code: code)
      pendingName = ""
      body.add ""; body.add "WKBRMDCHUNK" & $(chunks.len - 1); body.add ""
      inc i; continue
    body.add ln
    inc i
  # -- prose: org -> markdown ------------------------------------------------------
  let tmp = dir / ".wkb-rmd-export.org"
  writeFile(tmp, body.join("\n") & "\n")
  defer: removeFile(tmp)
  let (code, outp) = run("pandoc", @["-f", "org", "-t",
    "markdown-smart-simple_tables-multiline_tables-grid_tables+tex_math_dollars",
    "--wrap=preserve", tmp], dir)
  if code != 0:
    return (false, "", "pandoc failed: " & outp.strip.splitLines[0])
  var md = outp.replacef(re"(`[^`]+`)\{\.verbatim\}", "$1")
  # -- chunks back in --------------------------------------------------------------
  var outLines: seq[string]
  for l in md.splitLines:
    if l.startsWith("WKBRMDCHUNK") and l[11 .. ^1].allCharsInSet(Digits):
      let c = chunks[parseInt(l[11 .. ^1])]
      var head = "```{" & c.engine
      if c.label.len > 0: head.add " " & c.label
      if c.opts.len > 0: head.add ", " & c.opts.join(", ")
      outLines.add head & "}"
      var body = c.code
      while body.len > 0 and body[^1].strip.len == 0: body.setLen(body.len - 1)
      outLines.add body
      outLines.add "```"
    else: outLines.add l
  let q = proc(s: string): string = "\"" & s.replace("\\", "\\\\").replace("\"", "\\\"") & "\""
  let yamlDate = if date.len == 0 or date.startsWith("\\"): "\"`r format(Sys.Date())`\"" else: q(date)
  var yaml = @["---"]
  if title.len > 0: yaml.add "title: " & q(title)
  if author.len > 0: yaml.add "author: " & q(author)
  yaml.add "date: " & yamlDate
  yaml.add @["output:", "  html_document:", "    toc: true", "    toc_float: true",
             "    code_folding: show", "---", ""]
  (true, (yaml & outLines).join("\n").strip(leading = false) & "\n", "")

proc rmdExport*(app: var App) =
  ## Export this org file as R Markdown (<name>.Rmd beside it): prose via
  ## pandoc, src blocks as knitr chunks that run again when knitted.
  if app.filePath.len == 0 or not app.filePath.toLowerAscii.endsWith(".org"):
    app.msg = "rmd: save the buffer as an .org file first"; return
  if findExe("pandoc").len == 0:
    app.msg = "rmd: pandoc not on PATH"; return
  var lines: seq[string]
  for i in 0 ..< app.ed.getLineCount(): lines.add app.ed.getLineText(i)
  let src = absolutePath(app.filePath)
  let (ok, text, err) = orgToRmd(app, lines, src.parentDir)
  if not ok: (app.msg = "rmd: " & err; return)
  let dst = src.changeFileExt("Rmd")
  writeFile(dst, text)
  app.msg = "rmd: wrote " & dst.extractFilename & " (" & $text.count("\n```{") &
            " chunks; knit to re-run them)"

proc extend*(app: var App) =
  defcommand("rmd-export", "Export: R Markdown (.Rmd; src blocks as knitr chunks)", rmdExport)
  registerExport("rmd", "R Markdown (.Rmd, chunks re-run when knitted)", "rmd-export")
