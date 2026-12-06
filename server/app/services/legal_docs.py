from __future__ import annotations

import html
import json
import re
from dataclasses import dataclass
from datetime import date
from pathlib import Path

from app.core.config import settings

ALLOWED_SLUGS = ("user-agreement", "privacy-policy")

_SLUG_META = {
    "user-agreement": {
        "title": "用户协议",
        "related_href": "./privacy-policy.html",
        "related_label": "隐私政策",
    },
    "privacy-policy": {
        "title": "隐私政策",
        "related_href": "./user-agreement.html",
        "related_label": "用户协议",
    },
}


@dataclass
class LegalDoc:
    slug: str
    title: str
    updated_at: str
    body: str

    def to_dict(self) -> dict[str, str]:
        return {
            "slug": self.slug,
            "title": self.title,
            "updated_at": self.updated_at,
            "body": self.body,
        }


class LegalDocsError(RuntimeError):
    pass


def resolve_legal_dir() -> Path:
    raw = (settings.legal_dir or "").strip() or "../website/legal"
    path = Path(raw)
    if not path.is_absolute():
        path = (Path.cwd() / path).resolve()
    return path


def _content_path(slug: str) -> Path:
    return resolve_legal_dir() / "content" / f"{slug}.json"


def _html_path(slug: str) -> Path:
    return resolve_legal_dir() / f"{slug}.html"


def _default_doc(slug: str) -> LegalDoc:
    meta = _SLUG_META[slug]
    return LegalDoc(
        slug=slug,
        title=meta["title"],
        updated_at=date.today().isoformat(),
        body="",
    )


def list_docs() -> list[LegalDoc]:
    return [get_doc(slug) for slug in ALLOWED_SLUGS]


def get_doc(slug: str) -> LegalDoc:
    if slug not in ALLOWED_SLUGS:
        raise LegalDocsError("未知协议")
    path = _content_path(slug)
    if not path.exists():
        return _default_doc(slug)
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        raise LegalDocsError(f"读取协议失败：{exc}") from exc
    meta = _SLUG_META[slug]
    return LegalDoc(
        slug=slug,
        title=str(data.get("title") or meta["title"]).strip() or meta["title"],
        updated_at=str(data.get("updated_at") or date.today().isoformat()).strip(),
        body=str(data.get("body") or ""),
    )


def save_doc(*, slug: str, title: str, updated_at: str, body: str) -> LegalDoc:
    if slug not in ALLOWED_SLUGS:
        raise LegalDocsError("未知协议")
    meta = _SLUG_META[slug]
    cleaned_title = title.strip() or meta["title"]
    cleaned_updated = updated_at.strip() or date.today().isoformat()
    cleaned_body = body.replace("\r\n", "\n").strip()
    doc = LegalDoc(
        slug=slug,
        title=cleaned_title,
        updated_at=cleaned_updated,
        body=cleaned_body,
    )

    legal_dir = resolve_legal_dir()
    content_dir = legal_dir / "content"
    content_dir.mkdir(parents=True, exist_ok=True)
    _content_path(slug).write_text(
        json.dumps(doc.to_dict(), ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )
    _html_path(slug).write_text(render_html(doc), encoding="utf-8")
    return doc


def _body_to_article_html(body: str) -> str:
    """极简 Markdown：## 标题、段落、`- ` 列表。"""
    text = body.replace("\r\n", "\n").strip()
    if not text:
        return "<p></p>"

    blocks = re.split(r"\n\s*\n", text)
    parts: list[str] = []
    for block in blocks:
        lines = [ln.rstrip() for ln in block.split("\n") if ln.strip() != ""]
        if not lines:
            continue
        if len(lines) == 1 and lines[0].startswith("## "):
            heading = html.escape(lines[0][3:].strip())
            parts.append(f"<h2>{heading}</h2>")
            continue
        if all(ln.startswith("- ") for ln in lines):
            items = "".join(
                f"<li>{html.escape(ln[2:].strip())}</li>" for ln in lines
            )
            parts.append(f"<ul>{items}</ul>")
            continue
        # 段内可混 ## 行
        buf: list[str] = []
        for ln in lines:
            if ln.startswith("## "):
                if buf:
                    parts.append(f"<p>{'<br />'.join(html.escape(x) for x in buf)}</p>")
                    buf = []
                parts.append(f"<h2>{html.escape(ln[3:].strip())}</h2>")
            else:
                buf.append(ln)
        if buf:
            parts.append(f"<p>{'<br />'.join(html.escape(x) for x in buf)}</p>")
    return "\n      ".join(parts) if parts else "<p></p>"


def render_html(doc: LegalDoc) -> str:
    meta = _SLUG_META[doc.slug]
    article = _body_to_article_html(doc.body)
    title = html.escape(doc.title)
    updated = html.escape(doc.updated_at)
    related_href = meta["related_href"]
    related_label = html.escape(meta["related_label"])
    return f"""<!DOCTYPE html>
<html lang="zh-CN">
<head>
  <meta charset="UTF-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1" />
  <title>{title} · Cici</title>
  <style>
    :root {{
      color-scheme: light;
      --ink: #1f2a37;
      --muted: #6b7a90;
      --bg: #f5f8fc;
      --card: #ffffff;
      --line: #e8eef6;
      --accent: #4e7cff;
    }}
    * {{ box-sizing: border-box; }}
    body {{
      margin: 0;
      font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", "PingFang SC",
        "Hiragino Sans GB", "Microsoft YaHei", sans-serif;
      background: linear-gradient(180deg, #eef4ff 0%, var(--bg) 40%, #fff 100%);
      color: var(--ink);
      line-height: 1.7;
    }}
    .wrap {{
      max-width: 720px;
      margin: 0 auto;
      padding: 28px 20px 48px;
    }}
    .brand {{
      font-size: 14px;
      font-weight: 700;
      color: var(--accent);
      letter-spacing: 0.02em;
      margin-bottom: 10px;
    }}
    h1 {{
      margin: 0 0 8px;
      font-size: 28px;
      font-weight: 800;
    }}
    .meta {{
      color: var(--muted);
      font-size: 13px;
      margin-bottom: 22px;
    }}
    article {{
      background: var(--card);
      border: 1px solid var(--line);
      border-radius: 18px;
      padding: 22px 20px;
    }}
    h2 {{
      font-size: 17px;
      margin: 22px 0 8px;
    }}
    h2:first-child {{ margin-top: 0; }}
    p, li {{ margin: 0 0 10px; }}
    ul {{ padding-left: 1.2em; margin: 0 0 10px; }}
    .footer {{
      margin-top: 18px;
      color: var(--muted);
      font-size: 13px;
    }}
    a {{ color: var(--accent); }}
  </style>
</head>
<body>
  <div class="wrap">
    <div class="brand">Cici 英语</div>
    <h1>{title}</h1>
    <div class="meta">更新日期：{updated}</div>
    <article>
      {article}
    </article>
    <p class="footer">相关文档：<a href="{related_href}">{related_label}</a></p>
  </div>
</body>
</html>
"""
