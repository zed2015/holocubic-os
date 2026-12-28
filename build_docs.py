#!/usr/bin/env python3
"""把主线 docs/*.md 构建为 Apple 风格的静态 HTML 阅读页（零第三方依赖）。

用法：
    python3 website/build_docs.py              # 默认读取 ../docs，输出到 website/docs/
    python3 website/build_docs.py --docs ../docs --out docs

约定：
- 主线 docs/*.md 是唯一内容真源；本脚本只读取、不修改任何 .md。
- 生成 website/docs/<name>.html、website/docs/index.html、docs.css、docs.js。
- 发布到公开仓库 zed2015/holocubic-os 时，把 website/ 内容复制到仓库根目录，
  其中 website/docs/ 会落到公开仓库 docs/ 下，与主线 docs/*.md 镜像共存；
  页面里的 ../styles.css、../app.js 会正确指向根目录同名文件。
- 主线 docs 更新后重跑本脚本即可同步官网阅读页。
"""

from __future__ import annotations

import argparse
import html
import re
import sys
from pathlib import Path

# 文档分组与网站导航一致的克制信息架构
GROUPS = [
    ("当前状态", ["STATUS", "ROADMAP", "ECOSYSTEM-VISION"]),
    ("架构与设计", ["ARCHITECTURE", "ARCHITECTURE-ROADMAP", "APP-RESUME-DESIGN", "MULTI-BOARD-R16N8", "REPOSITORY-LAYOUT"]),
    ("开发与 API", ["LUA-API", "LVGL-API", "APP-PACKAGE", "COMPATIBILITY", "CLOCTECK-HTTP-COMPAT"]),
    ("硬件与验证", ["BRINGUP", "QEMU-VERIFY", "VIRTUAL-TARGET", "SIMULATOR-GUIDE", "REFERENCE-AUDIT", "COMPLIANCE", "APP-SWITCH-PERF"]),
    ("流程与规范", ["WIFI-PROVISIONING-PLAN", "COMPAT-CLEANUP-PLAN", "CONTRIBUTING"]),
]

GROUP_ORDER = {name: i for i, (name, _) in enumerate(GROUPS)}
STEM_ORDER = {stem: i for _, stems in GROUPS for i, stem in enumerate(stems)}

DOC_CSS = r"""/* HoloCubic OS — Apple-style documentation reader
   CSS variables are inherited from ../styles.css (官网同款设计令牌) */
.doc-shell {
  width: min(1320px, calc(100% - 48px));
  margin: 0 auto;
  padding: calc(var(--nav-h) + 44px) 0 96px;
  display: grid;
  grid-template-columns: 232px minmax(0, 1fr) 200px;
  gap: clamp(28px, 4vw, 56px);
  align-items: start;
}
.docs-side {
  position: sticky; top: calc(var(--nav-h) + 32px);
  max-height: calc(100vh - var(--nav-h) - 64px);
  overflow-y: auto; padding-right: 6px;
}
.docs-side h2 {
  font-size: 12px; font-weight: 600; letter-spacing: .12em; text-transform: uppercase;
  color: var(--muted); margin: 0 0 14px;
}
.docs-group { margin: 0 0 22px; }
.docs-group h3 {
  font-size: 11px; font-weight: 600; letter-spacing: .1em; text-transform: uppercase;
  color: var(--muted); margin: 0 0 8px 12px;
}
.docs-group ul { list-style: none; margin: 0; padding: 0; display: flex; flex-direction: column; gap: 2px; }
.docs-group a {
  display: block; padding: 7px 12px; border-radius: 8px;
  font-size: 13px; font-weight: 500; color: var(--ink-soft); line-height: 1.35;
  transition: background .18s, color .18s;
}
.docs-group a:hover { background: var(--bg-light-2); color: var(--ink); }
.docs-group a.is-active { background: rgba(0, 113, 227, .09); color: var(--blue); font-weight: 600; }
.docs-article { min-width: 0; max-width: 790px; }
.doc-crumb { font-size: 12px; color: var(--muted); margin: 0 0 22px; }
.doc-crumb a:hover { color: var(--blue); }
.doc-crumb span { margin: 0 8px; opacity: .5; }
.doc-kicker {
  font-size: 12px; font-weight: 600; letter-spacing: .16em; text-transform: uppercase;
  color: var(--blue); margin: 0 0 12px;
}
.doc-title {
  font-size: clamp(32px, 4.2vw, 48px); line-height: 1.1; letter-spacing: -.035em;
  margin: 0 0 18px; color: var(--ink);
}
.doc-meta {
  display: flex; flex-wrap: wrap; align-items: center; gap: 10px;
  padding-bottom: 26px; margin-bottom: 8px;
  border-bottom: 1px solid var(--line-light);
  font-size: 12px; color: var(--muted);
}
.doc-meta .pill {
  border: 1px solid var(--line-light); border-radius: 999px;
  padding: 3px 10px; background: var(--bg-light-2); color: var(--ink-soft);
}
.doc-meta a { color: var(--blue); }
.doc-meta a:hover { text-decoration: underline; }
.doc-prose { font-size: 16px; line-height: 1.78; color: var(--ink-soft); }
.doc-prose h2 {
  font-size: clamp(23px, 2.6vw, 29px); line-height: 1.2; letter-spacing: -.025em;
  color: var(--ink); margin: 56px 0 18px; padding-top: 8px;
}
.doc-prose h3 {
  font-size: 19px; line-height: 1.3; letter-spacing: -.015em;
  color: var(--ink); margin: 38px 0 14px;
}
.doc-prose h4 { font-size: 16px; color: var(--ink); margin: 28px 0 10px; }
.doc-prose p { margin: 0 0 16px; }
.doc-prose ul, .doc-prose ol { margin: 0 0 18px; padding-left: 24px; }
.doc-prose li { margin: 6px 0; }
.doc-prose li > ul, .doc-prose li > ol { margin: 6px 0; }
.doc-prose a { color: var(--blue); }
.doc-prose a:hover { text-decoration: underline; }
.doc-prose code {
  font-family: var(--mono); font-size: .86em;
  background: var(--bg-light-2); border: 1px solid rgba(0, 0, 0, .05);
  border-radius: 5px; padding: 1px 5px; color: var(--ink);
  word-break: break-word;
}
.doc-prose strong { color: var(--ink); font-weight: 600; }
.doc-rule { border: 0; border-top: 1px solid var(--line-light); margin: 44px 0; }
.doc-callout {
  background: rgba(0, 113, 227, .05); border-left: 3px solid var(--blue);
  border-radius: 0 12px 12px 0; padding: 16px 20px; margin: 24px 0;
}
.doc-callout-title {
  font-size: 12px; font-weight: 600; letter-spacing: .08em;
  text-transform: uppercase; color: var(--blue); margin-bottom: 6px;
}
.doc-callout p:last-child { margin-bottom: 0; }
.code-card {
  background: #12141a; color: #e5e7eb; border-radius: 14px;
  overflow: hidden; margin: 24px 0;
}
.code-head {
  display: flex; align-items: center; justify-content: space-between;
  padding: 9px 16px; background: #1b1e26;
  border-bottom: 1px solid rgba(255, 255, 255, .08);
  font-family: var(--mono); font-size: 11px; color: var(--white-muted);
}
.code-copy {
  border: 0; background: transparent; color: #a1a1a6; cursor: pointer;
  font-family: var(--sans); font-size: 11px; padding: 4px 8px; border-radius: 6px;
}
.code-copy:hover { background: rgba(255, 255, 255, .1); color: #fff; }
.code-card pre {
  margin: 0; padding: 18px 20px; overflow-x: auto;
  font-size: 12.5px; line-height: 1.65; tab-size: 4;
}
.code-card code { background: none; border: 0; padding: 0; color: inherit; font-size: inherit; }
.doc-table-wrap {
  overflow-x: auto; margin: 24px 0;
  border: 1px solid var(--line-light); border-radius: 12px;
}
.doc-table { width: 100%; border-collapse: collapse; font-size: 14px; line-height: 1.6; }
.doc-table th, .doc-table td {
  padding: 12px 15px; text-align: left; vertical-align: top;
  border-bottom: 1px solid var(--line-light);
}
.doc-table thead th { background: var(--bg-light-2); color: var(--ink); font-weight: 600; white-space: nowrap; }
.doc-table tbody tr:last-child td { border-bottom: 0; }
.doc-table tbody tr:hover { background: rgba(0, 113, 227, .025); }
.doc-toc {
  position: sticky; top: calc(var(--nav-h) + 32px);
  max-height: calc(100vh - var(--nav-h) - 64px); overflow-y: auto;
  border-left: 1px solid var(--line-light); padding-left: 16px;
}
.doc-toc h2 {
  font-size: 11px; font-weight: 600; letter-spacing: .12em; text-transform: uppercase;
  color: var(--muted); margin: 0 0 12px;
}
.doc-toc a {
  display: block; font-size: 12px; line-height: 1.45; color: var(--muted);
  padding: 5px 0; transition: color .18s;
}
.doc-toc a:hover, .doc-toc a.is-active { color: var(--blue); }
.doc-toc .toc-sub { padding-left: 12px; font-size: 11.5px; }
.docs-foot {
  border-top: 1px solid var(--line-light); background: var(--bg-light-2);
  padding: 32px 0; color: var(--muted); font-size: 13px;
}
.docs-foot-inner {
  width: min(1320px, calc(100% - 48px)); margin: 0 auto;
  display: flex; flex-wrap: wrap; justify-content: space-between; gap: 16px; align-items: center;
}
.docs-foot a { color: var(--blue); }
.docs-foot a:hover { text-decoration: underline; }
/* 文档页统一使用深色毛玻璃导航，与首页视觉语言保持一致 */
.doc-page .nav.light {
  background: rgba(12, 13, 16, .82); border-color: rgba(255, 255, 255, .08); color: var(--white);
}
.doc-page .nav.light .nav-cta { color: #2997ff; }
.doc-page .nav.light .mobile-menu { background: rgba(12, 13, 16, .96); color: var(--white); }
.index-head {
  background: radial-gradient(ellipse 70% 90% at 50% 0%, #101c36 0%, #05070d 65%, #000 100%);
  color: var(--white); padding: calc(var(--nav-h) + 84px) 0 72px;
}
.index-head .wrap { width: min(1120px, calc(100% - 48px)); }
.index-head .kicker { color: #63b3ff; }
.index-head h1 { font-size: clamp(40px, 6vw, 68px); margin: 0 0 18px; }
.index-head .lede { color: var(--white-muted); margin: 0; }
.index-groups { width: min(1120px, calc(100% - 48px)); margin: 0 auto; padding: 64px 0 96px; }
.index-group { margin-bottom: 56px; }
.index-group h2 {
  font-size: 22px; letter-spacing: -.02em; color: var(--ink);
  margin: 0 0 20px; padding-bottom: 12px; border-bottom: 1px solid var(--line-light);
}
.index-cards { display: grid; grid-template-columns: repeat(auto-fill, minmax(280px, 1fr)); gap: 16px; }
.index-card {
  display: block; padding: 22px 24px; border: 1px solid var(--line-light);
  border-radius: 16px; background: var(--bg-light);
  transition: transform .2s, border-color .2s, box-shadow .2s;
}
.index-card:hover {
  transform: translateY(-2px); border-color: var(--blue);
  box-shadow: 0 10px 30px rgba(0, 0, 0, .06);
}
.index-card strong { display: block; font-size: 17px; color: var(--ink); margin-bottom: 6px; }
.index-card small { display: block; font-family: var(--mono); font-size: 11px; color: var(--muted); margin-bottom: 10px; }
.index-card p { margin: 0; font-size: 13px; line-height: 1.6; color: var(--ink-soft); }
@media (max-width: 1120px) {
  .doc-shell { grid-template-columns: 210px minmax(0, 1fr); }
  .doc-toc { display: none; }
}
@media (max-width: 820px) {
  .doc-shell { display: block; width: min(100% - 32px, 720px); padding-top: calc(var(--nav-h) + 20px); }
  .docs-side {
    position: static; max-height: none; overflow-x: auto; overflow-y: hidden;
    display: flex; gap: 8px; padding: 0 0 14px; margin-bottom: 12px;
    border-bottom: 1px solid var(--line-light);
  }
  .docs-side h2, .docs-group h3 { display: none; }
  .docs-group { display: flex; gap: 8px; margin: 0; }
  .docs-group ul { flex-direction: row; gap: 8px; }
  .docs-group a {
    white-space: nowrap; padding: 7px 13px; border: 1px solid var(--line-light);
    border-radius: 999px; font-size: 12.5px;
  }
  .docs-group a.is-active { border-color: var(--blue); background: rgba(0, 113, 227, .08); }
  .doc-title { font-size: 32px; }
  .doc-prose { font-size: 15.5px; }
  .doc-table { font-size: 13px; }
  .doc-table th, .doc-table td { padding: 10px 12px; }
  .index-groups, .index-head .wrap { width: calc(100% - 32px); }
  .docs-foot-inner { width: calc(100% - 32px); }
}
@media (prefers-reduced-motion: reduce) {
  .index-card, .docs-group a, .code-copy { transition: none; }
}
"""

DOC_JS = r"""(function () {
  'use strict';
  document.querySelectorAll('.code-copy').forEach(function (btn) {
    btn.addEventListener('click', function () {
      var card = btn.closest('.code-card');
      var code = card && card.querySelector('pre code');
      if (!code) return;
      var text = code.textContent;
      if (navigator.clipboard && navigator.clipboard.writeText) {
        navigator.clipboard.writeText(text).then(function () {
          btn.textContent = '已复制';
          setTimeout(function () { btn.textContent = '复制'; }, 1600);
        }).catch(function () {});
      }
    });
  });
})();
"""

NAV_HTML = """<a class="skip" href="#main">跳到主要内容</a>
<header class="nav" id="nav">
  <div class="nav-inner">
    <a class="nav-brand" href="../index.html#top" aria-label="返回 HoloCubic OS 官网">
      <span class="brand-mark" aria-hidden="true"><span></span></span>
      <span class="brand-name">HoloCubic OS</span>
    </a>
    <nav class="nav-links" aria-label="主导航">
      <a href="../index.html#top">概览</a>
      <a href="../index.html#display">显示</a>
      <a href="../index.html#setup">配网</a>
      <a href="../index.html#developers">开发者</a>
      <a href="../index.html#specs">规格</a>
      <a href="index.html">{active_label}</a>
    </nav>
    <a class="nav-cta" href="../index.html#console">打开控制台 <span aria-hidden="true">↗</span></a>
    <button class="nav-menu" id="nav-menu" aria-label="打开菜单" aria-expanded="false" aria-controls="mobile-menu">
      <span></span><span></span>
    </button>
  </div>
  <div class="mobile-menu" id="mobile-menu" hidden>
    <a href="../index.html#top">概览</a>
    <a href="../index.html#display">显示</a>
    <a href="../index.html#setup">配网</a>
    <a href="../index.html#developers">开发者</a>
    <a href="../index.html#specs">规格</a>
    <a href="index.html">{active_label}</a>
    <a href="../index.html#console">打开控制台</a>
  </div>
</header>
"""

FOOTER_HTML = """<footer class="docs-foot">
  <div class="docs-foot-inner">
    <span>实现状态以 <a href="STATUS.html">STATUS.md</a> 为准 · 页面由 <code>website/build_docs.py</code> 从主线 docs 生成</span>
    <span><a href="index.html">全部文档</a> · <a href="../index.html#top">返回官网 ↗</a></span>
  </div>
</footer>
"""

CODE_RE = re.compile(r"```([^\n`]*)\n(.*?)\n?```", re.S)
LINK_RE = re.compile(r"(?<!!)\[([^\]]+)\]\(([^)\s]+)(?:\s+\"[^\"]*\")?\)")
AUTOLINK_RE = re.compile(r"<(https?://[^>]+)>")
SEP_RE = re.compile(r"^\|?\s*:?-{2,}:?\s*(\|\s*:?-{2,}:?\s*)+\|?$")
HEAD_RE = re.compile(r"^(#{1,6})\s+(.*?)\s*#*\s*$")
UL_RE = re.compile(r"^(\s*)[-*+]\s+(.*)$")
OL_RE = re.compile(r"^(\s*)(\d+)\.\s+(.*)$")
DATE_RE = re.compile(r"(?:最后同步|更新)[：:]*\s*\*{0,2}(\d{4}-\d{2}-\d{2})")


def esc(text: str) -> str:
    return html.escape(text, quote=True)


def slugify(text: str) -> str:
    plain = re.sub(r"[`*_\[\]]", "", text).strip().lower()
    slug = re.sub(r"[^\w\u4e00-\u9fff-]+", "-", plain).strip("-")
    return slug or "section"


def join_wrapped(lines: list[str]) -> str:
    out = ""
    for line in lines:
        line = line.strip()
        if not line:
            continue
        if out and out[-1].isascii() and out[-1].isalnum() and line[0].isascii() and line[0].isalnum():
            out += " " + line
        else:
            out += line
    return out


def inline(text: str, available: set[str]) -> str:
    """行内 Markdown → HTML；先保护代码跨度与生成标签，其余文本转义以杜绝原始 HTML 泄漏。"""
    holds: list[str] = []

    def hold(raw_html: str) -> str:
        holds.append(raw_html)
        return "\x00H%d\x00" % (len(holds) - 1)

    def hold_code(m: re.Match) -> str:
        return hold("<code>" + esc(m.group(2)) + "</code>")

    text = re.sub(r"(`+)(.*?)\1", hold_code, text, flags=re.S)

    # 自动链接 <https://...>
    text = AUTOLINK_RE.sub(
        lambda m: hold('<a href="%s" target="_blank" rel="noopener">%s</a>' % (esc(m.group(1)), esc(m.group(1)))),
        text,
    )

    def link_repl(m: re.Match) -> str:
        label, url = m.group(1), m.group(2)
        inner = inline_unprotected(label, available)
        if url.startswith("http://") or url.startswith("https://"):
            return hold('<a href="%s" target="_blank" rel="noopener">%s</a>' % (esc(url), inner))
        if url.startswith("#"):
            return hold('<a href="%s">%s</a>' % (esc(url), inner))
        stem = re.sub(r"\.md(#.*)?$", "", url.split("/")[-1])
        if stem in available and "/" not in url:
            return hold('<a href="%s.html">%s</a>' % (esc(stem), inner))
        # 主线工程内部文件（../CONTRACT.md、../../ref/...）未在官网发布，降级为代码展示，避免死链
        return hold('<code title="主线工程内文档，未在官网发布">%s</code>' % inner)

    text = LINK_RE.sub(link_repl, text)
    text = re.sub(r"\*\*(.+?)\*\*", lambda m: hold("<strong>%s</strong>" % m.group(1)), text)
    text = re.sub(r"(?<![\w*])\*([^*\n]+?)\*(?![\w*])", lambda m: hold("<em>%s</em>" % m.group(1)), text)
    text = esc(text)
    hold_re = re.compile(r"\x00H(\d+)\x00")

    def restore(m: re.Match) -> str:
        raw = holds[int(m.group(1))]
        return hold_re.sub(restore, raw) if "\x00H" in raw else raw

    return hold_re.sub(restore, text)


def inline_unprotected(text: str, available: set[str]) -> str:
    """链接文字中的行内代码与粗体，返回已转义、可安全嵌入标签内部的 HTML。"""
    codes: list[str] = []

    def hold(m: re.Match) -> str:
        codes.append("<code>" + esc(m.group(2)) + "</code>")
        return "\x00C%d\x00" % (len(codes) - 1)

    text = re.sub(r"(`+)(.*?)\1", hold, text, flags=re.S)
    text = esc(text)
    text = re.sub(r"\*\*(.+?)\*\*", r"<strong>\1</strong>", text)
    for i, code in enumerate(codes):
        text = text.replace("\x00C%d\x00" % i, code)
    return text


def split_table_row(line: str) -> list[str]:
    s = line.strip()
    if s.startswith("|"):
        s = s[1:]
    if s.endswith("|") and not s.endswith(r"\|"):
        s = s[:-1]
    return [c.strip().replace(r"\|", "|") for c in re.split(r"(?<!\\)\|", s)]


def render_table(lines: list[str], available: set[str]) -> str:
    aligns = [a.strip() for a in split_table_row(lines[1])]
    align_attr = []
    for a in aligns:
        if a.startswith(":") and a.endswith(":"):
            align_attr.append("center")
        elif a.endswith(":"):
            align_attr.append("right")
        else:
            align_attr.append("left")
    head = split_table_row(lines[0])
    ths = "".join(
        '<th%s>%s</th>' % ((' style="text-align:%s"' % align_attr[i]) if i < len(align_attr) else "", inline(c, available))
        for i, c in enumerate(head)
    )
    rows = []
    for row in lines[2:]:
        cells = split_table_row(row)
        tds = "".join(
            '<td%s>%s</td>' % ((' style="text-align:%s"' % align_attr[i]) if i < len(align_attr) else "", inline(c, available))
            for i, c in enumerate(cells)
        )
        rows.append("<tr>%s</tr>" % tds)
    return '<div class="doc-table-wrap"><table class="doc-table"><thead><tr>%s</tr></thead><tbody>%s</tbody></table></div>' % (ths, "\n".join(rows))


def render_list(lines: list[str], available: set[str]) -> str:
    """支持两级嵌套及多行续行。"""
    items: list[list] = []
    for line in lines:
        m = UL_RE.match(line)
        kind = "ul"
        if not m:
            m = OL_RE.match(line)
            kind = "ol"
        if m:
            indent = len(m.group(1).replace("\t", "    "))
            level = 0 if indent < 2 else 1
            body = m.group(2) if kind == "ul" else m.group(3)
            items.append([level, kind, body])
        elif items and line.startswith("  ") and line.strip():
            items[-1][2] += " " + line.strip()
    out: list[str] = []
    stack: list[tuple[int, str]] = []
    for level, kind, body in items:
        if not stack or level > stack[-1][0]:
            out.append("<%s>" % kind)
            stack.append((level, kind))
        else:
            while stack and stack[-1][0] > level:
                out.append("</li></%s>" % stack.pop()[1])
            out.append("</li>")
            if stack[-1][1] != kind:
                out.append("</%s><%s>" % (stack[-1][1], kind))
                stack[-1] = (level, kind)
        out.append("<li>%s" % inline(body, available))
    while stack:
        out.append("</li></%s>" % stack.pop()[1])
    return "".join(out)


def is_list_start(line: str) -> bool:
    return bool(UL_RE.match(line) or OL_RE.match(line))


def render_blocks(lines: list[str], available: set[str], slugs: dict[str, int], toc: list[tuple[int, str, str]]) -> str:
    out: list[str] = []
    i = 0
    n = len(lines)
    while i < n:
        line = lines[i]
        stripped = line.strip()
        if not stripped:
            i += 1
            continue

        # 代码块
        if stripped.startswith("```") or stripped.startswith("~~~"):
            fence = stripped[:3]
            lang = stripped[3:].strip() or "text"
            buf = []
            i += 1
            while i < n and not lines[i].strip().startswith(fence):
                buf.append(lines[i])
                i += 1
            i += 1
            label = esc(lang)
            out.append(
                '<div class="code-card"><div class="code-head"><span>%s</span>'
                '<button class="code-copy" type="button">复制</button></div>'
                '<pre><code>%s</code></pre></div>' % (label, esc("\n".join(buf)))
            )
            continue

        # 标题
        m = HEAD_RE.match(stripped)
        if m:
            level = len(m.group(1))
            raw = m.group(2)
            base = slugify(re.sub(r"[`*_]", "", raw))
            count = slugs.get(base, 0)
            slugs[base] = count + 1
            anchor = base if count == 0 else "%s-%d" % (base, count + 1)
            if level in (2, 3):
                toc.append((level, anchor, re.sub(r"[`*_\[\]]", "", raw)))
            out.append('<h%d id="%s">%s</h%d>' % (level, esc(anchor), inline(raw, available), level))
            i += 1
            continue

        # 分割线
        if re.fullmatch(r"(-{3,}|\*{3,}|_{3,})", stripped):
            out.append('<hr class="doc-rule">')
            i += 1
            continue

        # 表格
        if stripped.startswith("|") and i + 1 < n and SEP_RE.match(lines[i + 1].strip()):
            j = i + 2
            while j < n and lines[j].strip().startswith("|"):
                j += 1
            out.append(render_table(lines[i:j], available))
            i = j
            continue

        # 引用 → Apple 风格 callout
        if stripped.startswith(">"):
            buf = []
            while i < n and lines[i].strip().startswith(">"):
                buf.append(re.sub(r"^\s*>\s?", "", lines[i]))
                i += 1
            title_m = re.match(r"^\s*\*\*(.+?)\*\*", buf[0]) if buf else None
            title = title_m.group(1) if title_m else "说明"
            if title_m:
                buf[0] = re.sub(r"^\s*\*\*.+?\*\*\s*[：:]?\s*", "", buf[0], count=1)
            out.append('<aside class="doc-callout"><div class="doc-callout-title">%s</div>%s</aside>' % (
                esc(title), render_blocks(buf, available, slugs, toc)
            ))
            continue

        # 列表
        if is_list_start(line):
            j = i
            while j < n and (is_list_start(lines[j]) or (lines[j].startswith("  ") and lines[j].strip() and not HEAD_RE.match(lines[j].strip()))):
                j += 1
            out.append(render_list(lines[i:j], available))
            i = j
            continue

        # 段落
        buf = []
        while i < n:
            cur = lines[i].strip()
            if not cur:
                break
            if cur.startswith("```") or cur.startswith("~~~") or HEAD_RE.match(cur) or cur.startswith(">") \
                    or re.fullmatch(r"(-{3,}|\*{3,}|_{3,})", cur) or is_list_start(lines[i]) \
                    or (cur.startswith("|") and i + 1 < n and SEP_RE.match(lines[i + 1].strip())):
                break
            buf.append(cur)
            i += 1
        if buf:
            out.append("<p>%s</p>" % inline(join_wrapped(buf), available))
    return "\n".join(out)


def extract_summary(lines: list[str]) -> str:
    for line in lines:
        s = line.strip()
        if not s or s.startswith("#") or s.startswith(">") or s.startswith("|") or s.startswith("```") or s.startswith("---"):
            continue
        if is_list_start(s):
            continue
        s = re.sub(r"\[([^\]]+)\]\([^)]+\)", r"\1", s)
        s = re.sub(r"[`*_]", "", s)
        s = re.sub(r"<[^>]+>", "", s)
        return s[:110] + ("…" if len(s) > 110 else "")
    return "工程参考文档。"


def page(title: str, label: str, main_html: str) -> str:
    return """<!DOCTYPE html>
<html lang="zh-CN">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
<meta name="theme-color" content="#000000">
<meta name="description" content="HoloCubic OS 工程文档 — %(desc)s">
<title>%(title)s · HoloCubic OS 文档</title>
<link rel="stylesheet" href="../styles.css">
<link rel="stylesheet" href="docs.css">
</head>
<body class="doc-page">
%(nav)s
%(main)s
%(foot)s
<script src="../app.js"></script>
<script src="docs.js"></script>
</body>
</html>
""" % {
        "desc": esc(title),
        "title": esc(title),
        "nav": NAV_HTML.format(active_label=esc(label)),
        "main": main_html,
        "foot": FOOTER_HTML,
    }


def sidebar(active: str, stems: list[str]) -> str:
    groups_html = []
    for name, group_stems in GROUPS:
        visible = [s for s in group_stems if s in stems]
        if not visible:
            continue
        links = "".join(
            '<li><a href="%s.html"%s>%s</a></li>' % (
                s, ' class="is-active"' if s == active else "", meta[s]["title"]
            )
            for s in visible
        )
        groups_html.append('<div class="docs-group"><h3>%s</h3><ul>%s</ul></div>' % (esc(name), links))
    return '<aside class="docs-side" aria-label="文档目录"><h2>工程文档</h2>%s</aside>' % "".join(groups_html)


meta: dict[str, dict] = {}


def build(source: Path, out: Path) -> int:
    global meta
    out.mkdir(parents=True, exist_ok=True)
    md_files = sorted(source.glob("*.md"))
    if not md_files:
        raise SystemExit("未找到 Markdown 源文件：%s" % source)

    meta = {}
    bodies: dict[str, str] = {}
    tocs: dict[str, list[tuple[int, str, str]]] = {}
    for f in md_files:
        stem = f.stem
        lines = f.read_text(encoding="utf-8").replace("\r\n", "\n").split("\n")
        # 去掉首个 H1 作为页面标题，其余正文原样渲染
        title = stem
        start = 0
        for idx, line in enumerate(lines):
            m = HEAD_RE.match(line.strip())
            if m and len(m.group(1)) == 1:
                title = re.sub(r"[`*_]", "", m.group(2)).strip()
                start = idx + 1
                break
        body_lines = lines[start:]
        toc: list[tuple[int, str, str]] = []
        bodies[stem] = render_blocks(body_lines, {p.stem for p in md_files}, {}, toc)
        tocs[stem] = toc
        date_m = DATE_RE.search("\n".join(lines[:12]))
        meta[stem] = {
            "title": title,
            "date": date_m.group(1) if date_m else "",
            "summary": extract_summary(body_lines),
            "group": GROUP_ORDER.get(stem, 99),
        }

    stems = sorted(meta, key=lambda s: (meta[s]["group"], STEM_ORDER.get(s, 99), s))
    for stem in stems:
        info = meta[stem]
        toc_html = ""
        if tocs[stem]:
            links = "".join(
                '<a href="#%s"%s>%s</a>' % (esc(a), ' class="toc-sub"' if lvl == 3 else "", esc(t))
                for lvl, a, t in tocs[stem]
            )
            toc_html = '<aside class="doc-toc" aria-label="本页目录"><h2>本页内容</h2>%s</aside>' % links
        date_pill = '<span class="pill">最后同步 %s</span>' % info["date"] if info["date"] else ""
        main = """<main id="main" class="doc-shell">
%s
<article class="docs-article">
  <p class="doc-crumb"><a href="../index.html#top">HoloCubic OS</a><span>/</span><a href="index.html">文档</a><span>/</span>%s</p>
  <p class="doc-kicker">工程文档 · %s</p>
  <h1 class="doc-title">%s</h1>
  <div class="doc-meta"><span class="pill">docs/%s.md</span>%s<a href="index.html">全部文档 ↗</a></div>
  <div class="doc-prose">%s</div>
</article>
%s
</main>
""" % (
            sidebar(stem, stems),
            esc(info["title"]),
            esc(next((n for n, ss in GROUPS if stem in ss), "参考")),
            esc(info["title"]),
            esc(stem),
            date_pill,
            bodies[stem],
            toc_html,
        )
        (out / ("%s.html" % stem)).write_text(page(info["title"], info["title"], main), encoding="utf-8")

    # 文档总览页
    cards = []
    for name, group_stems in GROUPS:
        visible = [s for s in group_stems if s in meta]
        if not visible:
            continue
        item_html = "".join(
            '<a class="index-card" href="%s.html"><strong>%s</strong><small>docs/%s.md%s</small><p>%s</p></a>' % (
                s, esc(meta[s]["title"]), s,
                " · " + meta[s]["date"] if meta[s]["date"] else "",
                esc(meta[s]["summary"]),
            )
            for s in visible
        )
        cards.append('<section class="index-group"><h2>%s</h2><div class="index-cards">%s</div></section>' % (esc(name), item_html))
    index_main = """<main id="main">
<div class="index-head"><div class="wrap">
  <p class="kicker">Documentation</p>
  <h1>所有文档，<br>一处可读。</h1>
  <p class="lede">实现状态、系统架构、API 契约与验收记录，均以官网同款排版呈现。实现状态单一真源为 <a href="STATUS.html" style="color:#63b3ff">STATUS.md</a>。</p>
</div></div>
<div class="index-groups">%s</div>
</main>
""" % "\n".join(cards)
    (out / "index.html").write_text(page("工程文档", "文档", index_main), encoding="utf-8")
    (out / "docs.css").write_text(DOC_CSS, encoding="utf-8")
    (out / "docs.js").write_text(DOC_JS, encoding="utf-8")
    return len(stems)


def main() -> None:
    here = Path(__file__).resolve().parent
    ap = argparse.ArgumentParser(description="将主线 docs/*.md 构建为官网 Apple 风格 HTML 阅读页")
    ap.add_argument("--docs", type=Path, default=here.parent / "docs", help="主线 Markdown 源目录（默认 ../docs）")
    ap.add_argument("--out", type=Path, default=here / "docs", help="HTML 输出目录（默认 website/docs）")
    args = ap.parse_args()
    count = build(args.docs.resolve(), args.out.resolve())
    print("已生成 %d 篇文档阅读页 + index.html / docs.css / docs.js → %s" % (count, args.out))


if __name__ == "__main__":
    main()
