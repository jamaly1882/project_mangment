#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""يبني PDF عربيًا من docs/التقرير-النهائي.md (RTL سليم، خط Amiri، غلاف وفهرس)."""
import os, re
import arabic_reshaper
from bidi.algorithm import get_display
from reportlab.lib.pagesizes import A4
from reportlab.lib.units import mm
from reportlab.lib import colors
from reportlab.lib.styles import ParagraphStyle
from reportlab.lib.enums import TA_RIGHT, TA_CENTER, TA_LEFT
from reportlab.pdfbase import pdfmetrics
from reportlab.pdfbase.ttfonts import TTFont
from reportlab.lib.utils import ImageReader
from reportlab.platypus import (BaseDocTemplate, PageTemplate, Frame, Paragraph,
                                Spacer, Table, TableStyle, KeepTogether, PageBreak,
                                HRFlowable, ListFlowable, ListItem, Image)

B1, B2 = "\x01", "\x02"          # علامتا العريض بعد التشكيل
_reshaper = arabic_reshaper.ArabicReshaper(
    {"delete_harakat": True, "support_ligatures": True})

PAGE_W = A4[0] - 30 * mm

ROOT = "/home/user/project_mangment"
FONTS = os.path.join(ROOT, "assets/fonts")
OUT = os.path.join(ROOT, "docs/التقرير-النهائي.pdf")
MD = os.path.join(ROOT, "docs/التقرير-النهائي.md")
LOGO = os.path.join(ROOT, "docs/logo/roads_authority_logo.png")
TEAL = colors.HexColor("#0F4C5C")

pdfmetrics.registerFont(TTFont("Amiri", os.path.join(FONTS, "Amiri-Regular.ttf")))
pdfmetrics.registerFont(TTFont("Amiri-Bold", os.path.join(FONTS, "Amiri-Bold.ttf")))
pdfmetrics.registerFontFamily("Amiri", normal="Amiri", bold="Amiri-Bold",
                              italic="Amiri", boldItalic="Amiri-Bold")

GREEN = colors.HexColor("#0F5132")
GREEN_L = colors.HexColor("#E8F1EC")
GOLD = colors.HexColor("#B08D3F")
GREY = colors.HexColor("#5B6770")
LINE = colors.HexColor("#C9D6CE")


# نحفظ الأقواس اللاتينية كرموز خاصة حتى لا يقلبها محرك الاتجاه العربي،
# ثم نعيدها في مكانها الصحيح بعد ترتيب الاتجاه.
P_L, P_R = "\ue000", "\ue001"


def _is_arabic(ch):
    o = ord(ch)
    return (0x0600 <= o <= 0x06FF or 0x0750 <= o <= 0x077F
            or 0x08A0 <= o <= 0x08FF or 0xFB50 <= o <= 0xFDFF
            or 0xFE70 <= o <= 0xFEFF)


MIRROR = {"(": ")", ")": "(", "[": "]", "]": "[", "{": "}", "}": "{",
          "\u00ab": "\u00bb", "\u00bb": "\u00ab"}


def shape(text):
    """تشكيل عربي + إعادة ترتيب ثنائية الاتجاه، مع عكس الأقواس في السياق العربي."""
    if not text:
        return ""
    guarded = text.replace("(", P_L).replace(")", P_R)
    out = get_display(_reshaper.reshape(guarded))
    chars = list(out)
    for i, c in enumerate(chars):
        if c not in MIRROR:
            continue
        near_arabic = False
        for rng in (range(i - 1, -1, -1), range(i + 1, len(chars))):
            for j in rng:
                if chars[j] in MIRROR or chars[j].isspace() or chars[j] == "\u200f":
                    continue
                near_arabic = _is_arabic(chars[j])
                break
            if near_arabic:
                break
        if near_arabic:
            chars[i] = MIRROR[c]
    return "".join(chars).replace(P_L, "(").replace(P_R, ")")


def strip_marks(s):
    return s.replace(B1, "").replace(B2, "")


def markup_to_logical(text):
    """يحوّل **عريض** و`كود` إلى علامات داخلية مع تهريب HTML."""
    text = text.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")
    text = re.sub(r"`([^`]*)`", r"\1", text)
    return re.sub(r"\*\*([^*]+)\*\*",
                  lambda m: B1 + m.group(1) + B2, text)


def render_line(logical, size):
    """ينتج سطرًا مرئيًا واحدًا (بلا التفاف) مع غلاف Paragraph."""
    if logical.count(B1) != logical.count(B2):
        logical = strip_marks(logical)
    visual = shape(logical)
    if visual.count(B1) != visual.count(B2) or B1 not in visual:
        return strip_marks(visual)
    # قد ينقلب ترتيب العلامتين بعد الترتيب البصري (RTL): نضبط الفتح والإغلاق
    reversed_order = visual.find(B1) > visual.find(B2)
    visual = visual.replace(B1, "\x0b").replace(B2, "\x0c")
    open_t, close_t = ("\x0c", "\x0b") if reversed_order else ("\x0b", "\x0c")
    visual = (visual.replace(open_t, "<b>").replace(close_t, "</b>"))
    return visual


def ar_digits(n):
    """يحوّل الأرقام إلى أرقام عربية-هندية (١٢٣) لتنسيق عربي سليم."""
    return str(n).translate(str.maketrans("0123456789", "٠١٢٣٤٥٦٧٨٩"))


def bullet_para(text, marker, size=10.5, indent=6 * mm):
    """بند قائمة: العلامة في بداية السطر (يمين) والسطور التالية مزاحة."""
    logical = markup_to_logical(text)
    first_w = PAGE_W - indent
    lines = wrap(logical, size, first_w)
    if not lines:
        return []
    lines[0] = marker + "  " + lines[0]
    st_first = S["li"]
    st_next = ParagraphStyle("li2", parent=S["li"], rightIndent=indent)
    flows = [Paragraph(render_line(lines[0], size), st_first)]
    for ln in lines[1:]:
        flows.append(Paragraph(render_line(ln, size), st_next))
    return flows


def _fit(text, size, width, font):
    return pdfmetrics.stringWidth(strip_marks(shape(text)), font, size) <= width


def wrap(text, size, width, bold=False):
    """يقسّم نصًا منطقيًا على أسطر بحسب عرض الخط الفعلي، بلا أيتام."""
    font = "Amiri-Bold" if bold else "Amiri"
    words = text.split(" ")
    # ألصق علامات الترقيم المفردة بالكلمة السابقة
    merged = []
    for w in words:
        if merged and w and all(ch in "().,،؛:!؟»«-_/" for ch in w):
            merged[-1] = merged[-1] + w
        else:
            merged.append(w)
    words = [w for w in merged if w]
    lines, cur = [], ""
    for w in words:
        cand = (cur + " " + w) if cur else w
        if _fit(cand, size, width, font):
            cur = cand
        else:
            if cur:
                lines.append(cur)
            cur = w
    if cur:
        lines.append(cur)
    # لا تترك كلمة واحدة في آخر سطر إن أمكن سحب كلمة من السطر السابق
    if len(lines) >= 2 and len(lines[-1].split(" ")) == 1:
        prev = lines[-2].split(" ")
        if len(prev) > 1:
            trial_prev = " ".join(prev[:-1])
            trial_last = prev[-1] + " " + lines[-1]
            if _fit(trial_last, size, width, font):
                lines[-2] = trial_prev
                lines[-1] = trial_last
    return lines


def para(text, style, size, width=PAGE_W, extra=None, spaced=True):
    """يبني فقرات RTL بأسطر محسوبة يدويًا (يمنع الفوضى والفيض)."""
    flows = []
    for ln in wrap(markup_to_logical(text), size, width):
        flows.append(Paragraph(render_line(ln, size), style))
    return flows


def style(name, size, leading, **kw):
    kw.setdefault("alignment", TA_RIGHT)
    return ParagraphStyle(name, fontName="Amiri", fontSize=size, leading=leading,
                          wordWrap=None, **kw)


S = {
    "h1": style("h1", 20, 28, textColor=GREEN, spaceAfter=4, alignment=TA_CENTER),
    "h2": style("h2", 15, 22, textColor=GREEN, spaceBefore=12, spaceAfter=4),
    "h3": style("h3", 12.5, 18, textColor=GOLD, spaceBefore=9, spaceAfter=3),
    "body": style("body", 10.5, 17, spaceAfter=2),
    "li": style("li", 10.5, 17, spaceAfter=1),
    "cell": style("cell", 8.8, 12.5),
    "cellh": style("cellh", 9.2, 12.5, textColor=colors.white),
    "quote": style("quote", 10.5, 17, textColor=GREY, rightIndent=4, leftIndent=4),
}


def ar_page(n):
    return shape("صفحة " + str(n).translate(str.maketrans("0123456789", "٠١٢٣٤٥٦٧٨٩")))


_logo_img = ImageReader(LOGO)


def decorate(canv, doc):
    canv.saveState()
    w, h = A4
    canv.setFillColor(TEAL)
    canv.rect(0, h - 14 * mm, w, 14 * mm, stroke=0, fill=1)
    # الشعار داخل الشريط العلوي (يمين الصفحة)
    lh = 8.6 * mm
    lw = lh * _logo_img.getSize()[0] / _logo_img.getSize()[1]
    # خلفية بيضاء صغيرة للشعار حتى تظهر ألوانه بوضوح على الشريط الداكن
    canv.setFillColor(colors.white)
    canv.roundRect(w - 15.5 * mm - lw - 1.1 * mm, h - 13.1 * mm,
                   lw + 2.2 * mm, lh + 2.2 * mm, 1.4 * mm, stroke=0, fill=1)
    canv.drawImage(_logo_img, w - 16 * mm - lw, h - 12 * mm, lw, lh,
                   mask="auto", preserveAspectRatio=True)
    canv.setFillColor(colors.white)
    canv.setFont("Amiri-Bold", 9)
    canv.drawRightString(w - 16 * mm - lw - 4 * mm, h - 8.2 * mm,
                         shape("نظام إدارة المشاريع — azal"))
    canv.setFont("Amiri", 8)
    canv.drawString(15 * mm, h - 8.2 * mm, shape("التقرير النهائي"))
    canv.setStrokeColor(GOLD); canv.setLineWidth(1.4)
    canv.line(15 * mm, h - 15.2 * mm, w - 15 * mm, h - 15.2 * mm)
    canv.setStrokeColor(LINE); canv.setLineWidth(0.6)
    canv.line(15 * mm, 14 * mm, w - 15 * mm, 14 * mm)
    canv.setFillColor(GREY); canv.setFont("Amiri", 8)
    canv.drawRightString(w - 15 * mm, 9 * mm, shape("سرّي — للاستخدام الداخلي"))
    canv.drawCentredString(w / 2, 9 * mm, ar_page(doc.page))
    canv.restoreState()


class Doc(BaseDocTemplate):
    def __init__(self, fn, **kw):
        super().__init__(fn, pagesize=A4, leftMargin=15 * mm, rightMargin=15 * mm,
                         topMargin=21 * mm, bottomMargin=18 * mm,
                         title="التقرير النهائي — نظام إدارة المشاريع azal",
                         author="فريق azal", **kw)
        f = Frame(self.leftMargin, self.bottomMargin, self.width, self.height, id="n")
        self.addPageTemplates([PageTemplate(id="p", frames=[f], onPage=decorate)])


# ----------------------------- الجداول -----------------------------
def build_table(rows):
    def cells(r):
        return [c.strip() for c in r.strip().strip("|").split("|")]

    header = cells(rows[0])
    body = []
    for r in rows[1:]:
        c = cells(r)
        if all(re.fullmatch(r":?-{2,}:?", x) for x in c if x):
            continue
        body.append(c)
    ncol = max([len(header)] + [len(b) for b in body])
    header += [""] * (ncol - len(header))
    body = [b + [""] * (ncol - len(b)) for b in body]

    # عرض الأعمدة بحسب أطول محتوى فيها
    weights = []
    for c in range(ncol):
        longest = 0
        for r in [header] + body:
            longest = max(longest, min(len(strip_marks(r[c])), 90))
        weights.append(max(longest, 8))
    total = sum(weights)
    widths = [PAGE_W * w / total for w in weights]
    # حد أدنى وأقصى معقولة
    widths = [max(18 * mm, min(w, 0.55 * PAGE_W)) for w in widths]
    scale = PAGE_W / sum(widths)
    widths = [w * scale for w in widths]

    def cell(text, st, width):
        flows = para(text, st, st.fontSize, width - 10)
        return flows if flows else [Paragraph("", st)]

    data = [[cell(c, S["cellh"], widths[i]) and cell(c, S["cellh"], widths[i])
             for i, c in enumerate(header)]]
    for r in body:
        data.append([cell(c, S["cell"], widths[i]) for i, c in enumerate(r)])

    t = Table(data, colWidths=widths, repeatRows=1, hAlign="CENTER")
    st = [("BACKGROUND", (0, 0), (-1, 0), GREEN),
          ("VALIGN", (0, 0), (-1, -1), "MIDDLE"),
          ("TOPPADDING", (0, 0), (-1, -1), 4),
          ("BOTTOMPADDING", (0, 0), (-1, -1), 4),
          ("LEFTPADDING", (0, 0), (-1, -1), 5),
          ("RIGHTPADDING", (0, 0), (-1, -1), 5),
          ("GRID", (0, 0), (-1, -1), 0.4, LINE),
          ("LINEBELOW", (0, 0), (-1, 0), 0.8, GOLD)]
    for r in range(1, len(data)):
        if r % 2 == 0:
            st.append(("BACKGROUND", (0, r), (-1, r), GREEN_L))
    t.setStyle(TableStyle(st))
    return t


LATIN_TOKEN = re.compile(r"[A-Za-z0-9_@#$%^&*+=<>(){}\[\]|~`'\".,;:!?/\\-]+")


def _esc(t):
    return (t.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")
             .replace(" ", "&nbsp;"))


BOX = {"\u2502": "|", "\u251c": "+", "\u2514": "+", "\u2500": "-",
       "\u2551": "|", "\u2550": "="}


def code_line(row):
    """سطر كود (لاتيني فقط): Roman/ASCII مضمون، مع الحفاظ على المسافات."""
    row = "".join(BOX.get(c, c) for c in row)
    esc = (row.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;"))
    # عرض ثابت للخط الروماني، مع مسافات غير قابلة للكسر
    return esc.replace(" ", "&nbsp;") or "&nbsp;"


# ----------------------------- Markdown -----------------------------
def parse(md):
    H2_N = [1]
    lines = md.splitlines()
    flow, i = [], 0
    while i < len(lines):
        s = lines[i].strip()
        if not s:
            i += 1; continue
        if s.startswith("### "):
            flow += para(s[4:], S["h3"], 12.5); i += 1; continue
        if s.startswith("## "):
            title = re.sub(r"^\s*\d+\)\s*", "", s[3:])
            flow.append(Paragraph(shape("%d) %s" % (H2_N[0], title)), S["h2"]))
            H2_N[0] += 1
            flow.append(HRFlowable(width="100%", thickness=0.7, color=LINE,
                                   spaceBefore=1, spaceAfter=5))
            i += 1; continue
        if s.startswith("# "):
            flow.append(Paragraph(shape(s[2:]), S["h1"])); i += 1; continue
        if s.startswith("```"):
            i += 1; buf = []
            while i < len(lines) and not lines[i].strip().startswith("```"):
                buf.append(lines[i]); i += 1
            i += 1
            for row in buf:
                flow.append(Paragraph(code_line(row), ParagraphStyle(
                    "code", fontName="Courier", fontSize=8, leading=11.5,
                    alignment=TA_LEFT, textColor=colors.HexColor("#243B2E"))))
            flow.append(Spacer(1, 6))
            continue
        if s.startswith("|"):
            rows = []
            while i < len(lines) and lines[i].strip().startswith("|"):
                rows.append(lines[i].strip()); i += 1
            flow.append(build_table(rows)); flow.append(Spacer(1, 5)); continue
        if s.startswith("> "):
            buf = []
            while i < len(lines) and lines[i].strip().startswith(">"):
                buf.append(lines[i].strip().lstrip(">").strip()); i += 1
            flow += para(" ".join(buf), S["quote"], 10.5, PAGE_W - 8)
            flow.append(Spacer(1, 4)); continue
        if re.match(r"^(-{3,}|\*{3,})$", s):
            flow.append(HRFlowable(width="100%", thickness=0.8, color=GOLD,
                                   spaceBefore=6, spaceAfter=8)); i += 1; continue
        if re.match(r"^[-*] ", s):
            items = []
            while i < len(lines):
                cur_line = lines[i]
                if re.match(r"^[-*] ", cur_line.strip()):
                    items.append(cur_line.strip()[2:]); i += 1
                elif (cur_line.startswith("  ") and cur_line.strip()
                      and not cur_line.strip().startswith(("#", "|", "---"))):
                    if not items:
                        break
                    items[-1] += " " + cur_line.strip(); i += 1
                else:
                    break
            for x in items:
                flow += bullet_para(x, "•")
            flow.append(Spacer(1, 3))
            continue
        if re.match(r"^\d+\. ", s):
            items = []
            while i < len(lines):
                cur_line = lines[i]
                if re.match(r"^\d+\. ", cur_line.strip()):
                    items.append(re.sub(r"^\d+\. ", "", cur_line.strip())); i += 1
                elif (cur_line.startswith("  ") and cur_line.strip()
                      and not cur_line.strip().startswith(("#", "|", "---"))):
                    if not items:
                        break
                    items[-1] += " " + cur_line.strip(); i += 1
                else:
                    break
            for n, x in enumerate(items, 1):
                flow += bullet_para(x, ar_digits(n) + ".")
            flow.append(Spacer(1, 3))
            continue
        buf = []
        while i < len(lines):
            t = lines[i].strip()
            if (not t or t.startswith(("#", "|", ">", "```", "---"))
                    or re.match(r"^[-*] ", t) or re.match(r"^\d+\. ", t)):
                break
            buf.append(t); i += 1
        flow += para(" ".join(buf), S["body"], 10.5)
        flow.append(Spacer(1, 4))
    return flow


md = open(MD, encoding="utf-8").read()

# ----------------------------- الغلاف -----------------------------
cover = [Spacer(1, 6 * mm)]
_logo = Image(LOGO)
_lw = 46 * mm
_logo.drawWidth = _lw
_logo.drawHeight = _lw * _logo.imageHeight / _logo.imageWidth
cover.append(_logo)
cover.append(Spacer(1, 4 * mm))
for t, sz in [("الجمهورية اليمنية", 12),
              ("الوحدة التنفيذية لصيانة الطرق والأماكن العامة", 12)]:
    cover.append(Paragraph(shape(t), style("c" + t, sz, 19, alignment=TA_CENTER,
                                          textColor=GREY)))
cover += [Spacer(1, 10 * mm),
          HRFlowable(width="55%", thickness=1.2, color=GOLD, hAlign="CENTER"),
          Spacer(1, 12 * mm),
          Paragraph(shape("التقرير النهائي"),
                    style("t", 40, 52, alignment=TA_CENTER, textColor=GREEN)),
          Spacer(1, 3 * mm),
          Paragraph(shape("نظام إدارة المشاريع — azal"),
                    style("st", 21, 31, alignment=TA_CENTER, textColor=GOLD)),
          Spacer(1, 7 * mm),
          Paragraph(shape("منصة متكاملة لإدارة المشاريع والبنود والتنفيذ والحسابات"),
                    style("d", 12.5, 20, alignment=TA_CENTER, textColor=GREY)),
          Paragraph(shape("Flutter · Firebase Firestore · Supabase Storage"),
                    style("d2", 10.5, 16, alignment=TA_CENTER, textColor=GREY)),
          Spacer(1, 16 * mm)]

meta = [("الإصدار", "1.0.0+1"),
        ("اسم الحزمة", "com.project.manger"),
        ("الفرع", "arena/5b4e6217-project-mangment"),
        ("أساس المراجعة", "7e39e30 (master)"),
        ("تاريخ التقرير", "11 ديسمبر 2026م — 2 رجب 1448هـ"),
        ("التصنيف", "سرّي — للاستخدام الداخلي")]
mt_rows = []
for k, v in meta:
    st_k = style("mk" + k, 10, 15, textColor=colors.white)
    mt_rows.append([Paragraph(shape(k), st_k), Paragraph(shape(v), style("mv" + k, 10, 15))])
mt = Table(mt_rows, colWidths=[52 * mm, 84 * mm], hAlign="CENTER")
mt.setStyle(TableStyle([
    ("BACKGROUND", (0, 0), (0, -1), GREEN),
    ("BACKGROUND", (1, 0), (1, -1), GREEN_L),
    ("GRID", (0, 0), (-1, -1), 0.4, LINE),
    ("VALIGN", (0, 0), (-1, -1), "MIDDLE"),
    ("ALIGN", (0, 0), (0, -1), "RIGHT"),
    ("TOPPADDING", (0, 0), (-1, -1), 6), ("BOTTOMPADDING", (0, 0), (-1, -1), 6),
    ("LEFTPADDING", (0, 0), (-1, -1), 8), ("RIGHTPADDING", (0, 0), (-1, -1), 8),
]))
cover.append(mt)
cover += [Spacer(1, 18 * mm),
          Paragraph(shape("أُعِدّ هذا التقرير بمراجعة شاملة للمستودع: "
                          "الكود، الوثائق، قواعد الأمان، والاختبارات."),
                    style("foot", 10.5, 17, alignment=TA_CENTER, textColor=GREY)),
          PageBreak()]

# ----------------------------- الفهرس -----------------------------
toc = [Paragraph(shape("المحتويات"), S["h1"]),
       HRFlowable(width="100%", thickness=1, color=GOLD, spaceAfter=10)]
for n, sec in enumerate(re.findall(r"^## (.+)$", md, re.M)):
    title = re.sub(r"^\s*\d+\)\s*", "", sec)
    toc.append(Paragraph(shape("%s. %s" % (ar_digits(n + 1), title)),
                         style("toc%d" % n, 11.5, 22,
                               textColor=colors.HexColor("#243B2E"))))
toc.append(PageBreak())

# ----------------------------- صفحة الاعتماد -----------------------------
sign = [PageBreak(), Spacer(1, 10 * mm),
        Paragraph(shape("اعتماد التقرير"), S["h1"]),
        HRFlowable(width="100%", thickness=1, color=GOLD, spaceBefore=2, spaceAfter=12)]

sig_logo = Image(LOGO)
sig_logo.drawWidth = 21 * mm
sig_logo.drawHeight = 21 * mm * sig_logo.imageHeight / sig_logo.imageWidth

sign.append(sig_logo)
sign.append(Spacer(1, 4 * mm))
sign.append(Paragraph(shape("الوحدة التنفيذية لصيانة الطرق والأماكن العامة"),
                      style("sl", 11.5, 18, alignment=TA_CENTER, textColor=GREEN)))
sign.append(Paragraph(shape("نظام إدارة المشاريع — azal"),
                      style("sl2", 10.5, 16, alignment=TA_CENTER, textColor=GREY)))
sign.append(Spacer(1, 14 * mm))

SIG_TITLES = ["مدير إدارة المشاريع", "المدير المالي", "المشرف الرئيسي (المدير)"]
cells = []
for t in SIG_TITLES:
    cells.append([
        Paragraph(shape("الاسم: ................................"),
                  style("sg1", 10, 17, alignment=TA_CENTER)),
        Spacer(1, 12 * mm),
        Paragraph(shape("التوقيع: ................................"),
                  style("sg2", 10, 17, alignment=TA_CENTER)),
        Spacer(1, 7 * mm),
        Paragraph(shape(t), style("sg3", 10.5, 17, alignment=TA_CENTER,
                                  textColor=GREEN)),
    ])
grid = Table([[cells[0], cells[1], cells[2]]],
             colWidths=[PAGE_W / 3] * 3, hAlign="CENTER", rowHeights=[48 * mm])
grid.setStyle(TableStyle([
    ("GRID", (0, 0), (-1, -1), 0.4, LINE),
    ("BACKGROUND", (0, 0), (-1, -1), GREEN_L),
    ("VALIGN", (0, 0), (-1, -1), "TOP"),
    ("TOPPADDING", (0, 0), (-1, -1), 6),
]))
sign.append(grid)
sign.append(Spacer(1, 16 * mm))
sign.append(Paragraph(shape("ختم الجهة"), style("st2", 10, 16, alignment=TA_CENTER,
                                               textColor=GREY)))
sign.append(Spacer(1, 26 * mm))
sign.append(HRFlowable(width="45%", thickness=0.8, color=LINE, hAlign="CENTER"))

doc = Doc(OUT)
doc.build(cover + toc + parse(md) + sign)
print("OK", OUT, os.path.getsize(OUT), "bytes")
