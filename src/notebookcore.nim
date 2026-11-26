## The notebook HTML look without the editor: the pandoc Lua filter and page
## template that give org-html's markup (so the same theme CSS applies), the
## #+HTML_HEAD / #+SETUPFILE collection, image embedding, and the pandoc run.
## Used by notebook_html (wkbenchless) and by Cartouche for the published
## version of a paper.

import std/[os, osproc, strutils, times, base64, streams]

var gNotebookHtmlEmbedMax* = 0   ## embed images up to this many bytes (0 = all)

const luaFilter = """
local sn, fig, tab = 0, 0, 0
local cite_sidenotes = false

local function esc(s)
  return (s:gsub('&', '&amp;'):gsub('<', '&lt;'):gsub('>', '&gt;'))
end
local function inl_html(inlines)
  return (pandoc.write(pandoc.Pandoc({pandoc.Plain(inlines)}), 'html'):gsub('%s+$', ''))
end
local function blk_html(blocks)
  return (pandoc.write(pandoc.Pandoc(blocks), 'html'):gsub('%s+$', ''))
end
local function strip_p(s) return (s:gsub('</?p[^>]*>', '')) end

local function side(kind, id, marker_class, marker, content)
  return string.format('<label for="%s" class="%s">%s</label>' ..
    '<input type="checkbox" id="%s" class="margin-toggle"/><span class="%s">%s</span>',
    id, marker_class, marker, id, kind, content)
end

-- org-html src block, syntax-highlighted by pandoc, collapsed in <details>
local function src_block(cb, caption)
  local lang = cb.attributes['org-language'] or cb.classes[1] or 'source'
  local out = pandoc.write(pandoc.Pandoc({cb}), 'html')
  local code = out:match('<code[^>]*>(.-)</code>') or esc(cb.text)
  code = code:gsub('<a href="#cb[%d%-]+"[^>]*></a>', ''):gsub('<span id="cb[%d%-]+">', '<span>')
  local summary = caption
  if summary == nil or summary == '' then
    summary = (cb.identifier ~= '' and cb.identifier) or
              (lang:sub(1, 1):upper() .. lang:sub(2) .. ' code')
  end
  return pandoc.RawBlock('html',
    '<details class="src-collapsed"><summary>' .. summary .. '</summary>\n' ..
    '<div class="org-src-container">\n<pre class="src src-' .. lang:lower() .. '">' ..
    code .. '</pre>\n</div>\n</details>')
end

local function is_src(cb)
  return #cb.classes > 0 and not cb.classes:includes('example')
end

local function figure_html(img, caption)
  local h = '<div class="figure">\n<p>' .. inl_html({img}) .. '</p>\n'
  if caption and caption ~= '' then
    fig = fig + 1
    h = h .. '<p><span class="figure-number">Figure ' .. fig .. ': </span>' .. caption .. '</p>\n'
  end
  return pandoc.RawBlock('html', h .. '</div>')
end

return {
 { Meta = function(m) cite_sidenotes = m['citeproc-sidenotes'] ~= nil end },
 {
  traverse = 'topdown',

  Div = function(div)
    if div.classes:includes('captioned-content') then
      local caption, code
      for _, b in ipairs(div.content) do
        if b.t == 'Div' and b.classes:includes('caption') then
          caption = strip_p(blk_html(b.content))
        elseif b.t == 'CodeBlock' then code = b end
      end
      if code and is_src(code) then return src_block(code, caption), false end
    elseif div.classes:includes('marginnote') then
      sn = sn + 1
      return pandoc.RawBlock('html', '<p>' .. side('marginnote', 'mn-b' .. sn,
        'margin-toggle', '&#8853;', strip_p(blk_html(div.content))) .. '</p>'), false
    end
  end,

  CodeBlock = function(cb)
    if is_src(cb) then return src_block(cb, nil) end
    return pandoc.RawBlock('html', '<pre class="example">' .. esc(cb.text) .. '</pre>')
  end,

  Figure = function(f)
    local img
    pandoc.walk_block(pandoc.Div(f.content), { Image = function(i) img = img or i end })
    if not img then return nil end
    local cap = inl_html(pandoc.utils.blocks_to_inlines(f.caption.long))
    return figure_html(img, cap), false
  end,

  Para = function(p)             -- a standalone image is a figure in org-html
    if #p.content == 1 and p.content[1].t == 'Image' then
      return figure_html(p.content[1], nil), false
    end
  end,

  Table = function(t)
    local cap = t.caption.long
    if #cap > 0 then
      tab = tab + 1
      local inl = pandoc.utils.blocks_to_inlines(cap)
      table.insert(inl, 1, pandoc.RawInline('html',
        '<span class="table-number">Table ' .. tab .. ': </span>'))
      t.caption.long = { pandoc.Plain(inl) }
      return t
    end
  end,

  Note = function(n)             -- footnotes -> numbered sidenotes
    sn = sn + 1
    return pandoc.RawInline('html', side('sidenote', 'sn-' .. sn,
      'margin-toggle sidenote-number', '', strip_p(blk_html(n.content)))), false
  end,

  Cite = function(c)             -- (after citeproc) citations -> sidenotes
    if not cite_sidenotes then return nil end
    sn = sn + 1
    return pandoc.RawInline('html', side('sidenote', 'cn-' .. sn,
      'margin-toggle sidenote-number', '', inl_html(c.content))), false
  end,

  Link = function(l)             -- [[mn:][text]] -> margin note
    if l.target == 'mn:' or l.target:sub(1, 3) == 'mn:' then
      sn = sn + 1
      return pandoc.RawInline('html', side('marginnote', 'mn-' .. sn,
        'margin-toggle', '&#8853;', inl_html(l.content))), false
    end
  end,
 },
}
"""

const pageTemplate = """<!DOCTYPE html>
<html lang="$if(lang)$$lang$$else$en$endif$">
<head>
<meta charset="utf-8"/>
<meta name="viewport" content="width=device-width, initial-scale=1"/>
<title>$pagetitle$</title>
$if(author)$<meta name="author" content="$for(author)$$author$$sep$; $endfor$"/>
$endif$<meta name="generator" content="wkbenchless notebook-html"/>
$for(header-includes)$
$header-includes$
$endfor$
</head>
<body>
<div id="content" class="content">
$if(title)$<h1 class="title">$title$$if(subtitle)$<br/><span class="subtitle">$subtitle$</span>$endif$</h1>
$endif$$if(byline)$$if(author)$<p class="author byline" style="text-align:center;">$for(author)$$author$$sep$, $endfor$</p>
$endif$$endif$$if(toc)$<div id="table-of-contents" role="doc-toc">
<h2>Table of Contents</h2>
<div id="text-table-of-contents" role="doc-toc">
$table-of-contents$
</div>
</div>
$endif$$if(abstract)$<div class="abstract">
$abstract$
</div>
$endif$$body$
</div>
$if(nopostamble)$$else$<div id="postamble" class="status">
$if(author)$<p class="author">Author: $for(author)$$author$$sep$, $endfor$</p>
$endif$$if(date)$<p class="date">Date: $date$</p>
$endif$<p class="date">Created: $created$</p>
</div>
$endif$
</body>
</html>
"""

# Token colours for the highlighted code (pandoc's classes, pygments palette);
# scoped to pre.src so they never touch the theme's own rules.
const tokenCss = """<style type="text/css">
pre.src, pre.example { overflow-x: auto; }   /* long lines scroll inside their box */
/* the theme's body line-height (1.3em = a fixed 20.8px) is inherited by the
   large headings, so a wrapped title overlapped itself: scale with the font */
h1, h2, h3, h4 { line-height: 1.25; }
h1.title { line-height: 1.2; }
pre.src span.kw, pre.src span.cf { color: #007020; font-weight: bold; }
pre.src span.dt { color: #902000; }
pre.src span.dv, pre.src span.bn, pre.src span.fl { color: #40a070; }
pre.src span.ch, pre.src span.st, pre.src span.vs, pre.src span.ss, pre.src span.sc { color: #4070a0; }
pre.src span.co, pre.src span.do, pre.src span.an, pre.src span.cv, pre.src span.in { color: #60a0b0; font-style: italic; }
pre.src span.ot, pre.src span.op { color: #666666; }
pre.src span.fu { color: #06287e; }
pre.src span.al, pre.src span.er { color: #ff0000; font-weight: bold; }
pre.src span.cn, pre.src span.va { color: #19177c; }
pre.src span.pp, pre.src span.at, pre.src span.im, pre.src span.bu, pre.src span.ex { color: #7d9029; }
pre.src span.wa { color: #60a0b0; font-weight: bold; font-style: italic; }
</style>"""

proc keywordValue*(line, key: string): string =
  ## "#+KEY: value" -> "value" (case-insensitive key), else "".
  let s = line.strip()
  if s.toLowerAscii.startsWith(key): s[key.len .. ^1].strip() else: ""

proc collectSetup*(path: string; lines: seq[string]; heads, options: var seq[string];
                  depth = 0) =
  ## #+HTML_HEAD / #+HTML_HEAD_EXTRA and #+OPTIONS lines, following #+SETUPFILE
  ## (relative to the including file), in document order -- as Emacs reads them.
  for ln in lines:
    let low = ln.strip().toLowerAscii
    if low.startsWith("#+setupfile:") and depth < 5:
      var f = keywordValue(ln, "#+setupfile:").strip(chars = {'"', ' '})
      if not f.isAbsolute: f = path.parentDir / f
      if fileExists(f):
        collectSetup(f, readFile(f).splitLines(), heads, options, depth + 1)
    elif low.startsWith("#+html_head:"):
      heads.add ln.strip()[len("#+html_head:") .. ^1].strip()
    elif low.startsWith("#+html_head_extra:"):
      heads.add ln.strip()[len("#+html_head_extra:") .. ^1].strip()
    elif low.startsWith("#+options:"):
      options.add ln.strip()[len("#+options:") .. ^1].splitWhitespace()

proc optionValue*(options: seq[string]; key: string): string =
  ## The last `key:value` among #+OPTIONS tokens ("" if absent).
  for o in options:
    if o.startsWith(key & ":"): result = o[key.len + 1 .. ^1]

proc mimeOf(path: string): string =
  case path.splitFile.ext.toLowerAscii
  of ".png": "image/png"
  of ".jpg", ".jpeg": "image/jpeg"
  of ".gif": "image/gif"
  of ".svg": "image/svg+xml"
  of ".webp": "image/webp"
  of ".bmp": "image/bmp"
  else: ""

proc embedImages*(html, baseDir: string; embedded, linked: var int): string =
  ## <img src="local path"> -> a base64 data URI, like the init.el advice (but
  ## by default for every size, so the report is one self-contained file).
  var pos = 0
  while true:
    let a = html.find("<img", pos)
    if a < 0:
      result.add html[pos .. ^1]; break
    let b = html.find('>', a)
    if b < 0:
      result.add html[pos .. ^1]; break
    result.add html[pos ..< a]
    var tag = html[a .. b]
    let q = tag.find(" src=\"")
    if q >= 0:
      let start = q + 6
      let stop = tag.find('"', start)
      if stop > start:
        let orig = tag[start ..< stop]
        var src = orig
        if not src.startsWith("data:") and not src.startsWith("http"):
          if src.startsWith("file:"): src = src[5 .. ^1]
          let f = if src.isAbsolute: src else: baseDir / src
          let mime = mimeOf(f)
          if mime.len > 0 and fileExists(f) and
             (gNotebookHtmlEmbedMax == 0 or getFileSize(f) <= gNotebookHtmlEmbedMax):
            tag = tag[0 ..< start] & "data:" & mime & ";base64," & encode(readFile(f)) &
                  tag[stop .. ^1]
            inc embedded
          else: inc linked
    result.add tag
    pos = b + 1


proc renderNotebookHtml*(src: string; setupLines, bodyLines: seq[string]; outFile: string;
                         defaultHead = ""; extraBody = ""; byline = false;
                         postamble = true):
    tuple[ok: bool; msg: string; embedded, linked: int] =
  ## Render `bodyLines` (org, exports already applied) to a self-contained
  ## `outFile` in the notebook style. The CSS and #+OPTIONS come from
  ## `setupLines` (following #+SETUPFILE relative to `src`); `defaultHead`
  ## is used when they give no #+HTML_HEAD. `extraBody` is HTML added at the
  ## end of the page (before </body>). `byline`: the authors under the
  ## title; `postamble`: the Author/Created footer (reports keep it).
  let pandocExe = findExe("pandoc")
  if pandocExe.len == 0: return (false, "pandoc not on PATH", 0, 0)
  let dir = src.parentDir
  var heads, options: seq[string]
  collectSetup(src, setupLines, heads, options)
  if heads.len == 0 and defaultHead.len > 0: heads.add defaultHead
  let tmp = getTempDir() / "wkb-notebook-html-" & $getCurrentProcessId()
  createDir(tmp)
  defer: removeDir(tmp)
  let orgTmp = dir / (".wkb-export-" & src.splitFile.name & ".org")   # same dir: relative paths hold
  writeFile(orgTmp, bodyLines.join("\n"))
  defer: removeFile(orgTmp)
  writeFile(tmp / "filter.lua", luaFilter)
  writeFile(tmp / "template.html", pageTemplate)
  writeFile(tmp / "head.html", heads.join("\n") & "\n" & tokenCss & "\n")
  var args = @["-f", "org", "-t", "html5", "--standalone", "--wrap=none",
               "--template=" & tmp / "template.html",
               "--include-in-header=" & tmp / "head.html",
               "--shift-heading-level-by=1",
               "-V", "created=" & now().format("yyyy-MM-dd ddd HH:mm")]
  if byline: args.add @["-V", "byline=true"]
  if not postamble: args.add @["-V", "nopostamble=true"]
  # org defaults: toc and section numbers on, unless #+OPTIONS says otherwise
  let toc = optionValue(options, "toc")
  if toc != "nil":
    args.add "--toc"
    if toc.len > 0 and toc[0] in Digits: args.add "--toc-depth=" & toc
  if optionValue(options, "num") != "nil": args.add "--number-sections"
  # every #+bibliography: -- a paper may cite from several .bib files
  var bibs: seq[string]
  for ln in setupLines:
    let v = keywordValue(ln, "#+bibliography:").expandTilde
    if v.len == 0: continue
    let path = if v.isAbsolute: v else: dir / v
    if fileExists(path) and path notin bibs: bibs.add path
  if bibs.len > 0:
    args.add @["--citeproc", "-M", "citeproc-sidenotes=true"]
    for b in bibs: args.add "--bibliography=" & b
  args.add @["--lua-filter=" & tmp / "filter.lua"]    # after citeproc: sees formatted cites
  args.add @[orgTmp, "-o", outFile & ".tmp"]
  let p = startProcess(pandocExe, workingDir = dir, args = args, options = {poStdErrToStdOut})
  let outp = p.outputStream.readAll()
  let code = p.waitForExit()
  p.close()
  if code != 0:
    let ls = outp.strip().splitLines()
    return (false, "pandoc failed: " & ls[0 .. min(2, ls.high)].join(" | "), 0, 0)
  var embedded, linked = 0
  var html = embedImages(readFile(outFile & ".tmp"), dir, embedded, linked)
  removeFile(outFile & ".tmp")
  if extraBody.len > 0:
    let at = html.rfind("</body>")
    html = if at >= 0: html[0 ..< at] & extraBody & "\n" & html[at .. ^1] else: html & extraBody
  writeFile(outFile, html)
  (true, "", embedded, linked)
